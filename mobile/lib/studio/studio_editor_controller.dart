// What's on the label being edited, what's selected, and undo.

import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'studio_document.dart';

/// What was on the label, and where the changed item was before and after.
typedef _Step = ({List<StudioElement> elements, int? before, int? after});

class StudioEditorController extends ChangeNotifier {
  StudioEditorController(List<StudioElement> elements, {int? selected})
      : _elements = List.unmodifiable(elements),
        _selected = selected;

  static const _undoLimit = 100;

  /// Small enough for a tiny caption, big enough to grab.
  static const double smallest = 24;
  static const double largest = 900;

  List<StudioElement> _elements;
  int? _selected;
  Object? _merge;
  final _undo = <_Step>[];
  final _redo = <_Step>[];

  List<StudioElement> get elements => _elements;
  int? get selectedIndex => _selected;
  StudioElement? get selected =>
      _selected == null ? null : _elements[_selected!];
  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;

  void select(int? index) {
    if (index == _selected) return;
    _selected = index;
    _merge = null;
    notifyListeners();
  }

  /// Changes that share a [merge] value, such as one drag or one run of typing,
  /// undo together.
  void updateSelected(StudioElement element, {Object? merge}) {
    final index = _selected;
    if (index == null) return;
    _change([..._elements]..[index] = _keepOnLabel(element), index,
        merge: merge);
  }

  void add(StudioElement element) =>
      _change([..._elements, _keepOnLabel(element)], _elements.length);

  void duplicate() {
    final element = selected;
    if (element == null) return;
    final box = element.box;
    // Step back toward the middle so a copy near a corner stays in view.
    add(element.withBox(box.copyWith(
      x: box.x + (box.x > studioLabelWidth * .75 ? -18 : 18),
      y: box.y + (box.y > studioLabelHeight * .75 ? -18 : 18),
    )));
  }

  void delete() {
    final index = _selected;
    if (index == null) return;
    _change([..._elements]..removeAt(index), null);
  }

  /// Moves the selected item one step toward the front (1) or back (-1).
  void reorder(int by) {
    final index = _selected;
    if (index == null) return;
    final next = (index + by).clamp(0, _elements.length - 1);
    if (next == index) return;
    final list = [..._elements];
    list.insert(next, list.removeAt(index));
    _change(list, next);
  }

  void undo() => _step(_undo, _redo);
  void redo() => _step(_redo, _undo);

  void _step(List<_Step> from, List<_Step> to) {
    if (from.isEmpty) return;
    final step = from.removeLast();
    to.add((
      elements: _elements,
      before: step.before,
      after: step.after,
    ));
    // An item added or removed shifts the others, so the old place means nothing.
    if (step.elements.length != _elements.length) {
      _selected = null;
    } else if (step.before != step.after) {
      // The change moved an item. Stay with it, or with the one it traded with.
      if (_selected == step.before) {
        _selected = step.after;
      } else if (_selected == step.after) {
        _selected = step.before;
      }
    }
    _elements = step.elements;
    _merge = null;
    notifyListeners();
  }

  void _change(List<StudioElement> next, int? selected, {Object? merge}) {
    if (merge == null || merge != _merge) {
      _undo.add((elements: _elements, before: _selected, after: selected));
      if (_undo.length > _undoLimit) _undo.removeAt(0);
    }
    _merge = merge;
    _redo.clear();
    _elements = List.unmodifiable(next);
    _selected = selected;
    notifyListeners();
  }

  static StudioElement _keepOnLabel(StudioElement element) {
    final box = element.box;
    final isLine =
        element is StudioShape && element.kind == StudioShapeKind.line;
    var width = box.width, height = box.height;
    if (element.keepsShape) {
      // Scale both sides together so faces and photos never stretch.
      final least = math.min(width, height), most = math.max(width, height);
      final by = least < smallest
          ? smallest / least
          : most > largest
              ? largest / most
              : 1.0;
      width *= by;
      height *= by;
    } else {
      width = width.clamp(smallest, largest);
      if (!isLine) height = height.clamp(smallest, largest);
    }
    return element.withBox(StudioBox(
      box.x.clamp(0, studioLabelWidth),
      box.y.clamp(0, studioLabelHeight),
      width,
      height,
      box.angle % 360,
    ));
  }
}

/// Pulls a moving box onto the label's center lines and margins.
({StudioBox box, double? guideX, double? guideY}) snapStudioBox(StudioBox box) {
  const reach = 7.0;
  final radians = box.radians;
  final cos = math.cos(radians).abs(), sin = math.sin(radians).abs();
  final halfWidth = (box.width * cos + box.height * sin) / 2;
  final halfHeight = (box.width * sin + box.height * cos) / 2;

  ({double value, double? guide}) snap(double at, double half, double size) {
    final options = [
      (size / 2, size / 2),
      (studioMargin + half, studioMargin),
      (size - studioMargin - half, size - studioMargin),
    ]..sort((a, b) => (a.$1 - at).abs().compareTo((b.$1 - at).abs()));
    final (value, guide) = options.first;
    return (value - at).abs() <= reach
        ? (value: value, guide: guide)
        : (value: at, guide: null);
  }

  final x = snap(box.x, halfWidth, studioLabelWidth);
  final y = snap(box.y, halfHeight, studioLabelHeight);
  return (
    box: box.copyWith(x: x.value, y: y.value),
    guideX: x.guide,
    guideY: y.guide,
  );
}

/// Straightens a turn that is nearly level, upright or diagonal.
double snapStudioAngle(double angle) {
  final nearest = (angle / 45).round() * 45.0;
  return (angle - nearest).abs() <= 4 ? nearest : angle;
}
