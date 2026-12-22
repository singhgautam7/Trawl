import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/routes.dart';
import '../../core/data/apis.dart';
import '../../core/data/events.dart';
import '../../core/errors/error_table.dart';
import '../../core/settings/settings_store.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/breakpoints.dart';
import '../../shared/widgets/app_button.dart';
import '../../shared/widgets/trawl_app_bar.dart';
import '../../shared/widgets/trawl_list.dart';
import '../add/kit.dart';

/// What Trawl asks for and why (board Permissions). Notification and battery text say they
/// are used only for downloads (decision D5).
class PermissionsPage extends ConsumerWidget {
  const PermissionsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(systemStateProvider).valueOrNull;
    final system = ref.read(systemApiProvider);
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      body: TrawlHeaderPage(
        header: const TrawlAppBar(title: 'Permissions', showBack: true, showBrand: false),
        body: ListView(
          padding: EdgeInsets.fromLTRB(20, 0, 20, systemNavBarInset(context) + TrawlSpace.xxl),
          children: [
            TrawlHeaderPage.gap(),
            Text('Trawl asks for as little as it can. Each one is your choice.', style: tt.bodyMedium!.copyWith(color: cs.onSurfaceVariant)),
            const SizedBox(height: TrawlSpace.sectionGap),
            if (s != null) ...[
              const PermissionCards(),
              const SizedBox(height: TrawlSpace.md),
              PermissionCard(
                icon: Icons.folder_rounded,
                title: 'Download folder',
                on: s.folderOk,
                text: 'Download/Trawl needs no permission. A folder of your own needs one, only for that folder.',
                button: 'Change folder',
                onButton: () async {
                  final p = await system.pickFolder();
                  // A refused folder comes back with an empty uri: keep the one in use.
                  if (p != null && p.uri.isNotEmpty) await ref.read(settingsProvider.notifier).setSetting('fs.defaultFolder', p.uri);
                },
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Notifications, background running and exact alarms, each with its reason. Shared by
/// this screen and the first run. The state follows Android: Kotlin sends it on resume.
class PermissionCards extends ConsumerStatefulWidget {
  const PermissionCards({super.key});

  @override
  ConsumerState<PermissionCards> createState() => _PermissionCardsState();
}

class _PermissionCardsState extends ConsumerState<PermissionCards> {
  // Android stops showing its prompt after a refusal or two, so the button then
  // leads to the settings page instead of doing nothing.
  var _refused = false;

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(systemStateProvider).valueOrNull;
    if (s == null) return const SizedBox.shrink();
    final system = ref.read(systemApiProvider);
    return Column(
      spacing: TrawlSpace.md,
      children: [
        PermissionCard(
          icon: Icons.notifications_rounded,
          title: 'Notifications',
          on: s.notifications,
          text: 'Shows speed, time left and results while Trawl is closed. Used only for downloads.',
          button: s.notifications || _refused ? 'Open settings' : 'Turn on',
          onButton: () async {
            if (s.notifications || _refused) return system.openSettings('notifications');
            final ok = await system.requestNotifications();
            if (!ok && mounted) setState(() => _refused = true);
          },
        ),
        PermissionCard(
          icon: Icons.battery_charging_full_rounded,
          title: 'Let Trawl run in the background',
          on: s.batteryUnrestricted,
          text:
              'Some phones stop long downloads to save battery. This opens Android\u2019s battery page, where you choose Unrestricted. Used only for downloads.',
          button: 'Open battery settings',
          onButton: () => system.openSettings('battery'),
        ),
        PermissionCard(
          icon: Icons.alarm_rounded,
          title: 'Start at the time you pick',
          on: s.exactAlarm,
          text: 'Exact alarms let a scheduled download start on time. Without them it can start late. Used only for downloads.',
          button: s.exactAlarm ? 'Open settings' : 'Allow exact alarms',
          onButton: () => system.openSettings('exactAlarm'),
        ),
      ],
    );
  }
}

class PermissionCard extends StatelessWidget {
  const PermissionCard({
    super.key,
    required this.icon,
    required this.title,
    required this.on,
    required this.text,
    required this.button,
    required this.onButton,
  });
  final IconData icon;
  final String title;
  final bool on;
  final String text;
  final String button;
  final VoidCallback onButton;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return TrawlCard(
      padding: const EdgeInsets.all(TrawlSpace.cardPadding),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            spacing: TrawlSpace.lg,
            children: [
              TrawlIconTile(icon: icon),
              Expanded(child: Text(title, style: tt.titleMedium)),
              TrawlPill(label: on ? 'On' : 'Off', tone: on ? TrawlTone.completed : TrawlTone.neutral),
            ],
          ),
          const SizedBox(height: TrawlSpace.md),
          Text(text, style: tt.bodyMedium!.copyWith(color: cs.onSurfaceVariant)),
          const SizedBox(height: 14),
          Align(
            alignment: Alignment.centerLeft,
            child: AppButton(label: button, type: on ? AppButtonType.outline : AppButtonType.normal, height: 40, fitLabel: true, onPressed: onButton),
          ),
        ],
      ),
    );
  }
}

/// Board BatteryHelp: three steps to Unrestricted.
class BatteryHelpSheet extends ConsumerWidget {
  const BatteryHelpSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final steps = ['Open battery settings', 'Choose Unrestricted', 'Come back to Trawl'];
    return KitSheet(
      title: 'Keep downloads going',
      leading: const TrawlIconTile(icon: Icons.battery_alert_rounded, tone: TrawlTone.warning),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: TrawlSpace.lg,
        children: [
          Text(errorFor('E-44').message, style: tt.bodyLarge!.copyWith(color: cs.onSurfaceVariant)),
          Column(
            spacing: TrawlSpace.md,
            children: [
              for (final (i, t) in steps.indexed)
                Row(
                  spacing: TrawlSpace.md,
                  children: [
                    CircleAvatar(
                      radius: 14,
                      backgroundColor: cs.secondaryContainer,
                      child: Text('${i + 1}', style: tt.labelLarge!.copyWith(color: cs.onSecondaryContainer)),
                    ),
                    Expanded(child: Text(t, style: tt.bodyMedium)),
                  ],
                ),
            ],
          ),
          Text('Used only for downloads.', style: tt.bodySmall!.copyWith(color: cs.onSurfaceVariant)),
          stackedButtons([
            (
              FixButton.fixBackground.label,
              () {
                ref.read(systemApiProvider).openSettings('battery');
                context.canPop() ? context.pop() : context.go(Routes.home);
              },
            ),
            (FixButton.notNow.label, () => context.canPop() ? context.pop() : context.go(Routes.home)),
          ]),
        ],
      ),
    );
  }
}
