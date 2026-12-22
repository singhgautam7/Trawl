import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/channel/api.g.dart' hide FileKind;
import '../../../core/channel/api.g.dart' as api show FileKind;
import '../../../core/format/format.dart';
import '../../../core/motion/motion.dart';
import '../../../core/settings/settings_store.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/app_button.dart';
import '../../../shared/widgets/trawl_bottom_sheet.dart';
import '../../../shared/widgets/trawl_button_group.dart';
import '../../../shared/widgets/trawl_chips.dart';
import '../../../shared/widgets/trawl_list.dart';
import '../downloads_state.dart';

/// The types of the filter, in the order of the boards, with their chip words and glyphs.
const typeChips = <(api.FileKind, String, IconData)>[
  (api.FileKind.video, 'Videos', Icons.movie_rounded),
  (api.FileKind.music, 'Music', Icons.music_note_rounded),
  (api.FileKind.photo, 'Photos', Icons.image_rounded),
  (api.FileKind.document, 'Documents', Icons.description_rounded),
  (api.FileKind.compressed, 'Compressed', Icons.folder_zip_rounded),
  (api.FileKind.program, 'Programs', Icons.android_rounded),
  (api.FileKind.subtitle, 'Subtitles', Icons.subtitles_rounded),
  (api.FileKind.torrent, 'Torrents', Icons.hub_rounded),
  (api.FileKind.stream, 'Streams', Icons.live_tv_rounded),
  (api.FileKind.other, 'Others', Icons.insert_drive_file_rounded),
];

Future<void> showFilterSheet(BuildContext context) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useRootNavigator: true, // over the nav pill
  useSafeArea: true,
  sheetAnimationStyle: trawlSheetStyle(context),
  builder: (_) => UncontrolledProviderScope(
    container: ProviderScope.containerOf(context, listen: false),
    child: const _FilterSheet(),
  ),
);

const _sorts = [(SortBy.newest, 'Newest first'), (SortBy.oldest, 'Oldest first'), (SortBy.name, 'Name'), (SortBy.size, 'Size')];
const _groups = [('none', 'None'), ('type', 'Type'), ('date', 'Day')];

class _FilterSheet extends ConsumerWidget {
  const _FilterSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final f = ref.watch(listFilterProvider);
    final sort = sortFromSetting(ref.watch(settingProvider('ui.sortOrder')));
    final group = (ref.watch(settingProvider('ui.groupBy')) as String?) ?? 'none';
    final count = ref.watch(filteredCountProvider);
    final notifier = ref.read(listFilterProvider.notifier);
    final settings = ref.read(settingsProvider.notifier);
    final cs = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    Widget section(String title, Widget child) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [TrawlSectionHeader(title: title), child],
    );

    return TrawlBottomSheet(
      title: 'Filter and sort',
      bodyPadding: const EdgeInsets.fromLTRB(TrawlSpace.screenMargin, TrawlSpace.xs, TrawlSpace.screenMargin, TrawlSpace.lg),
      actions: Padding(
        padding: const EdgeInsets.fromLTRB(TrawlSpace.screenMargin, 0, TrawlSpace.screenMargin, TrawlSpace.xl),
        child: Row(
          spacing: TrawlSpace.sm,
          children: [
            Expanded(
              child: AppButton(
                label: 'Reset',
                type: AppButtonType.outline,
                horizontalPadding: TrawlSpace.lg,
                onPressed: () {
                  notifier.reset();
                  settings.setSetting('ui.sortOrder', 'newest');
                  settings.setSetting('ui.groupBy', 'none');
                },
              ),
            ),
            Expanded(
              flex: 2,
              child: AppButton(
                label: 'Show ${countWord(count, 'download')}',
                type: AppButtonType.primary,
                horizontalPadding: TrawlSpace.lg,
                fitLabel: true,
                onPressed: () => Navigator.of(context).pop(),
              ),
            ),
          ],
        ),
      ),
      child: Column(
        spacing: TrawlSpace.lg,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          section(
            'Sort by',
            Wrap(
              spacing: TrawlSpace.sm,
              runSpacing: TrawlSpace.sm,
              children: [
                for (final (s, label) in _sorts)
                  TrawlChip(label: label, selected: sort == s, onTap: () => settings.setSetting('ui.sortOrder', s.name)),
              ],
            ),
          ),
          section(
            'Group by',
            TrawlButtonGroup<String>(
              options: [for (final (v, l) in _groups) TrawlButtonOption(value: v, label: l)],
              selected: group,
              onChanged: (v) => settings.setSetting('ui.groupBy', v),
            ),
          ),
          section(
            'Type',
            Wrap(
              spacing: TrawlSpace.sm,
              runSpacing: TrawlSpace.sm,
              children: [
                for (final (k, label, icon) in typeChips)
                  TrawlChip(
                    label: label,
                    icon: icon,
                    selected: f.kinds.contains(k),
                    onTap: () => notifier.update((s) => s.copyWith(kinds: {...s.kinds}..toggle(k))),
                  ),
              ],
            ),
          ),
          TrawlGroup(
            color: cs.surfaceContainerHigh,
            children: [
              MergeSemantics(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: TrawlSpace.lg, vertical: TrawlSpace.sm),
                  child: Row(
                    children: [
                      Expanded(child: Text('Only with errors', style: text.titleMedium)),
                      Switch(value: f.onlyErrors, onChanged: (v) => notifier.update((s) => s.copyWith(onlyErrors: v))),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

extension _Toggle<T> on Set<T> {
  void toggle(T v) => contains(v) ? remove(v) : add(v);
}
