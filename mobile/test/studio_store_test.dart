import 'dart:io';
import 'dart:typed_data';

import 'package:ctc_printer/studio/studio_document.dart';
import 'package:ctc_printer/studio/studio_library.dart';
import 'package:ctc_printer/studio/studio_signature_starters.dart';
import 'package:ctc_printer/studio/studio_starters.dart';
import 'package:ctc_printer/studio/studio_store.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory root;
  late FileStudioStore store;

  setUp(() {
    root = Directory.systemTemp.createTempSync('studio-store');
    store = FileStudioStore(() async => root);
  });
  tearDown(() => root.deleteSync(recursive: true));

  File fileFor(String id) => File('${root.path}/labels/$id.json');

  test('a label survives a save and reload, accents and line breaks included',
      () async {
    final label = StudioDocument.text('Zoë & Søren\niced “oat” ☕');
    await store.save(label);

    final contents = await FileStudioStore(() async => root).list();
    expect(contents.unreadable, isEmpty);
    final loaded = contents.labels.single;
    expect(loaded.id, label.id);
    expect(loaded.text, 'Zoë & Søren\niced “oat” ☕');
    expect(loaded.title, 'Zoë & Søren');
    expect(loaded.createdAt, label.createdAt);
    expect(loaded.updatedAt, label.updatedAt);
  });

  test('every starter survives a save, and older labels still open', () async {
    for (final starter in [...studioStarters, ...studioSignatureStarters]) {
      final label = StudioDocument.create(starter.elements);
      await store.save(label);
      final loaded =
          (await store.list()).labels.firstWhere((item) => item.id == label.id);
      expect(loaded.toJson(), label.toJson());
    }
    final old = StudioElement.fromJson({'type': 'text', 'text': 'Jamie'});
    expect(old.box.toJson(), StudioBox.full.toJson());
    for (final damaged in [
      {
        'type': 'smiley',
        'box': [1, 2, 0, 4, 0]
      },
      {'type': 'shape', 'kind': 'star'},
      {'type': 'hologram'},
    ]) {
      expect(() => StudioElement.fromJson(damaged),
          throwsA(isA<StudioFormatException>()));
    }
  });

  test('pictures last as long as a label uses them', () async {
    final png = Uint8List.fromList([1, 2, 3]);
    await store.savePicture('used', png);
    await store.savePicture('spare', png);
    const box = StudioBox(100, 100, 50, 50);
    final label =
        StudioDocument.create(const [StudioPicture('used', box: box)]);
    await store.save(label);
    fileFor('broken').writeAsStringSync('{');

    // A label that can't be read might still need any of them.
    await StudioLibrary(store).load();
    expect(await store.readPicture('spare'), png);

    fileFor('broken').deleteSync();
    await StudioLibrary(store).load();
    expect(await store.readPicture('used'), png);
    expect(await store.readPicture('spare'), isNull);

    await store.delete(label.id);
    await StudioLibrary(store).load();
    expect(await store.readPicture('used'), isNull);
    expect(() => store.readPicture('../labels/x'), throwsArgumentError);
  });

  test('one damaged label is reported and kept while the others open',
      () async {
    final good = StudioDocument.text('Fridge');
    await store.save(good);
    fileFor('broken').writeAsStringSync('{"schema": 1, "id": "bro');
    fileFor('empty').writeAsStringSync('');
    fileFor('wrong').writeAsStringSync('{"schema":1,"id":"other"}');

    final contents = await store.list();
    expect(contents.labels.single.id, good.id);
    expect(contents.unreadable.map((item) => item.id),
        unorderedEquals(['broken', 'empty', 'wrong']));
    expect(contents.unreadable.every((item) => !item.fromNewerApp), isTrue);
    expect(fileFor('broken').readAsStringSync(), '{"schema": 1, "id": "bro');
  });

  test('a label from a newer app version is left exactly as it was', () async {
    final label = StudioDocument.text('Kit');
    await store.save(label);
    const newer = '{"schema":2,"id":"future","layers":[1,2]}';
    fileFor('future').writeAsStringSync(newer);

    final contents = await store.list();
    expect(contents.labels, hasLength(1));
    expect(contents.unreadable.single.fromNewerApp, isTrue);
    expect(fileFor('future').readAsStringSync(), newer);
  });

  test('a save replaces the old file whole and leaves nothing behind',
      () async {
    final label = StudioDocument.text('One');
    await store.save(label);
    // What a crash halfway through an earlier save would leave.
    File('${fileFor(label.id).path}.tmp').writeAsStringSync('half a la');
    expect((await store.list()).labels.single.text, 'One');

    await store.save(label.withElements([const StudioText('Two')]));
    expect((await store.list()).labels.single.text, 'Two');
    expect(Directory('${root.path}/labels').listSync(), hasLength(1));
  });

  test('an id can never point outside the label folder', () async {
    for (final id in ['../escape', 'a/b', '', '.hidden']) {
      await expectLater(store.delete(id), throwsArgumentError);
    }
  });

  group('library', () {
    late StudioLibrary library;
    setUp(() async {
      library = StudioLibrary(store);
      await library.load();
    });
    tearDown(() => library.dispose());

    test('rename, duplicate and delete reach storage', () async {
      final label = StudioDocument.text('Jamie');
      expect(await library.save(label), isTrue);
      expect(await library.rename(label.id, '  Morning cup '), isTrue);
      expect(library.labels.single.title, 'Morning cup');
      expect(library.labels.single.text, 'Jamie');

      expect(await library.duplicate(label.id), isTrue);
      expect(library.labels, hasLength(2));
      final copy = library.labels.firstWhere((item) => item.id != label.id);
      expect(copy.title, 'Morning cup copy');
      expect(copy.text, 'Jamie');

      expect(await library.delete(label.id), isTrue);
      final stored = await store.list();
      expect(stored.labels.single.id, copy.id);
    });

    test('newest work comes first', () async {
      final first = StudioDocument.text('First');
      final second = StudioDocument.text('Second');
      await library.save(first);
      await library.save(second);
      await library.save(first.withElements([const StudioText('First again')]));
      expect(
          library.labels.map((label) => label.text), ['First again', 'Second']);
    });

    test('quick saves land in order', () async {
      final label = StudioDocument.text('J');
      await Future.wait([
        for (final text in ['Ja', 'Jam', 'Jami', 'Jamie'])
          library.save(label.withElements([StudioText(text)])),
      ]);
      expect((await store.list()).labels.single.text, 'Jamie');
    });

    test('a failed save says so and keeps the label on screen', () async {
      final failing = StudioLibrary(_FullStore());
      addTearDown(failing.dispose);
      await failing.load();
      final label = StudioDocument.text('Jamie');
      expect(await failing.save(label), isFalse);
      expect(failing.error, contains('not saved'));
    });

    test('labels that cannot be read are reported, not shown as none',
        () async {
      final failing = StudioLibrary(_FullStore(failList: true));
      addTearDown(failing.dispose);
      await failing.load();
      expect(failing.error, contains('could not be opened'));
      expect(failing.loaded, isFalse);
    });
  });
}

class _FullStore implements StudioStore {
  _FullStore({this.failList = false});
  final bool failList;

  @override
  Future<StudioStoreContents> list() async => failList
      ? throw const FileSystemException('unavailable')
      : const StudioStoreContents(labels: [], unreadable: []);
  @override
  Future<void> save(StudioDocument document) async =>
      throw const FileSystemException('No space left on device');
  @override
  Future<void> delete(String id) async =>
      throw const FileSystemException('unavailable');
  @override
  Future<void> savePicture(String id, Uint8List png) async =>
      throw const FileSystemException('No space left on device');
  @override
  Future<Uint8List?> readPicture(String id) async => null;
  @override
  Future<void> keepPictures(Set<String> used) async {}
}
