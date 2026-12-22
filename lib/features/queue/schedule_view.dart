import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/routes.dart';
import '../../core/channel/api.g.dart';
import '../../core/data/apis.dart';
import '../../core/data/events.dart';
import '../../core/errors/error_table.dart';
import '../../core/format/format.dart';
import '../../core/settings/settings_store.dart';
import '../../core/theme/app_theme.dart' hide FileKind;
import '../../shared/widgets/error_banner.dart';
import '../../shared/widgets/trawl_list.dart';
import '../add/kit.dart';
import 'queue_data.dart';
import 'queue_page.dart';
import 'queue_sheets.dart';
import 'schedule_pick_sheet.dart';

/// The Schedule tab (boards Q2, Q3).
class ScheduleView extends ConsumerStatefulWidget {
  const ScheduleView({super.key});

  @override
  ConsumerState<ScheduleView> createState() => _ScheduleViewState();
}

class _ScheduleViewState extends ConsumerState<ScheduleView> {
  var _hideExact = false;
  var _hideBattery = false;

  Object? _s(String k) => ref.watch(settingProvider(k));
  Future<bool> _set(String k, Object? v) => ref.read(settingsProvider.notifier).setSetting(k, v);

  Future<void> _pickTime(String key) async {
    final cur = _s(key) as int;
    final t = await showTimePicker(context: context, initialTime: TimeOfDay(hour: cur ~/ 60, minute: cur % 60));
    if (t != null) _set(key, t.hour * 60 + t.minute);
  }

  String _next(ScheduleState? s, bool crosses) {
    if (s?.nextStart == null) return 'Off';
    final d = DateTime.fromMillisecondsSinceEpoch(s!.nextStart!);
    final n = DateTime.now();
    final today = DateTime(n.year, n.month, n.day);
    final days = DateTime(d.year, d.month, d.day).difference(today).inDays;
    final word = days == 0 ? (crosses ? 'tonight' : 'today') : (days == 1 ? 'tomorrow' : formatDate(s.nextStart!).split(',').first);
    return 'Next: $word, ${formatClock(s.nextStart!)}';
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final cat = ref.read(catalogProvider);
    final sched = ref.watch(scheduleStateProvider).valueOrNull;
    final sys = ref.watch(systemStateProvider).valueOrNull;
    final enabled = _s('q.schedule.enabled') == true;
    final start = _s('q.schedule.start') as int;
    final stop = _s('q.schedule.stop') as int;
    final days = ((_s('q.schedule.days') as List?) ?? const []).cast<int>();
    final exact = _s('q.schedule.exact') == true;
    final crosses = start > stop;
    final everyDay = days.length == 7;
    final ids = ref.watch(scheduledIdsProvider);
    final limit = (_s('dl.speedLimit') as num).round();
    final dayOpts = cat['q.schedule.days'].options;
    final warn = <Widget>[
      if (exact && sched != null && !sched.exactAllowed && !_hideExact)
        ErrorBanner(
          tone: ErrorBannerTone.warning,
          message: errorFor('E-19').variants['alarm']!,
          actions: [
            ErrorBannerAction('Allow exact time', () => ref.read(systemApiProvider).openSettings('exactAlarm')),
            ErrorBannerAction(FixButton.notNow.label, () => setState(() => _hideExact = true)),
          ],
        ),
      if (enabled && sys != null && !sys.batteryUnrestricted && !_hideBattery)
        ErrorBanner(
          tone: ErrorBannerTone.warning,
          message: errorFor('E-44').message,
          actions: [
            ErrorBannerAction(FixButton.fixBackground.label, () => context.push(Routes.batteryHelp)),
            ErrorBannerAction(FixButton.notNow.label, () => setState(() => _hideBattery = true)),
          ],
        ),
    ];
    Widget time(String label, int v, String key) => Expanded(
      child: Material(
        color: cs.surfaceContainerHigh,
        borderRadius: TrawlShape.largeR,
        child: InkWell(
          borderRadius: TrawlShape.largeR,
          onTap: () => _pickTime(key),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: tt.bodySmall!.copyWith(color: cs.onSurfaceVariant)),
                Text(formatMinutes(v), style: tt.titleLarge),
              ],
            ),
          ),
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 20,
      children: [
        ...warn,
        DecoratedBox(
          decoration: BoxDecoration(color: cs.surfaceContainer, borderRadius: TrawlShape.cardR, border: Border.all(color: cs.outlineVariant)),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 20,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(everyDay ? (crosses ? 'Every night' : 'Every day') : 'On chosen days', style: tt.titleMedium),
                          Text(enabled ? _next(sched, crosses) : 'Off', style: tt.bodyMedium!.copyWith(color: cs.onSurfaceVariant)),
                        ],
                      ),
                    ),
                    Semantics(
                      label: 'Schedule',
                      child: Switch(value: enabled, onChanged: (v) => _set('q.schedule.enabled', v)),
                    ),
                  ],
                ),
                Row(spacing: TrawlSpace.sm, children: [time('Start', start, 'q.schedule.start'), time('Stop', stop, 'q.schedule.stop')]),
                _ScheduleBar(start: start, stop: stop),
                Row(
                  spacing: 6,
                  children: [
                    for (final o in dayOpts)
                      Expanded(
                        child: Semantics(
                          label: o.label,
                          selected: days.contains(o.value),
                          button: true,
                          child: Material(
                            color: days.contains(o.value) ? cs.primary : cs.surfaceContainerHigh,
                            borderRadius: days.contains(o.value) ? TrawlShape.mediumR : TrawlShape.fullR,
                            child: InkWell(
                              borderRadius: TrawlShape.fullR,
                              onTap: () {
                                final v = o.value as int;
                                final next = days.contains(v) ? ([...days]..remove(v)) : ([...days, v]..sort());
                                if (next.isNotEmpty) _set('q.schedule.days', next);
                              },
                              child: SizedBox(
                                height: 44,
                                child: Center(
                                  child: Text(
                                    o.label[0],
                                    style: tt.labelLarge!.copyWith(color: days.contains(o.value) ? cs.onPrimary : cs.onSurface),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
        group([
          SwitchRow(title: 'Wi-Fi only', subtitle: 'Waits if there is no Wi-Fi', value: _s('q.schedule.wifiOnly') == true, onChanged: (v) => _set('q.schedule.wifiOnly', v)),
          KitRow(
            title: 'Speed limit',
            trailing: Row(mainAxisSize: MainAxisSize.min, spacing: 8, children: [
              Text(limit == 0 ? 'Off' : formatSpeed(limit), style: tt.bodyMedium!.copyWith(color: cs.onSurfaceVariant)),
              const TrawlChevron(),
            ]),
            onTap: () => showGlobalLimit(context),
          ),
          SwitchRow(title: 'Start at the exact minute', subtitle: 'Off: within about 10 minutes', value: exact, onChanged: (v) => _set('q.schedule.exact', v)),
        ]),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            sectionHeader(
              'On the schedule',
              trailing: TrawlSectionAction(label: 'Add downloads', onTap: () => showSchedulePick(context)),
            ),
            if (ids.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text('Nothing is on the schedule yet.', style: tt.bodyMedium!.copyWith(color: cs.onSurfaceVariant)),
              )
            else
              QueueList(ids: ids),
          ],
        ),
      ],
    );
  }
}

/// The night window on a 24-hour line (component ScheduleBar).
class _ScheduleBar extends StatelessWidget {
  const _ScheduleBar({required this.start, required this.stop});
  final int start;
  final int stop;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Semantics(
      label: 'Runs from ${formatMinutes(start)} to ${formatMinutes(stop)}',
      child: ExcludeSemantics(
        child: SizedBox(
          height: 8,
          child: CustomPaint(painter: _BarPainter(start / 1440, stop / 1440, cs.primary, cs.surfaceContainerHighest)),
        ),
      ),
    );
  }
}

class _BarPainter extends CustomPainter {
  _BarPainter(this.a, this.b, this.on, this.off);
  final double a, b;
  final Color on, off;

  @override
  void paint(Canvas c, Size s) {
    final r = RRect.fromRectAndRadius(Offset.zero & s, Radius.circular(s.height / 2));
    c.drawRRect(r, Paint()..color = off);
    c.save();
    c.clipRRect(r);
    final p = Paint()..color = on;
    if (a <= b) {
      c.drawRect(Rect.fromLTRB(a * s.width, 0, b * s.width, s.height), p);
    } else {
      c.drawRect(Rect.fromLTRB(a * s.width, 0, s.width, s.height), p);
      c.drawRect(Rect.fromLTRB(0, 0, b * s.width, s.height), p);
    }
    c.restore();
  }

  @override
  bool shouldRepaint(_BarPainter o) => o.a != a || o.b != b || o.on != on || o.off != off;
}
