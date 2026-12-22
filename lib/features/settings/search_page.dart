import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/settings/settings_store.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/breakpoints.dart';
import '../../shared/widgets/trawl_app_bar.dart';
import '../../shared/widgets/trawl_empty_state.dart';
import '../../shared/widgets/trawl_search_pill.dart';
import 'setting_rows.dart';
import 'settings_model.dart';

/// Boards `SettingsSearch` and `SettingsSearchNone`.
class SettingsSearchPage extends ConsumerStatefulWidget {
  const SettingsSearchPage({super.key});

  @override
  ConsumerState<SettingsSearchPage> createState() => _SettingsSearchPageState();
}

class _SettingsSearchPageState extends ConsumerState<SettingsSearchPage> {
  final _text = TextEditingController();
  var _query = '';

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _set(String q) => setState(() => _query = q.trim());

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final hits = ref.watch(catalogProvider).search(_query);
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const TrawlAppBar(showBack: true, title: 'Settings', floating: false),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: TrawlSpace.screenMargin),
              child: TrawlSearchPill(
                controller: _text,
                hint: 'Search settings',
                onChanged: _set,
                interceptBack: false,
                backLabel: 'Clear search',
                onClose: () {
                  _text.clear();
                  _set('');
                },
              ),
            ),
            Expanded(
              child: _query.isNotEmpty && hits.isEmpty
                  ? SingleChildScrollView(
                      child: TrawlEmptyState(
                        icon: Icons.search_off_rounded,
                        title: 'No match for \u2018$_query\u2019.',
                        description: 'Try another word.',
                        actionLabel: 'Clear search',
                        onAction: () {
                          _text.clear();
                          _set('');
                        },
                      ),
                    )
                  : ListView.builder(
                      padding: EdgeInsets.fromLTRB(
                        TrawlSpace.screenMargin,
                        TrawlSpace.xl,
                        TrawlSpace.screenMargin,
                        navBarBottomPadding(context),
                      ),
                      itemCount: hits.isEmpty ? 0 : hits.length + 1,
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
                                match: _query,
                                line: d.pagePath.join(', '),
                                onOpen: () => context.push(routeTo(d)),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
