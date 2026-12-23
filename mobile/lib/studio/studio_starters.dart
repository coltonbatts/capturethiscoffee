// Ready-made designs, developed from the September label explorations: the
// person's name leads, and Capture This signs off.

import 'studio_document.dart';
import 'studio_smiley.dart';

class StudioStarter {
  const StudioStarter(this.name, this.elements);

  final String name;
  final List<StudioElement> elements;
}

StudioText _text(
        String text, double left, double top, double width, double height,
        {StudioAlign align = StudioAlign.left,
        bool white = false,
        bool bold = true,
        double angle = 0}) =>
    StudioText(text,
        box: StudioBox.fromEdges(left, top, width, height, angle),
        align: align,
        white: white,
        bold: bold);

StudioShape _block(double left, double top, double width, double height,
        {bool white = false, bool rounded = false}) =>
    StudioShape(StudioShapeKind.rectangle,
        box: StudioBox.fromEdges(left, top, width, height),
        white: white,
        rounded: rounded);

StudioShape _line(double left, double top, double width) =>
    StudioShape(StudioShapeKind.line,
        box: StudioBox.fromEdges(left, top, width, 4));

StudioSmiley _smiley(double left, double top, double width,
        {bool white = false}) =>
    StudioSmiley(
        box: StudioBox.fromEdges(left, top, width, width / studioSmileyAspect),
        white: white);

final List<StudioStarter> studioStarters = [
  StudioStarter('Big name', [
    _text('LUKE\nLANTER', 26, 18, 420, 188),
    _line(26, 218, 515),
    _text('Iced oat latte', 26, 228, 370, 46),
    _text('CAPTURE THIS', 26, 288, 190, 30),
    _smiley(446, 234, 95),
  ]),
  StudioStarter('After hours', [
    _block(0, 0, studioLabelWidth, studioLabelHeight),
    _text('LUKE\nLANTER', 26, 56, 350, 178, white: true),
    _text('COFFEE ON SET', 26, 22, 240, 28, white: true),
    _smiley(418, 28, 118, white: true),
    _text('CAPTURE THIS', 402, 142, 150, 26,
        white: true, align: StudioAlign.center),
    _block(26, 252, 515, 62, white: true),
    _text('Iced oat latte', 44, 260, 479, 46),
  ]),
  StudioStarter('Soft', [
    _text('Luke\nLanter', 26, 64, 440, 186),
    _text('CAPTURE THIS', 26, 26, 190, 30),
    _smiley(478, 24, 64),
    _block(206, 260, 335, 58, rounded: true),
    _text('Iced oat latte', 228, 268, 291, 42,
        white: true, align: StudioAlign.center),
  ]),
  StudioStarter('Side stripe', [
    _block(0, 0, 24, studioLabelHeight),
    _text('LUKE\nLANTER', 46, 22, 390, 196),
    _line(46, 236, 400),
    _text('Iced oat latte', 46, 254, 400, 52),
    _smiley(462, 26, 82),
    _text('CAPTURE THIS', 403, 201, 200, 28,
        angle: 270, align: StudioAlign.center),
  ]),
  StudioStarter('Property tag', [
    StudioShape(StudioShapeKind.rectangle,
        box: StudioBox.fromEdges(14, 14, 539, 312),
        filled: false,
        rounded: true),
    _text('CAMERA A', 38, 88, 491, 104),
    _block(38, 36, 226, 42, rounded: true),
    _text('CAPTURE THIS', 54, 42, 194, 30,
        white: true, align: StudioAlign.center),
    _line(38, 204, 491),
    _text('Lenses and filters', 38, 216, 370, 46),
    _text('Please return to the truck', 38, 270, 370, 32, bold: false),
    _smiley(432, 222, 96),
  ]),
  StudioStarter('Stacked', [
    _text('PLEASE', 26, 18, 515, 88),
    _block(0, 112, studioLabelWidth, 112),
    _text('DON’T TOUCH', 26, 116, 515, 104, white: true),
    _text('We’re still using it', 26, 240, 390, 46),
    _text('CAPTURE THIS', 26, 292, 190, 28),
    _smiley(446, 236, 95),
  ]),
];
