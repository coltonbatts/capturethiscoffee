// Pictures used on labels: bringing one in from Photos, and keeping only the
// ones on screen in memory.

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

import 'studio_document.dart';

/// Saved no larger than this on its longest side.
const int studioPictureLimit = 1600;

/// Shown no larger than this. A label is only 567 dots wide.
const int _shownLimit = 1000;

/// A picture ready to save: upright, gray, and with nothing left of the original
/// file, such as where a photo was taken.
class StudioImport {
  const StudioImport({
    required this.png,
    required this.width,
    required this.height,
    required this.look,
  });

  final Uint8List png;
  final int width;
  final int height;

  /// A first guess at which look suits it.
  final StudioPictureLook look;
}

/// Throws when the file isn't a picture the phone can read.
Future<StudioImport> importStudioPicture(Uint8List file) async {
  final source = await _decode(file, studioPictureLimit);
  try {
    final data = await source.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (data == null) throw StateError('Could not read the picture.');
    final pixels = data.buffer.asUint8List();
    var between = 0, seen = 0;
    for (var i = 0; i < pixels.length; i += 4) {
      // Color is already scaled by opacity here, and so is this gray.
      final gray =
          (0.299 * pixels[i] + 0.587 * pixels[i + 1] + 0.114 * pixels[i + 2])
              .round();
      pixels[i] = pixels[i + 1] = pixels[i + 2] = gray;
      if (pixels[i + 3] > 200) {
        seen++;
        if (gray > 50 && gray < 205) between++;
      }
    }
    if (seen == 0) throw const FormatException('The picture is empty.');
    final gray = await _fromPixels(pixels, source.width, source.height);
    try {
      final png = await gray.toByteData(format: ui.ImageByteFormat.png);
      if (png == null) throw StateError('Could not save the picture.');
      return StudioImport(
        png: png.buffer.asUint8List(),
        width: gray.width,
        height: gray.height,
        // Artwork is mostly solid dark and light. Photos are mostly between.
        look: between < seen * .2
            ? StudioPictureLook.logo
            : StudioPictureLook.photo,
      );
    } finally {
      gray.dispose();
    }
  } finally {
    source.dispose();
  }
}

/// The phone's own decoder: it reads every Photos format, turns sideways
/// pictures upright, and shrinks huge ones as it reads them.
Future<ui.Image> _decode(Uint8List file, int limit) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(file);
  final codec =
      await ui.instantiateImageCodecWithSize(buffer, getTargetSize: (w, h) {
    final longest = math.max(w, h);
    if (longest <= limit) return ui.TargetImageSize(width: w, height: h);
    final by = limit / longest;
    return ui.TargetImageSize(
        width: math.max(1, (w * by).round()),
        height: math.max(1, (h * by).round()));
  });
  try {
    return (await codec.getNextFrame()).image;
  } finally {
    codec.dispose();
  }
}

Future<ui.Image> _fromPixels(Uint8List pixels, int width, int height) {
  final done = Completer<ui.Image>();
  ui.decodeImageFromPixels(
      pixels, width, height, ui.PixelFormat.rgba8888, done.complete);
  return done.future;
}

/// Pictures in use right now. Whoever shows one holds it, and it's let go when
/// nobody does. Painters listen and draw each picture when it arrives.
class StudioPictures extends ChangeNotifier {
  StudioPictures(this._read);

  final Future<Uint8List?> Function(String id) _read;
  final Map<String, _Held> _held = {};
  bool _disposed = false;

  ui.Image? operator [](String id) => _held[id]?.image;

  /// Completes once loaded, or once it's clear the picture can't be.
  Future<void> hold(String id) {
    final held = _held.putIfAbsent(id, _Held.new);
    held.uses++;
    return held.loading ??= _load(id, held);
  }

  void release(String id) {
    final held = _held[id];
    if (held == null || --held.uses > 0) return;
    _held.remove(id);
    held.image?.dispose();
    held.image = null;
  }

  Future<void> _load(String id, _Held held) async {
    try {
      final file = await _read(id);
      if (file == null) return;
      final image = await _decode(file, _shownLimit);
      if (_disposed || held.uses <= 0) {
        image.dispose();
        return;
      }
      held.image = image;
      notifyListeners();
    } catch (_) {
      // Left empty: the label says a picture is missing and won't print.
    }
  }

  @override
  void dispose() {
    _disposed = true;
    for (final held in _held.values) {
      held.image?.dispose();
    }
    _held.clear();
    super.dispose();
  }
}

class _Held {
  int uses = 0;
  ui.Image? image;
  Future<void>? loading;
}

/// The pictures these items need, each once.
Set<String> studioPictureIds(Iterable<StudioElement> elements) =>
    {for (final item in elements.whereType<StudioPicture>()) item.picture};
