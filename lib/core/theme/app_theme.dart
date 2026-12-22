import 'package:flutter/material.dart';

import '../motion/motion_level.dart';
import '../motion/spring_curve.dart';
import '../utils/locale_font.dart';
import 'theme_families.dart';
import 'trawl_tokens.dart';

export 'trawl_tokens.dart';
export 'theme_families.dart' show ThemeVariant;
export 'theme_families.dart' show themeFamilyName, themeFamilyBlurb;

/// Trawl M3 spacing (specs/design/trawl-m3-round-1-design-system tokens.md §1).
/// 4/8 scale plus the layout metrics that are defined once.
abstract final class TrawlSpace {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
  static const double xxl = 32;
  static const double xxxl = 48;

  /// Horizontal edge of every screen (Perch Space.screen).
  static const double screenMargin = 20;

  /// Between sections (Perch Space.section).
  static const double sectionGap = 28;

  /// Section header to its content.
  static const double sectionHeaderGap = 8;

  /// Between stacked cards / tiles.
  static const double cardGap = 12;
  static const double cardPadding = 16;

  /// The one hero card per screen.
  static const double cardPaddingHero = 20;

  static const double listItem1 = 56;
  static const double listItem2 = 72;
  static const double listItem3 = 88;
  static const double listRowPadH = 16;
  static const double listRowPadV = 8;
  static const double tapTarget = 48;

  /// Bottom padding of every scroll view that sits under the floating nav.
  static const double navClearance = 108;
}

/// Trawl M3 shape scale (tokens.md §2). Rounded, never squircle.
abstract final class TrawlShape {
  static const double none = 0;

  /// Bar tops.
  static const double extraSmall = 4;

  /// Chips, tooltips, heatmap cells, inline badges.
  static const double small = 8;

  /// Category tiles, menu rows, inner tiles in cards.
  static const double medium = 12;

  /// Text fields, snackbar, nested containers.
  static const double large = 16;

  /// Cards, grouped lists, menus.
  static const double largeIncreased = 20;

  /// Sheets (top), dialogs.
  static const double extraLarge = 28;

  /// Buttons, icon buttons, nav pill, FAB, segmented, progress, badges.
  static const double full = 999;

  static const BorderRadius smallR = BorderRadius.all(Radius.circular(small));
  static const BorderRadius mediumR = BorderRadius.all(Radius.circular(medium));
  static const BorderRadius largeR = BorderRadius.all(Radius.circular(large));
  static const BorderRadius cardR =
      BorderRadius.all(Radius.circular(largeIncreased));
  static const BorderRadius sheetR =
      BorderRadius.vertical(top: Radius.circular(extraLarge));
  static const BorderRadius fullR = BorderRadius.all(Radius.circular(full));
}

/// Motion tokens (tokens.md §8, from Perch `Motion`). Only new components use
/// these; existing animations keep their own timings.
/// Elevation tokens. Trawl's depth is tonal (surface containers + borders);
/// the one exception is `shadow.float` (v7.0.0-c handoff, "New tokens"): a
/// surface that floats over content of the same colour (the floating header
/// pill and its docked islands, the reorder lift layer). Painted as a layer
/// whose opacity follows the morph, never animated as a shadow.
abstract final class TrawlElevation {
  /// shadow.float: light 0 1 2 / 8 % + 0 4 12 / 10 %; dark 0 1 2 / 40 % +
  /// 0 4 16 / 50 %.
  static List<BoxShadow> float(ColorScheme cs) {
    final dark = cs.brightness == Brightness.dark;
    return [
      BoxShadow(
        color: cs.shadow.withValues(alpha: dark ? 0.40 : 0.08),
        offset: const Offset(0, 1),
        blurRadius: 2,
      ),
      BoxShadow(
        color: cs.shadow.withValues(alpha: dark ? 0.50 : 0.10),
        offset: const Offset(0, 4),
        blurRadius: dark ? 16 : 12,
      ),
    ];
  }
}

abstract final class TrawlMotion {
  // ---- Effects (opacity, colour: never springs). v7.0.0 motion.md. ----
  static const Duration instant = Duration(milliseconds: 90);
  static const Duration fast = Duration(milliseconds: 150);
  static const Duration navIndicator = Duration(milliseconds: 220);
  static const Duration navHide = Duration(milliseconds: 160);

  /// A tab tap slides the whole page over (ease in and out).
  static const Duration tabSlide = Duration(milliseconds: 300);
  static const Duration reducedFade = Duration(milliseconds: 90);
  static const Duration fxInstant = instant;
  static const Duration fxFast = fast;
  static const Duration fxDefault = Duration(milliseconds: 200);

  /// Every opacity and colour change.
  static const Curve curveEffects = Cubic(0.33, 1, 0.68, 1);

  /// Anything the finger caused.
  static const Curve spring = Curves.easeOutBack;

  /// Anything the system caused.
  static const Curve decelerate = curveEffects;

  // ---- Springs (mass 1). Interruptible: retarget with [SpringTo]. ----
  /// Small things: press, chips, radios, switch thumb, chevrons, menus.
  static final SpringDescription springFast =
      SpringDescription.withDampingRatio(mass: 1, stiffness: 800, ratio: 0.6);

  /// Medium things: enter, expand, list insert, dialogs, release of cards.
  static final SpringDescription springDefault =
      SpringDescription.withDampingRatio(mass: 1, stiffness: 380, ratio: 0.8);

  /// Large surfaces: sheets opening, container transform.
  static final SpringDescription springSlow =
      SpringDescription.withDampingRatio(mass: 1, stiffness: 200, ratio: 0.8);

  /// Reflow with no visible bounce: heights, widths, closing.
  static final SpringDescription springStandard =
      SpringDescription.withDampingRatio(mass: 1, stiffness: 700, ratio: 0.9);

  /// Every spatial motion at the Subtle level (critically damped).
  static final SpringDescription springSubtle =
      SpringDescription.withDampingRatio(mass: 1, stiffness: 600, ratio: 1.0);

  /// Cached spring curves for implicit animations (use `.settle` as duration,
  /// `.clamped` for sizes).
  static final SpringCurve fastCurve = SpringCurve(springFast);
  static final SpringCurve defaultCurve = SpringCurve(springDefault);
  static final SpringCurve slowCurve = SpringCurve(springSlow);
  static final SpringCurve standardCurve = SpringCurve(springStandard);
  static final SpringCurve subtleCurve = SpringCurve(springSubtle);

  /// [expressive] at Expressive, [springSubtle] at Subtle. (Off: callers skip.)
  static SpringDescription spatial(MotionLevel l, SpringDescription expressive) =>
      l == MotionLevel.subtle ? springSubtle : expressive;

  /// Curve counterpart of [spatial].
  static SpringCurve spatialCurve(MotionLevel l, SpringCurve expressive) =>
      l == MotionLevel.subtle ? subtleCurve : expressive;

  /// How long a finished row shows its check before it leaves (HANDOFF section 9).
  static const Duration finishHold = Duration(milliseconds: 600);

  // ---- Stagger ----
  static const Duration staggerStep = Duration(milliseconds: 30);
  static const int staggerLimit = 6;

  /// Delay of item [index]: 30 ms steps, items past the 6th share the 6th's.
  static Duration staggerDelay(int index) =>
      staggerStep * (index < 0 ? 0 : (index < staggerLimit ? index : staggerLimit - 1));

  // ---- Caps ----
  static const Duration reflow = Duration(milliseconds: 230);
  static const Duration containerTransform = Duration(milliseconds: 240);
  static const Duration sheet = Duration(milliseconds: 260);
  static const Duration snackEnter = Duration(milliseconds: 180);
  static const Duration snackExit = Duration(milliseconds: 140);
  static const Duration digitRoll = Duration(milliseconds: 300);

  /// Theme change ripple (decision 15, slowed after device review): a timed
  /// reveal on an even ease-in-out so the circle visibly sweeps across the
  /// screen (a spring or the emphasized curve covered most of it in ~100 ms
  /// and read as a flash). Subtle is shorter.
  static const Duration themeReveal = Duration(milliseconds: 800);
  static const Duration themeRevealSubtle = Duration(milliseconds: 500);
  static const Curve themeRevealCurve = Curves.easeInOutSine;
  static const Curve themeRevealSubtleCurve = Curves.easeInOutSine;

  // ---- Press amounts ----
  static const double pressScaleCard = 0.98; // cards and list rows
  static const double pressScaleSubtle = 0.99;
  static const double pressScaleFab = 0.96;
  static const double pressScaleChip = 0.96;
  static const double buttonGroupWiden = 0.15;

  /// Android's animator duration scale reaches Flutter only as
  /// disableAnimations (scale 0); 0.5x / 2x are not exposed by the engine, so
  /// this stays 1.0. Multiply durations by it where one is built by hand.
  static const double durationScale = 1.0;

  /// Effective level here: preference + device, and the phone's Remove
  /// animations wins (Off). Cheap: reads one InheritedWidget. Without a
  /// [MotionScope] (tests, startup error app) it is Expressive unless the
  /// phone asks for no animations.
  static MotionLevel levelOf(BuildContext context) {
    final s = MotionScope.maybeOf(context);
    if (s != null) return s.level;
    return (MediaQuery.maybeDisableAnimationsOf(context) ?? false)
        ? MotionLevel.off
        : MotionLevel.expressive;
  }

  /// Not Expressive: callers that only know "reduced" keep working.
  static bool reduced(BuildContext context) =>
      levelOf(context) != MotionLevel.expressive;

  static Duration of(BuildContext context, Duration full) =>
      reduced(context) ? reducedFade : full;

  static Curve curveOf(BuildContext context, Curve full) =>
      reduced(context) ? Curves.linear : full;

  /// [base] at variable weight [wght] (FontVariation 'wght'; harmless on a
  /// static font, which then snaps to the nearest [FontWeight]).
  static TextStyle weightStyle(TextStyle base, double wght) => base.copyWith(
        fontWeight: FontWeight.lerp(FontWeight.w100, FontWeight.w900,
            ((wght - 100) / 800).clamp(0.0, 1.0)),
        fontVariations: [FontVariation('wght', wght)],
      );
}

/// Data-viz tokens (tokens.md §6).
@immutable
class TrawlChartTheme extends ThemeExtension<TrawlChartTheme> {
  /// 5 tonal steps of the seed, weakest to strongest on this surface.
  final List<Color> ramp;

  final Color gridline;

  /// Opacity of unselected series while one is selected.
  static const double unselectedAlpha = 0.38;

  const TrawlChartTheme({
    required this.ramp,
    required this.gridline,
  });

  @override
  TrawlChartTheme copyWith() => this;

  @override
  TrawlChartTheme lerp(ThemeExtension<TrawlChartTheme>? other, double t) {
    if (other is! TrawlChartTheme) return this;
    return TrawlChartTheme(
      ramp: [
        for (var i = 0; i < ramp.length; i++)
          Color.lerp(ramp[i], other.ramp[i], t)!
      ],
      gridline: Color.lerp(gridline, other.gridline, t)!,
    );
  }
}

extension TrawlThemeX on BuildContext {
  TrawlTokens get trawl => Theme.of(this).extension<TrawlTokens>()!;
  TrawlWarning get trawlWarning => Theme.of(this).extension<TrawlWarning>()!;
  TrawlChartTheme get trawlChart => Theme.of(this).extension<TrawlChartTheme>()!;
}

class AppTheme {
  /// [pureBlack] = the page is #000000 in dark; [seed] = Android wallpaper
  /// colour ("From your wallpaper"); [expressive] = tinted backgrounds (off:
  /// neutral greys). One surface rule for every family.
  static ThemeData dark([
    ThemeVariant variant = ThemeVariant.buoy,
    bool pureBlack = false,
    Color? seed,
    bool expressive = true,
  ]) =>
      _build(trawlPalette(variant, Brightness.dark,
          expressive: expressive, pureBlack: pureBlack, seed: seed));

  static ThemeData light([
    ThemeVariant variant = ThemeVariant.buoy,
    Color? seed,
    bool expressive = true,
  ]) =>
      _build(trawlPalette(variant, Brightness.light,
          expressive: expressive, seed: seed));

  /// Incognito tabs: the dark theme with cool neutrals, in light and dark alike.
  static ThemeData incognito([ThemeVariant variant = ThemeVariant.buoy]) {
    final p = trawlPalette(variant, Brightness.dark);
    return _build(TrawlPalette(TrawlIncognito.scheme(p.scheme), p.warning, p.ramp));
  }

  /// A family's scheme without building a ThemeData (theme previews).
  static ColorScheme schemeOf(ThemeVariant variant, Brightness b,
          {bool expressive = true, bool pureBlack = false, Color? seed}) =>
      trawlPalette(variant, b, expressive: expressive, pureBlack: pureBlack, seed: seed).scheme;

  static TrawlChartTheme _chart(TrawlPalette p) {
    return TrawlChartTheme(
      ramp: p.ramp,
      gridline: p.scheme.outlineVariant,
    );
  }

  static ThemeData _build(TrawlPalette p) {
    final cs = p.scheme;
    final dark = cs.brightness == Brightness.dark;
    final text = buildTrawlTextTheme(cs);
    const stadium = StadiumBorder();
    final labelLarge = text.labelLarge!;

    return ThemeData(
      useMaterial3: true,
      brightness: cs.brightness,
      colorScheme: cs,
      extensions: [
        dark ? TrawlTokens.dark : TrawlTokens.light,
        TrawlWarning(p.warning[0], p.warning[1], p.warning[2]),
        _chart(p),
      ],
      textTheme: text,
      splashFactory: InkSparkle.splashFactory,
      // Part G: every remaining InkWell / ListTile / menu item presses with the
      // same layer as the History card (`trawlPressedLayer`, onSurface 10%).
      splashColor: cs.onSurface.withValues(alpha: 0.1),
      highlightColor: cs.onSurface.withValues(alpha: 0.1),
      scaffoldBackgroundColor: cs.surface,
      canvasColor: cs.surface,
      cardTheme: CardThemeData(
        color: cs.surfaceContainer,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: TrawlShape.cardR,
          side: BorderSide(color: cs.outlineVariant),
        ),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: cs.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: text.titleLarge,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: cs.surfaceContainer,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        indicatorColor: cs.secondaryContainer,
        indicatorShape: stadium,
        iconTheme: WidgetStateProperty.resolveWith((s) => IconThemeData(
              color: s.contains(WidgetState.selected)
                  ? cs.onSecondaryContainer
                  : cs.onSurfaceVariant,
              size: 24,
            )),
        labelTextStyle: WidgetStateProperty.resolveWith((s) =>
            text.labelMedium!.copyWith(
                color: s.contains(WidgetState.selected)
                    ? cs.onSurface
                    : cs.onSurfaceVariant)),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: cs.surface,
        indicatorColor: cs.secondaryContainer,
        indicatorShape: stadium,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: cs.surfaceContainerHigh,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        border: const OutlineInputBorder(
          borderRadius: TrawlShape.largeR,
          borderSide: BorderSide.none,
        ),
        enabledBorder: const OutlineInputBorder(
          borderRadius: TrawlShape.largeR,
          borderSide: BorderSide.none,
        ),
        disabledBorder: const OutlineInputBorder(
          borderRadius: TrawlShape.largeR,
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: TrawlShape.largeR,
          borderSide: BorderSide(color: cs.primary, width: 2),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: TrawlShape.largeR,
          borderSide: BorderSide(color: cs.error, width: 2),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: TrawlShape.largeR,
          borderSide: BorderSide(color: cs.error, width: 2),
        ),
        hintStyle: text.bodyLarge!.copyWith(color: cs.onSurfaceVariant),
        labelStyle: text.bodyLarge!.copyWith(color: cs.onSurfaceVariant),
        floatingLabelStyle: text.bodySmall!.copyWith(color: cs.primary),
        helperStyle: text.bodySmall!.copyWith(color: cs.onSurfaceVariant),
        counterStyle: text.bodySmall!.copyWith(color: cs.onSurfaceVariant),
        errorStyle: text.bodySmall!.copyWith(color: cs.error),
        prefixIconColor: cs.onSurfaceVariant,
        suffixIconColor: cs.onSurfaceVariant,
      ),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: cs.primary,
        selectionColor: cs.primary.withValues(alpha: 0.3),
        selectionHandleColor: cs.primary,
      ),
      dividerTheme: DividerThemeData(
        color: cs.outlineVariant,
        thickness: 1,
        space: 1,
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: cs.inverseSurface,
        contentTextStyle: text.bodyMedium!.copyWith(color: cs.onInverseSurface),
        actionTextColor: cs.inversePrimary,
        shape: const RoundedRectangleBorder(borderRadius: TrawlShape.largeR),
        behavior: SnackBarBehavior.floating,
        elevation: 0,
      ),
      chipTheme: ChipThemeData(
        backgroundColor: Colors.transparent,
        selectedColor: cs.secondaryContainer,
        disabledColor: cs.onSurface.withValues(alpha: 0.12),
        side: WidgetStateBorderSide.resolveWith((s) => s
                .contains(WidgetState.selected)
            ? BorderSide.none
            : BorderSide(color: cs.outlineVariant)),
        checkmarkColor: cs.onSecondaryContainer,
        showCheckmark: true,
        labelStyle: labelLarge.copyWith(color: cs.onSurfaceVariant),
        secondaryLabelStyle:
            labelLarge.copyWith(color: cs.onSecondaryContainer),
        iconTheme: IconThemeData(color: cs.primary, size: 18),
        shape: const RoundedRectangleBorder(borderRadius: TrawlShape.smallR),
        padding: const EdgeInsets.symmetric(horizontal: 8),
        labelPadding: const EdgeInsets.symmetric(horizontal: 8),
        elevation: 0,
        pressElevation: 0,
        surfaceTintColor: Colors.transparent,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: cs.surfaceContainerLow,
        modalBackgroundColor: cs.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        modalElevation: 0,
        modalBarrierColor: Colors.black.withValues(alpha: 0.32),
        shape: const RoundedRectangleBorder(borderRadius: TrawlShape.sheetR),
        showDragHandle: false,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: cs.surfaceContainerHigh,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        barrierColor: Colors.black.withValues(alpha: 0.32),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(TrawlShape.extraLarge)),
        ),
        titleTextStyle: text.headlineSmall!.copyWith(color: cs.onSurface),
        contentTextStyle:
            text.bodyMedium!.copyWith(color: cs.onSurfaceVariant),
        actionsPadding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          shape: stadium,
          minimumSize: const Size(64, 40),
          padding: const EdgeInsets.symmetric(horizontal: 16),
          textStyle: labelLarge,
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          elevation: 0,
          shadowColor: Colors.transparent,
          surfaceTintColor: Colors.transparent,
          backgroundColor: cs.secondaryContainer,
          foregroundColor: cs.onSecondaryContainer,
          shape: stadium,
          minimumSize: const Size(64, 40),
          padding: const EdgeInsets.symmetric(horizontal: 16),
          textStyle: labelLarge,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: cs.onSurface,
          side: BorderSide(color: cs.outlineVariant),
          shape: stadium,
          minimumSize: const Size(64, 40),
          padding: const EdgeInsets.symmetric(horizontal: 16),
          textStyle: labelLarge,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: cs.primary,
          shape: stadium,
          minimumSize: const Size(48, 40),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          textStyle: labelLarge,
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(shape: const CircleBorder()),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: cs.primaryContainer,
        foregroundColor: cs.onPrimaryContainer,
        elevation: 0,
        focusElevation: 0,
        hoverElevation: 0,
        highlightElevation: 0,
        shape: const CircleBorder(),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          minimumSize: const WidgetStatePropertyAll(Size(48, 40)),
          shape: const WidgetStatePropertyAll(stadium),
          side: WidgetStatePropertyAll(BorderSide(color: cs.outline)),
          textStyle: WidgetStatePropertyAll(labelLarge),
          backgroundColor: WidgetStateProperty.resolveWith((s) =>
              s.contains(WidgetState.selected)
                  ? cs.secondaryContainer
                  : Colors.transparent),
          foregroundColor: WidgetStateProperty.resolveWith((s) =>
              s.contains(WidgetState.selected)
                  ? cs.onSecondaryContainer
                  : cs.onSurface),
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbIcon: WidgetStateProperty.resolveWith((s) =>
            s.contains(WidgetState.selected)
                ? Icon(Icons.check_rounded, size: 16, color: cs.primary)
                : null),
      ),
      checkboxTheme: const CheckboxThemeData(
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(2))),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: cs.primary,
        linearTrackColor: cs.secondaryContainer,
        circularTrackColor: Colors.transparent,
        // ignore: deprecated_member_use
        year2023: false,
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: cs.primary,
        inactiveTrackColor: cs.secondaryContainer,
        thumbColor: cs.primary,
      ),
      listTileTheme: ListTileThemeData(
        iconColor: cs.onSurfaceVariant,
        minVerticalPadding: TrawlSpace.listRowPadV,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: TrawlSpace.listRowPadH),
        horizontalTitleGap: 16,
        titleTextStyle: text.titleMedium!.copyWith(color: cs.onSurface),
        subtitleTextStyle:
            text.bodyMedium!.copyWith(color: cs.onSurfaceVariant),
        shape: const RoundedRectangleBorder(borderRadius: TrawlShape.mediumR),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: cs.surfaceContainer,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        menuPadding: const EdgeInsets.all(TrawlSpace.sm),
        textStyle: labelLarge.copyWith(color: cs.onSurface),
        shape: RoundedRectangleBorder(
          borderRadius: TrawlShape.cardR,
          side: BorderSide(color: cs.outlineVariant),
        ),
      ),
      menuTheme: MenuThemeData(
        style: MenuStyle(
          backgroundColor: WidgetStatePropertyAll(cs.surfaceContainer),
          surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
          elevation: const WidgetStatePropertyAll(0),
          padding: const WidgetStatePropertyAll(EdgeInsets.all(TrawlSpace.sm)),
          shape: WidgetStatePropertyAll(RoundedRectangleBorder(
            borderRadius: TrawlShape.cardR,
            side: BorderSide(color: cs.outlineVariant),
          )),
        ),
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: cs.inverseSurface,
          borderRadius: const BorderRadius.all(Radius.circular(TrawlShape.extraSmall)),
        ),
        textStyle: text.bodySmall!.copyWith(color: cs.onInverseSurface),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      ),
      datePickerTheme: DatePickerThemeData(
        backgroundColor: cs.surfaceContainerHigh,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(TrawlShape.extraLarge)),
        ),
        rangeSelectionBackgroundColor: cs.secondaryContainer,
      ),
      timePickerTheme: TimePickerThemeData(
        backgroundColor: cs.surfaceContainerHigh,
        elevation: 0,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(TrawlShape.extraLarge)),
        ),
      ),
    );
  }
}
