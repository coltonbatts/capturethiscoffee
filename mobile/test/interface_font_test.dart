// Guards the interface typeface.
//
// Two things here cannot be caught by the App Store screenshot goldens, which
// is why this file exists: `flutter test` does not load bundled fonts unless a
// test asks it to, so those goldens render placeholder box glyphs and would
// pass unchanged if Geist vanished from the bundle entirely.
//
// The failure this is really aimed at: someone replaces the variable TTF with
// a static instance. Nothing throws, nothing looks obviously broken, and every
// weight silently collapses to the nearest static face.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ctc_printer/studio/studio_fonts.dart';
import 'package:ctc_printer/theme.dart';

Future<void> _loadInterfaceFonts() async {
  await (FontLoader(kInterfaceFont)
        ..addFont(rootBundle.load('assets/fonts/Geist-Variable.ttf')))
      .load();
  await (FontLoader(kInterfaceMonoFont)
        ..addFont(rootBundle.load('assets/fonts/GeistMono-Variable.ttf')))
      .load();
  await (FontLoader(kHeadlineFont)
        ..addFont(rootBundle.load('assets/fonts/CaptureHeadline.ttf')))
      .load();
  await (FontLoader(kMenuFont)
        ..addFont(rootBundle.load('assets/fonts/CaptureMenu.ttf')))
      .load();
}

double _widthOf(String text, TextStyle style) {
  final painter = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: TextDirection.ltr,
  )..layout();
  return painter.width;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(_loadInterfaceFonts);

  const sample = 'Coffee, ready for set.';

  test('interface fonts and label fonts never mix', () {
    // The invariant that protects physical output. Interface type and label
    // type must never be the same family, in either direction.
    const interface = {
      kInterfaceFont,
      kInterfaceMonoFont,
      kHeadlineFont,
      kMenuFont,
      kTypewriterFont,
    };
    final labels = {
      'Arial',
      for (final font in StudioFont.values) font.family,
    };
    expect(interface.intersection(labels), isEmpty);
  });

  test('headline and menu fonts draw every letter as a capital', () {
    for (final family in [kHeadlineFont, kMenuFont]) {
      final style = TextStyle(fontFamily: family, fontSize: 32);
      const words = 'Your labels café';
      expect(_widthOf(words, style),
          closeTo(_widthOf(words.toUpperCase(), style), 0.01),
          reason: '$family should come from tool/make_caps_fonts.py.');
      expect(_widthOf(words, style),
          isNot(closeTo(_widthOf(words, const TextStyle(fontSize: 32)), 0.01)),
          reason: '$family did not load.');
    }
  });

  test('Geist renders differently from the fallback font', () {
    final geist =
        _widthOf(sample, const TextStyle(fontFamily: kInterfaceFont, fontSize: 32));
    final fallback = _widthOf(sample, const TextStyle(fontSize: 32));

    // If the family failed to register, Flutter falls back silently and these
    // measure identically.
    expect(
      geist,
      isNot(closeTo(fallback, 0.01)),
      reason: 'Geist did not load — the app is silently rendering in the '
          'fallback font. Check assets/fonts/Geist-Variable.ttf and its '
          'pubspec.yaml registration.',
    );
  });

  test('the weight axis responds across the range the design uses', () {
    final widths = <double, double>{
      for (final w in <double>[400, 600, 750])
        w: _widthOf(
          sample,
          TextStyle(
            fontFamily: kInterfaceFont,
            fontSize: 32,
            fontVariations: [FontVariation('wght', w)],
          ),
        ),
    };

    // A variable face gets wider as it gets heavier. A static instance returns
    // one width for every request.
    final distinct = widths.values.map((w) => w.toStringAsFixed(2)).toSet();
    expect(
      distinct.length,
      greaterThan(1),
      reason: 'Every weight measured identically, so the wght axis is not '
          'responding. assets/fonts/Geist-Variable.ttf has probably been '
          'replaced with a static instance.',
    );

    expect(
      widths[750]!,
      greaterThan(widths[400]!),
      reason: 'wght 750 should render wider than wght 400.',
    );
  });

  test('GeistMono is monospaced and distinct from Geist', () {
    const mono = TextStyle(fontFamily: kInterfaceMonoFont, fontSize: 16);

    // Every glyph advances by the same amount, which is the entire reason the
    // activity log uses it.
    expect(
      _widthOf('iiii', mono),
      closeTo(_widthOf('WWWW', mono), 0.01),
      reason: 'GeistMono is not advancing uniformly — it is not the mono face.',
    );

    expect(
      _widthOf('WWWW', mono),
      isNot(closeTo(
        _widthOf('WWWW', const TextStyle(fontFamily: kInterfaceFont, fontSize: 16)),
        0.01,
      )),
    );
  });

  test('the type scale keeps tracking proportional to size', () {
    // letterSpacing is in logical pixels here while the site specifies em, so
    // every value is size * em. This is the one arithmetic trap in theme.dart:
    // change a font size without recomputing tracking and the headline
    // silently drifts off the site's -0.08em.
    void expectEm(TextStyle style, double em, String name) {
      expect(
        style.letterSpacing! / style.fontSize!,
        closeTo(em, 0.002),
        reason: '$name tracking should be ${em}em of its font size.',
      );
    }

    expectEm(CaptureType.hero, -0.08, 'hero');
    expectEm(CaptureType.pageTitle, -0.08, 'pageTitle');
    expectEm(CaptureType.sectionTitle, -0.08, 'sectionTitle');
    expectEm(CaptureType.cardTitle, -0.08, 'cardTitle');
    expectEm(CaptureType.rowTitle, -0.08, 'rowTitle');
    expectEm(CaptureType.statNumber, -0.08, 'statNumber');
    expectEm(CaptureType.action, -0.05, 'action');
    expectEm(CaptureType.menu, 0.02, 'menu');
    expectEm(CaptureType.rowName, -0.035, 'rowName');
  });

  test('the animated count uses tabular figures', () {
    // The deck counts this number downward. Proportional digits make it jitter
    // as the glyphs change width mid-animation.
    expect(
      CaptureType.statNumber.fontFeatures,
      contains(const FontFeature.tabularFigures()),
    );
  });
}
