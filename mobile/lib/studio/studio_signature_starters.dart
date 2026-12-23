// The signature designs, in the manner of the Capture This website: its wide
// wordmark, quiet details, thin rules and plenty of space. One idea each.

import 'studio_document.dart';
import 'studio_fonts.dart';
import 'studio_smiley.dart';
import 'studio_starters.dart';

StudioText _wide(
        String text, double left, double top, double width, double height,
        {StudioAlign align = StudioAlign.left, bool white = false}) =>
    StudioText(text,
        box: StudioBox.fromEdges(left, top, width, height),
        font: StudioFont.wide,
        align: align,
        white: white);

StudioText _quiet(
        String text, double left, double top, double width, double height,
        {StudioAlign align = StudioAlign.left, bool white = false}) =>
    StudioText(text,
        box: StudioBox.fromEdges(left, top, width, height),
        bold: false,
        align: align,
        white: white);

StudioShape _rule(double top) => StudioShape(StudioShapeKind.line,
    box: StudioBox.fromEdges(studioMargin, top, 515, 3));

StudioSmiley _smiley(double left, double top, double width,
        {bool white = false}) =>
    StudioSmiley(
        box: StudioBox.fromEdges(left, top, width, width / studioSmileyAspect),
        white: white);

StudioGraphic _art(StudioGraphicKind kind, double left, double top,
        double width, double height) =>
    StudioGraphic(kind, box: StudioBox.fromEdges(left, top, width, height));

const _right = StudioAlign.right;

final List<StudioStarter> studioSignatureStarters = [
  StudioStarter('Cargo', [
    _wide('LUKE LANTER', 26, 16, 515, 72),
    _rule(98),
    _quiet('Iced oat latte', 26, 114, 300, 32),
    _quiet('No. 024', 26, 146, 300, 32),
    _art(StudioGraphicKind.barcode, 26, 198, 290, 42),
    _art(StudioGraphicKind.globe, 361, 120, 180, 120),
    _rule(258),
    _wide('CAPTURE THIS', 26, 275, 260, 42),
    _smiley(489, 272, 52),
  ]),
  StudioStarter('Masthead', [
    _smiley(26, 22, 48),
    _quiet('No. 024', 341, 28, 200, 32, align: _right),
    _rule(78),
    _wide('LUKE\nLANTER', 26, 92, 515, 178),
    _quiet('Iced oat latte', 26, 286, 290, 32),
    _wide('CAPTURE THIS', 331, 285, 210, 34, align: _right),
  ]),
  StudioStarter('Noir', [
    StudioShape(StudioShapeKind.rectangle,
        box: StudioBox.fromEdges(0, 0, studioLabelWidth, studioLabelHeight)),
    _smiley(26, 26, 86, white: true),
    _wide('CAPTURE THIS', 331, 24, 210, 34, align: _right, white: true),
    _wide('LUKE LANTER', 26, 212, 420, 60, white: true),
    _quiet('Iced oat latte', 26, 278, 420, 34, white: true),
  ]),
  StudioStarter('Big smile', [
    _art(StudioGraphicKind.badge, 261, 30, 280, 280),
    _wide('LUKE\nLANTER', 26, 24, 215, 80),
    _quiet('Iced oat latte', 26, 108, 215, 46),
    _wide('CAPTURE THIS', 26, 280, 215, 34),
  ]),
  StudioStarter('Ledger', [
    _rule(26),
    _quiet('For', 26, 58, 90, 32),
    _wide('LUKE LANTER', 136, 40, 405, 68),
    _rule(122),
    _quiet('Order', 26, 154, 90, 32),
    _quiet('Iced oat latte', 136, 146, 405, 48),
    _rule(218),
    _quiet('From', 26, 250, 90, 32),
    _wide('CAPTURE THIS', 136, 246, 300, 42),
    _smiley(487, 243, 54),
    _rule(311),
  ]),
  StudioStarter('Case tag', [
    _wide('CAMERA A', 26, 16, 515, 90),
    _quiet('Lenses and filters', 26, 116, 380, 36),
    _art(StudioGraphicKind.arrow, 501, 122, 40, 40),
    _rule(250),
    _wide('CAPTURE THIS', 26, 270, 260, 42),
    _smiley(489, 267, 52),
  ]),
];
