// The label under your finger: tap to select, drag to move, corners to resize
// and turn, or pinch.

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme.dart';
import 'studio_document.dart';
import 'studio_editor_controller.dart';
import 'studio_pictures.dart';
import 'studio_raster.dart';

enum _Mode { none, move, resize, turn, pinch }

class StudioCanvas extends StatefulWidget {
  const StudioCanvas({
    super.key,
    required this.editor,
    required this.pictures,
    required this.preview,
    required this.onDragging,
    required this.onEditText,
  });

  /// Space around the label so handles at its very edge can be grabbed.
  static const double border = 22;

  static double heightFor(double width) =>
      (width - border * 2) * studioLabelHeight / studioLabelWidth + border * 2;
  static double widthFor(double height) =>
      (height - border * 2) * studioLabelWidth / studioLabelHeight + border * 2;

  final StudioEditorController editor;
  final StudioPictures pictures;

  /// The real dots, once drawn. Null shows smooth artwork instead.
  final Uint8List? preview;
  final ValueChanged<bool> onDragging;
  final VoidCallback onEditText;

  @override
  State<StudioCanvas> createState() => _StudioCanvasState();
}

class _StudioCanvasState extends State<StudioCanvas> {
  double _scale = 1;
  int _fingers = 0;
  Offset _down = Offset.zero;
  Object _gesture = Object();
  _Mode _mode = _Mode.none;
  StudioElement? _from;

  /// The dragged item as it is now.
  StudioElement? _moving;

  /// Fingers left over from a pinch do nothing until all of them lift.
  bool _leftover = false;
  double? _guideX, _guideY;

  StudioEditorController get _editor => widget.editor;

  Offset _toLabel(Offset point) =>
      (point - const Offset(StudioCanvas.border, StudioCanvas.border)) / _scale;
  Offset _toScreen(Offset point) =>
      point * _scale + const Offset(StudioCanvas.border, StudioCanvas.border);

  /// Screen positions of the turn and resize handles, kept where they can be
  /// reached even when the item hangs off the label.
  (Offset turn, Offset resize) _handles(StudioBox box, Size size) {
    Offset place(double x, double y) {
      final at = _toScreen(box.toLabel(Offset(x, y)));
      return Offset(
          at.dx.clamp(14, size.width - 14), at.dy.clamp(14, size.height - 14));
    }

    return (
      place(-box.width / 2, -box.height / 2),
      place(box.width / 2, box.height / 2),
    );
  }

  bool _contains(StudioElement element, Offset point) {
    final reach = 12 / _scale;
    final box = element.box;
    final at = box.toLocal(point);
    final dx = at.dx.abs() - box.width / 2, dy = at.dy.abs() - box.height / 2;
    if (dx > reach || dy > reach) return false;
    // An empty frame is only its outline; what's inside should stay reachable.
    if (element
        case StudioShape(filled: false, kind: != StudioShapeKind.line)) {
      return math.max(dx, dy) > -reach - element.stroke;
    }
    return true;
  }

  int? _hit(Offset point) {
    for (var i = _editor.elements.length - 1; i >= 0; i--) {
      if (_contains(_editor.elements[i], point)) return i;
    }
    return null;
  }

  /// Backgrounds have to be selected first, so they don't slide by accident.
  bool _isBackground(StudioElement element) =>
      element.box.width * element.box.height >
      studioLabelWidth * studioLabelHeight * .7;

  void _tap(TapUpDetails details) {
    final index = _hit(_toLabel(details.localPosition));
    if (index != null &&
        index == _editor.selectedIndex &&
        _editor.selected is StudioText) {
      widget.onEditText();
      return;
    }
    _editor.select(index);
    if (index == null) FocusScope.of(context).unfocus();
  }

  void _start(ScaleStartDetails details, Size size) {
    final point = _toLabel(_down);
    _mode = _Mode.none;
    if (details.pointerCount > 1) {
      if (_editor.selected != null) _mode = _Mode.pinch;
    } else {
      final selected = _editor.selected;
      if (selected != null) {
        final (turn, resize) = _handles(selected.box, size);
        final toTurn = (turn - _down).distance;
        final toResize = (resize - _down).distance;
        if (math.min(toTurn, toResize) <= 24) {
          _mode = toTurn < toResize ? _Mode.turn : _Mode.resize;
        }
      }
      if (_mode == _Mode.none) {
        final hit = _hit(point);
        if (selected != null &&
            _contains(selected, point) &&
            (hit == _editor.selectedIndex || !_isBackground(selected))) {
          _mode = _Mode.move;
        } else if (hit != null && !_isBackground(_editor.elements[hit])) {
          _editor.select(hit);
          _mode = _Mode.move;
        }
      }
    }
    _from = _moving = _editor.selected;
    if (_mode != _Mode.none) widget.onDragging(true);
  }

  void _update(ScaleUpdateDetails details) {
    final from = _from;
    if (from == null || _mode == _Mode.none) return;
    // A picture that finished loading, say, may have taken over the selection.
    if (!identical(_editor.selected, _moving)) return;
    final box = from.box;
    final start = _toLabel(_down);
    final now = _toLabel(details.localFocalPoint);
    double? guideX, guideY;
    final StudioBox next;
    switch (_mode) {
      case _Mode.none:
        return;
      case _Mode.move:
        final moved = box.copyWith(
            x: box.x + now.dx - start.dx, y: box.y + now.dy - start.dy);
        final snapped = snapStudioBox(moved);
        next = snapped.box;
        guideX = snapped.guideX;
        guideY = snapped.guideY;
      case _Mode.resize:
        next = _resized(from, box.toLocal(now) - box.toLocal(start));
      case _Mode.turn:
        final by =
            (now - box.center).direction - (start - box.center).direction;
        next = box.copyWith(
            angle: snapStudioAngle(box.angle + by * 180 / math.pi));
      case _Mode.pinch:
        next = box.copyWith(
          width: box.width * details.scale,
          height: _isLine(from) ? box.height : box.height * details.scale,
          angle: snapStudioAngle(box.angle + details.rotation * 180 / math.pi),
        );
    }
    if ((guideX != null && guideX != _guideX) ||
        (guideY != null && guideY != _guideY)) {
      HapticFeedback.selectionClick();
    }
    _guideX = guideX;
    _guideY = guideY;
    _editor.updateSelected(from.withBox(next), merge: _gesture);
    _moving = _editor.selected;
  }

  static bool _isLine(StudioElement element) =>
      element is StudioShape && element.kind == StudioShapeKind.line;

  /// Drags the far corner while the opposite one stays put.
  static StudioBox _resized(StudioElement element, Offset by) {
    final box = element.box;
    const least = StudioEditorController.smallest;
    var width = math.max(least, box.width + by.dx);
    var height = math.max(least, box.height + by.dy);
    if (_isLine(element)) height = box.height;
    if (element.keepsShape) {
      final scale = math.max(math.max(width / box.width, height / box.height),
          least / math.min(box.width, box.height));
      width = box.width * scale;
      height = box.height * scale;
    }
    final center =
        box.toLabel(Offset((width - box.width) / 2, (height - box.height) / 2));
    return box.copyWith(
        x: center.dx, y: center.dy, width: width, height: height);
  }

  void _end() {
    if (_mode == _Mode.none) return;
    _mode = _Mode.none;
    setState(() => _guideX = _guideY = null);
    widget.onDragging(false);
  }

  String _describe(StudioElement element) => switch (element) {
        StudioText(:final text) when text.trim().isEmpty => 'Empty text',
        StudioText(:final text) => 'Text: ${text.trim()}',
        StudioSmiley() => 'Smiley',
        StudioGraphic(:final kind) => kind.label,
        StudioPicture() => 'Picture',
        StudioShape(kind: StudioShapeKind.line) => 'Line',
        StudioShape(kind: StudioShapeKind.ellipse) => 'Circle',
        StudioShape() => 'Box',
      };

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, constraints) {
          final size = constraints.biggest;
          _scale = (size.width - StudioCanvas.border * 2) / studioLabelWidth;
          final elements = _editor.elements;
          final selected = _editor.selected;
          final preview = widget.preview;
          return Listener(
            onPointerDown: (event) {
              if (_fingers++ == 0) {
                _gesture = Object();
                _leftover = false;
              }
              _down = event.localPosition;
            },
            onPointerUp: (_) => _fingers = math.max(0, _fingers - 1),
            onPointerCancel: (_) => _fingers = math.max(0, _fingers - 1),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: _tap,
              onScaleStart: (details) {
                if (_fingers > 1) _leftover = true;
                if (_leftover && _fingers < 2) return;
                _start(details, size);
              },
              onScaleUpdate: _update,
              onScaleEnd: (_) => _end(),
              child: Stack(
                children: [
                  Positioned.fill(
                    child: Padding(
                      padding: const EdgeInsets.all(StudioCanvas.border),
                      child: Semantics(
                        image: true,
                        label: 'Label preview',
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            CustomPaint(
                                painter: StudioLabelPainter(
                                    elements, widget.pictures)),
                            if (preview != null)
                              Image.memory(preview,
                                  gaplessPlayback: true,
                                  fit: BoxFit.fill,
                                  excludeFromSemantics: true,
                                  filterQuality: FilterQuality.medium),
                          ],
                        ),
                      ),
                    ),
                  ),
                  Positioned.fill(
                    child: IgnorePointer(
                      child: CustomPaint(
                        painter: _SelectionPainter(
                          elements: elements,
                          selected: selected,
                          handles: selected == null
                              ? null
                              : _handles(selected.box, size),
                          scale: _scale,
                          toScreen: _toScreen,
                          guideX: _guideX,
                          guideY: _guideY,
                        ),
                      ),
                    ),
                  ),
                  for (final (index, element) in elements.indexed)
                    Positioned.fromRect(
                      rect: Rect.fromCenter(
                        center: _toScreen(element.box.center),
                        width: math.max(44, element.box.width * _scale),
                        height: math.max(44, element.box.height * _scale),
                      ),
                      child: Semantics(
                        key: Key('studio-item-$index'),
                        button: true,
                        selected: index == _editor.selectedIndex,
                        label: _describe(element),
                        onTap: () => _editor.select(index),
                        child: const SizedBox.expand(),
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      );
}

class _SelectionPainter extends CustomPainter {
  const _SelectionPainter({
    required this.elements,
    required this.selected,
    required this.handles,
    required this.scale,
    required this.toScreen,
    required this.guideX,
    required this.guideY,
  });

  final List<StudioElement> elements;
  final StudioElement? selected;
  final (Offset turn, Offset resize)? handles;
  final double scale;
  final Offset Function(Offset) toScreen;
  final double? guideX, guideY;

  // Not a label color, so it can't be mistaken for something that prints.
  static const _accent = Color(0xFF2563EB);

  void _outline(Canvas canvas, StudioBox box, Paint paint) {
    final w = box.width / 2, h = box.height / 2;
    canvas.drawPath(
        Path()
          ..addPolygon([
            for (final corner in [
              Offset(-w, -h),
              Offset(w, -h),
              Offset(w, h),
              Offset(-w, h),
            ])
              toScreen(box.toLabel(corner))
          ], true),
        paint);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..color = CaptureColors.rule;
    final faint = Paint()
      ..style = PaintingStyle.stroke
      ..color = CaptureColors.ruleSoft;
    final label = toScreen(Offset.zero) &
        Size(studioLabelWidth * scale, studioLabelHeight * scale);
    canvas.drawRect(label, line);
    for (final element in elements) {
      if (element is StudioText && element.text.trim().isEmpty) {
        _outline(canvas, element.box, faint);
      }
    }
    final guide = Paint()
      ..color = _accent
      ..strokeWidth = 1;
    if (guideX case final x?) {
      final at = toScreen(Offset(x, 0)).dx;
      canvas.drawLine(Offset(at, label.top), Offset(at, label.bottom), guide);
    }
    if (guideY case final y?) {
      final at = toScreen(Offset(0, y)).dy;
      canvas.drawLine(Offset(label.left, at), Offset(label.right, at), guide);
    }

    final box = selected?.box;
    final ends = handles;
    if (box == null || ends == null) return;
    _outline(
        canvas,
        box,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = _accent);
    _handle(canvas, ends.$1, Icons.rotate_right);
    _handle(canvas, ends.$2, Icons.open_in_full);
  }

  void _handle(Canvas canvas, Offset at, IconData icon) {
    canvas
      ..drawCircle(at, 12, Paint()..color = Colors.white)
      ..drawCircle(at, 11, Paint()..color = _accent);
    final glyph = TextPainter(
      text: TextSpan(
        text: String.fromCharCode(icon.codePoint),
        style: TextStyle(
            fontFamily: icon.fontFamily, fontSize: 14, color: Colors.white),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    glyph.paint(canvas, at - Offset(glyph.width / 2, glyph.height / 2));
    glyph.dispose();
  }

  // Everything here changes with the label, and it's a few lines to draw.
  @override
  bool shouldRepaint(_SelectionPainter old) => true;
}
