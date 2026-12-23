// Pictures and typefaces on labels.
// Regenerate: flutter test test/studio_pictures_test.dart --update-goldens

import 'dart:convert';
import 'dart:math' as math;

import 'package:ctc_printer/studio/studio_document.dart';
import 'package:ctc_printer/studio/studio_fonts.dart';
import 'package:ctc_printer/studio/studio_pictures.dart';
import 'package:ctc_printer/studio/studio_raster.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

/// A black disc on nothing, as a logo file usually is.
Uint8List artwork() {
  final image = img.Image(width: 200, height: 200, numChannels: 4);
  for (final pixel in image) {
    final inside =
        math.sqrt(math.pow(pixel.x - 100, 2) + math.pow(pixel.y - 100, 2)) < 70;
    pixel.setRgba(0, 0, 0, inside ? 255 : 0);
  }
  return img.encodePng(image);
}

/// Left to right, black to white.
Uint8List _ramp() {
  final image = img.Image(width: 600, height: 300);
  for (final pixel in image) {
    final value = (pixel.x * 255 / 599).round();
    pixel.setRgb(value, value, value);
  }
  return img.encodePng(image);
}

Future<StudioPictures> _with(Uint8List file) async {
  final png = (await importStudioPicture(file)).png;
  final pictures = StudioPictures((id) async => id == 'missing' ? null : png);
  addTearDown(pictures.dispose);
  await pictures.hold('one');
  return pictures;
}

/// How much of an area is black, from 0 to 1.
double _ink(StudioRaster raster, int left, int top, int width, int height) {
  var black = 0;
  for (var y = top; y < top + height; y++) {
    for (var x = left; x < left + width; x++) {
      black += raster.ink[y * studioRasterWidth + x];
    }
  }
  return black / (width * height);
}

const _wide = StudioPicture('one', box: StudioBox(283, 170, 500, 250));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final arial = FontLoader('Arial')
      ..addFont(rootBundle.load('assets/fonts/Arial.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Arial-Bold.ttf'));
    await arial.load();
    for (final (family, file) in [
      ('Anton', 'Anton-Regular'),
      ('ArchivoExpanded', 'ArchivoExpanded-ExtraBold'),
      ('DMSerifDisplay', 'DMSerifDisplay-Regular'),
      ('SpaceMono', 'SpaceMono-Bold'),
      ('PermanentMarker', 'PermanentMarker-Regular'),
    ]) {
      await (FontLoader(family)
            ..addFont(rootBundle.load('assets/fonts/$file.ttf')))
          .load();
    }
  });

  group('bringing one in', () {
    test('a sideways photo comes in upright, without its hidden details',
        () async {
      final photo = img.Image(width: 80, height: 40);
      for (final pixel in photo) {
        final value = pixel.x < 40 ? 0 : 255;
        pixel.setRgb(value, value, value);
      }
      photo.exif.imageIfd.orientation = 6; // Turn clockwise to view.
      photo.exif.imageIfd.make = 'SecretCamera';
      final file = img.encodeJpg(photo);
      expect(latin1.decode(file), contains('SecretCamera'));

      final picture = await importStudioPicture(file);
      expect([picture.width, picture.height], [40, 80]);
      final saved = img.decodePng(picture.png)!;
      expect(saved.getPixel(20, 5).r, lessThan(40)); // Left became top.
      expect(saved.getPixel(20, 75).r, greaterThan(215));
      expect(latin1.decode(picture.png), isNot(contains('SecretCamera')));
    });

    test('a huge photo is saved at a sensible size', () async {
      final picture = await importStudioPicture(
          img.encodeJpg(img.Image(width: 4000, height: 1000)));
      expect([picture.width, picture.height], [studioPictureLimit, 400]);
    });

    test('logos and photos are told apart', () async {
      expect(
          (await importStudioPicture(artwork())).look, StudioPictureLook.logo);
      expect(
          (await importStudioPicture(_ramp())).look, StudioPictureLook.photo);
    });

    test('damaged and empty files are refused', () async {
      final half = artwork();
      for (final file in [
        Uint8List(0),
        Uint8List.fromList(utf8.encode('not a picture')),
        half.sublist(0, 60),
        img.encodePng(img.Image(width: 9, height: 9, numChannels: 4)),
      ]) {
        await expectLater(importStudioPicture(file), throwsA(anything));
      }
    });
  });

  group('printing one', () {
    test('a see-through logo is crisp on white, and swaps', () async {
      final pictures = await _with(artwork());
      const logo = StudioPicture('one',
          box: StudioBox(283, 170, 200, 200), look: StudioPictureLook.logo);
      final raster = (await renderStudioLabel([logo], pictures)).raster;
      expect(_ink(raster, 243, 130, 80, 80), 1);
      expect(_ink(raster, 184, 71, 20, 20), 0);
      final swapped = (await renderStudioLabel([
        const StudioShape(StudioShapeKind.rectangle,
            box: StudioBox(283, 170, 567, 340)),
        logo.withWhite(true),
      ], pictures))
          .raster;
      expect(_ink(swapped, 243, 130, 80, 80), 0);
      expect(_ink(swapped, 184, 71, 20, 20), 1);
    });

    test('photo dots average out to the right gray, and lightness works',
        () async {
      final pictures = await _with(_ramp());
      Future<StudioRaster> at(double lightness) async =>
          (await renderStudioLabel(
                  [_wide.copyWith(lightness: lightness)], pictures))
              .raster;
      final normal = await at(0);
      for (final (left, black) in [(70, .87), (258, .5), (440, .13)]) {
        expect(_ink(normal, left, 60, 50, 200), closeTo(black, .06));
      }
      expect(_ink(normal, 0, 0, 567, 40), 0); // Dots stay in the picture.
      expect(_ink(await at(.6), 258, 60, 50, 200), lessThan(.25));
      expect(_ink(await at(-.6), 258, 60, 50, 200), greaterThan(.75));
    });

    test('words over a photo stay solid', () async {
      final pictures = await _with(_ramp());
      final raster = (await renderStudioLabel([
        _wide,
        const StudioShape(StudioShapeKind.rectangle,
            box: StudioBox(400, 170, 80, 60)),
        const StudioShape(StudioShapeKind.rectangle,
            box: StudioBox(150, 170, 80, 60), white: true),
      ], pictures))
          .raster;
      expect(_ink(raster, 364, 144, 72, 52), 1);
      expect(_ink(raster, 114, 144, 72, 52), 0);
    });

    test('a lost picture stops the print instead of vanishing', () async {
      final pictures = await _with(artwork());
      await pictures.hold('missing');
      final render = await renderStudioLabel(
          const [StudioPicture('missing', box: StudioBox(100, 100, 50, 50))],
          pictures);
      expect(render.problem, StudioProblem.missingPicture);
    });

    test('a picture leaves memory once nothing shows it', () async {
      final pictures = await _with(artwork());
      await pictures.hold('one');
      pictures.release('one');
      expect(pictures['one'], isNotNull);
      pictures.release('one');
      expect(pictures['one'], isNull);
      await pictures.hold('one');
      expect(pictures['one'], isNotNull);
    });
  });

  for (final font in StudioFont.values) {
    test('${font.label} prints whole and matches its picture', () async {
      final render = await renderStudioLabel([
        StudioText('Jamie Park',
            font: font, box: const StudioBox(283, 85, 515, 120)),
        StudioText('Alexandria Montgomery-Whitfield, gjpqy & “Zoë”',
            font: font, box: const StudioBox(283, 230, 515, 150)),
      ]);
      expect(render.problem, isNull);
      await expectLater(render.raster.toPng(),
          matchesGoldenFile('goldens/studio/font-${font.name}.png'));
    });
  }

  test('a photo matches its picture', () async {
    final render = await renderStudioLabel([_wide], await _with(_ramp()));
    await expectLater(render.raster.toPng(),
        matchesGoldenFile('goldens/studio/photo-dots.png'));
  });

  test('every bundled open font has its license in the app', () async {
    registerFontLicenses();
    registerFontLicenses();
    final entries = await LicenseRegistry.licenses
        .where((entry) => entry.packages.any(const {
              'Anton',
              'Archivo',
              'DM Serif Display',
              'Geist',
              'Permanent Marker',
              'Space Mono',
            }.contains))
        .toList();
    expect(entries, hasLength(6));
    expect(entries.every((entry) => entry.paragraphs.isNotEmpty), isTrue);
  });
}
