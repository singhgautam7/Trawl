import 'package:flutter/material.dart';

/// Monospace style for raw SMS text, sender ids, hashes and similar. Backed by
/// the JetBrains Mono weights bundled in pubspec `fonts:`, so the engine has
/// it from the first frame. Do not use GoogleFonts.jetBrainsMono: a runtime
/// font load parses on the UI thread and relayouts every route on arrival.
TextStyle monoFont({
  double? fontSize,
  FontWeight? fontWeight,
  Color? color,
  double? letterSpacing,
  double? height,
  TextDecoration? decoration,
  List<FontFeature>? fontFeatures,
}) {
  return TextStyle(
    fontFamily: 'JetBrainsMono',
    fontSize: fontSize,
    fontWeight: fontWeight,
    color: color,
    letterSpacing: letterSpacing,
    height: height,
    decoration: decoration,
    fontFeatures: fontFeatures,
  );
}

/// Instrument Serif italic, the About page's editorial accent (board 3.13).
/// Bundled in pubspec `fonts:` (never a runtime GoogleFonts load). The family
/// ships one weight, so [fontWeight] is accepted for call-site parity but not
/// applied (no faux bold); the style is always italic.
TextStyle serifFont({
  double? fontSize,
  FontWeight? fontWeight,
  FontStyle? fontStyle,
  Color? color,
  double? letterSpacing,
  double? height,
  TextDecoration? decoration,
  Color? decorationColor,
  TextDecorationStyle? decorationStyle,
}) {
  return TextStyle(
    fontFamily: 'InstrumentSerif',
    fontStyle: FontStyle.italic,
    fontSize: fontSize,
    color: color,
    letterSpacing: letterSpacing,
    height: height,
    decoration: decoration,
    decorationColor: decorationColor,
    decorationStyle: decorationStyle,
  );
}

/// Inter at [fontWeight], Trawl's only text family (Latin, English only at
/// launch). Inter is one bundled variable font (assets/fonts/InterVariable.ttf,
/// wght 400..700); the axis is set explicitly because the engine does not map
/// FontWeight to it on every platform.
///
/// Always call this from any text builder. Never set a font family directly
/// from a widget.
TextStyle localeFont({
  double? fontSize,
  FontWeight? fontWeight,
  Color? color,
  double? letterSpacing,
  double? height,
  TextDecoration? decoration,
  FontStyle? fontStyle,
  List<FontFeature>? fontFeatures,
}) {
  final weight = fontWeight ?? FontWeight.w400;
  return TextStyle(
    fontFamily: 'Inter',
    fontSize: fontSize,
    fontWeight: weight,
    fontVariations: [FontVariation('wght', weight.value.clamp(400, 700).toDouble())],
    color: color,
    letterSpacing: letterSpacing,
    height: height ?? 1.30,
    decoration: decoration,
    fontStyle: fontStyle,
    fontFeatures: fontFeatures,
  );
}

/// Trawl M3 type scale (tokens.md §3): 13 roles, 9 sizes, Inter (or the
/// locale's Noto family) via [localeFont]. Figures are tabular everywhere so
/// amounts line up.
///
TextTheme buildTrawlTextTheme(ColorScheme cs) {
  const tab = [FontFeature.tabularFigures()];
  TextStyle r(double size, double line, FontWeight w, double tracking,
          [Color? color]) =>
      localeFont(
        fontSize: size,
        fontWeight: w,
        letterSpacing: tracking,
        height: line / size,
        color: color ?? cs.onSurface,
        fontFeatures: tab,
      );
  return TextTheme(
    displayLarge: r(57, 64, FontWeight.w700, -0.25),
    displayMedium: r(45, 52, FontWeight.w700, 0),
    displaySmall: r(36, 44, FontWeight.w700, -0.5),
    headlineLarge: r(32, 40, FontWeight.w700, -0.5),
    headlineMedium: r(28, 36, FontWeight.w700, -0.25),
    headlineSmall: r(24, 32, FontWeight.w600, 0),
    titleLarge: r(22, 28, FontWeight.w600, -0.2),
    titleMedium: r(16, 24, FontWeight.w600, 0.1),
    titleSmall: r(14, 20, FontWeight.w600, 0.1),
    bodyLarge: r(16, 24, FontWeight.w400, 0),
    bodyMedium: r(14, 20, FontWeight.w400, 0),
    bodySmall: r(12, 16, FontWeight.w400, 0, cs.onSurfaceVariant),
    labelLarge: r(14, 20, FontWeight.w600, 0.1),
    labelMedium: r(12, 16, FontWeight.w600, 0.5),
    labelSmall: r(11, 16, FontWeight.w500, 0.5),
  );
}

/// Section header style: labelMedium, uppercase is applied by the caller,
/// 0.8 tracking, onSurfaceVariant (tokens.md §3).
TextStyle sectionHeaderStyle(BuildContext context) {
  final t = Theme.of(context);
  return t.textTheme.labelMedium!.copyWith(
    letterSpacing: 0.8,
    color: t.colorScheme.onSurfaceVariant,
  );
}
