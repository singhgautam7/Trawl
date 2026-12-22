import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/settings/settings_store.dart';
import '../../core/theme/app_theme.dart';
import '../../shared/widgets/trawl_empty_state.dart';
import 'setting_rows.dart';
import 'settings_model.dart';

/// What the header search of Settings found, as a sliver. The rows are boards `SettingsSearch` and `SettingsSearchNone`.
class SettingsHits extends ConsumerWidget {
  const SettingsHits({super.key, required this.query, required this.onClear});
  final String query;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final hits = searchHits(ref.watch(catalogProvider), query);
    if (hits.isEmpty) {
      return SliverToBoxAdapter(
        child: TrawlEmptyState(
          icon: Icons.search_off_rounded,
          title: 'No match for \u2018$query\u2019.',
          description: 'Try another word.',
          actionLabel: 'Clear search',
          onAction: onClear,
        ),
      );
    }
    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(TrawlSpace.screenMargin, TrawlSpace.sm, TrawlSpace.screenMargin, 0),
      sliver: SliverList.builder(
        itemCount: hits.length + 1,
        itemBuilder: (context, i) {
          if (i == 0) {
            return Padding(
              padding: const EdgeInsets.only(bottom: TrawlSpace.sectionHeaderGap),
              child: Text(
                hits.length == 1 ? '1 setting' : '${hits.length} settings',
                style: tt.bodyMedium!.copyWith(color: cs.onSurfaceVariant),
              ),
            );
          }
          final d = hits[i - 1];
          const r = Radius.circular(TrawlShape.largeIncreased);
          final first = i == 1, last = i == hits.length;
          // One card drawn row by row, so the list stays lazy.
          return Material(
            key: ValueKey(d.key),
            color: cs.surfaceContainer,
            borderRadius: BorderRadius.vertical(
              top: first ? r : Radius.zero,
              bottom: last ? r : Radius.zero,
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                if (!first) Divider(height: 1, color: cs.outlineVariant),
                SettingRow(
                  d,
                  match: query,
                  line: d.pagePath.join(', '),
                  onOpen: () => context.push(routeTo(d)),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
