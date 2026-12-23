// The yellow band across the top of a page, and the headlines that sit in it.

import 'package:flutter/material.dart';

import '../theme.dart';

/// A headline in the site's wide capitals.
///
/// These start out large, so they grow less than body text at the bigger
/// accessibility sizes. Unlimited, a wide word breaks in the middle on a phone.
class Headline extends StatelessWidget {
  const Headline(this.text, {super.key, this.style = CaptureType.pageTitle});

  final String text;
  final TextStyle style;

  @override
  Widget build(BuildContext context) => Semantics(
        // On its own, so VoiceOver doesn't run it into the line below.
        container: true,
        header: true,
        child: Text(text, style: style, textScaler: scalerOf(context)),
      );

  static TextScaler scalerOf(BuildContext context) =>
      MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.35);
}

/// Runs edge to edge, so put it outside the page's own padding.
class YellowBand extends StatelessWidget {
  const YellowBand({
    super.key,
    this.title,
    this.children = const [],
    this.padding = const EdgeInsets.fromLTRB(20, 20, 20, 22),
  });

  final String? title;
  final List<Widget> children;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: const BoxDecoration(
          color: CaptureColors.yellow,
          border: Border(bottom: BorderSide(color: CaptureColors.rule)),
        ),
        child: Padding(
          padding: padding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (title case final title?) Headline(title),
              if (title != null && children.isNotEmpty)
                const SizedBox(height: 10),
              ...children,
            ],
          ),
        ),
      );
}

/// The page's own side padding, one child at a time, so a [ListView] can hold
/// an edge-to-edge band and still build its rows lazily.
List<Widget> inset(List<Widget> children) => [
      for (final child in children)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: child,
        ),
    ];

/// The same padding around a handful of widgets that belong together.
class PageBody extends StatelessWidget {
  const PageBody({
    super.key,
    required this.children,
    this.padding = const EdgeInsets.fromLTRB(20, 22, 20, 0),
  });

  final List<Widget> children;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => Padding(
        padding: padding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      );
}
