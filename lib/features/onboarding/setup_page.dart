import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/data/apis.dart';
import '../../core/data/events.dart';
import '../../core/format/format.dart';
import '../../core/settings/settings_store.dart';
import '../../core/theme/app_theme.dart' hide FileKind;
import '../../shared/widgets/trawl_button_group.dart';
import '../../shared/widgets/trawl_list.dart';
import '../add/kit.dart';
import 'onboarding_flow.dart';

/// Step 2 (board O2), with the refused folder (O4) as a sheet.
class SetupStep extends ConsumerWidget {
  const SetupStep({super.key});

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

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(systemStateProvider).valueOrNull;
    final typed = ref.watch(settingProvider('fs.useTypeFolders')) == true;
    final theme = ref.watch(settingProvider('ui.theme')) as String;
    final folder = (ref.watch(settingProvider('fs.defaultFolder')) as String?) ?? '';
    return ListView(
      padding: stepPadding,
      children: [
        const StepHeader('Set up Trawl', 'You can change all of this later.'),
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
          MergeSemantics(
            child: TrawlListRow(
              title: 'Sort into folders by type',
              subtitle: 'Videos, Music, Documents and more',
              titleLines: 2,
              subtitleLines: 2,
              onTap: () => ref.read(settingsProvider.notifier).setSetting('fs.useTypeFolders', !typed),
              trailing: Switch(value: typed, onChanged: (v) => ref.read(settingsProvider.notifier).setSetting('fs.useTypeFolders', v)),
            ),
          ),
        ]),
        const SizedBox(height: TrawlSpace.xl),
        sectionHeader('Theme'),
        TrawlButtonGroup<String>(
          height: TrawlSpace.tapTarget,
          showCheck: false,
          options: const [
            TrawlButtonOption(value: 'light', label: 'Light'),
            TrawlButtonOption(value: 'dark', label: 'Dark'),
            TrawlButtonOption(value: 'system', label: 'System'),
          ],
          selected: theme,
          onChanged: (v) => ref.read(settingsProvider.notifier).setSetting('ui.theme', v),
        ),
      ],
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
