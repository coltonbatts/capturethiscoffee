// Keeps labels on this phone, one file each, so one damaged file can never take
// the others with it.

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'studio_document.dart';

class StudioUnreadable {
  const StudioUnreadable(this.id, {required this.fromNewerApp});

  final String id;
  final bool fromNewerApp;
}

class StudioStoreContents {
  const StudioStoreContents({required this.labels, required this.unreadable});

  final List<StudioDocument> labels;
  final List<StudioUnreadable> unreadable;
}

abstract interface class StudioStore {
  Future<StudioStoreContents> list();
  Future<void> save(StudioDocument document);
  Future<void> delete(String id);

  Future<void> savePicture(String id, Uint8List png);

  /// Null when there is no such picture.
  Future<Uint8List?> readPicture(String id);

  /// Removes saved pictures that no label uses.
  Future<void> keepPictures(Set<String> used);
}

class FileStudioStore implements StudioStore {
  FileStudioStore(this._root);

  final Future<Directory> Function() _root;

  Future<Directory> _labels() async =>
      Directory('${(await _root()).path}/labels').create(recursive: true);

  Future<Directory> _pictures() async =>
      Directory('${(await _root()).path}/label-pictures')
          .create(recursive: true);

  static final _id = RegExp(r'^[a-z0-9][a-z0-9-]*$');

  Future<File> _file(String id) async {
    if (!_id.hasMatch(id)) throw ArgumentError.value(id, 'id', 'Not an id');
    return File('${(await _labels()).path}/$id.json');
  }

  Future<File> _picture(String id) async {
    if (!_id.hasMatch(id)) throw ArgumentError.value(id, 'id', 'Not an id');
    return File('${(await _pictures()).path}/$id.png');
  }

  @override
  Future<StudioStoreContents> list() async {
    final labels = <StudioDocument>[];
    final unreadable = <StudioUnreadable>[];
    await for (final entry in (await _labels()).list()) {
      if (entry is! File || !entry.path.endsWith('.json')) continue;
      final name = entry.uri.pathSegments.last;
      final id = name.substring(0, name.length - '.json'.length);
      try {
        final label =
            StudioDocument.fromJson(jsonDecode(await entry.readAsString()));
        if (label.id != id) throw const StudioFormatException();
        labels.add(label);
      } on StudioFormatException catch (error) {
        unreadable.add(StudioUnreadable(id, fromNewerApp: error.fromNewerApp));
      } catch (_) {
        unreadable.add(StudioUnreadable(id, fromNewerApp: false));
      }
    }
    return StudioStoreContents(labels: labels, unreadable: unreadable);
  }

  /// Writes beside the old file, then swaps it in whole. A crash or full phone
  /// leaves the previous version intact.
  @override
  Future<void> save(StudioDocument document) async {
    final file = await _file(document.id);
    final draft = File('${file.path}.tmp');
    await draft.writeAsString(jsonEncode(document.toJson()), flush: true);
    await draft.rename(file.path);
  }

  @override
  Future<void> delete(String id) async {
    final file = await _file(id);
    if (await file.exists()) await file.delete();
  }

  @override
  Future<void> savePicture(String id, Uint8List png) async {
    final file = await _picture(id);
    final draft = File('${file.path}.tmp');
    await draft.writeAsBytes(png, flush: true);
    await draft.rename(file.path);
  }

  @override
  Future<Uint8List?> readPicture(String id) async {
    final file = await _picture(id);
    return await file.exists() ? file.readAsBytes() : null;
  }

  @override
  Future<void> keepPictures(Set<String> used) async {
    await for (final entry in (await _pictures()).list()) {
      final id = entry.uri.pathSegments.last.split('.').first;
      if (entry is File && !used.contains(id)) await entry.delete();
    }
  }
}

class MemoryStudioStore implements StudioStore {
  MemoryStudioStore([
    List<StudioDocument> labels = const [],
    this._unreadable = const [],
  ]) : _labels = {for (final label in labels) label.id: label};

  final Map<String, StudioDocument> _labels;
  final List<StudioUnreadable> _unreadable;

  @override
  Future<StudioStoreContents> list() async => StudioStoreContents(
      labels: _labels.values.toList(), unreadable: _unreadable);
  @override
  Future<void> save(StudioDocument document) async =>
      _labels[document.id] = document;
  @override
  Future<void> delete(String id) async => _labels.remove(id);

  final Map<String, Uint8List> pictures = {};

  @override
  Future<void> savePicture(String id, Uint8List png) async =>
      pictures[id] = png;
  @override
  Future<Uint8List?> readPicture(String id) async => pictures[id];
  @override
  Future<void> keepPictures(Set<String> used) async =>
      pictures.removeWhere((id, _) => !used.contains(id));
}
