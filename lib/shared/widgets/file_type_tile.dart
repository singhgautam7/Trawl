import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';

/// Glyph for each file kind.
IconData fileKindIcon(FileKind k) => switch (k) {
      FileKind.videos => Icons.movie_rounded,
      FileKind.music => Icons.music_note_rounded,
      FileKind.photos => Icons.image_rounded,
      FileKind.documents => Icons.description_rounded,
      FileKind.compressed => Icons.folder_zip_rounded,
      FileKind.programs => Icons.android_rounded,
      FileKind.subtitles => Icons.subtitles_rounded,
      FileKind.torrents => Icons.swap_vert_rounded,
      FileKind.others => Icons.insert_drive_file_rounded,
      FileKind.streams => Icons.live_tv_rounded,
    };

/// Tile for a file kind: radius 12, tinted by the kind's tone, glyph in the
/// strong tone (trawl-tokens `--t-<kind>` and `--t-<kind>-bg`).
class FileTypeTile extends StatelessWidget {
  final FileKind kind;
  final double size;

  /// Shows a check in the finished colours instead of the kind.
  final bool done;

  /// Corner radius.
  final double radius;

  const FileTypeTile({
    super.key,
    required this.kind,
    this.size = 40,
    this.done = false,
    this.radius = TrawlShape.medium,
  });

  @override
  Widget build(BuildContext context) {
    final t = context.trawl;
    final tone = t.tone(kind);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: done ? t.completedContainer : tone.bg,
        borderRadius: BorderRadius.circular(radius),
      ),
      child: ExcludeSemantics(
        child: Icon(done ? Icons.check_rounded : fileKindIcon(kind), color: done ? t.completed : tone.fg, size: size / 2),
      ),
    );
  }
}
