// The typefaces a label can use. Label type only, never the app's own interface.

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

enum StudioFont {
  arial('Classic', 'Arial', hasRegular: true),
  wide('Wide', 'ArchivoExpanded', tracking: -.065),
  anton('Poster', 'Anton'),
  serif('Elegant', 'DMSerifDisplay'),
  mono('Typewriter', 'SpaceMono'),
  marker('Marker', 'PermanentMarker');

  const StudioFont(this.label, this.family,
      {this.hasRegular = false, this.tracking = 0});

  final String label;
  final String family;

  /// Only Arial comes in two weights, so only it offers Bold.
  final bool hasRegular;

  /// Space added between letters, as a share of the type size.
  final double tracking;
}

const _licenses = {
  'Anton': 'OFL-Anton.txt',
  'Archivo': 'OFL-Archivo.txt',
  'DM Serif Display': 'OFL-DMSerifDisplay.txt',
  'Geist': 'OFL-Geist.txt',
  'Permanent Marker': 'LICENSE-PermanentMarker.txt',
  'Space Mono': 'OFL-SpaceMono.txt',
};

bool _registered = false;

/// Lists the bundled fonts' licenses on the app's Licenses page.
void registerFontLicenses() {
  if (_registered) return;
  _registered = true;
  LicenseRegistry.addLicense(() async* {
    for (final MapEntry(key: font, value: file) in _licenses.entries) {
      yield LicenseEntryWithLineBreaks(
          [font], await rootBundle.loadString('assets/fonts/$file'));
    }
  });
}
