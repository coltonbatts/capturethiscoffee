// The original smiley, turned into a stencil the label painter can ink black or
// white. Its yellow circle would print as nothing, so only the face is kept.

import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Where the face sits in the artwork, and its proportions.
const ui.Rect studioSmileySource = ui.Rect.fromLTWH(88, 151, 532, 472);
final double studioSmileyAspect =
    studioSmileySource.width / studioSmileySource.height;

/// Null until loaded. Painters listen and draw it when it arrives.
final ValueNotifier<ui.Image?> studioSmiley = ValueNotifier(null);

Future<void> loadStudioSmiley() async {
  if (studioSmiley.value != null) return;
  final file = await rootBundle.load('assets/capture-this-smiley.png');
  final codec = await ui.instantiateImageCodec(file.buffer.asUint8List());
  final art = (await codec.getNextFrame()).image;
  codec.dispose();
  final data = await art.toByteData(format: ui.ImageByteFormat.rawRgba);
  if (data == null) throw StateError('Could not read the smiley.');

  final stencil = Uint8List(art.width * art.height * 4);
  for (var i = 0; i < stencil.length; i += 4) {
    final alpha = data.getUint8(i + 3);
    final brightness = 0.299 * data.getUint8(i) +
        0.587 * data.getUint8(i + 1) +
        0.114 * data.getUint8(i + 2);
    // Black is ink, the circle's yellow is not, with a soft edge between.
    stencil[i + 3] =
        alpha < 128 ? 0 : (255 - brightness * 1.25).clamp(0, 255).round();
  }
  final done = Completer<ui.Image>();
  ui.decodeImageFromPixels(
      stencil, art.width, art.height, ui.PixelFormat.rgba8888, done.complete);
  art.dispose();
  studioSmiley.value ??= await done.future;
}
