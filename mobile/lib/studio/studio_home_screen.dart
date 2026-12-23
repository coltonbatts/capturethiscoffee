// The front door: make a label, reopen one, or go to the coffee side.

import 'dart:async';

import 'package:flutter/material.dart';

import '../theme.dart';
import '../widgets/brand_mark.dart';
import '../widgets/yellow_band.dart';
import 'studio_document.dart';
import 'studio_editor_screen.dart';
import 'studio_library.dart';
import 'studio_pictures.dart';
import 'studio_print_controller.dart';
import 'studio_print_question.dart';
import 'studio_raster.dart';
import 'studio_signature_starters.dart';
import 'studio_smiley.dart';
import 'studio_starters.dart';

class StudioHomeScreen extends StatelessWidget {
  const StudioHomeScreen({
    super.key,
    required this.studio,
    required this.library,
    required this.onOpenCoffee,
    required this.coffeeNeedsCheck,
  });

  final StudioPrintController studio;
  final StudioLibrary library;
  final VoidCallback onOpenCoffee;
  final bool coffeeNeedsCheck;

  void _open(BuildContext context,
      {StudioDocument? label, StudioStarter? starter}) {
    studio.clearError();
    unawaited(Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => StudioEditorScreen(
          studio: studio,
          library: library,
          label: label,
          starter: starter?.elements),
    )));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          titleSpacing: 15,
          title: const Padding(
            padding: EdgeInsets.only(right: 5),
            child: BrandAppBarTitle(detail: 'Label maker', atEnd: true),
          ),
        ),
        bottomNavigationBar:
            _CoffeeEntry(onTap: onOpenCoffee, needsCheck: coffeeNeedsCheck),
        body: ListenableBuilder(
          listenable: Listenable.merge([studio, library]),
          builder: (context, _) => _body(context),
        ),
      );

  Widget _body(BuildContext context) {
    final labels = library.labels;
    final unreadable = library.unreadable.length;
    final columns = MediaQuery.textScalerOf(context).scale(14) > 20 ? 1 : 2;

    return CustomScrollView(
      slivers: [
        SliverList.list(children: [
          if (studio.needsAnswer)
            DecoratedBox(
              decoration: const BoxDecoration(
                  border:
                      Border(bottom: BorderSide(color: CaptureColors.rule))),
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: StudioPrintQuestion(onAnswer: studio.resolve),
              ),
            ),
          YellowBand(
            padding: const EdgeInsets.fromLTRB(20, 22, 20, 24),
            children: [
              // The app bar already says it out loud.
              const ExcludeSemantics(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: SizedBox(
                    width: 480,
                    child: FittedBox(
                      fit: BoxFit.fitWidth,
                      child: Text('Capture This',
                          softWrap: false, style: CaptureType.hero),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 18),
              FilledButton.icon(
                key: const Key('new-label'),
                style: CaptureButtons.accent,
                onPressed: () => _open(context),
                icon: const Icon(Icons.add),
                label: const Text('New label'),
              ),
            ],
          ),
        ]),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 26, 20, 0),
          sliver: SliverList.list(children: [
            const Headline('Start from', style: CaptureType.sectionTitle),
            const SizedBox(height: 14),
            _Starters(studioStarters,
                pictures: library.pictures,
                onOpen: (starter) => _open(context, starter: starter)),
            const SizedBox(height: 28),
            const Headline('Signature', style: CaptureType.sectionTitle),
            const SizedBox(height: 14),
            _Starters(studioSignatureStarters,
                pictures: library.pictures,
                onOpen: (starter) => _open(context, starter: starter)),
            const SizedBox(height: 28),
            const Headline('Your labels', style: CaptureType.sectionTitle),
            if (library.error case final error?) ...[
              const SizedBox(height: 8),
              Semantics(
                liveRegion: true,
                child: Text(error,
                    style: const TextStyle(color: CaptureColors.danger)),
              ),
            ],
            if (unreadable > 0) ...[
              const SizedBox(height: 8),
              Text(unreadable == 1
                  ? '1 label can’t be opened. It’s still on this phone.'
                  : '$unreadable labels can’t be opened. They’re still on this phone.'),
            ],
            if (library.loaded && labels.isEmpty) ...[
              const SizedBox(height: 8),
              const Text('Labels you make are saved here.'),
            ],
            const SizedBox(height: 14),
          ]),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          sliver: SliverList.builder(
            itemCount: (labels.length / columns).ceil(),
            itemBuilder: (context, row) => Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var column = 0; column < columns; column++) ...[
                    if (column > 0) const SizedBox(width: 14),
                    Expanded(
                      child: switch (row * columns + column) {
                        final index when index < labels.length => _LabelCard(
                            key: ValueKey(labels[index].id),
                            label: labels[index],
                            library: library,
                            onOpen: () => _open(context, label: labels[index]),
                          ),
                        _ => const SizedBox.shrink(),
                      },
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

enum _LabelAction { rename, duplicate, delete }

class _LabelCard extends StatelessWidget {
  const _LabelCard({
    super.key,
    required this.label,
    required this.library,
    required this.onOpen,
  });

  final StudioDocument label;
  final StudioLibrary library;
  final VoidCallback onOpen;

  Future<void> _act(BuildContext context, _LabelAction action) async {
    switch (action) {
      case _LabelAction.rename:
        final name = await showDialog<String>(
            context: context, builder: (_) => _RenameDialog(label.title));
        if (name != null && name.trim().isNotEmpty) {
          await library.rename(label.id, name);
        }
      case _LabelAction.duplicate:
        await library.duplicate(label.id);
      case _LabelAction.delete:
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text('Delete “${label.title}”?'),
            content: const Text('You can’t undo this.'),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: const Text('Keep it')),
              FilledButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: const Text('Delete')),
            ],
          ),
        );
        if (confirmed ?? false) await library.delete(label.id);
    }
  }

  @override
  Widget build(BuildContext context) => Material(
        type: MaterialType.transparency,
        child: InkWell(
          key: Key('label-${label.id}'),
          onTap: onOpen,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Framed(_Thumbnail(label.elements, library.pictures)),
              Row(
                children: [
                  Expanded(
                    child: Text(label.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall),
                  ),
                  PopupMenuButton<_LabelAction>(
                    key: Key('label-menu-${label.id}'),
                    tooltip: 'More for ${label.title}',
                    onSelected: (action) => unawaited(_act(context, action)),
                    itemBuilder: (_) => const [
                      PopupMenuItem(
                          value: _LabelAction.rename, child: Text('Rename')),
                      PopupMenuItem(
                          value: _LabelAction.duplicate,
                          child: Text('Duplicate')),
                      PopupMenuItem(
                          value: _LabelAction.delete, child: Text('Delete')),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),
      );
}

class _Starters extends StatefulWidget {
  const _Starters(this.starters,
      {required this.pictures, required this.onOpen});

  final List<StudioStarter> starters;
  final StudioPictures pictures;
  final ValueChanged<StudioStarter> onOpen;

  @override
  State<_Starters> createState() => _StartersState();
}

class _StartersState extends State<_Starters> {
  @override
  void initState() {
    super.initState();
    // Thumbnails draw without it until it arrives. A real failure is reported
    // when a label that uses it is opened.
    unawaited(loadStudioSmiley().catchError((Object _) {}));
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        clipBehavior: Clip.none,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final starter in widget.starters)
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: SizedBox(
                  width: 168,
                  child: Semantics(
                      button: true,
                      child: InkWell(
                        key: Key('starter-${starter.name}'),
                        onTap: () => widget.onOpen(starter),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _Framed(
                                _Thumbnail(starter.elements, widget.pictures)),
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 10),
                              child: Text(starter.name,
                                  textAlign: TextAlign.center,
                                  style: Theme.of(context).textTheme.bodySmall),
                            ),
                          ],
                        ),
                      )),
                ),
              ),
          ],
        ),
      );
}

/// A thin black line around a label picture, like the photos on the site.
class _Framed extends StatelessWidget {
  const _Framed(this.child);

  final Widget child;

  @override
  Widget build(BuildContext context) => DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: const BoxDecoration(
            border:
                Border.fromBorderSide(BorderSide(color: CaptureColors.rule))),
        child: child,
      );
}

class _Thumbnail extends StatefulWidget {
  const _Thumbnail(this.elements, this.pictures);

  final List<StudioElement> elements;
  final StudioPictures pictures;

  @override
  State<_Thumbnail> createState() => _ThumbnailState();
}

class _ThumbnailState extends State<_Thumbnail> {
  Set<String> _held = const {};

  @override
  void initState() {
    super.initState();
    _hold();
  }

  @override
  void didUpdateWidget(_Thumbnail old) {
    super.didUpdateWidget(old);
    if (old.elements != widget.elements) _hold();
  }

  void _hold() {
    final before = _held;
    _held = studioPictureIds(widget.elements);
    for (final id in _held) {
      unawaited(widget.pictures.hold(id));
    }
    before.forEach(widget.pictures.release);
  }

  @override
  void dispose() {
    _held.forEach(widget.pictures.release);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AspectRatio(
        aspectRatio: studioLabelWidth / studioLabelHeight,
        child: RepaintBoundary(
            child: CustomPaint(
                painter: StudioLabelPainter(widget.elements, widget.pictures))),
      );
}

class _RenameDialog extends StatefulWidget {
  const _RenameDialog(this.current);

  final String current;

  @override
  State<_RenameDialog> createState() => _RenameDialogState();
}

class _RenameDialogState extends State<_RenameDialog> {
  late final _name = TextEditingController(text: widget.current)
    ..selection =
        TextSelection(baseOffset: 0, extentOffset: widget.current.length);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Rename label'),
        content: TextField(
          key: const Key('rename-field'),
          controller: _name,
          autofocus: true,
          maxLength: 60,
          textCapitalization: TextCapitalization.sentences,
          onSubmitted: (value) => Navigator.pop(context, value),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(context, _name.text),
              child: const Text('Save')),
        ],
      );
}

class _CoffeeEntry extends StatelessWidget {
  const _CoffeeEntry({required this.onTap, required this.needsCheck});

  final VoidCallback onTap;
  final bool needsCheck;

  @override
  Widget build(BuildContext context) => Material(
        color: CaptureColors.ink,
        child: Semantics(
            button: true,
            child: InkWell(
              key: const Key('open-coffee'),
              onTap: onTap,
              child: SafeArea(
                top: false,
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Shoot day coffee',
                                textScaler: Headline.scalerOf(context),
                                style: CaptureType.cardTitle
                                    .copyWith(color: CaptureColors.yellow)),
                            if (needsCheck) ...[
                              const SizedBox(height: 4),
                              const Text('A coffee label needs a check',
                                  style: TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w700)),
                            ],
                          ],
                        ),
                      ),
                      const Icon(Icons.arrow_forward,
                          color: CaptureColors.yellow),
                    ],
                  ),
                ),
              ),
            )),
      );
}
