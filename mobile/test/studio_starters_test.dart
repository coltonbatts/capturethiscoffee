// The starter designs exactly as they print, with sample and with long words.
// Regenerate: flutter test test/studio_starters_test.dart --update-goldens
// Look at the pictures before keeping them.

import 'package:ctc_printer/studio/studio_document.dart';
import 'package:ctc_printer/studio/studio_signature_starters.dart';
import 'package:ctc_printer/studio/studio_raster.dart';
import 'package:ctc_printer/studio/studio_starters.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// The words a person would replace, and awkwardly long replacements.
const _long = {
  'LUKE\nLANTER': 'ALEXANDRIA MONTGOMERY-WHITFIELD',
  'Luke\nLanter': 'Alexandria Montgomery-Whitfield',
  'LUKE LANTER': 'ALEXANDRIA MONTGOMERY-WHITFIELD',
  'Iced oat latte': 'Iced oat latte with extra vanilla',
  'CAMERA A': 'SECOND UNIT CAMERA B',
  'Lenses and filters': 'Batteries, cards, chargers and cables',
  'DON’T TOUCH': 'MOVE ANYTHING ON THIS TABLE',
  'We’re still using it': 'We’re still shooting the close-ups here',
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    for (final (family, files) in const [
      ('Arial', ['Arial', 'Arial-Bold']),
      ('ArchivoExpanded', ['ArchivoExpanded-ExtraBold']),
      ('SpaceMono', ['SpaceMono-Bold']),
    ]) {
      final loader = FontLoader(family);
      for (final file in files) {
        loader.addFont(rootBundle.load('assets/fonts/$file.ttf'));
      }
      await loader.load();
    }
  });

  test('six designs, two with no coffee wording', () {
    expect(studioStarters, hasLength(6));
    final general = studioStarters.where((starter) {
      final words = StudioDocument.create(starter.elements).text.toLowerCase();
      return !words.contains('coffee') && !words.contains('latte');
    });
    expect(general, hasLength(2));
  });

  test('six signature designs that sign off as Capture This', () {
    expect(studioSignatureStarters, hasLength(6));
    for (final starter in studioSignatureStarters) {
      expect(StudioDocument.create(starter.elements).text,
          contains('CAPTURE THIS'));
    }
    final names = [...studioStarters, ...studioSignatureStarters]
        .map((starter) => starter.name)
        .toSet();
    expect(names, hasLength(12), reason: 'names key the front screen');
  });

  for (final starter in [...studioStarters, ...studioSignatureStarters]) {
    final file = starter.name.toLowerCase().replaceAll(' ', '-');
    for (final long in [false, true]) {
      final name = long ? '$file-long' : file;
      test('$name prints whole and matches its picture', () async {
        final render = await renderStudioLabel([
          for (final element in starter.elements)
            if (long && element is StudioText)
              element.copyWith(text: _long[element.text] ?? element.text)
            else
              element,
        ]);
        expect(render.problem, isNull);
        await expectLater(render.raster.toPng(),
            matchesGoldenFile('goldens/studio/$name.png'));
      });
    }
  }
}
