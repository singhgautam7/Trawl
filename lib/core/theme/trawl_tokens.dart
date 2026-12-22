import 'package:flutter/material.dart';

/// The ten file kinds. Order is the order of the tokens board.
enum FileKind {
  videos,
  music,
  photos,
  documents,
  compressed,
  programs,
  subtitles,
  torrents,
  others,
  streams,
}

/// One file kind: [fg] for icon and text on [bg], [viz] for bars.
@immutable
class FileTone {
  const FileTone(this.fg, this.bg, this.viz);
  final Color fg;
  final Color bg;
  final Color viz;

  static FileTone lerp(FileTone a, FileTone b, double t) => FileTone(
        Color.lerp(a.fg, b.fg, t)!,
        Color.lerp(a.bg, b.bg, t)!,
        Color.lerp(a.viz, b.viz, t)!,
      );
}

/// Download state and file type colours (`--t-*` in trawl-tokens.css). They do
/// not change with the theme family; light and dark are the two sets. The
/// warning roles come from the family (see [TrawlWarning]).
///
/// Waiting is never red: waiting, paused and queued use neutral roles.
@immutable
class TrawlTokens extends ThemeExtension<TrawlTokens> {
  const TrawlTokens({
    required this.merging,
    required this.mergingContainer,
    required this.onMergingContainer,
    required this.completed,
    required this.completedContainer,
    required this.onCompletedContainer,
    required this.parts,
    required this.partsPaused,
    required this.types,
  });

  final Color merging;
  final Color mergingContainer;
  final Color onMergingContainer;
  final Color completed;
  final Color completedContainer;
  final Color onCompletedContainer;

  /// The tint behind a row for its finished ranges, while it downloads and while it is paused.
  final Color parts;
  final Color partsPaused;

  /// Indexed by [FileKind.index].
  final List<FileTone> types;

  FileTone tone(FileKind k) => types[k.index];

  static const light = TrawlTokens(
    merging: Color(0xFF4E57A9),
    mergingContainer: Color(0xFFE6E6FF),
    onMergingContainer: Color(0xFF293284),
    completed: Color(0xFF446813),
    completedContainer: Color(0xFFDFEEC6),
    onCompletedContainer: Color(0xFF274300),
    parts: Color.fromRGBO(178, 79, 0, .08),
    partsPaused: Color.fromRGBO(111, 96, 85, .08),
    types: [
      FileTone(Color(0xFF6D3BD7), Color(0xFFEEE4FF), Color(0xFF8C5DF7)),
      FileTone(Color(0xFFB4136D), Color(0xFFFFE0E9), Color(0xFFDC3A8C)),
      FileTone(Color(0xFF006591), Color(0xFFD4EBFF), Color(0xFF0084BC)),
      FileTone(Color(0xFF005AC2), Color(0xFFE0E8FF), Color(0xFF2E78EC)),
      FileTone(Color(0xFF855300), Color(0xFFFFE4C7), Color(0xFFAE6E00)),
      FileTone(Color(0xFF006B5F), Color(0xFFCAF0E8), Color(0xFF008C7D)),
      FileTone(Color(0xFF575E6F), Color(0xFFE1E8FC), Color(0xFF757C8E)),
      FileTone(Color(0xFF416900), Color(0xFFDFEEC6), Color(0xFF568A00)),
      FileTone(Color(0xFF655E4C), Color(0xFFF2E7D1), Color(0xFF837B69)),
      FileTone(Color(0xFF494BD6), Color(0xFFE8E6FF), Color(0xFF686BF6)),
    ],
  );

  static const dark = TrawlTokens(
    merging: Color(0xFFBDC2FF),
    mergingContainer: Color(0xFF3F4154),
    onMergingContainer: Color(0xFFDFE0FF),
    completed: Color(0xFFA9D473),
    completedContainer: Color(0xFF3C452F),
    onCompletedContainer: Color(0xFFD9E8C0),
    parts: Color.fromRGBO(232, 147, 98, .10),
    partsPaused: Color.fromRGBO(173, 162, 156, .10),
    types: [
      FileTone(Color(0xFFD0BCFF), Color(0xFF453F53), Color(0xFFC6AFFF)),
      FileTone(Color(0xFFFFB0CD), Color(0xFF553B44), Color(0xFFFF9EC4)),
      FileTone(Color(0xFF89CEFF), Color(0xFF334451), Color(0xFF6AC4FF)),
      FileTone(Color(0xFFADC6FF), Color(0xFF3A4254), Color(0xFF9CBBFF)),
      FileTone(Color(0xFFFFB95F), Color(0xFF523F27), Color(0xFFFFA92A)),
      FileTone(Color(0xFF4FDBC8), Color(0xFF2E4742), Color(0xFF41D0BD)),
      FileTone(Color(0xFFBFC6DA), Color(0xFF3B4252), Color(0xFFB4BBCF)),
      FileTone(Color(0xFF91DB2A), Color(0xFF3C452F), Color(0xFF87CF1B)),
      FileTone(Color(0xFFD0C6B0), Color(0xFF484232), Color(0xFFC4BBA6)),
      FileTone(Color(0xFFC0C1FF), Color(0xFF404054), Color(0xFFB3B5FF)),
    ],
  );

  @override
  TrawlTokens copyWith() => this;

  @override
  TrawlTokens lerp(ThemeExtension<TrawlTokens>? other, double t) {
    if (other is! TrawlTokens) return this;
    Color l(Color a, Color b) => Color.lerp(a, b, t)!;
    return TrawlTokens(
      merging: l(merging, other.merging),
      mergingContainer: l(mergingContainer, other.mergingContainer),
      onMergingContainer: l(onMergingContainer, other.onMergingContainer),
      completed: l(completed, other.completed),
      completedContainer: l(completedContainer, other.completedContainer),
      onCompletedContainer: l(onCompletedContainer, other.onCompletedContainer),
      parts: l(parts, other.parts),
      partsPaused: l(partsPaused, other.partsPaused),
      types: [
        for (var i = 0; i < types.length; i++)
          FileTone.lerp(types[i], other.types[i], t)
      ],
    );
  }
}

/// Warning roles (trying again, low space). Generated with the family.
@immutable
class TrawlWarning extends ThemeExtension<TrawlWarning> {
  const TrawlWarning(this.color, this.container, this.onContainer);
  final Color color;
  final Color container;
  final Color onContainer;

  @override
  TrawlWarning copyWith() => this;

  @override
  TrawlWarning lerp(ThemeExtension<TrawlWarning>? other, double t) {
    if (other is! TrawlWarning) return this;
    return TrawlWarning(
      Color.lerp(color, other.color, t)!,
      Color.lerp(container, other.container, t)!,
      Color.lerp(onContainer, other.onContainer, t)!,
    );
  }
}

/// Incognito: the dark roles with cool neutrals (trawl-tokens.css,
/// `data-mode="incognito"`). Same in light and dark.
abstract final class TrawlIncognito {
  static const _surface = Color(0xFF13121D);
  static const _lowest = Color(0xFF0B0B15);
  static const _low = Color(0xFF181823);
  static const _container = Color(0xFF1E1E29);
  static const _high = Color(0xFF292935);
  static const _highest = Color(0xFF31313E);
  static const _onSurface = Color(0xFFF0F0F3);
  static const _onSurfaceVariant = Color(0xFFA3A4AC);
  static const _outline = Color(0xFF7F7F87);
  static const _outlineVariant = Color(0xFF3C3C48);

  static ColorScheme scheme(ColorScheme dark) => dark.copyWith(
        surface: _surface,
        surfaceDim: _surface,
        surfaceBright: _high,
        surfaceContainerLowest: _lowest,
        surfaceContainerLow: _low,
        surfaceContainer: _container,
        surfaceContainerHigh: _high,
        surfaceContainerHighest: _highest,
        onSurface: _onSurface,
        onSurfaceVariant: _onSurfaceVariant,
        outline: _outline,
        outlineVariant: _outlineVariant,
      );
}
