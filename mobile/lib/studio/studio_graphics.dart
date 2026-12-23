// Ready-drawn artwork for labels, drawn in printer dots so it stays crisp at any
// size.

import 'dart:math' as math;
import 'dart:ui';

import 'studio_document.dart';

/// Lines thinner than this can break up on paper.
const double _stroke = 3;

void paintStudioGraphic(
    Canvas canvas, StudioGraphicKind kind, Rect rect, Color color) {
  final fill = Paint()..color = color;
  final line = Paint()
    ..color = color
    ..style = PaintingStyle.stroke
    ..strokeWidth = _stroke;
  switch (kind) {
    // The face is cut out by the label painter, which has the original artwork.
    case StudioGraphicKind.badge:
      canvas.drawOval(rect, fill);
    case StudioGraphicKind.globe:
      _globe(canvas, rect.deflate(_stroke / 2), line);
    case StudioGraphicKind.arrow:
      _arrow(canvas, rect, line..strokeWidth = rect.shortestSide * .12);
    case StudioGraphicKind.barcode:
      _barcode(canvas, rect, fill);
  }
}

void _globe(Canvas canvas, Rect rect, Paint line) {
  final center = rect.center;
  final across = rect.width / 2, down = rect.height / 2;
  canvas
    ..drawOval(rect, line)
    ..drawOval(
        Rect.fromCenter(center: center, width: across, height: rect.height),
        line)
    ..drawLine(rect.topCenter, rect.bottomCenter, line);
  for (final at in const [-.5, 0.0, .5]) {
    final half = across * math.sqrt(1 - at * at);
    canvas.drawLine(center + Offset(-half, down * at),
        center + Offset(half, down * at), line);
  }
}

void _arrow(Canvas canvas, Rect rect, Paint line) {
  final box = rect.deflate(line.strokeWidth / 2);
  canvas
    ..drawLine(box.bottomLeft, box.topRight, line)
    ..drawPath(
        Path()
          ..moveTo(box.left + box.width * .2, box.top)
          ..lineTo(box.right, box.top)
          ..lineTo(box.right, box.bottom - box.height * .2),
        line);
}

/// Decoration only: the bars are made up, always the same way, and don't scan.
void _barcode(Canvas canvas, Rect rect, Paint fill) {
  const bars = [3.0, 3.0, 5.0, 8.0, 11.0], gaps = [3.0, 3.0, 5.0, 7.0];
  var seed = 7;
  int next(int sides) => (seed = seed * 16807 % 2147483647) % sides;
  for (var x = rect.left; x < rect.right - 2;) {
    final bar = math.min(bars[next(bars.length)], rect.right - x);
    canvas.drawRect(Rect.fromLTWH(x, rect.top, bar, rect.height), fill);
    x += bar + gaps[next(gaps.length)];
  }
}
