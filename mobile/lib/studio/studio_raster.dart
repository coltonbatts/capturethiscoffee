// The finished black-and-white label: exactly the dots the printer receives.
//
// Preview and print share this one object. Nothing may rescale it afterwards,
// because rescaling is what turns crisp type and photo dots to mush.

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show Listenable;
import 'package:flutter/rendering.dart';
import 'package:image/image.dart' as img;

import 'studio_document.dart';
import 'studio_pictures.dart';
import 'studio_fonts.dart';
import 'studio_graphics.dart';
import 'studio_smiley.dart';

/// The M2_H printhead width, and 50x30mm stock at that scale.
const int studioRasterWidth = 567;
const int studioRasterHeight = 340;

const double _largestType = 240;
const double _smallestType = 20;

class StudioRaster {
  StudioRaster(Uint8List ink) : ink = Uint8List.fromList(ink) {
    if (ink.length != studioRasterWidth * studioRasterHeight) {
      throw ArgumentError('A label must be 567x340 dots.');
    }
  }

  /// One byte per dot, row by row. 1 is black.
  final Uint8List ink;

  late final bool isBlank = !ink.contains(1);

  Uint8List toPng() {
    final image = img.Image(
        width: studioRasterWidth, height: studioRasterHeight, numChannels: 3);
    for (final pixel in image) {
      final value = ink[pixel.y * studioRasterWidth + pixel.x] == 1 ? 0 : 255;
      pixel.setRgb(value, value, value);
    }
    return img.encodePng(image);
  }
}

enum StudioProblem {
  tooLong('Some text is too long to fit. Use fewer words or a bigger box.'),
  missingPicture('A picture can’t be shown. Delete it and add it again.'),
  offEdge('Some text runs off the edge. Move it or make it smaller.');

  const StudioProblem(this.message);
  final String message;
}

class StudioRender {
  const StudioRender(this.raster, this.problem);

  final StudioRaster raster;

  /// Why this must not print: words would be missing. Null when it's fine.
  final StudioProblem? problem;
}

/// Anything holding [pictures] should wait for them to load first.
Future<StudioRender> renderStudioLabel(List<StudioElement> elements,
    [StudioPictures? pictures]) async {
  if (elements.any((item) =>
      item is StudioSmiley ||
      item is StudioGraphic && item.kind == StudioGraphicKind.badge)) {
    await loadStudioSmiley();
  }
  StudioProblem? problem;
  final gray = await _toGray((canvas) =>
      problem = paintStudioLabel(canvas, elements, pictures: pictures));
  final hasPhoto = elements.any(
      (item) => item is StudioPicture && item.look == StudioPictureLook.photo);
  final photo = hasPhoto
      ? await _toGray((canvas) => paintStudioLabel(canvas, elements,
          pictures: pictures, photosOnly: true))
      : null;
  return StudioRender(StudioRaster(_toInk(gray, photo)), problem);
}

/// Draws a whole label at printer size. Everything that shows or prints a label
/// goes through here.
///
/// [photosOnly] draws a map instead: white where a photo shows, black elsewhere.
StudioProblem? paintStudioLabel(ui.Canvas canvas, List<StudioElement> elements,
    {StudioPictures? pictures, bool photosOnly = false}) {
  const label = ui.Rect.fromLTWH(0, 0, studioLabelWidth, studioLabelHeight);
  StudioProblem? problem;
  canvas
    ..save()
    ..clipRect(label)
    ..drawRect(label, ui.Paint()..color = photosOnly ? _black : _white);
  for (final element in elements) {
    final box = element.box;
    canvas
      ..save()
      ..translate(box.x, box.y)
      ..rotate(box.radians);
    final color = element.white && !photosOnly ? _white : _black;
    final rect = ui.Rect.fromCenter(
        center: ui.Offset.zero, width: box.width, height: box.height);
    switch (element) {
      case StudioText():
        problem ??= _paintText(canvas, element, rect, color);
      case StudioShape():
        _paintShape(canvas, element, rect, color);
      case StudioPicture():
        final image = pictures?[element.picture];
        if (image == null) {
          problem ??= StudioProblem.missingPicture;
        } else {
          final isPhoto = element.look == StudioPictureLook.photo;
          canvas.drawImageRect(
              image,
              ui.Rect.fromLTWH(
                  0, 0, image.width.toDouble(), image.height.toDouble()),
              rect,
              ui.Paint()
                ..filterQuality = ui.FilterQuality.medium
                ..colorFilter = photosOnly
                    ? ui.ColorFilter.mode(
                        isPhoto ? _white : _black, ui.BlendMode.srcIn)
                    : _toned(element));
        }
      case StudioSmiley():
        _paintSmiley(canvas, rect, color);
      case StudioGraphic(:final kind):
        paintStudioGraphic(canvas, kind, rect, color);
        if (kind == StudioGraphicKind.badge) {
          final width = rect.width * .74;
          _paintSmiley(
              canvas,
              ui.Rect.fromCenter(
                  center: rect.center + ui.Offset(0, rect.height * .03),
                  width: width,
                  height: width / studioSmileyAspect),
              photosOnly || element.white ? _black : _white);
        }
    }
    canvas.restore();
  }
  canvas.restore();
  return problem;
}

void _paintSmiley(ui.Canvas canvas, ui.Rect rect, ui.Color color) {
  final smiley = studioSmiley.value;
  if (smiley == null) return;
  canvas.drawImageRect(
      smiley,
      studioSmileySource,
      rect,
      ui.Paint()
        ..filterQuality = ui.FilterQuality.medium
        ..colorFilter = ui.ColorFilter.mode(color, ui.BlendMode.srcIn));
}

const _black = ui.Color(0xFF000000);
const _white = ui.Color(0xFFFFFFFF);

/// Lightness, and black swapped with white, applied to a gray picture.
ui.ColorFilter _toned(StudioPicture picture) {
  final by = picture.white ? -1.0 : 1.0;
  final add = (picture.white ? 255.0 : 0.0) + picture.lightness * 150;
  return ui.ColorFilter.matrix([
    ...[by, 0, 0, 0, add],
    ...[0, by, 0, 0, add],
    ...[0, 0, by, 0, add],
    ...[0, 0, 0, 1, 0],
  ]);
}

void _paintShape(
    ui.Canvas canvas, StudioShape shape, ui.Rect rect, ui.Color color) {
  final isLine = shape.kind == StudioShapeKind.line;
  final paint = ui.Paint()..color = color;
  if (!shape.filled && !isLine) {
    // Keep the outline inside the box, so its edge is where the box shows it.
    final stroke = math.min(shape.stroke, rect.shortestSide / 2);
    paint
      ..style = ui.PaintingStyle.stroke
      ..strokeWidth = stroke;
    rect = rect.deflate(stroke / 2);
  }
  switch (shape.kind) {
    case StudioShapeKind.ellipse:
      canvas.drawOval(rect, paint);
    case StudioShapeKind.rectangle when shape.rounded:
      canvas.drawRRect(
          ui.RRect.fromRectAndRadius(
              rect, ui.Radius.circular(math.min(26, rect.shortestSide / 2))),
          paint);
    case StudioShapeKind.rectangle || StudioShapeKind.line:
      canvas.drawRect(rect, paint);
  }
}

StudioProblem? _paintText(
    ui.Canvas canvas, StudioText element, ui.Rect rect, ui.Color color) {
  if (element.text.trim().isEmpty) return null;
  final size = studioTextSize(element);
  final painter = _layout(element, size ?? _smallestType, color);
  try {
    final top = -painter.height / 2;
    if (size == null) {
      // Shown cut off, with the reason beside it, and never printed.
      canvas.clipRect(rect);
      painter.paint(canvas, ui.Offset(rect.left, math.max(rect.top, top)));
      return StudioProblem.tooLong;
    }
    painter.paint(canvas, ui.Offset(rect.left, top));
    final lines = painter.computeLineMetrics();
    final left = lines.map((line) => line.left).reduce(math.min);
    final right = lines.map((line) => line.left + line.width).reduce(math.max);
    final onLabel = [
      ui.Offset(rect.left + left, top),
      ui.Offset(rect.left + right, top),
      ui.Offset(rect.left + left, -top),
      ui.Offset(rect.left + right, -top),
    ].map(element.box.toLabel).every((corner) =>
        corner.dx > -2 &&
        corner.dy > -2 &&
        corner.dx < studioLabelWidth + 2 &&
        corner.dy < studioLabelHeight + 2);
    return onLabel ? null : StudioProblem.offEdge;
  } finally {
    painter.dispose();
  }
}

final _sizes = <(String, StudioFont, bool, double, double), double?>{};

/// The largest size that fits the text in its box without breaking a word.
/// Null when even the smallest readable size doesn't fit.
double? studioTextSize(StudioText element) {
  final box = element.box;
  final key = (
    element.text.trim(),
    element.font,
    element.bold,
    box.width,
    box.height,
  );
  if (_sizes.containsKey(key)) return _sizes[key];
  if (_sizes.length > 300) _sizes.clear();

  double? found;
  for (var size = _largestType; size >= _smallestType; size -= 2) {
    // One line can't be shorter than its type, so skip sizes that can't work.
    if (size > box.height) continue;
    final painter = _layout(element, size, const ui.Color(0xFF000000));
    final fits = painter.minIntrinsicWidth <= box.width &&
        painter.height <= box.height &&
        !_strandsHyphen(painter, element.text.trim());
    painter.dispose();
    if (fits) {
      found = size;
      break;
    }
  }
  return _sizes[key] = found;
}

/// A hyphen belongs at the end of a line. When it only just doesn't fit, the
/// layout pushes it to the next one instead.
bool _strandsHyphen(TextPainter painter, String text) {
  for (var at = text.indexOf('-', 1); at > 0; at = text.indexOf('-', at + 1)) {
    if (text[at - 1].trim().isEmpty) continue;
    if (painter.getLineBoundary(TextPosition(offset: at)).start == at) {
      return true;
    }
  }
  return false;
}

TextPainter _layout(StudioText element, double size, ui.Color color) =>
    TextPainter(
      text: TextSpan(
        text: element.text.trim(),
        style: TextStyle(
          fontFamily: element.font.family,
          // The others have one weight. Asking for bold would smear a fake one.
          fontWeight: element.font.hasRegular && element.bold
              ? FontWeight.w700
              : FontWeight.w400,
          fontSize: size,
          letterSpacing: size * element.font.tracking,
          height: 1.08,
          color: color,
        ),
      ),
      textAlign: switch (element.align) {
        StudioAlign.left => TextAlign.left,
        StudioAlign.center => TextAlign.center,
        StudioAlign.right => TextAlign.right,
      },
      textDirection: TextDirection.ltr,
    )..layout(minWidth: element.box.width, maxWidth: element.box.width);

/// Draws a label scaled to whatever space it's given.
class StudioLabelPainter extends CustomPainter {
  StudioLabelPainter(this.elements, this.pictures)
      : super(repaint: Listenable.merge([studioSmiley, pictures]));

  final List<StudioElement> elements;
  final StudioPictures pictures;

  @override
  void paint(ui.Canvas canvas, ui.Size size) {
    canvas.scale(size.width / studioLabelWidth);
    paintStudioLabel(canvas, elements, pictures: pictures);
  }

  @override
  bool shouldRepaint(StudioLabelPainter old) => old.elements != elements;
}

/// Brightness of every dot, 0 to 255.
Future<Uint8List> _toGray(void Function(ui.Canvas) paint) async {
  final recorder = ui.PictureRecorder();
  paint(ui.Canvas(recorder));
  final picture = recorder.endRecording();
  final ui.Image image;
  try {
    image = await picture.toImage(studioRasterWidth, studioRasterHeight);
  } finally {
    picture.dispose();
  }
  try {
    final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (data == null) throw StateError('Could not draw the label.');
    final gray = Uint8List(studioRasterWidth * studioRasterHeight);
    for (var i = 0; i < gray.length; i++) {
      gray[i] = (0.299 * data.getUint8(i * 4) +
              0.587 * data.getUint8(i * 4 + 1) +
              0.114 * data.getUint8(i * 4 + 2))
          .round();
    }
    return gray;
  } finally {
    image.dispose();
  }
}

/// Type and shapes become the nearest of black or white. Where [photo] is white,
/// each dot also passes what it got wrong to its neighbors (Floyd–Steinberg),
/// so an area averages out to the right gray. This happens at the printer's own
/// resolution and is the last thing done to the label.
Uint8List _toInk(Uint8List gray, Uint8List? photo) {
  final ink = Uint8List(gray.length);
  bool isPhoto(int at) => photo != null && photo[at] >= 128;
  const width = studioRasterWidth;
  var carried = Float64List(width + 2);
  for (var y = 0; y < studioRasterHeight; y++) {
    final next = Float64List(width + 2);
    // Alternate direction each row, so the dots don't line up into worms.
    final step = y.isEven ? 1 : -1;
    for (var n = 0, x = step > 0 ? 0 : width - 1; n < width; n++, x += step) {
      final at = y * width + x;
      if (!isPhoto(at)) {
        // Exact middle gray, at the edge of a letter, counts as black.
        ink[at] = gray[at] <= 128 ? 1 : 0;
        continue;
      }
      final wanted = gray[at] + carried[x + 1];
      final black = wanted < 128;
      ink[at] = black ? 1 : 0;
      final error = wanted - (black ? 0 : 255);
      carried[x + 1 + step] += error * 7 / 16;
      next[x + 1 - step] += error * 3 / 16;
      next[x + 1] += error * 5 / 16;
      next[x + 1 + step] += error * 1 / 16;
    }
    carried = next;
  }
  return ink;
}
