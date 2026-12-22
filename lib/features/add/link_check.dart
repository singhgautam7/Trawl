import 'package:flutter/material.dart';

import '../../core/channel/api.g.dart';
import '../../core/errors/error_table.dart';
import '../../core/format/format.dart';
import '../../core/theme/app_theme.dart';
import '../../shared/widgets/download_bar.dart';
import '../../shared/widgets/error_banner.dart';
import '../../shared/widgets/trawl_list.dart';
import 'kit.dart';

/// What the sheet's buttons mean in the add flow. The words come from the error table.
const _skipInAdd = {FixButton.remove, FixButton.pause, FixButton.cancel, FixButton.copyDetails, FixButton.resume};

/// The result under the link field while and after checking (boards A2 to A6).
class LinkCheck extends StatelessWidget {
  const LinkCheck({super.key, required this.checking, this.info, this.errorId, this.errorArgs, required this.onFix});

  final bool checking;
  final ProbeInfo? info;
  final String? errorId;
  final Map<String, String>? errorArgs;
  final void Function(FixButton) onFix;

  /// Errors that mean "waiting or not reachable" rather than "stop": drawn quietly.
  static const _quiet = {'E-16a', 'E-16b', 'E-21', 'E-22', 'E-01'};
  static const _warn = {'E-09', 'E-08', 'E-24', 'E-17b', 'E-35'};

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    if (errorId != null) {
      final def = errorFor(errorId);
      final actions = [
        for (final b in def.buttons)
          if (!_skipInAdd.contains(b)) ErrorBannerAction(b.label, () => onFix(b)),
      ];
      final message = fillMessage(def.template, errorArgs);
      if (_quiet.contains(errorId)) return _QuietBanner(message: message, actions: actions);
      return ErrorBanner(
        message: message,
        actions: actions,
        tone: _warn.contains(errorId) ? ErrorBannerTone.warning : ErrorBannerTone.error,
      );
    }
    if (checking) {
      return group([
        TrawlListRow(
          leading: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(color: cs.surfaceContainerHigh, borderRadius: TrawlShape.mediumR),
            child: Icon(Icons.link_rounded, size: 20, color: cs.onSurface),
          ),
          title: 'Checking the link',
          below: const Padding(
            padding: EdgeInsets.only(top: TrawlSpace.sm),
            child: DownloadBar(mode: DownloadBarMode.probe, semanticLabel: 'Checking the link'),
          ),
        ),
      ]);
    }
    final i = info;
    if (i == null) return const SizedBox.shrink();
    final sizeLine = [if (i.size >= 0) formatBytes(i.size), kindName(i.kind)].join(' \u00b7 ');
    return group([
      KitRow(leading: kindTile(i.kind), title: i.name, subtitle: sizeLine),
      TrawlListRow(
        minHeight: 48,
        leading: SizedBox(
          width: 40,
          child: Icon(
            i.canResume ? Icons.check_rounded : Icons.block_rounded,
            size: 20,
            color: i.canResume ? context.trawl.completed : cs.onSurfaceVariant,
          ),
        ),
        title: i.canResume ? 'Can resume' : 'Can\u2019t resume',
      ),
    ]);
  }
}

/// A note that is not an alarm: the site is slow or away. On `surface-container-high`.
class _QuietBanner extends StatelessWidget {
  const _QuietBanner({required this.message, required this.actions});
  final String message;
  final List<ErrorBannerAction> actions;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return DecoratedBox(
      decoration: BoxDecoration(color: cs.surfaceContainerHigh, borderRadius: TrawlShape.cardR),
      child: Padding(
        padding: const EdgeInsets.all(TrawlSpace.lg),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: TrawlSpace.md,
          children: [
            Icon(Icons.schedule_rounded, size: 20, color: cs.onSurface),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(message, style: tt.bodyMedium),
                  const SizedBox(height: TrawlSpace.md),
                  Wrap(
                    spacing: TrawlSpace.sm,
                    runSpacing: TrawlSpace.sm,
                    children: [
                      for (final (i, a) in actions.indexed)
                        TextButton(
                          style: TextButton.styleFrom(
                            minimumSize: const Size(0, 40),
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            backgroundColor: i == 0 ? cs.onSurface : null,
                            foregroundColor: i == 0 ? cs.surfaceContainerHigh : cs.onSurface,
                            side: i == 0 ? null : BorderSide(color: cs.onSurface),
                          ),
                          onPressed: a.onPressed,
                          child: Text(a.label),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
