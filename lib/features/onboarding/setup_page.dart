import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/routes.dart';
import '../../core/channel/api.g.dart' show FileKind;
import '../../core/data/apis.dart';
import '../../core/data/events.dart';
import '../../core/format/format.dart';
import '../../core/settings/settings_store.dart';
import '../../core/theme/app_theme.dart' hide FileKind;
import '../../core/utils/breakpoints.dart';
import '../../shared/widgets/app_button.dart';
import '../../shared/widgets/trawl_button_group.dart';
import '../../shared/widgets/trawl_list.dart';
import '../add/kit.dart';

/// Board O2, with the explainer (O3) and the refused folder (O4) as sheets.
class SetupPage extends ConsumerWidget {
  const SetupPage({super.key});

  Future<void> _folder(BuildContext context, WidgetRef ref) async {
    final p = await ref.read(systemApiProvider).pickFolder();
    if (p == null || !context.mounted) return;
    // ponytail: Kotlin answers a refused tree (the card root, Downloads itself) with an empty uri.
    if (p.uri.isEmpty) {
      await showSheet<void>(context, (_) => _RefusedSheet(onPick: () => _folder(context, ref)));
      return;
    }
    await ref.read(settingsProvider.notifier).setSetting('fs.defaultFolder', p.uri);
  }

  Future<void> _notify(BuildContext context, WidgetRef ref) async {
    final go = await showSheet<bool>(context, (_) => const _NotifySheet());
    if (go == true) await ref.read(systemApiProvider).requestNotifications();
  }

  Future<void> _finish(BuildContext context, WidgetRef ref) async {
    await ref.read(onboardedProvider.notifier).finish();
    if (context.mounted) context.go(Routes.home);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(systemStateProvider).valueOrNull;
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final typed = ref.watch(settingProvider('fs.useTypeFolders')) == true;
    final theme = ref.watch(settingProvider('ui.theme')) as String;
    final folder = (ref.watch(settingProvider('fs.defaultFolder')) as String?) ?? '';
    return Scaffold(
      body: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 60, 20, 24),
              children: [
                Text('Set up Trawl', style: tt.headlineMedium),
                Text('You can change all of this later.', style: tt.bodyMedium!.copyWith(color: cs.onSurfaceVariant)),
                const SizedBox(height: 24),
                sectionHeader('Save to'),
                group([
                  KitRow(
                    leading: const TrawlIconTile(icon: Icons.folder_rounded),
                    title: softPath(folder.isEmpty ? (s?.folderLabel ?? 'Download/Trawl') : (s?.folderLabel ?? folder)),
                    titleLines: 2,
                    subtitle: s == null ? null : '${formatBytes(s.freeBytes)} free${folder.isEmpty ? ', no permission needed' : ''}',
                  ),
                  KitRow(
                    title: 'Choose another folder',
                    subtitle: 'A folder of yours, or an SD card',
                    trailing: const TrawlChevron(),
                    onTap: () => _folder(context, ref),
                  ),
                  SwitchRow(
                    title: 'Sort into folders by type',
                    subtitle: 'Videos, Music, Documents and more',
                    value: typed,
                    onChanged: (v) => ref.read(settingsProvider.notifier).setSetting('fs.useTypeFolders', v),
                  ),
                ]),
                const SizedBox(height: 24),
                sectionHeader('Theme'),
                TrawlButtonGroup<String>(
                  height: 48,
                  showCheck: false,
                  options: const [
                    TrawlButtonOption(value: 'light', label: 'Light'),
                    TrawlButtonOption(value: 'dark', label: 'Dark'),
                    TrawlButtonOption(value: 'system', label: 'System'),
                  ],
                  selected: theme,
                  onChanged: (v) => ref.read(settingsProvider.notifier).setSetting('ui.theme', v),
                ),
                const SizedBox(height: 24),
                sectionHeader('Notifications'),
                group([
                  KitRow(
                    leading: const TrawlIconTile(icon: Icons.notifications_rounded),
                    title: 'Show progress',
                    subtitle: 'Speed and time left',
                    trailing: s?.notifications == true
                        ? Icon(Icons.check_circle_rounded, color: context.trawl.completed)
                        : AppButton(label: 'Turn on', type: AppButtonType.normal, height: 40, onPressed: () => _notify(context, ref)),
                  ),
                  if (s != null && !s.batteryUnrestricted)
                    KitRow(
                      leading: const TrawlIconTile(icon: Icons.battery_charging_full_rounded),
                      title: 'Keep downloads going',
                      subtitle: 'Used only for downloads',
                      trailing: AppButton(
                        label: 'Set up',
                        type: AppButtonType.normal,
                        height: 40,
                        onPressed: () => context.push(Routes.batteryHelp),
                      ),
                    ),
                ]),
              ],
            ),
          ),
          Container(
            padding: EdgeInsets.fromLTRB(20, 24, 20, systemNavBarInset(context) + 24),
            decoration: BoxDecoration(
              gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment(0, -0.4), colors: [cs.surface.withValues(alpha: 0), cs.surface]),
            ),
            child: Row(
              spacing: TrawlSpace.sm,
              children: [
                AppButton(label: 'Back', type: AppButtonType.outline, onPressed: () => context.canPop() ? context.pop() : context.go(Routes.welcome)),
                Expanded(child: AppButton(label: 'Start using Trawl', type: AppButtonType.primary, fullWidth: true, onPressed: () => _finish(context, ref))),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _NotifySheet extends StatelessWidget {
  const _NotifySheet();

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return KitSheet(
      title: 'See progress outside the app',
      actions: sheetButtons(
        secondary: 'Not now',
        onSecondary: () => Navigator.of(context).pop(false),
        primary: 'Continue',
        onPrimary: () => Navigator.of(context).pop(true),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 16,
        children: [
          Text(
            'Trawl shows speed and time left in a notification, so you can close the app. Android will ask you to allow it next. Used only for downloads.',
            style: Theme.of(context).textTheme.bodyLarge!.copyWith(color: cs.onSurfaceVariant),
          ),
          TrawlGroup(
            color: cs.surfaceContainerHigh,
            children: [
              KitRow(
                leading: kindTile(FileKind.program),
                title: 'ubuntu-24.04.2-desktop\u2026',
                subtitle: '8.4 MB/s, 4 min left',
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _RefusedSheet extends StatelessWidget {
  const _RefusedSheet({required this.onPick});
  final VoidCallback onPick;

  @override
  Widget build(BuildContext context) => KitSheet(
    title: 'Android doesn\u2019t allow this folder',
    leading: const TrawlIconTile(icon: Icons.warning_amber_rounded, tone: TrawlTone.warning),
    actions: sheetButtons(
      secondary: 'Use default',
      onSecondary: () => Navigator.of(context).pop(),
      primary: 'Choose folder',
      onPrimary: () {
        Navigator.of(context).pop();
        onPick();
      },
    ),
    child: Text(
      'Pick a folder inside it instead, or keep Download/Trawl.',
      style: Theme.of(context).textTheme.bodyLarge!.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
    ),
  );
}
