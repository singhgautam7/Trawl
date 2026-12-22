// The small torrent sheets: nobody is sharing (T5), add trackers, seeding limits (T4).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/channel/api.g.dart';
import '../../core/data/apis.dart';
import '../../core/data/torrents.dart';
import '../../core/errors/error_table.dart';
import '../../core/settings/settings_store.dart';
import '../../core/theme/app_theme.dart';
import '../../shared/widgets/app_button.dart';
import '../../shared/widgets/trawl_list.dart';
import '../add/field_pages.dart';
import '../add/kit.dart';
import '../details/details_actions.dart';

/// Board T5.
Future<void> showNobodySharing(BuildContext context, int id) => showSheet<void>(
  context,
  (_) => Consumer(
    builder: (context, ref, _) {
      // "Nobody is sharing this right now. Trawl will keep looking."
      final words = errorFor('E-56').message.split('. ');
      return KitSheet(
        title: words.first,
        leading: const TrawlIconTile(icon: Icons.group_off_rounded, tone: TrawlTone.neutral),
        actions: sheetButtons(
          secondary: FixButton.pause.label,
          onSecondary: () async {
            final r = await ref.read(downloadsApiProvider).pause([id]);
            if (context.mounted && reportResult(context, r)) Navigator.of(context).pop();
          },
          primary: FixButton.addTrackers.label,
          onPrimary: () async {
            if (await addTrackers(context, ref, id) && context.mounted) Navigator.of(context).pop();
          },
        ),
        child: Text(
          words.skip(1).join('. '),
          style: Theme.of(context).textTheme.bodyLarge!.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
      );
    },
  ),
);

/// Asks for tracker addresses, one per line. True when they were added.
Future<bool> addTrackers(BuildContext context, WidgetRef ref, int id) async {
  final api = ref.read(torrentsApiProvider);
  final v = await showFieldPage(
    context,
    title: FixButton.addTrackers.label,
    action: 'Add',
    note: 'One address on each line.',
    fields: [const FieldSpec('Trackers', mono: true, lines: 4)],
  );
  if (v == null || v.first.isEmpty) return false;
  final r = await api.addTrackers(id, v.first);
  return context.mounted && reportResult(context, r);
}

/// Board T4: the limits of one torrent.
Future<void> showTorrentLimits(BuildContext context, int id, SeedLimits limits) =>
    showSheet<void>(context, (_) => _LimitsSheet(id: id, limits: limits));

/// Where the sliders stop. 0 is no limit; the catalogue's limits bound the settings.
const _ratioStops = <num>[0, 0.5, 1, 1.5, 2, 3, 5, 10, 20];
const _minuteStops = <num>[0, 30, 60, 120, 240, 480, 1440, 10080];

/// "1.0", "120 min" or "No limit".
String ratioLimit(double r) => r <= 0 ? 'No limit' : r.toStringAsFixed(1);
String minuteLimit(int m) => m <= 0 ? 'No limit' : '$m min';

class _LimitsSheet extends ConsumerStatefulWidget {
  const _LimitsSheet({required this.id, required this.limits});
  final int id;
  final SeedLimits limits;

  @override
  ConsumerState<_LimitsSheet> createState() => _LimitsSheetState();
}

class _LimitsSheetState extends ConsumerState<_LimitsSheet> {
  late var _enabled = widget.limits.enabled;
  late var _ratio = widget.limits.ratio;
  late var _minutes = widget.limits.minutes;
  late var _wifi = widget.limits.wifiOnly;

  /// The stops, with the value the torrent has now among them.
  late final _ratios = ({..._ratioStops, _ratio}.toList()..sort());
  late final _times = ({..._minuteStops, _minutes}.toList()..sort());

  Future<void> _save() async {
    final r = await ref.read(torrentsApiProvider).setLimits(
      widget.id,
      SeedLimits(enabled: _enabled, ratio: _ratio, minutes: _minutes, wifiOnly: _wifi),
    );
    if (!mounted || !reportResult(context, r)) return;
    ref.invalidate(torrentDetailsProvider(widget.id));
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final catalog = ref.read(catalogProvider);
    Widget card(String key, bool value, ValueChanged<bool> on) =>
        group([SwitchRow(title: catalog[key].label, subtitle: catalog[key].sub, value: value, onChanged: on)]);
    Widget slider(String label, String shown, List<num> stops, num value, ValueChanged<num> on) {
      final tt = Theme.of(context).textTheme;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            spacing: TrawlSpace.md,
            children: [
              Expanded(child: Text(label, style: tt.titleMedium)),
              Text(shown, style: tt.titleMedium!.copyWith(color: Theme.of(context).colorScheme.primary)),
            ],
          ),
          Slider(
            padding: const EdgeInsets.symmetric(vertical: TrawlSpace.md),
            max: (stops.length - 1).toDouble(),
            divisions: stops.length - 1,
            value: stops.indexOf(value).toDouble(),
            semanticFormatterCallback: (_) => '$label $shown',
            onChanged: _enabled ? (i) => on(stops[i.round()]) : null,
          ),
        ],
      );
    }

    return KitSheet(
      title: 'Seeding limits',
      description: 'Whichever comes first. This torrent only.',
      actions: AppButton(label: 'Save', type: AppButtonType.primary, fullWidth: true, onPressed: _save),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: TrawlSpace.lg,
        children: [
          card('tr.seed', _enabled, (v) => setState(() => _enabled = v)),
          slider('Stop at ratio', ratioLimit(_ratio), _ratios, _ratio, (v) => setState(() => _ratio = v.toDouble())),
          slider('Stop after', minuteLimit(_minutes), _times, _minutes, (v) => setState(() => _minutes = v.toInt())),
          card('tr.seedWifiOnly', _wifi, (v) => setState(() => _wifi = v)),
        ],
      ),
    );
  }
}
