// Capture This design tokens. The look follows capturethis.com: flat yellow,
// white and black, square corners, thin black rules, wide headlines in capitals
// and typewriter text.
//
// FONT POLICY
//
// - [kHeadlineFont]: headlines and main buttons. An interface-only copy of
//   Archivo Expanded, the free stand-in for the site's paid headline face.
// - [kMenuFont]: the top bar. Geist, in capitals.
// - [kTypewriterFont]: descriptions and captions. Built into iOS.
// - [kInterfaceFont]: controls, form fields and people's names.
//
// The first two draw lowercase letters as capitals, so write normal words.
//
// None of these may reach a label, and label fonts stay out of the interface.
// The label painters name their own family on every TextStyle, so nothing here
// can be inherited into one. If a change to this file moves a label golden, the
// change is wrong, not the golden.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Controls, form fields and people's names. Never use this on a label.
const String kInterfaceFont = 'Geist';

/// Monospace, for the activity log.
const String kInterfaceMonoFont = 'GeistMono';

const String kHeadlineFont = 'CaptureHeadline';
const String kMenuFont = 'CaptureMenu';
const String kTypewriterFont = 'Courier';

/// Geist is variable across `wght` 100-900, so the web's off-scale weights
/// survive the port instead of being rounded to the nearest static face.
///
/// [FontWeight] is set alongside every one of these as a fallback for the
/// case where the variable axis is unavailable; the two must agree or text
/// renders at one weight in tests and another on device.
List<FontVariation> _wght(double weight) => [FontVariation('wght', weight)];

/// Yellow, white and black, from capturethis.com. Red is only for trouble.
abstract final class CaptureColors {
  /// The page field.
  static const paper = Color(0xFFFFFFFF);

  /// Cards and inputs.
  static const surface = Color(0xFFFFFFFF);

  /// Recessed fills.
  static const surfaceMuted = Color(0xFFF2F2F2);

  static const ink = Color(0xFF000000);

  /// Secondary text.
  static const muted = Color(0xFF4A4A4A);

  /// Placeholders and finished rows. The lightest grey that still reads.
  static const faint = Color(0xFF737373);

  /// The site's yellow: the top bar, page headers and the field a label sits
  /// on. It's a background, not a sign that something can be pressed. The main
  /// action is black with yellow lettering, see [CaptureButtons.accent].
  static const yellow = Color(0xFFFFC700);

  static const danger = Color(0xFFA32929);

  /// The standard line: thin and black.
  static const rule = Color(0xFF000000);

  /// Between rows in a long list, and anywhere black would shout.
  static const ruleSoft = Color(0x40000000);

  static const disabledFill = Color(0xFFE6E6E6);
  static const disabledInk = Color(0xFF666666);

  static const errorSurface = Color(0xFFFBEDED);
  static const onErrorSurface = Color(0xFF7A1F1F);

  /// Status rail for a row that still needs someone. Words carry the state too.
  static const attention = yellow;

  /// Status rail for a finished day, or a label whose outcome is unknown.
  static const zinc400 = Color(0xFFA1A1AA);
}

/// Every corner is square, like the site. Named so a shape can still say what
/// it is.
abstract final class CaptureRadii {
  static const BorderRadius controlBorder = BorderRadius.zero;
  static const BorderRadius cardBorder = BorderRadius.zero;
  static const BorderRadius sheetBorder = BorderRadius.zero;
}

/// `--capture-ease`, the web's `cubic-bezier(0.22, 1, 0.36, 1)`.
abstract final class CaptureMotion {
  static const Curve ease = Cubic(0.22, 1, 0.36, 1);

  /// Overshoot, for the print-confirmation stamp.
  static const Curve spring = Cubic(0.34, 1.56, 0.64, 1);

  static const Duration fast = Duration(milliseconds: 180);
  static const Duration base = Duration(milliseconds: 300);
  static const Duration slow = Duration(milliseconds: 420);
}

/// Type scale.
///
/// `letterSpacing` is in logical pixels but the site specifies `em`, so every
/// headline value is -0.08 times its own size. Change a size and recompute it.
abstract final class CaptureType {
  /// The wordmark-sized headline.
  static const TextStyle hero = TextStyle(
    fontFamily: kHeadlineFont,
    fontSize: 39,
    fontWeight: FontWeight.w800,
    letterSpacing: -3.12, // -0.08em
    height: 1.0,
    color: CaptureColors.ink,
  );

  /// Page titles, on the yellow header.
  static const TextStyle pageTitle = TextStyle(
    fontFamily: kHeadlineFont,
    fontSize: 29,
    fontWeight: FontWeight.w800,
    letterSpacing: -2.32, // -0.08em
    height: 1.05,
    color: CaptureColors.ink,
  );

  /// Sections within a page.
  static const TextStyle sectionTitle = TextStyle(
    fontFamily: kHeadlineFont,
    fontSize: 24,
    fontWeight: FontWeight.w800,
    letterSpacing: -1.92, // -0.08em
    height: 1.05,
    color: CaptureColors.ink,
  );

  /// Dialogs, sheets and cards.
  static const TextStyle cardTitle = TextStyle(
    fontFamily: kHeadlineFont,
    fontSize: 18,
    fontWeight: FontWeight.w800,
    letterSpacing: -1.44, // -0.08em
    height: 1.15,
    color: CaptureColors.ink,
  );

  /// One destination in a menu.
  static const TextStyle rowTitle = TextStyle(
    fontFamily: kHeadlineFont,
    fontSize: 15.5,
    fontWeight: FontWeight.w800,
    letterSpacing: -1.24, // -0.08em
    height: 1.15,
    color: CaptureColors.ink,
  );

  /// The big counts. They animate, so the digits must all be one width or the
  /// words beside them twitch.
  static final TextStyle statNumber =
      pageTitle.copyWith(fontFeatures: const [FontFeature.tabularFigures()]);

  /// Main buttons.
  static const TextStyle action = TextStyle(
    fontFamily: kHeadlineFont,
    fontSize: 16,
    fontWeight: FontWeight.w800,
    letterSpacing: -0.8, // -0.05em
    height: 1.15,
  );

  /// The top bar.
  static const TextStyle menu = TextStyle(
    fontFamily: kMenuFont,
    fontSize: 14.5,
    fontWeight: FontWeight.w400,
    letterSpacing: 0.29, // 0.02em
    color: CaptureColors.ink,
  );

  static final TextTheme textTheme = TextTheme(
    headlineLarge: hero,
    headlineMedium: pageTitle,
    headlineSmall: sectionTitle,
    titleLarge: cardTitle,
    titleMedium: _geist(16, 600, -0.3),
    titleSmall: _geist(14, 600, -0.15),
    // Form fields use this one.
    bodyLarge: _geist(16, 400, 0).copyWith(height: 1.45),
    bodyMedium: _typewriter(14.5),
    bodySmall: _typewriter(13),
    labelLarge: _geist(15, 600, -0.1),
    labelMedium: _geist(13, 600, 0),
    labelSmall: _typewriter(12),
  );

  static TextStyle _geist(double size, double weight, double tracking) =>
      TextStyle(
        fontFamily: kInterfaceFont,
        fontSize: size,
        fontWeight: weight >= 600 ? FontWeight.w600 : FontWeight.w400,
        fontVariations: _wght(weight),
        letterSpacing: tracking,
        color: CaptureColors.ink,
      );

  static TextStyle _typewriter(double size) => TextStyle(
        fontFamily: kTypewriterFont,
        fontSize: size,
        fontWeight: FontWeight.w400,
        // Geist's weight must not follow this text if a style is merged.
        fontVariations: const [],
        letterSpacing: 0,
        height: 1.35,
        color: CaptureColors.ink,
      );

  /// A person's name in a list. Not capitals: names keep the case they were
  /// given.
  static final TextStyle rowName = TextStyle(
    fontFamily: kInterfaceFont,
    fontSize: 20,
    fontWeight: FontWeight.w600,
    fontVariations: _wght(600),
    letterSpacing: -0.7, // -0.035em
    height: 1.1,
    color: CaptureColors.ink,
  );

  /// Activity log.
  static final TextStyle mono = TextStyle(
    fontFamily: kInterfaceMonoFont,
    fontSize: 12,
    fontWeight: FontWeight.w400,
    fontVariations: _wght(400),
    height: 1.5,
    color: CaptureColors.muted,
  );

  /// Small bold headings, like SERVICES on the site.
  static final TextStyle eyebrow =
      _typewriter(13).copyWith(fontWeight: FontWeight.w700);
}

/// Button styles beyond the themed default.
abstract final class CaptureButtons {
  /// The action someone came to take: black with yellow lettering, once per
  /// screen, and only when it would work. A disabled one goes grey.
  static ButtonStyle get accent => FilledButton.styleFrom(
        minimumSize: const Size(44, 56),
        backgroundColor: CaptureColors.ink,
        foregroundColor: CaptureColors.yellow,
        disabledBackgroundColor: CaptureColors.disabledFill,
        disabledForegroundColor: CaptureColors.disabledInk,
        elevation: 0,
        textStyle: CaptureType.action,
        shape: const RoundedRectangleBorder(),
      );
}

ThemeData buildCaptureTheme() {
  const colorScheme = ColorScheme.light(
    primary: CaptureColors.ink,
    onPrimary: Colors.white,
    secondary: CaptureColors.yellow,
    onSecondary: CaptureColors.ink,
    surface: CaptureColors.paper,
    onSurface: CaptureColors.ink,
    surfaceContainerLowest: CaptureColors.surface,
    surfaceContainerHighest: CaptureColors.surfaceMuted,
    outline: CaptureColors.muted,
    outlineVariant: CaptureColors.ruleSoft,
    error: CaptureColors.danger,
    onError: Colors.white,
    errorContainer: CaptureColors.errorSurface,
    onErrorContainer: CaptureColors.onErrorSurface,
  );

  return ThemeData(
    useMaterial3: true,
    colorScheme: colorScheme,
    // Interface type. Catches anything that builds a TextStyle without going
    // through CaptureType — never the label renderer, which names its own.
    fontFamily: kInterfaceFont,
    scaffoldBackgroundColor: CaptureColors.paper,
    canvasColor: CaptureColors.paper,
    textTheme: CaptureType.textTheme,
    textSelectionTheme: const TextSelectionThemeData(
      selectionColor: CaptureColors.yellow,
      cursorColor: CaptureColors.ink,
      selectionHandleColor: CaptureColors.ink,
    ),
    dividerTheme: const DividerThemeData(
      color: CaptureColors.ruleSoft,
      thickness: 1,
      space: 1,
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: CaptureColors.yellow,
      foregroundColor: CaptureColors.ink,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      titleSpacing: 0,
      centerTitle: false,
      systemOverlayStyle: SystemUiOverlayStyle.dark,
      shape: Border(
        bottom: BorderSide(color: CaptureColors.rule, width: 1),
      ),
      titleTextStyle: CaptureType.menu,
      iconTheme: IconThemeData(color: CaptureColors.ink, size: 22),
    ),
    cardTheme: const CardThemeData(
      color: CaptureColors.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      margin: EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(
        side: BorderSide(color: CaptureColors.rule, width: 1),
        borderRadius: CaptureRadii.cardBorder,
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(44, 50),
        backgroundColor: CaptureColors.ink,
        foregroundColor: Colors.white,
        disabledBackgroundColor: CaptureColors.disabledFill,
        disabledForegroundColor: CaptureColors.disabledInk,
        elevation: 0,
        textStyle: CaptureType.textTheme.labelLarge,
        shape: const RoundedRectangleBorder(
          borderRadius: CaptureRadii.controlBorder,
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(44, 50),
        foregroundColor: CaptureColors.ink,
        disabledForegroundColor: CaptureColors.disabledInk,
        side: const BorderSide(color: CaptureColors.rule, width: 1),
        textStyle: CaptureType.textTheme.labelLarge,
        shape: const RoundedRectangleBorder(
          borderRadius: CaptureRadii.controlBorder,
        ),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: CaptureColors.ink,
        minimumSize: const Size(44, 44),
        textStyle: CaptureType.textTheme.labelLarge,
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        foregroundColor: CaptureColors.ink,
        minimumSize: const Size(44, 44),
      ),
    ),
    inputDecorationTheme: const InputDecorationTheme(
      filled: true,
      fillColor: CaptureColors.surface,
      hintStyle: TextStyle(color: CaptureColors.faint),
      // Always above the field, in typewriter, like the site's own headings.
      floatingLabelBehavior: FloatingLabelBehavior.always,
      helperMaxLines: 3,
      errorMaxLines: 3,
      floatingLabelStyle: TextStyle(
        fontFamily: kTypewriterFont,
        fontVariations: [],
        fontSize: 17, // Drawn at three quarters.
        fontWeight: FontWeight.w700,
        color: CaptureColors.ink,
      ),
      contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 16),
      border: OutlineInputBorder(
        borderSide: BorderSide(color: CaptureColors.rule, width: 1),
        borderRadius: CaptureRadii.controlBorder,
      ),
      enabledBorder: OutlineInputBorder(
        borderSide: BorderSide(color: CaptureColors.rule, width: 1),
        borderRadius: CaptureRadii.controlBorder,
      ),
      focusedBorder: OutlineInputBorder(
        borderSide: BorderSide(color: CaptureColors.ink, width: 2),
        borderRadius: CaptureRadii.controlBorder,
      ),
    ),
    chipTheme: ChipThemeData(
      color: WidgetStateProperty.resolveWith((states) =>
          states.contains(WidgetState.selected)
              ? CaptureColors.ink
              : CaptureColors.paper),
      side: const BorderSide(color: CaptureColors.rule),
      shape: const RoundedRectangleBorder(),
      showCheckmark: false,
      labelStyle: CaptureType.textTheme.labelMedium!.copyWith(
          color: WidgetStateColor.resolveWith((states) =>
              states.contains(WidgetState.selected)
                  ? Colors.white
                  : CaptureColors.ink)),
      iconTheme: const IconThemeData(color: CaptureColors.ink, size: 15),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 11),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: SegmentedButton.styleFrom(
        backgroundColor: CaptureColors.paper,
        foregroundColor: CaptureColors.ink,
        selectedBackgroundColor: CaptureColors.ink,
        selectedForegroundColor: Colors.white,
        side: const BorderSide(color: CaptureColors.rule),
        textStyle: CaptureType.textTheme.labelMedium,
        shape: const RoundedRectangleBorder(),
        minimumSize: const Size(44, 48),
      ),
    ),
    floatingActionButtonTheme: const FloatingActionButtonThemeData(
      backgroundColor: CaptureColors.ink,
      foregroundColor: CaptureColors.yellow,
      elevation: 0,
      focusElevation: 0,
      hoverElevation: 0,
      highlightElevation: 0,
      extendedTextStyle: CaptureType.action,
      shape: RoundedRectangleBorder(),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: CaptureColors.paper,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      labelTextStyle: WidgetStatePropertyAll(CaptureType.textTheme.labelLarge),
      shape: const RoundedRectangleBorder(
          side: BorderSide(color: CaptureColors.rule)),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: CaptureColors.ink,
      contentTextStyle:
          CaptureType.textTheme.bodyMedium!.copyWith(color: Colors.white),
      actionTextColor: CaptureColors.yellow,
    ),
    datePickerTheme: const DatePickerThemeData(
      backgroundColor: CaptureColors.paper,
      surfaceTintColor: Colors.transparent,
      headerBackgroundColor: CaptureColors.yellow,
      headerForegroundColor: CaptureColors.ink,
      shape:
          RoundedRectangleBorder(side: BorderSide(color: CaptureColors.rule)),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? Colors.white
            : CaptureColors.surface,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? CaptureColors.ink
            : CaptureColors.surfaceMuted,
      ),
      trackOutlineColor: const WidgetStatePropertyAll(CaptureColors.rule),
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: CaptureColors.ink,
      linearTrackColor: CaptureColors.disabledFill,
      circularTrackColor: Colors.transparent,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: CaptureColors.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: const RoundedRectangleBorder(
        side: BorderSide(color: CaptureColors.rule, width: 1),
        borderRadius: CaptureRadii.cardBorder,
      ),
      titleTextStyle: CaptureType.textTheme.titleLarge,
      contentTextStyle: CaptureType.textTheme.bodyMedium,
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: CaptureColors.paper,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      dragHandleColor: CaptureColors.ink,
      shape: RoundedRectangleBorder(borderRadius: CaptureRadii.sheetBorder),
    ),
    listTileTheme: ListTileThemeData(
      titleTextStyle: TextStyle(
        fontFamily: kInterfaceFont,
        fontSize: 15,
        fontWeight: FontWeight.w600,
        fontVariations: _wght(600),
        letterSpacing: -0.2,
        color: CaptureColors.ink,
      ),
      subtitleTextStyle: CaptureType.textTheme.bodySmall,
    ),
  );
}

/// Field labels sit on one line, so at the largest text sizes they stop growing
/// before the end of the question is cut off.
Widget captureFieldLabels(BuildContext context, Widget? child) {
  final theme = Theme.of(context);
  final fields = theme.inputDecorationTheme;
  final style = fields.floatingLabelStyle!;
  final scaler = MediaQuery.textScalerOf(context);
  final size = style.fontSize!;
  final fitted =
      size * scaler.clamp(maxScaleFactor: 1.6).scale(size) / scaler.scale(size);
  return Theme(
    data: theme.copyWith(
      inputDecorationTheme:
          fields.copyWith(floatingLabelStyle: style.copyWith(fontSize: fitted)),
    ),
    child: child!,
  );
}
