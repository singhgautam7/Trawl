import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/channel/api.g.dart';
import '../../core/data/downloads.dart';
import '../../core/settings/settings_store.dart';

/// Tab keys of `ui.listTabs`, with the words on the tab and the contract tab.
const listTabDefs = <String, (String, ListTab)>{
  'all': ('All', ListTab.all),
  'downloading': ('Downloading', ListTab.downloading),
  'queued': ('Queued', ListTab.queued),
  'paused': ('Paused', ListTab.paused),
  'finished': ('Downloaded', ListTab.finished),
  'failed': ('Failed', ListTab.failed),
  'scheduled': ('Scheduled', ListTab.scheduled),
  'missing': ('Missing file', ListTab.missing),
};

/// The tabs the person chose, in the order of [listTabDefs]. All is always there.
final listTabsProvider = Provider<List<ListTab>>((ref) {
  final chosen = ((ref.watch(settingProvider('ui.listTabs')) as List?) ?? const ['all']).toSet()..add('all');
  return [
    for (final e in listTabDefs.entries)
      if (chosen.contains(e.key)) e.value.$2,
  ];
});

/// What the list shows besides the tab and the sort, which are kept as settings.
class ListFilter {
  const ListFilter({this.tab = ListTab.all, this.kinds = const {}, this.onlyErrors = false, this.text = ''});
  final ListTab tab;
  final Set<FileKind> kinds;
  final bool onlyErrors;
  final String text;

  bool get filtered => kinds.isNotEmpty || onlyErrors;

  ListFilter copyWith({ListTab? tab, Set<FileKind>? kinds, bool? onlyErrors, String? text}) => ListFilter(
    tab: tab ?? this.tab,
    kinds: kinds ?? this.kinds,
    onlyErrors: onlyErrors ?? this.onlyErrors,
    text: text ?? this.text,
  );
}

class ListFilterNotifier extends Notifier<ListFilter> {
  @override
  ListFilter build() => const ListFilter();

  void update(ListFilter Function(ListFilter) f) => state = f(state);
  void reset() => state = ListFilter(tab: state.tab, text: state.text);
}

final listFilterProvider = NotifierProvider<ListFilterNotifier, ListFilter>(ListFilterNotifier.new);

SortBy sortFromSetting(Object? v) => SortBy.values.where((s) => s.name == v).firstOrNull ?? SortBy.newest;

/// The query for the list on screen.
final listQueryProvider = Provider<DlQuery>((ref) {
  final f = ref.watch(listFilterProvider);
  final text = f.text.trim();
  return DlQuery(
    // A search looks in every tab.
    tab: text.isEmpty ? f.tab : ListTab.all,
    sort: sortFromSetting(ref.watch(settingProvider('ui.sortOrder'))),
    kinds: f.kinds.toList()..sort((a, b) => a.index.compareTo(b.index)),
    onlyErrors: f.onlyErrors,
    text: text.isEmpty ? null : text,
  );
});

/// Selection mode. Rows read these, so only the rows whose answer changes rebuild.
final selectingProvider = StateProvider<bool>((ref) => false);
final selectedIdsProvider = StateProvider<Set<int>>((ref) => const {});

/// The selected rows, for the actions that fit them. It changes with their states, not with progress.
final selectedRowsProvider = Provider<List<DlRow>>(
  (ref) => [for (final id in ref.watch(selectedIdsProvider)) ?ref.watch(rowProvider(id))],
);

/// Puts [id] in or takes it out. Taking the last one out ends selection.
void toggleSelected(WidgetRef ref, int id) {
  final s = ref.read(selectedIdsProvider);
  final next = s.contains(id) ? ({...s}..remove(id)) : {...s, id};
  ref.read(selectedIdsProvider.notifier).state = next;
  if (next.isEmpty) ref.read(selectingProvider.notifier).state = false;
}

/// Rows by id for the tab hint: how many match the current filter, for "Show N downloads".
final filteredCountProvider = Provider<int>((ref) => ref.watch(downloadsProvider(ref.watch(listQueryProvider))).valueOrNull?.length ?? 0);
