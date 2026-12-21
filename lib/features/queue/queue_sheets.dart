import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/routes.dart';
import '../../core/channel/api.g.dart';
import '../../core/data/apis.dart';
import '../../core/data/downloads.dart';
import '../../core/data/events.dart';
import '../../core/errors/error_table.dart';
import '../../core/format/format.dart';
import '../../core/settings/settings_store.dart';
import '../../core/theme/app_theme.dart';
import '../../shared/widgets/animated_amount.dart';
import '../../shared/widgets/trawl_chips.dart';
import '../../shared/widgets/trawl_list.dart';
import '../../shared/widgets/trawl_shape_loader.dart';
import '../add/kit.dart';
import 'queue_data.dart';

/// Board Q7: how many downloads run at once.
Future<void> showAtOnce(BuildContext context) => showSheet<void>(context, (_) => const AtOnceSheet());

class AtOnceSheet extends ConsumerStatefulWidget {
  const AtOnceSheet({super.key});

  @override
  ConsumerState<AtOnceSheet> createState() => _AtOnceSheetState();
}

class _AtOnceSheetState extends ConsumerState<AtOnceSheet> {
  double? _drag;

  @override
  Widget build(BuildContext context) {
    final def = ref.read(catalogProvider)['dl.maxConcurrent'];
    final saved = (ref.watch(settingProvider('dl.maxConcurrent')) as num).toDouble();
    final v = _drag ?? saved;
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return KitSheet(
      title: def.label,
      description: 'The rest wait their turn.',
      actions: sheetButtons(primary: 'Done', onPrimary: () => Navigator.of(context).pop()),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AnimatedValueText(value: v, text: '${v.round()}', style: tt.displayMedium!.copyWith(fontWeight: FontWeight.w700)),
          Semantics(
            label: def.label,
            value: '${v.round()}',
            child: Slider(
              value: v,
              min: def.min!.toDouble(),
              max: def.max!.toDouble(),
              divisions: (def.max! - def.min!).round(),
              onChanged: (x) => setState(() => _drag = x),
              onChangeEnd: (x) {
                ref.read(settingsProvider.notifier).setSetting('dl.maxConcurrent', x.round());
                setState(() => _drag = null);
              },
            ),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('${def.min}', style: tt.bodySmall!.copyWith(color: cs.onSurfaceVariant)),
              Text('${def.max}', style: tt.bodySmall!.copyWith(color: cs.onSurfaceVariant)),
            ],
          ),
        ],
      ),
    );
  }
}

/// The one speed limit for all downloads (the queue's Limit tile and the schedule's Speed limit row).
Future<void> showGlobalLimit(BuildContext context) => showSheet<void>(context, (_) => const _GlobalLimitSheet());

class _GlobalLimitSheet extends ConsumerWidget {
  const _GlobalLimitSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final def = ref.read(catalogProvider)['dl.speedLimit'];
    final now = (ref.watch(settingProvider('dl.speedLimit')) as num).round();
    return KitSheet(
      title: def.label,
      description: def.sub,
      actions: sheetButtons(primary: 'Done', onPrimary: () => Navigator.of(context).pop()),
      child: Wrap(
        spacing: TrawlSpace.sm,
        runSpacing: TrawlSpace.sm,
        children: [
          for (final p in def.presets)
            TrawlChip(
              label: p == 0 ? 'Off' : formatSpeed(p.round()),
              selected: now == p.round(),
              onTap: () => ref.read(settingsProvider.notifier).setSetting('dl.speedLimit', p.round()),
            ),
        ],
      ),
    );
  }
}

/// Board Q4: each reason a download may not be running, with the button that fixes it.
Future<void> showWhyNot(BuildContext context) => showSheet<void>(context, (_) => const WhyNotSheet());

class WhyNotSheet extends ConsumerWidget {
  const WhyNotSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reasons = ref.watch(blockReasonsProvider);
    final n = reasons.valueOrNull?.where((r) => !r.ok).length ?? 0;
    return KitSheet(
      title: 'Why isn\u2019t it running?',
      description: reasons.hasValue ? (n == 0 ? 'Nothing is in the way' : '${countWord(n, 'thing')} to look at') : null,
      child: reasons.when(
        loading: () => const Padding(
          padding: EdgeInsets.symmetric(vertical: TrawlSpace.xl),
          child: Center(child: TrawlShapeLoader(size: 40)),
        ),
        error: (_, _) => Text(errorFor(null).message),
        data: (list) {
          final sorted = [...list.where((r) => !r.ok), ...list.where((r) => r.ok)];
          return group([for (final r in sorted) _ReasonRow(reason: r)]);
        },
      ),
    );
  }
}

class _ReasonRow extends ConsumerWidget {
  const _ReasonRow({required this.reason});
  final BlockReason reason;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final api = ref.read(downloadsApiProvider);
    final system = ref.read(systemApiProvider);
    final sys = ref.watch(systemStateProvider).valueOrNull;
    final rows = ref.watch(rowsStoreProvider).values;
    final n = reason.count;
    final router = GoRouter.of(context);

    void close() => Navigator.of(context).pop();
    Future<void> each(Iterable<int> ids, FixAction a) async {
      for (final id in ids) {
        await api.fix(id, a);
      }
      ref.invalidate(blockReasonsProvider);
    }

    // (icon, title, detail, button label, what the button does)
    final (IconData icon, String title, String detail, String? button, VoidCallback? go) = switch (reason.id) {
      'wifiOnly' => (
        Icons.wifi_rounded,
        reason.ok ? 'Wi\u2011Fi only' : 'Wi\u2011Fi only is on',
        reason.ok ? 'Off' : '${countWord(n, 'download')} ${n == 1 ? 'is' : 'are'} waiting',
        'Use data',
        () => each([for (final r in rows) if (r.waitReason == 'wifi') r.id], FixAction.useMobileDataOnce),
      ),
      'battery' => (
        Icons.battery_alert_rounded,
        reason.ok ? 'Battery' : 'Battery limits',
        reason.ok ? 'Unrestricted' : errorFor('E-44').message,
        'Fix',
        () {
          close();
          router.push(Routes.batteryHelp);
        },
      ),
      'exactAlarm' => (
        Icons.alarm_rounded,
        'Exact alarms',
        reason.ok ? 'Allowed' : 'Trawl may start late',
        'Allow',
        () => system.openSettings('exactAlarm'),
      ),
      'notifications' => (
        Icons.notifications_rounded,
        'Notifications',
        reason.ok ? 'On' : 'Off',
        'Turn on',
        () async {
          await system.requestNotifications();
          ref.invalidate(blockReasonsProvider);
        },
      ),
      'space' => (
        Icons.sd_storage_rounded,
        reason.ok ? 'Free space' : errorFor('E-03').title,
        sys == null ? '' : (reason.ok ? '${formatBytes(sys.freeBytes)} free' : '${formatBytes(sys.freeBytes)} free, not enough'),
        FixButton.freeUpSpace.label,
        () => system.openSettings('storage'),
      ),
      'dataLimit' => (
        Icons.data_usage_rounded,
        'Data limit',
        reason.ok ? 'Not reached' : errorFor('E-47').variants['limit']!,
        FixButton.changeLimit.label,
        () {
          close();
          router.push(Routes.settings);
        },
      ),
      'paused' => (
        Icons.pause_circle_rounded,
        'Paused',
        reason.ok ? 'Nothing is paused' : '${countWord(n, 'download')} paused',
        FixButton.resumeAll.label,
        () async {
          await api.start([for (final r in rows) if (r.state == DlState.paused) r.id]);
          ref.invalidate(blockReasonsProvider);
        },
      ),
      'slots' => (
        Icons.view_list_rounded,
        'Simultaneous downloads',
        reason.ok ? 'Room for more' : '${countWord(n, 'download')} waiting for a free slot',
        'Change',
        () => showAtOnce(context),
      ),
      'offline' => (
        Icons.wifi_off_rounded,
        errorFor('E-01').title,
        reason.ok ? 'Online' : errorFor('E-01').message,
        FixButton.openNetworkSettings.label,
        () => system.openSettings('network'),
      ),
      _ => (Icons.help_outline_rounded, reason.id, '', null, null),
    };

    final warn = !reason.ok;
    return TrawlListRow(
      minHeight: 72,
      leading: TrawlIconTile(icon: icon, tone: warn ? TrawlTone.warning : TrawlTone.completed),
      title: title,
      subtitle: detail,
      subtitleLines: 3,
      trailing: warn && button != null
          ? TrawlChip(label: button, onTap: go, emphasis: true)
          : Icon(Icons.check_circle_rounded, color: context.trawl.completed),
    );
  }
}
