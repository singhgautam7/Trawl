import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';

enum ErrorBannerTone { warning, error }

/// One button of an [ErrorBanner]. Words come from the error table.
class ErrorBannerAction {
  const ErrorBannerAction(this.label, this.onPressed, {this.icon});
  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
}

/// An inline message with up to three buttons (boards A5, I4). The first
/// button is filled, the others outlined. [message] is the exact catalogue
/// text; [title] puts a bold line above it.
class ErrorBanner extends StatelessWidget {
  const ErrorBanner({
    super.key,
    required this.message,
    this.title,
    this.actions = const [],
    this.tone = ErrorBannerTone.error,
  }) : assert(actions.length <= 3);

  final String message;
  final String? title;
  final List<ErrorBannerAction> actions;
  final ErrorBannerTone tone;

  /// Height of a banner button; the touch target is 48.
  static const double buttonHeight = 40;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final (bg, fg, icon) = switch (tone) {
      ErrorBannerTone.warning => (
          context.trawlWarning.container,
          context.trawlWarning.onContainer,
          Icons.warning_amber_rounded
        ),
      ErrorBannerTone.error => (
          cs.errorContainer,
          cs.onErrorContainer,
          Icons.error_outline_rounded
        ),
    };
    final pad = title == null ? TrawlSpace.lg : TrawlSpace.cardPaddingHero;
    return Semantics(
      container: true,
      liveRegion: true,
      child: DecoratedBox(
        decoration: BoxDecoration(color: bg, borderRadius: TrawlShape.cardR),
        child: Padding(
          padding: EdgeInsets.all(pad),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: TrawlSpace.lg,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: TrawlSpace.md,
                children: [
                  ExcludeSemantics(child: Icon(icon, color: fg)),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (title != null)
                          Text(title!, style: tt.titleMedium!.copyWith(color: fg)),
                        Text(message, style: tt.bodyMedium!.copyWith(color: fg)),
                      ],
                    ),
                  ),
                ],
              ),
              if (actions.isNotEmpty)
                Wrap(
                  spacing: TrawlSpace.sm,
                  runSpacing: TrawlSpace.sm,
                  children: [
                    for (var i = 0; i < actions.length; i++)
                      _BannerButton(
                          action: actions[i], filled: i == 0, fg: fg, bg: bg),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BannerButton extends StatelessWidget {
  const _BannerButton({
    required this.action,
    required this.filled,
    required this.fg,
    required this.bg,
  });

  final ErrorBannerAction action;
  final bool filled;
  final Color fg;
  final Color bg;

  @override
  Widget build(BuildContext context) {
    final label = Text(
      action.label,
      style: Theme.of(context)
          .textTheme
          .labelLarge!
          .copyWith(color: filled ? bg : fg),
    );
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: TrawlSpace.tapTarget),
      child: Center(
        widthFactor: 1,
        child: Material(
          color: filled ? fg : Colors.transparent,
          shape: StadiumBorder(
              side: filled ? BorderSide.none : BorderSide(color: fg)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: action.onPressed,
            child: ConstrainedBox(
              constraints:
                  const BoxConstraints(minHeight: ErrorBanner.buttonHeight),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                    horizontal: TrawlSpace.lg, vertical: TrawlSpace.sm),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: TrawlSpace.sm,
                  children: [
                    if (action.icon != null)
                      Icon(action.icon,
                          size: 18, color: filled ? bg : fg),
                    Flexible(child: label),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
