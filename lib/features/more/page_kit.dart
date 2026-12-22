// Pieces shared by More, backup, analytics, speed test and about.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format/format.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/breakpoints.dart';
import '../../shared/widgets/app_button.dart';
import '../../shared/widgets/trawl_app_bar.dart';

/// A page with a back header, a lazy or short list and an optional pinned button.
class SubPage extends StatelessWidget {
  const SubPage({super.key, required this.title, required this.children, this.actions, this.bottom});
  final String title;
  final List<Widget> children;
  final List<Widget>? actions;
  final Widget? bottom;

  @override
  Widget build(BuildContext context) {
    final inset = systemNavBarInset(context);
    final list = ListView(
      padding: EdgeInsets.fromLTRB(
          TrawlSpace.screenMargin, 0, TrawlSpace.screenMargin, bottom == null ? inset + TrawlSpace.xxl : TrawlSpace.lg),
      children: [TrawlHeaderPage.gap(), ...children],
    );
    return Scaffold(
      body: TrawlHeaderPage(
        header: TrawlAppBar(title: title, showBack: true, showBrand: false, actions: actions),
        body: bottom == null
            ? list
            : Column(
                children: [
                  Expanded(child: list),
                  Padding(
                    padding: EdgeInsets.fromLTRB(
                        TrawlSpace.screenMargin, TrawlSpace.sm, TrawlSpace.screenMargin, inset + TrawlSpace.xl),
                    child: bottom,
                  ),
                ],
              ),
      ),
    );
  }
}

/// Something could not be loaded or done: an icon, what happened, and a way out.
class ProblemView extends StatelessWidget {
  const ProblemView({super.key, this.icon = Icons.error_outline_rounded, required this.title, required this.line, this.onRetry});
  final IconData icon;
  final String title;
  final String line;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: TrawlSpace.xxxl),
      child: Column(
        spacing: TrawlSpace.md,
        children: [
          CircleAvatar(
            radius: TrawlSpace.xxl + TrawlSpace.xs,
            backgroundColor: cs.secondaryContainer,
            child: Icon(icon, size: TrawlSpace.xxl, color: cs.onSecondaryContainer),
          ),
          Text(title, style: tt.titleMedium, textAlign: TextAlign.center),
          Text(line, style: tt.bodyMedium!.copyWith(color: cs.onSurfaceVariant), textAlign: TextAlign.center),
          if (onRetry != null) AppButton(label: 'Try again', icon: Icons.refresh_rounded, type: AppButtonType.primary, onPressed: onRetry),
        ],
      ),
    );
  }
}

/// Two buttons on one line, stacked when large text would squeeze them (rule 6).
Widget buttonPair(BuildContext context, Widget first, Widget second) =>
    MediaQuery.textScalerOf(context).scale(1) > 1.3
        ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: TrawlSpace.sm, children: [first, second])
        : Row(spacing: TrawlSpace.sm, children: [Expanded(child: first), Expanded(child: second)]);

/// Today, so tests can pin the dates and day names.
final pageNowProvider = Provider.autoDispose<DateTime>((ref) => DateTime.now());

const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

/// "18 Dec, 9:12 PM", "Today, 8:32 PM", with the year or the weekday on request.
String dateTimeLine(int epochMs, {DateTime? now, bool year = false, bool weekday = false}) {
  final day = formatDate(epochMs, now: year ? DateTime(0) : now);
  final line = day.startsWith('Today') ? day : '$day, ${formatClock(epochMs)}';
  return weekday && !day.startsWith('Today')
      ? '${_weekdays[DateTime.fromMillisecondsSinceEpoch(epochMs).weekday - 1]} $line'
      : line;
}
