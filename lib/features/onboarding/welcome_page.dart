import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/routes.dart';
import '../../core/theme/app_theme.dart' as th;
import '../../core/utils/breakpoints.dart';
import '../../shared/widgets/app_button.dart';
import '../../shared/widgets/file_type_tile.dart';

/// Board O1.
class WelcomePage extends StatelessWidget {
  const WelcomePage({super.key});

  // Offsets and turns of the five tiles as the board lays them out.
  static const _tiles = [
    (th.FileKind.videos, 56.0, 96.0, -8.0),
    (th.FileKind.documents, 122.0, 112.0, 5.0),
    (th.FileKind.music, 184.0, 94.0, 10.0),
    (th.FileKind.compressed, 92.0, 150.0, 8.0),
    (th.FileKind.photos, 152.0, 156.0, -6.0),
  ];

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(20, 40, 20, systemNavBarInset(context) + 24),
          child: Column(
            children: [
              Expanded(
                child: Center(
                  child: ExcludeSemantics(
                    child: SizedBox(
                      width: 280,
                      height: 250,
                      child: Stack(
                        children: [
                          for (final (k, x, y, deg) in _tiles)
                            Positioned(
                              left: x,
                              top: y,
                              child: Transform.rotate(angle: deg * 3.14159265 / 180, child: FileTypeTile(kind: k)),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 32),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Bring any file in', style: tt.headlineLarge),
                    const SizedBox(height: 12),
                    Text(
                      'Files, videos and torrents, fast and in the background. No account, no ads.',
                      style: tt.bodyLarge!.copyWith(color: cs.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              AppButton(label: 'Get started', type: AppButtonType.primary, fullWidth: true, onPressed: () => context.push(Routes.setup)),
            ],
          ),
        ),
      ),
    );
  }
}
