import 'dart:typed_data';

import 'package:ctc_printer/studio/studio_canvas.dart';
import 'package:ctc_printer/studio/studio_document.dart';
import 'package:ctc_printer/studio/studio_editor_controller.dart';
import 'package:ctc_printer/studio/studio_editor_screen.dart';
import 'package:ctc_printer/studio/studio_library.dart';
import 'package:ctc_printer/studio/studio_print_controller.dart';
import 'package:ctc_printer/studio/studio_raster.dart';
import 'package:ctc_printer/studio/studio_store.dart';
import 'package:ctc_printer/studio/studio_starters.dart';
import 'package:ctc_printer/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:niim_blue_flutter/niim_blue_flutter.dart' show PrintError;

import 'studio_pictures_test.dart' show artwork;
import 'studio_print_test.dart'
    show FakeJournalStore, FakeTransport, printerWith;

Future<StudioPrintController> _open(
    WidgetTester tester, FakeTransport transport, FakeJournalStore store,
    {bool connect = true,
    MemoryStudioStore? saved,
    List<StudioElement>? starter,
    Future<Uint8List?> Function()? pick}) async {
  final studio = (await tester.runAsync(() async {
    final value = StudioPrintController(
        await printerWith(transport, connect: connect), store);
    await value.start();
    return value;
  }))!;
  await tester.pumpWidget(MaterialApp(
      theme: buildCaptureTheme(),
      home: StudioEditorScreen(
          studio: studio,
          library: StudioLibrary(saved ?? MemoryStudioStore()),
          pickPicture: pick ?? () async => null,
          starter: starter)));
  return studio;
}

Future<void> _type(WidgetTester tester, String text) async {
  await tester.enterText(find.byKey(const Key('label-text')), text);
  await tester
      .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 400)));
  await tester.pump();
}

Future<void> _tapPrint(WidgetTester tester) async {
  await tester.ensureVisible(find.byKey(const Key('print-label')));
  await tester.tap(find.byKey(const Key('print-label')));
  await tester
      .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
  await tester.pump();
}

FilledButton _button(WidgetTester tester) =>
    tester.widget<FilledButton>(find.byKey(const Key('print-label')));

StudioEditorController _editor(WidgetTester tester) =>
    tester.widget<StudioCanvas>(find.byType(StudioCanvas)).editor;

/// Where a spot on the label is on screen.
Offset _at(WidgetTester tester, Offset dot) {
  final canvas = tester.getRect(find.byType(StudioCanvas));
  final scale = (canvas.width - StudioCanvas.border * 2) / studioLabelWidth;
  return canvas.topLeft +
      const Offset(StudioCanvas.border, StudioCanvas.border) +
      dot * scale;
}

/// Drags in small steps, as a finger does.
Future<void> _drag(WidgetTester tester, Offset from, Offset to) async {
  final start = _at(tester, from), end = _at(tester, to);
  final finger = await tester.startGesture(start);
  for (var i = 1; i <= 10; i++) {
    await finger.moveTo(Offset.lerp(start, end, i / 10)!);
    await tester.pump(const Duration(milliseconds: 16));
  }
  await finger.up();
  await tester
      .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
  await tester.pump(const Duration(milliseconds: 600));
}

const _block =
    StudioShape(StudioShapeKind.rectangle, box: StudioBox(150, 120, 100, 60));

void main() {
  group('editing', () {
    test('one drag or run of typing is one undo; a new edit clears redo', () {
      final editor = StudioEditorController(const [_block], selected: 0);
      final drag = Object();
      for (var x = 151.0; x < 200; x++) {
        editor.updateSelected(_block.withBox(_block.box.copyWith(x: x)),
            merge: drag);
      }
      editor.undo();
      expect(editor.elements.single.box.x, 150);
      expect(editor.canUndo, isFalse);
      editor.redo();
      expect(editor.elements.single.box.x, 199);
      editor.undo();
      editor.updateSelected(_block.withWhite(true));
      expect(editor.canRedo, isFalse);
    });

    test('add, duplicate, reorder and delete can all be undone', () {
      final editor = StudioEditorController(const [_block]);
      editor.add(const StudioText('Hi'));
      expect(editor.selected, isA<StudioText>());
      editor.reorder(-1);
      expect(editor.elements.first, isA<StudioText>());
      editor.duplicate();
      expect(editor.elements, hasLength(3));
      editor.delete();
      expect(editor.selected, isNull);
      while (editor.canUndo) {
        editor.undo();
      }
      expect(editor.elements, const [_block]);
    });

    test('undoing a change of order keeps the same item selected', () {
      final editor = StudioEditorController(
          const [StudioText('A'), StudioText('B'), StudioText('C')],
          selected: 0);
      editor.reorder(1);
      editor.undo();
      expect((editor.selected! as StudioText).text, 'A');
      editor.redo();
      expect((editor.selected! as StudioText).text, 'A');
    });

    test('nothing can be dragged off the label or shrunk away', () {
      final editor = StudioEditorController(const [_block], selected: 0);
      editor.updateSelected(
          _block.withBox(const StudioBox(-900, 9000, 1, 1, -90)));
      final box = editor.selected!.box;
      expect([box.x, box.y], [0, studioLabelHeight]);
      expect(box.width, StudioEditorController.smallest);
      expect(box.angle, 270);
    });

    test('items snap to the center and margins, turned ones too', () {
      final centered = snapStudioBox(const StudioBox(280, 174, 100, 60));
      expect([centered.box.x, centered.box.y], [283.5, 170]);
      expect(centered.guideX, 283.5);
      expect(snapStudioBox(const StudioBox(80, 100, 100, 60)).box.x, 76);
      expect(snapStudioBox(const StudioBox(60, 100, 100, 60, 90)).box.x, 56);
      expect(snapStudioBox(const StudioBox(200, 100, 100, 60)).guideX, isNull);
      expect(snapStudioAngle(87), 90);
      expect(snapStudioAngle(80), 80);
    });
  });

  test('words running off the edge are reported, a turned fit is not',
      () async {
    const text = StudioText('CAPTURE THIS', box: StudioBox(20, 170, 300, 60));
    expect((await renderStudioLabel([text])).problem, StudioProblem.offEdge);
    final turned = text.withBox(const StudioBox(40, 170, 300, 60, 90));
    expect((await renderStudioLabel([turned])).problem, isNull);
  });

  testWidgets('drag, resize and turn on the label itself', (tester) async {
    await _open(tester, FakeTransport(), FakeJournalStore(),
        starter: const [_block]);
    await tester.tapAt(_at(tester, const Offset(150, 120)));
    await tester.pump();
    expect(_editor(tester).selectedIndex, 0);

    await _drag(tester, const Offset(150, 120), const Offset(230, 200));
    var box = _editor(tester).elements.single.box;
    expect([box.x, box.y], [closeTo(230, 1), closeTo(200, 1)]);

    await _drag(tester, const Offset(280, 230), const Offset(330, 250));
    box = _editor(tester).elements.single.box;
    expect([box.width, box.height], [closeTo(150, 1), closeTo(80, 1)]);
    expect(box.x - box.width / 2, closeTo(180, 1));
    expect(box.y - box.height / 2, closeTo(170, 1));

    // The top-left handle, carried a quarter turn clockwise around the center.
    await _drag(tester, const Offset(180, 170), const Offset(295, 135));
    expect(_editor(tester).elements.single.box.angle, closeTo(90, 1));

    for (var i = 0; i < 3; i++) {
      await tester.tap(find.byKey(const Key('undo')));
      await tester.pump();
    }
    expect(_editor(tester).elements, const [_block]);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('two fingers resize and keep the smiley in shape',
      (tester) async {
    const smiley = StudioSmiley(box: StudioBox(283, 170, 112.7, 100));
    await _open(tester, FakeTransport(), FakeJournalStore(),
        starter: const [smiley]);
    await tester.tapAt(_at(tester, const Offset(283, 170)));
    await tester.pump();
    final one = await tester.startGesture(_at(tester, const Offset(240, 170)));
    final two = await tester.startGesture(_at(tester, const Offset(320, 170)));
    for (var i = 1; i <= 10; i++) {
      await one.moveTo(_at(tester, Offset(240 - i * 6, 170)));
      await two.moveTo(_at(tester, Offset(320 + i * 6, 170)));
      await tester.pump();
    }
    await one.up();
    await two.up();
    await tester.pump(const Duration(seconds: 1));
    final box = _editor(tester).elements.single.box;
    expect(box.width, greaterThan(150));
    expect(box.width / box.height, closeTo(1.127, .01));
  });

  testWidgets('lifting one finger after a pinch moves nothing', (tester) async {
    await _open(tester, FakeTransport(), FakeJournalStore(),
        starter: const [_block]);
    _editor(tester).select(0);
    await tester.pump();
    final one = await tester.startGesture(_at(tester, const Offset(130, 120)));
    final two = await tester.startGesture(_at(tester, const Offset(170, 120)));
    for (var x = 175.0; x <= 230; x += 5) {
      await two.moveTo(_at(tester, Offset(x, 120)));
      await tester.pump(const Duration(milliseconds: 16));
    }
    final pinched = _editor(tester).selected!.box;
    expect(pinched.width, greaterThan(_block.box.width));
    await one.up();
    for (var x = 230.0; x <= 242; x += 2) {
      await two.moveTo(_at(tester, Offset(x, 120)));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await two.up();
    await tester.pump(const Duration(milliseconds: 600));
    expect(_editor(tester).selected!.box.toJson(), pinched.toJson());

    // A new touch works as usual.
    await _drag(tester, const Offset(150, 120), const Offset(200, 160));
    expect(_editor(tester).selected!.box.x, greaterThan(pinched.x + 20));
  });

  testWidgets('graphics can be added to any label', (tester) async {
    await _open(tester, FakeTransport(), FakeJournalStore(),
        starter: const [_block]);
    final editor = _editor(tester);
    for (final kind in StudioGraphicKind.values) {
      final button = find.byKey(Key('add-${kind.name}'));
      await tester.scrollUntilVisible(button, 120,
          scrollable: find
              .descendant(
                  of: find.byType(ListView), matching: find.byType(Scrollable))
              .first);
      await tester.tap(button);
      await tester.pump();
      expect((editor.selected! as StudioGraphic).kind, kind);
      editor.select(null);
      await tester.pump();
    }
    await tester.ensureVisible(find.byKey(const Key('add-wordmark')));
    await tester.tap(find.byKey(const Key('add-wordmark')));
    await tester.pump();
    expect((editor.selected! as StudioText).text, 'CAPTURE THIS');
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('something added during a drag is not overwritten',
      (tester) async {
    await _open(tester, FakeTransport(), FakeJournalStore(),
        starter: const [_block]);
    final finger =
        await tester.startGesture(_at(tester, const Offset(150, 120)));
    for (var x = 155.0; x < 260; x += 5) {
      await finger.moveTo(_at(tester, Offset(x, 120)));
      await tester.pump(const Duration(milliseconds: 16));
      if (x == 200) _editor(tester).add(const StudioText('New'));
    }
    await finger.up();
    await tester.pump(const Duration(milliseconds: 600));
    expect(_editor(tester).elements.last, isA<StudioText>());
  });

  testWidgets('a full-label background only moves once it is selected',
      (tester) async {
    await _open(tester, FakeTransport(), FakeJournalStore(),
        starter: studioStarters[1].elements);
    await tester.tapAt(tester
        .getRect(find.byType(StudioCanvas))
        .topLeft
        .translate(3, 3)); // Outside everything.
    await tester.pump();
    await _drag(tester, const Offset(480, 212), const Offset(520, 250));
    expect(_editor(tester).elements, studioStarters[1].elements);
  });

  testWidgets('add a picture, change its look, undo and print', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(393, 1100);
    addTearDown(tester.view.reset);
    final saved = MemoryStudioStore();
    final transport = FakeTransport();
    Uint8List? next;
    await _open(tester, transport, FakeJournalStore(),
        saved: saved, starter: const [_block], pick: () async => next);
    Future<void> add() async {
      await tester.ensureVisible(find.byKey(const Key('add-picture')));
      await tester.tap(find.byKey(const Key('add-picture')));
      for (var i = 0; i < 12; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 25)));
        await tester.pump(const Duration(milliseconds: 20));
      }
    }

    await add(); // Changed their mind.
    expect(_editor(tester).elements, hasLength(1));
    next = Uint8List.fromList(List.filled(500, 7));
    await add();
    expect(find.text('That picture couldn’t be used. Try a different one.'),
        findsOneWidget);
    expect(_editor(tester).elements, const [_block]);

    next = artwork();
    await add();
    expect(find.textContaining('couldn’t be used'), findsNothing);
    final picture = _editor(tester).selected! as StudioPicture;
    expect(picture.look, StudioPictureLook.logo);
    expect(saved.pictures.keys, [picture.picture]);
    await tester.tap(find.text('Photo'));
    await tester.pump();
    expect((_editor(tester).selected! as StudioPicture).look,
        StudioPictureLook.photo);

    await tester.drag(find.byKey(const Key('lightness')), const Offset(60, 0));
    await tester.pump();
    expect((_editor(tester).selected! as StudioPicture).lightness,
        greaterThan(.1));
    await tester.tap(find.byKey(const Key('undo')));
    await tester.pump();
    expect((_editor(tester).selected! as StudioPicture).lightness, 0);

    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 300)));
    await tester.pump();
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 300)));
    await tester.pump(const Duration(seconds: 1));
    await _tapPrint(tester);
    expect(transport.pages, hasLength(1));
  });

  testWidgets('a starter is saved only once it is changed', (tester) async {
    final saved = MemoryStudioStore();
    await _open(tester, FakeTransport(), FakeJournalStore(),
        saved: saved, starter: studioStarters.first.elements);
    await tester.pump(const Duration(seconds: 1));
    expect((await saved.list()).labels, isEmpty);
    await _type(tester, 'Luca');
    await tester.pump(const Duration(seconds: 1));
    final label = (await saved.list()).labels.single;
    expect(label.title, 'Luca');
    expect(label.elements, hasLength(studioStarters.first.elements.length));
  });

  testWidgets('small phone, large text and a screen reader can edit and print',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 568);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    final semantics = tester.ensureSemantics();
    await _open(tester, FakeTransport(), FakeJournalStore(),
        starter: studioStarters.first.elements);
    expect(tester.takeException(), isNull);
    expect(find.bySemanticsLabel('Text: Iced oat latte'), findsOneWidget);
    expect(find.bySemanticsLabel('Smiley'), findsWidgets);
    expect(find.byKey(const Key('print-label')).hitTestable(), findsOneWidget);

    // With the keyboard up, the words being typed stay in view.
    tester.view.viewInsets = const FakeViewPadding(bottom: 260);
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('done-typing')).hitTestable(), findsOneWidget);
    semantics.dispose();
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('type, connect and print with one button', (tester) async {
    final transport = FakeTransport();
    await _open(tester, transport, FakeJournalStore(), connect: false);
    expect(_button(tester).onPressed, isNull);
    await _type(tester, 'Jamie');
    await _tapPrint(tester);
    expect(transport.pages, hasLength(1));
  });

  testWidgets('text that cannot fit explains itself and cannot print',
      (tester) async {
    await _open(tester, FakeTransport(), FakeJournalStore());
    await _type(tester, 'W' * 80);
    expect(find.text(StudioProblem.tooLong.message), findsOneWidget);
    expect(_button(tester).onPressed, isNull);
  });

  testWidgets('a failed print shows why beside the question', (tester) async {
    final transport = FakeTransport()
      ..fail = true
      ..failure = PrintError('Print error 1', 1);
    await _open(tester, transport, FakeJournalStore());
    await _type(tester, 'Jamie');
    await _tapPrint(tester);
    expect(find.text('Did your last label come out?'), findsOneWidget);
    expect(find.text('The printer says: Cover is open.'), findsOneWidget);
    // Let the two-beat failure vibration finish.
    await tester.pump(const Duration(milliseconds: 200));
  });

  testWidgets('an uncertain print asks before printing again', (tester) async {
    final transport = FakeTransport();
    await _open(tester, transport, FakeJournalStore()..pending = true);
    await _type(tester, 'Jamie');
    expect(find.text('Did your last label come out?'), findsOneWidget);
    expect(_button(tester).onPressed, isNull);
    await tester.ensureVisible(find.text('No'));
    await tester.pump();
    await tester.tap(find.text('No'));
    await tester.pump();
    await tester.pump();
    expect(transport.pages, isEmpty);
    expect(find.text('Did your last label come out?'), findsNothing);
    expect(_button(tester).onPressed, isNotNull);
  });
}
