// A saved label. Versioned so later app versions can add to it safely.

import 'dart:math' as math;
import 'dart:ui' show Offset;

import 'studio_fonts.dart';

class StudioFormatException implements Exception {
  const StudioFormatException({this.fromNewerApp = false});

  final bool fromNewerApp;
}

/// The label, in printer dots. One unit here is one dot on paper, so nothing is
/// ever rescaled between the editor and the printer.
const double studioLabelWidth = 567;
const double studioLabelHeight = 340;

/// Blank margin that items snap to, and that plain text keeps to.
const double studioMargin = 26;

/// Where something sits: its center, size, and clockwise turn in degrees.
class StudioBox {
  const StudioBox(this.x, this.y, this.width, this.height, [this.angle = 0]);

  StudioBox.fromEdges(double left, double top, double width, double height,
      [double angle = 0])
      : this(left + width / 2, top + height / 2, width, height, angle);

  /// The whole label inside its margins.
  static const full = StudioBox(
      studioLabelWidth / 2,
      studioLabelHeight / 2,
      studioLabelWidth - studioMargin * 2,
      studioLabelHeight - studioMargin * 2);

  final double x;
  final double y;
  final double width;
  final double height;
  final double angle;

  Offset get center => Offset(x, y);
  double get radians => angle * math.pi / 180;

  StudioBox copyWith(
          {double? x,
          double? y,
          double? width,
          double? height,
          double? angle}) =>
      StudioBox(x ?? this.x, y ?? this.y, width ?? this.width,
          height ?? this.height, angle ?? this.angle);

  /// A point on the label, measured from this box's center along its own sides.
  Offset toLocal(Offset point) => _turn(point - center, -radians);
  Offset toLabel(Offset local) => center + _turn(local, radians);

  static Offset _turn(Offset point, double by) => Offset(
      point.dx * math.cos(by) - point.dy * math.sin(by),
      point.dx * math.sin(by) + point.dy * math.cos(by));

  List<double> toJson() => [x, y, width, height, angle];

  static StudioBox fromJson(Object? json) {
    // Labels saved before items could move had one text filling the label.
    if (json == null) return full;
    if (json
        case [
          final num x,
          final num y,
          final num width,
          final num height,
          final num angle,
        ]
        when [x, y, width, height, angle].every((value) => value.isFinite) &&
            width > 0 &&
            height > 0) {
      return StudioBox(x.toDouble(), y.toDouble(), width.toDouble(),
          height.toDouble(), angle.toDouble());
    }
    throw const StudioFormatException();
  }
}

/// One thing on a label. Later items are drawn over earlier ones.
sealed class StudioElement {
  const StudioElement(this.box, this.white);

  final StudioBox box;

  /// White instead of black, for use on top of something black.
  final bool white;

  /// Its width and height always change together.
  bool get keepsShape => false;

  StudioElement withBox(StudioBox box);
  StudioElement withWhite(bool white);
  Map<String, Object?> _details();

  Map<String, Object?> toJson() => {
        ..._details(),
        'box': box.toJson(),
        if (white) 'white': true,
      };

  static StudioElement fromJson(Object? json) {
    if (json is! Map<String, Object?>) throw const StudioFormatException();
    final box = StudioBox.fromJson(json['box']);
    final white = json['white'] == true;
    return switch (json) {
      {'type': 'text', 'text': final String text} => StudioText(text,
          box: box,
          white: white,
          bold: json['bold'] != false,
          font: _named(StudioFont.values, json['font'], StudioFont.arial),
          align: _named(StudioAlign.values, json['align'], StudioAlign.center)),
      {'type': 'shape', 'kind': final String kind} =>
        StudioShape(_named(StudioShapeKind.values, kind),
            box: box,
            white: white,
            filled: json['filled'] != false,
            rounded: json['rounded'] == true,
            stroke: switch (json['stroke']) {
              null => StudioShape.strokes.first,
              final num value when value.isFinite && value > 0 =>
                value.toDouble(),
              _ => throw const StudioFormatException(),
            }),
      {'type': 'picture', 'picture': final String picture} =>
        StudioPicture(picture,
            box: box,
            white: white,
            look: _named(StudioPictureLook.values, json['look']),
            lightness: switch (json['lightness']) {
              null => 0,
              final num value when value.isFinite =>
                value.toDouble().clamp(-1, 1),
              _ => throw const StudioFormatException(),
            }),
      {'type': 'smiley'} => StudioSmiley(box: box, white: white),
      {'type': 'graphic', 'kind': final String kind} => StudioGraphic(
          _named(StudioGraphicKind.values, kind),
          box: box,
          white: white),
      _ => throw const StudioFormatException(),
    };
  }

  static T _named<T extends Enum>(List<T> values, Object? name, [T? missing]) {
    if (name == null && missing != null) return missing;
    return values.firstWhere((value) => value.name == name,
        orElse: () => throw const StudioFormatException());
  }
}

enum StudioAlign { left, center, right }

/// Text as large as its box allows.
class StudioText extends StudioElement {
  const StudioText(
    this.text, {
    StudioBox box = StudioBox.full,
    bool white = false,
    this.bold = true,
    this.font = StudioFont.arial,
    this.align = StudioAlign.center,
  }) : super(box, white);

  final String text;
  final bool bold;
  final StudioFont font;
  final StudioAlign align;

  StudioText copyWith(
          {String? text,
          StudioBox? box,
          bool? white,
          bool? bold,
          StudioFont? font,
          StudioAlign? align}) =>
      StudioText(text ?? this.text,
          box: box ?? this.box,
          white: white ?? this.white,
          bold: bold ?? this.bold,
          font: font ?? this.font,
          align: align ?? this.align);

  @override
  StudioText withBox(StudioBox box) => copyWith(box: box);
  @override
  StudioText withWhite(bool white) => copyWith(white: white);
  @override
  Map<String, Object?> _details() => {
        'type': 'text',
        'text': text,
        'bold': bold,
        'font': font.name,
        'align': align.name
      };
}

enum StudioShapeKind { rectangle, ellipse, line }

class StudioShape extends StudioElement {
  const StudioShape(
    this.kind, {
    required StudioBox box,
    bool white = false,
    this.filled = true,
    this.rounded = false,
    this.stroke = 4,
  }) : super(box, white);

  /// Thin, medium and thick, in dots.
  static const strokes = [4.0, 8.0, 16.0];

  final StudioShapeKind kind;
  final bool filled;
  final bool rounded;

  /// Outline thickness. A line's thickness is its height.
  final double stroke;

  StudioShape copyWith(
          {StudioBox? box,
          bool? white,
          bool? filled,
          bool? rounded,
          double? stroke}) =>
      StudioShape(kind,
          box: box ?? this.box,
          white: white ?? this.white,
          filled: filled ?? this.filled,
          rounded: rounded ?? this.rounded,
          stroke: stroke ?? this.stroke);

  @override
  StudioShape withBox(StudioBox box) => copyWith(box: box);
  @override
  StudioShape withWhite(bool white) => copyWith(white: white);
  @override
  Map<String, Object?> _details() => {
        'type': 'shape',
        'kind': kind.name,
        'filled': filled,
        'rounded': rounded,
        'stroke': stroke,
      };
}

/// The original Capture This smiley.
class StudioSmiley extends StudioElement {
  const StudioSmiley({required StudioBox box, bool white = false})
      : super(box, white);

  @override
  bool get keepsShape => true;
  @override
  StudioSmiley withBox(StudioBox box) => StudioSmiley(box: box, white: white);
  @override
  StudioSmiley withWhite(bool white) => StudioSmiley(box: box, white: white);
  @override
  Map<String, Object?> _details() => {'type': 'smiley'};
}

enum StudioGraphicKind {
  badge('Smiley badge'),
  globe('Globe'),
  arrow('Arrow'),
  barcode('Barcode');

  const StudioGraphicKind(this.label);

  final String label;
}

/// Ready-drawn artwork.
class StudioGraphic extends StudioElement {
  const StudioGraphic(this.kind, {required StudioBox box, bool white = false})
      : super(box, white);

  final StudioGraphicKind kind;

  @override
  bool get keepsShape =>
      kind == StudioGraphicKind.badge || kind == StudioGraphicKind.arrow;
  @override
  StudioGraphic withBox(StudioBox box) =>
      StudioGraphic(kind, box: box, white: white);
  @override
  StudioGraphic withWhite(bool white) =>
      StudioGraphic(kind, box: box, white: white);
  @override
  Map<String, Object?> _details() => {'type': 'graphic', 'kind': kind.name};
}

/// Two ways to print a gray picture on a printer that only has black.
enum StudioPictureLook {
  /// Crisp black and white, for logos and drawings.
  logo,

  /// Dots of black that read as gray, for photos.
  photo,
}

/// A picture or logo, saved beside the label.
class StudioPicture extends StudioElement {
  const StudioPicture(
    this.picture, {
    required StudioBox box,
    bool white = false,
    this.look = StudioPictureLook.photo,
    this.lightness = 0,
  }) : super(box, white);

  /// Which saved picture.
  final String picture;
  final StudioPictureLook look;

  /// -1 is darkest, 1 is lightest.
  final double lightness;

  /// For a picture, white means black and white swapped.
  StudioPicture copyWith(
          {StudioBox? box,
          bool? white,
          StudioPictureLook? look,
          double? lightness}) =>
      StudioPicture(picture,
          box: box ?? this.box,
          white: white ?? this.white,
          look: look ?? this.look,
          lightness: lightness ?? this.lightness);

  @override
  bool get keepsShape => true;
  @override
  StudioPicture withBox(StudioBox box) => copyWith(box: box);
  @override
  StudioPicture withWhite(bool white) => copyWith(white: white);
  @override
  Map<String, Object?> _details() => {
        'type': 'picture',
        'picture': picture,
        'look': look.name,
        'lightness': lightness,
      };
}

class StudioDocument {
  const StudioDocument({
    required this.id,
    required this.name,
    required this.createdAt,
    required this.updatedAt,
    required this.elements,
  });

  factory StudioDocument.text(String text) =>
      StudioDocument.create([StudioText(text)]);

  factory StudioDocument.create(List<StudioElement> elements) {
    final now = DateTime.now().toUtc();
    return StudioDocument(
      id: newStudioId(now),
      name: '',
      createdAt: now,
      updatedAt: now,
      elements: List.unmodifiable(elements),
    );
  }

  factory StudioDocument.fromJson(Object? json) {
    if (json case {'schema': final int version} when version > schema) {
      throw const StudioFormatException(fromNewerApp: true);
    }
    if (json
        case {
          'schema': schema,
          'id': final String id,
          'name': final String name,
          'createdAt': final String createdAt,
          'updatedAt': final String updatedAt,
          'elements': final List<Object?> elements,
        }) {
      final created = DateTime.tryParse(createdAt);
      final updated = DateTime.tryParse(updatedAt);
      if (created != null && updated != null) {
        return StudioDocument(
          id: id,
          name: name,
          createdAt: created,
          updatedAt: updated,
          elements: List.unmodifiable(elements.map(StudioElement.fromJson)),
        );
      }
    }
    throw const StudioFormatException();
  }

  static const schema = 1;

  final String id;

  /// Chosen by the person. Empty until they rename it.
  final String name;
  final DateTime createdAt;
  final DateTime updatedAt;
  final List<StudioElement> elements;

  String get text =>
      elements.whereType<StudioText>().map((item) => item.text).join('\n');

  /// Nothing on it that could print.
  bool get isEmpty =>
      elements.every((item) => item is StudioText && item.text.trim().isEmpty);

  /// What to call it on screen: the chosen name, else its first words.
  String get title {
    if (name.isNotEmpty) return name;
    return text.split('\n').map((line) => line.trim()).firstWhere(
          (line) => line.isNotEmpty,
          orElse: () => 'Untitled label',
        );
  }

  StudioDocument withElements(List<StudioElement> elements) => StudioDocument(
        id: id,
        name: name,
        createdAt: createdAt,
        updatedAt: DateTime.now().toUtc(),
        elements: List.unmodifiable(elements),
      );

  /// Renaming isn't editing, so the label keeps its place in the list.
  StudioDocument withName(String name) => StudioDocument(
        id: id,
        name: name.trim(),
        createdAt: createdAt,
        updatedAt: updatedAt,
        elements: elements,
      );

  StudioDocument copy() {
    final now = DateTime.now().toUtc();
    return StudioDocument(
      id: newStudioId(now),
      name: '$title copy',
      createdAt: now,
      updatedAt: now,
      elements: elements,
    );
  }

  Map<String, Object?> toJson() => {
        'schema': schema,
        'id': id,
        'name': name,
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
        'elements': [for (final element in elements) element.toJson()],
      };
}

final _random = math.Random.secure();

String newStudioId(DateTime now) =>
    '${now.microsecondsSinceEpoch.toRadixString(36)}'
    '-${_random.nextInt(1 << 32).toRadixString(36)}';
