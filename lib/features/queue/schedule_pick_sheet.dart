import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/data/apis.dart';
import '../../core/data/downloads.dart';
import '../../core/format/format.dart';
import '../../core/settings/settings_store.dart';
import '../../shared/widgets/trawl_list.dart';
import '../add/kit.dart';
import 'queue_data.dart';

/// Board Q6: choose which downloads wait for the schedule.
Future<void> showSchedulePick(BuildContext context) => showSheet<void>(context, (_) => const SchedulePickSheet());

class SchedulePickSheet extends ConsumerStatefulWidget {
  const SchedulePickSheet({super.key});

  @override
  ConsumerState<SchedulePickSheet> createState() => _SchedulePickSheetState();
}

class _SchedulePickSheetState extends ConsumerState<SchedulePickSheet> {
  late final Set<int> _on = {
    for (final id in ref.read(scheduledIdsProvider)) id,
  };
  late final Set<int> _was = {..._on};

  @override
  Widget build(BuildContext context) {
    final ids = ref.watch(queueIdsProvider).valueOrNull ?? const [];
    final rows = ref.watch(rowsStoreProvider);
    final auto = ref.watch(settingProvider('q.schedule.autoMark')) == true;
    final added = _on.difference(_was).length;
    return KitSheet(
      title: 'Add to the schedule',
      actions: sheetButtons(
        primary: added == 0 ? 'Done' : 'Add ${countWord(added, 'download')}',
        onPrimary: () async {
          final api = ref.read(downloadsApiProvider);
          final on = _on.difference(_was).toList();
          final off = _was.difference(_on).toList();
          if (on.isNotEmpty) await api.setScheduled(on, true);
          if (off.isNotEmpty) await api.setScheduled(off, false);
          if (context.mounted) Navigator.of(context).pop();
        },
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 16,
        children: [
          group([
            for (final id in ids)
              if (rows[id] case final r?)
                TrawlListRow(
                  minHeight: 56,
                  dense: true,
                  onTap: () => setState(() => _on.contains(id) ? _on.remove(id) : _on.add(id)),
                  leading: ExcludeSemantics(
                    child: Checkbox(value: _on.contains(id), onChanged: (v) => setState(() => v == true ? _on.add(id) : _on.remove(id))),
                  ),
                  title: r.name,
                  subtitle: r.totalBytes > 0 && r.doneBytes > 0 ? formatPair(r.doneBytes, r.totalBytes) : formatBytes(r.totalBytes),
                ),
          ]),
          group([
            SwitchRow(
              title: 'Include new downloads',
              subtitle: 'Anything you add later',
              value: auto,
              onChanged: (v) => ref.read(settingsProvider.notifier).setSetting('q.schedule.autoMark', v),
            ),
          ]),
        ],
      ),
    );
  }
}
