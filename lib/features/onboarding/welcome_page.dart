import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart' as th;
import '../../core/theme/app_theme.dart' show TrawlSpace;
import '../../shared/widgets/file_type_tile.dart';
import '../../shared/widgets/trawl_list.dart';
import 'onboarding_flow.dart';

/// Step 1 (board O1).
class WelcomeStep extends StatelessWidget {
  const WelcomeStep({super.key});

  // Offsets and turns of the five tiles as the board lays them out.
  static const _tiles = [
    (th.FileKind.videos, 56.0, 46.0, -8.0),
    (th.FileKind.documents, 122.0, 62.0, 5.0),
    (th.FileKind.music, 184.0, 44.0, 10.0),
    (th.FileKind.compressed, 92.0, 100.0, 8.0),
    (th.FileKind.photos, 152.0, 106.0, -6.0),
  ];

  static const _points = [
    (Icons.movie_rounded, 'Files, videos and streams'),
    (Icons.hub_rounded, 'Torrents and magnet links'),
    (Icons.travel_explore_rounded, 'A browser that finds downloads'),
    (Icons.bolt_rounded, 'Fast and in the background. No account, no ads.'),
  ];

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return CustomScrollView(
      slivers: [
        SliverFillRemaining(
          hasScrollBody: false,
          child: Padding(
            padding: stepPadding,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Center(
                    child: ExcludeSemantics(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: SizedBox(
                          width: 280,
                          height: 170,
                          child: Stack(
                            children: [
                              for (final (k, x, y, deg) in _tiles)
                                Positioned(
                                  left: x,
                                  top: y,
                                  child: Transform.rotate(angle: deg * math.pi / 180, child: FileTypeTile(kind: k)),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                Semantics(header: true, child: Text('Bring any file in', style: tt.headlineLarge)),
                const SizedBox(height: TrawlSpace.md),
                Text('Trawl is one app for all your downloads.', style: tt.bodyLarge!.copyWith(color: cs.onSurfaceVariant)),
                const SizedBox(height: TrawlSpace.lg),
                for (final (icon, text) in _points)
                  Padding(
                    padding: const EdgeInsets.only(bottom: TrawlSpace.md),
                    child: Row(
                      spacing: TrawlSpace.md,
                      children: [
                        TrawlIconTile(icon: icon),
                        Expanded(child: Text(text, style: tt.bodyMedium)),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
