// Change anything on a label, see the real dots, print it. Saves as you go.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../theme.dart';
import '../widgets/yellow_band.dart';
import 'studio_canvas.dart';
import 'studio_document.dart';
import 'studio_editor_controller.dart';
import 'studio_fonts.dart';
import 'studio_library.dart';
import 'studio_pictures.dart';
import 'studio_print_controller.dart';
import 'studio_print_question.dart';
import 'studio_raster.dart';
import 'studio_smiley.dart';

/// Lets the person choose one picture. Null if they change their mind.
Future<Uint8List?> pickFromPhotos() async {
  final file = await ImagePicker()
      .pickImage(source: ImageSource.gallery, requestFullMetadata: false);
  return file?.readAsBytes();
}

class StudioEditorScreen extends StatefulWidget {
  const StudioEditorScreen({
    super.key,
    required this.studio,
    required this.library,
    this.label,
    this.starter,
    this.pickPicture = pickFromPhotos,
  });

  final StudioPrintController studio;
  final StudioLibrary library;

  /// A saved label. Null starts a new one, which is saved once it's changed.
  final StudioDocument? label;

  /// What a new label starts with. Null is a single empty text.
  final List<StudioElement>? starter;

  final Future<Uint8List?> Function() pickPicture;

  @override
  State<StudioEditorScreen> createState() => _StudioEditorScreenState();
}

class _StudioEditorScreenState extends State<StudioEditorScreen>
    with WidgetsBindingObserver {
  static const _typing = 'typing';

  late final StudioEditorController _editor = _startEditor();
  final _text = TextEditingController();
  final _textFocus = FocusNode();
  final _panel = ScrollController();
  late StudioDocument? _label = widget.label;
  late List<StudioElement> _seen;
  Timer? _saveSoon;
  bool _unsaved = false;
  bool _dragging = false;
  bool _adding = false;
  String? _pictureError;
  Object _slide = Object();

  /// Every picture used since opening, so undo can bring one straight back.
  final _held = <String, Future<void>>{};
  late bool _asked = widget.studio.needsAnswer;
  int _generation = 0;
  StudioRender? _render;
  Uint8List? _preview;
  String? _renderError;

  StudioEditorController _startEditor() {
    final elements =
        widget.label?.elements ?? widget.starter ?? const [StudioText('')];
    // The first text is the one people change, so its field is ready to use.
    final first = elements.indexWhere((item) => item is StudioText);
    return StudioEditorController(elements, selected: first < 0 ? null : first);
  }

  @override
  void initState() {
    super.initState();
    _seen = _editor.elements;
    WidgetsBinding.instance.addObserver(this);
    _editor.addListener(_changed);
    widget.studio.addListener(_studioChanged);
    _syncField();
    unawaited(_draw());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) unawaited(_save());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.studio.removeListener(_studioChanged);
    unawaited(_save());
    _held.keys.forEach(widget.library.pictures.release);
    _editor.dispose();
    _text.dispose();
    _textFocus.dispose();
    _panel.dispose();
    super.dispose();
  }

  /// A new question sits at the top, so bring it into view.
  void _studioChanged() {
    final asking = widget.studio.needsAnswer || widget.studio.error != null;
    if (asking && !_asked && _panel.hasClients) _panel.jumpTo(0);
    _asked = asking;
  }

  void _changed() {
    _syncField();
    if (identical(_seen, _editor.elements)) {
      setState(() {});
      return;
    }
    final keepPreview = _onlyLightnessChanged(_seen, _editor.elements);
    _seen = _editor.elements;
    _unsaved = true;
    _pictureError = null;
    _saveSoon?.cancel();
    _saveSoon =
        Timer(const Duration(milliseconds: 500), () => unawaited(_save()));
    unawaited(_draw(keepPreview: keepPreview));
  }

  /// Then the last dots stay up until the next, so the slider doesn't flicker.
  static bool _onlyLightnessChanged(
      List<StudioElement> before, List<StudioElement> after) {
    if (before.length != after.length) return false;
    for (final (i, item) in after.indexed) {
      final was = before[i];
      if (identical(was, item)) continue;
      if (was is! StudioPicture ||
          item is! StudioPicture ||
          was.lightness == item.lightness) {
        return false;
      }
    }
    return true;
  }

  void _syncField() {
    final selected = _editor.selected;
    if (selected is StudioText && selected.text != _text.text) {
      _text.text = selected.text;
    }
  }

  Future<void> _save() async {
    _saveSoon?.cancel();
    if (!_unsaved) return;
    final elements = _editor.elements;
    final current = _label;
    if (current == null && StudioDocument.create(elements).isEmpty) return;
    _unsaved = false;
    final label = _label =
        current?.withElements(elements) ?? StudioDocument.create(elements);
    if (!await widget.library.save(label)) _unsaved = true;
  }

  Future<void> _draw({bool keepPreview = false}) async {
    final generation = ++_generation;
    // Until the new drawing lands there is nothing safe to print: the old one
    // no longer matches the label.
    setState(() {
      _render = null;
      if (!keepPreview) _preview = null;
      _renderError = null;
    });
    if (_dragging) return;
    try {
      final elements = _editor.elements;
      final pictures = widget.library.pictures;
      final needed = [
        for (final id in studioPictureIds(elements))
          _held.putIfAbsent(id, () => pictures.hold(id)),
      ];
      if (needed.isNotEmpty) await Future.wait(needed);
      if (!mounted || generation != _generation) return;
      final render = await renderStudioLabel(elements, pictures);
      if (!mounted || generation != _generation) return;
      final preview = render.raster.toPng();
      setState(() {
        _render = render;
        _preview = preview;
      });
    } catch (_) {
      if (!mounted || generation != _generation) return;
      setState(() => _renderError = 'This label could not be drawn.');
    }
  }

  void _setDragging(bool dragging) {
    _dragging = dragging;
    if (!dragging) unawaited(_draw());
  }

  /// Replacing the sample words is the usual reason to tap, so select them.
  void _editText() {
    _textFocus.requestFocus();
    _text.selection =
        TextSelection(baseOffset: 0, extentOffset: _text.text.length);
  }

  Future<void> _addPicture() async {
    FocusScope.of(context).unfocus();
    setState(() {
      _adding = true;
      _pictureError = null;
    });
    String? error;
    try {
      final file = await widget.pickPicture();
      if (file == null) return;
      final picture = await importStudioPicture(file);
      final id = await widget.library.addPicture(picture);
      // When it couldn't be saved, the library says why.
      if (id == null || !mounted) return;
      final scale = math.min(300 / picture.width, 240 / picture.height);
      _editor.add(StudioPicture(id,
          look: picture.look,
          box: StudioBox(studioLabelWidth / 2, studioLabelHeight / 2,
              picture.width * scale, picture.height * scale)));
    } on PlatformException {
      error = 'Your photos couldn’t be opened. Try again.';
    } catch (_) {
      error = 'That picture couldn’t be used. Try a different one.';
    } finally {
      if (mounted) {
        setState(() {
          _adding = false;
          _pictureError = error;
        });
        if (error != null && _panel.hasClients) _panel.jumpTo(0);
      }
    }
  }

  void _add(StudioElement element) {
    _editor.add(element);
    if (element is StudioText) _editText();
  }

  void _print(StudioRaster raster) {
    FocusScope.of(context).unfocus();
    unawaited(_save());
    unawaited(widget.studio.connectAndPrint(raster));
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([widget.studio, widget.library]),
        builder: (context, _) => _build(context),
      );

  Widget _build(BuildContext context) {
    final studio = widget.studio;
    final render = _render;
    final canPrint = render != null &&
        render.problem == null &&
        !render.raster.isBlank &&
        studio.ready &&
        !studio.busy &&
        !studio.needsAnswer;
    final message = _pictureError ??
        render?.problem?.message ??
        _renderError ??
        studio.error ??
        widget.library.error;
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.label?.title ?? 'New label'),
        actions: [
          IconButton(
            key: const Key('undo'),
            tooltip: 'Undo',
            onPressed: _editor.canUndo ? _editor.undo : null,
            icon: const Icon(Icons.undo),
          ),
          IconButton(
            key: const Key('redo'),
            tooltip: 'Redo',
            onPressed: _editor.canRedo ? _editor.redo : null,
            icon: const Icon(Icons.redo),
          ),
        ],
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, space) {
            // Leave room for the text field, whatever the phone or keyboard.
            final height = math.min(StudioCanvas.heightFor(space.maxWidth),
                math.max(120.0, space.maxHeight * .5));
            return Column(
              children: [
                Container(
                  height: height,
                  width: double.infinity,
                  alignment: Alignment.center,
                  color: CaptureColors.yellow,
                  child: SizedBox(
                    width:
                        math.min(space.maxWidth, StudioCanvas.widthFor(height)),
                    child: StudioCanvas(
                      editor: _editor,
                      pictures: widget.library.pictures,
                      preview: _preview,
                      onDragging: _setDragging,
                      onEditText: _editText,
                    ),
                  ),
                ),
                const Divider(color: CaptureColors.rule),
                Expanded(
                  child: ListView(
                    controller: _panel,
                    padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
                    children: [
                      if (message != null)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: Semantics(
                            liveRegion: true,
                            child: Text(message,
                                style: const TextStyle(
                                    color: CaptureColors.danger)),
                          ),
                        ),
                      if (studio.needsAnswer) ...[
                        StudioPrintQuestion(onAnswer: studio.resolve),
                        const SizedBox(height: 20),
                      ],
                      ..._selectedControls(),
                      _addControls(),
                      const SizedBox(height: 22),
                      _graphicControls(),
                    ],
                  ),
                ),
                if (keyboard)
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      key: const Key('done-typing'),
                      onPressed: () => FocusScope.of(context).unfocus(),
                      child: const Text('Done'),
                    ),
                  )
                else ...[
                  const Divider(color: CaptureColors.rule),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
                    child: SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        key: const Key('print-label'),
                        style: CaptureButtons.accent,
                        onPressed:
                            canPrint ? () => _print(render.raster) : null,
                        child: Text(studio.printer.isPrinting
                            ? 'Printing…'
                            : studio.busy
                                ? 'Connecting…'
                                : 'Print'),
                      ),
                    ),
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }

  List<Widget> _selectedControls() {
    final selected = _editor.selected;
    if (selected == null) {
      return const [
        Text('Tap anything on the label to change it.'),
        SizedBox(height: 16),
      ];
    }
    final index = _editor.selectedIndex!;
    return [
      if (selected is StudioText) ...[
        TextField(
          key: const Key('label-text'),
          controller: _text,
          focusNode: _textFocus,
          minLines: 1,
          maxLines: 3,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(labelText: 'What should it say?'),
          onChanged: (value) {
            if (_editor.selected case final StudioText current) {
              _editor.updateSelected(current.copyWith(text: value),
                  merge: _typing);
            }
          },
        ),
        const SizedBox(height: 12),
      ],
      Wrap(spacing: 8, runSpacing: 4, children: [
        ..._styleControls(selected),
        _Choice(
            selected is StudioPicture ? 'Swap black and white' : 'White',
            selected.white,
            (value) => _editor.updateSelected(selected.withWhite(value))),
      ]),
      if (selected is StudioPicture) _lightness(selected),
      const SizedBox(height: 4),
      Wrap(children: [
        _action('Center', Icons.filter_center_focus, () {
          _editor.updateSelected(selected.withBox(selected.box
              .copyWith(x: studioLabelWidth / 2, y: studioLabelHeight / 2)));
        }),
        _action('Duplicate', Icons.copy_outlined, _editor.duplicate),
        _action(
            'Bring forward',
            Icons.flip_to_front,
            index < _editor.elements.length - 1
                ? () => _editor.reorder(1)
                : null),
        _action('Send back', Icons.flip_to_back,
            index > 0 ? () => _editor.reorder(-1) : null),
        _action('Delete', Icons.delete_outline, _editor.delete),
      ]),
      const Divider(height: 32, color: CaptureColors.rule),
    ];
  }

  List<Widget> _styleControls(StudioElement selected) {
    switch (selected) {
      case StudioText():
        return [
          for (final font in StudioFont.values)
            _Choice(font.label, selected.font == font,
                (_) => _editor.updateSelected(selected.copyWith(font: font)),
                font: font),
          if (selected.font.hasRegular)
            _Choice(
                'Bold',
                selected.bold,
                (value) =>
                    _editor.updateSelected(selected.copyWith(bold: value))),
          for (final (align, name) in const [
            (StudioAlign.left, 'Left'),
            (StudioAlign.center, 'Middle'),
            (StudioAlign.right, 'Right'),
          ])
            _Choice(name, selected.align == align,
                (_) => _editor.updateSelected(selected.copyWith(align: align))),
        ];
      case StudioShape():
        final isLine = selected.kind == StudioShapeKind.line;
        final thickness = isLine ? selected.box.height : selected.stroke;
        return [
          if (!isLine)
            _Choice(
                'Filled',
                selected.filled,
                (value) =>
                    _editor.updateSelected(selected.copyWith(filled: value))),
          if (selected.kind == StudioShapeKind.rectangle)
            _Choice(
                'Rounded',
                selected.rounded,
                (value) =>
                    _editor.updateSelected(selected.copyWith(rounded: value))),
          if (isLine || !selected.filled)
            for (final (at, name) in const ['Thin', 'Medium', 'Thick'].indexed)
              _Choice(name, thickness == StudioShape.strokes[at], (_) {
                final stroke = StudioShape.strokes[at];
                _editor.updateSelected(isLine
                    ? selected.withBox(selected.box.copyWith(height: stroke))
                    : selected.copyWith(stroke: stroke));
              }),
        ];
      case StudioPicture():
        return [
          for (final (look, name) in const [
            (StudioPictureLook.logo, 'Logo'),
            (StudioPictureLook.photo, 'Photo'),
          ])
            _Choice(name, selected.look == look,
                (_) => _editor.updateSelected(selected.copyWith(look: look))),
        ];
      case StudioSmiley() || StudioGraphic():
        return const [];
    }
  }

  Widget _lightness(StudioPicture picture) => Row(children: [
        const ExcludeSemantics(child: Text('Darker')),
        Expanded(
          child: Slider(
            key: const Key('lightness'),
            min: -1,
            value: picture.lightness,
            semanticFormatterCallback: (value) =>
                'Lightness ${(value * 100).round()}',
            onChangeStart: (_) => _slide = Object(),
            onChanged: (value) => _editor.updateSelected(
                picture.copyWith(lightness: value.abs() < .04 ? 0 : value),
                merge: _slide),
          ),
        ),
        const ExcludeSemantics(child: Text('Lighter')),
      ]);

  Widget _action(String name, IconData icon, VoidCallback? onPressed) =>
      IconButton(tooltip: name, onPressed: onPressed, icon: Icon(icon));

  Widget _group(String name, List<Widget> buttons) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Headline(name, style: CaptureType.rowTitle),
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 8, children: buttons),
        ],
      );

  Widget _addControls() {
    const x = studioLabelWidth / 2, y = studioLabelHeight / 2;
    return _group(
      'Add',
      [
        OutlinedButton.icon(
          key: const Key('add-picture'),
          onPressed: _adding ? null : () => unawaited(_addPicture()),
          icon: const Icon(Icons.image_outlined, size: 18),
          label: Text(_adding ? 'Adding…' : 'Picture'),
        ),
        for (final (name, icon, element) in [
          (
            'Text',
            Icons.title,
            const StudioText('Text', box: StudioBox(x, y, 260, 80))
          ),
          (
            'Smiley',
            Icons.sentiment_satisfied_alt,
            StudioSmiley(box: StudioBox(x, y, 120, 120 / studioSmileyAspect))
          ),
          (
            'Line',
            Icons.horizontal_rule,
            const StudioShape(StudioShapeKind.line,
                box: StudioBox(x, y, 400, 4))
          ),
          (
            'Box',
            Icons.crop_square,
            const StudioShape(StudioShapeKind.rectangle,
                box: StudioBox(x, y, 220, 120), filled: false)
          ),
          (
            'Circle',
            Icons.circle_outlined,
            const StudioShape(StudioShapeKind.ellipse,
                box: StudioBox(x, y, 140, 140), filled: false)
          ),
        ])
          OutlinedButton.icon(
            key: Key('add-${name.toLowerCase()}'),
            onPressed: () => _add(element),
            icon: Icon(icon, size: 18),
            label: Text(name),
          ),
      ],
    );
  }

  /// Capture This artwork, ready to drop on any label.
  Widget _graphicControls() {
    const x = studioLabelWidth / 2, y = studioLabelHeight / 2;
    return _group(
      'Graphics',
      [
        OutlinedButton.icon(
          key: const Key('add-wordmark'),
          onPressed: () => _editor.add(const StudioText('CAPTURE THIS',
              font: StudioFont.wide, box: StudioBox(x, y, 360, 48))),
          icon: const Icon(Icons.branding_watermark_outlined, size: 18),
          label: const Text('Capture This'),
        ),
        for (final (kind, icon, width, height) in const [
          (StudioGraphicKind.badge, Icons.emoji_emotions, 110.0, 110.0),
          (StudioGraphicKind.globe, Icons.language, 196.0, 116.0),
          (StudioGraphicKind.arrow, Icons.north_east, 48.0, 48.0),
          (StudioGraphicKind.barcode, Icons.view_week, 280.0, 56.0),
        ])
          _graphicButton(kind, icon,
              StudioGraphic(kind, box: StudioBox(x, y, width, height))),
      ],
    );
  }

  Widget _graphicButton(
          StudioGraphicKind kind, IconData icon, StudioGraphic graphic) =>
      OutlinedButton.icon(
        key: Key('add-${kind.name}'),
        onPressed: () => _editor.add(graphic),
        icon: Icon(icon, size: 18),
        label: Text(kind.label),
      );
}

class _Choice extends StatelessWidget {
  const _Choice(this.name, this.on, this.onChanged, {this.font});

  final String name;
  final bool on;
  final ValueChanged<bool> onChanged;

  /// Shows the name in the typeface it stands for.
  final StudioFont? font;

  @override
  Widget build(BuildContext context) => FilterChip(
      label: Text(name,
          style: font == null
              ? null
              : TextStyle(
                  fontFamily: font!.family,
                  fontVariations: const [],
                  fontWeight:
                      font!.hasRegular ? FontWeight.w700 : FontWeight.w400)),
      selected: on,
      showCheckmark: false,
      onSelected: onChanged);
}
