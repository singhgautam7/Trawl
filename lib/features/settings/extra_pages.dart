import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/channel/api.g.dart';
import '../../core/data/apis.dart';
import '../../core/data/events.dart';
import '../../core/errors/error_table.dart';
import '../../core/format/format.dart';
import '../../core/settings/setting_def.dart';
import '../../core/settings/settings_store.dart';
import '../../core/theme/app_theme.dart' hide FileKind;
import '../../shared/widgets/app_button.dart';
import '../../shared/widgets/app_icon_button.dart';
import '../../shared/widgets/settings_section.dart';
import '../../shared/widgets/trawl_bottom_sheet.dart';
import '../../shared/widgets/trawl_empty_state.dart';
import '../../shared/widgets/trawl_skeleton.dart';
import '../add/kit.dart' show kindName, kindTile, showSheet;
import 'setting_actions.dart';
import 'setting_rows.dart';
import 'setting_sheets.dart';
import 'settings_model.dart';
import 'settings_pages.dart';

/// A folder of its own for each file type.
class TypeFoldersPage extends ConsumerWidget {
  const TypeFoldersPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final keys = ref.watch(catalogProvider).byKey.keys.where((k) => k.startsWith('fs.typeFolder.'));
    return SettingsFrame(
      title: 'Folder for each type',
      parent: 'Folders',
      children: [
        SettingsBlock(children: [for (final k in keys) _TypeFolderRow(k)]),
      ],
    );
  }
}

class _TypeFolderRow extends ConsumerWidget {
  const _TypeFolderRow(this.settingKey);
  final String settingKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final def = ref.watch(catalogProvider)[settingKey];
    final value = ref.watch(settingProvider(settingKey)) as String? ?? '';
    final enabled = ref.watch(settingProvider('fs.useTypeFolders')) == true;
    return RowShell(
      label: def.label,
      line: def.display(value),
      enabled: enabled,
      onTap: enabled
          ? () async {
              final uri = await pickFolder(context, ref);
              if (uri != null && context.mounted) await writeSetting(context, ref, settingKey, uri);
            }
          : null,
      trailing: value.isEmpty || !enabled
          ? const Icon(Icons.chevron_right_rounded)
          : AppIconButton(
              icon: Icons.close_rounded,
              semanticLabel: 'Clear ${def.label} folder',
              onPressed: () => writeSetting(context, ref, settingKey, ''),
            ),
    );
  }
}

/// The channel has no call for the type map yet.
class FileTypesPage extends StatelessWidget {
  const FileTypesPage({super.key});

  @override
  Widget build(BuildContext context) => const SettingsFrame(
    title: 'Edit file types',
    parent: 'Folders',
    children: [
      TrawlEmptyState(
        icon: Icons.category_rounded,
        title: 'Not available yet',
        description: 'Trawl sorts files by their extension. Editing the list comes later.',
      ),
    ],
  );
}

final storageUseProvider = FutureProvider.autoDispose<List<KindBytes>>(
  (ref) => ref.watch(systemApiProvider).storageUse(),
);

List<Widget> _loading() => [
  for (var i = 0; i < 3; i++)
    const Padding(
      padding: EdgeInsets.only(bottom: TrawlSpace.md),
      child: TrawlSkeleton(height: TrawlSpace.listItem2),
    ),
];

Widget _failed(VoidCallback retry) => TrawlEmptyState(
  icon: Icons.error_outline_rounded,
  title: errorFor(null).title,
  description: errorFor(null).message,
  actionLabel: 'Try again',
  onAction: retry,
);

class StoragePage extends ConsumerWidget {
  const StoragePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final use = ref.watch(storageUseProvider);
    final sys = ref.watch(systemStateProvider).valueOrNull;
    return SettingsFrame(
      title: 'Storage and cache',
      parent: 'Folders',
      bottom: AppButton(
        label: 'Clear work files',
        fullWidth: true,
        onPressed: () async {
          final done = await guard(context, () async {
            await ref.read(systemApiProvider).clearWorkFiles();
            return true;
          });
          if (done == true && context.mounted) {
            ref.invalidate(storageUseProvider);
            sayResult(context, CommandResult(ok: true), 'Work files cleared');
          }
        },
      ),
      children: [
        if (sys != null)
          SettingsBlock(
            children: [
              RowShell(label: 'Free space', line: '${formatBytes(sys.freeBytes)} of ${formatBytes(sys.totalBytes)}'),
            ],
          ),
        ...use.when(
          skipLoadingOnReload: true,
          loading: _loading,
          error: (_, _) => [_failed(() => ref.invalidate(storageUseProvider))],
          data: (list) => list.isEmpty
              ? const [
                  TrawlEmptyState(
                    icon: Icons.sd_storage_rounded,
                    title: 'Nothing here yet',
                    description: 'Files you download are counted here.',
                  ),
                ]
              : [
                  SettingsBlock(
                    title: 'Downloads',
                    children: [
                      for (final k in list)
                        ListTile(
                          leading: kindTile(k.kind),
                          title: Text(kindName(k.kind)),
                          subtitle: Text(countWord(k.count, 'file')),
                          trailing: Text(formatBytes(k.bytes)),
                        ),
                    ],
                  ),
                ],
        ),
      ],
    );
  }
}

final blockListsProvider = FutureProvider.autoDispose<List<BlockListInfo>>(
  (ref) => ref.watch(browserApiProvider).blockLists(),
);

class BlockListsPage extends ConsumerWidget {
  const BlockListsPage({super.key});

  Future<void> _run(BuildContext context, WidgetRef ref, Future<CommandResult> Function() call, String done) async {
    final r = await guard(context, call);
    if (!context.mounted) return;
    sayResult(context, r, done);
    ref.invalidate(blockListsProvider);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lists = ref.watch(blockListsProvider);
    final api = ref.read(browserApiProvider);
    return SettingsFrame(
      title: 'Block lists',
      parent: 'Ad blocking',
      bottom: AppButton(
        label: 'Add a list',
        type: AppButtonType.primary,
        fullWidth: true,
        onPressed: () => editText(
          context,
          _listAddress,
          '',
          (url) {
            if (url != '') _run(context, ref, () => api.addBlockList(url as String), 'List added');
          },
        ),
      ),
      children: lists.when(
        skipLoadingOnReload: true,
        loading: _loading,
        error: (_, _) => [_failed(() => ref.invalidate(blockListsProvider))],
        data: (all) => all.isEmpty
            ? const [
                TrawlEmptyState(
                  icon: Icons.shield_rounded,
                  title: 'No block lists yet',
                  description: 'Add one by its address.',
                ),
              ]
            : [
                SettingsBlock(
                  children: [
                    for (final l in all)
                      SwitchListTile(
                        key: ValueKey(l.id),
                        title: Text(l.name),
                        subtitle: Text('${countWord(l.rules, 'rule')}, ${l.licence}'),
                        value: l.enabled,
                        onChanged: (on) => _run(context, ref, () => api.setBlockList(l.id, on), on ? 'On' : 'Off'),
                      ),
                  ],
                ),
                AppButton(
                  label: 'Update now',
                  fullWidth: true,
                  onPressed: () => _run(context, ref, api.updateBlockLists, 'Lists updated'),
                ),
              ],
      ),
    );
  }
}

/// The sheet's field, shaped like a text setting.
final _listAddress = SettingDef.fromJson(const {
  'key': 'ad.listUrl',
  'label': 'List address',
  'type': 'text',
  'page': 'Ad blocking',
  'group': 'Blocking',
  'store': 'engine',
});

/// Hosts to block or allow, one on each line.
class MyRulesPage extends ConsumerStatefulWidget {
  const MyRulesPage({super.key});

  @override
  ConsumerState<MyRulesPage> createState() => _MyRulesPageState();
}

class _MyRulesPageState extends ConsumerState<MyRulesPage> {
  late final _text = TextEditingController(text: ref.read(settingProvider('ad.custom')) as String? ?? '');

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // The stored rules may land after the page opens.
    ref.listen(settingProvider('ad.custom'), (old, now) {
      if (_text.text == (old ?? '')) _text.text = now as String? ?? '';
    });
    return SettingsFrame(
      title: 'My rules',
      parent: 'Ad blocking',
      bottom: AppButton(
        label: 'Save',
        type: AppButtonType.primary,
        fullWidth: true,
        onPressed: () async {
          await writeSetting(context, ref, 'ad.custom', _text.text.trim());
          if (context.mounted) sayResult(context, CommandResult(ok: true), 'Rules saved');
        },
      ),
      children: [
        TextField(
          controller: _text,
          minLines: 8,
          maxLines: null,
          autocorrect: false,
          enableSuggestions: false,
          decoration: const InputDecoration(
            labelText: 'One rule on each line',
            hintText: 'ads.example.com',
            helperText: 'Block or allow sites yourself',
            alignLabelWithHint: true,
          ),
        ),
      ],
    );
  }
}

/// Board `SeedLimits`, off until torrents ship.
Future<void> showSeedLimitsSheet(BuildContext context) => showSheet<void>(
  context,
  (_) => Consumer(
    builder: (context, ref, _) => TrawlBottomSheet(
      title: 'Seeding limits',
      description: 'Coming soon',
      child: SettingsBlock(
        children: [
          for (final k in ['tr.seed', 'tr.seedRatio', 'tr.seedMinutes', 'tr.seedWifiOnly'])
            SettingRow(ref.watch(catalogProvider)[k]),
        ],
      ),
    ),
  ),
);

/// The page at [name], built by hand where the catalogue's rows are not enough.
Widget settingsPageNamed(String name, String? highlight) => switch (name) {
  SpecialPages.typeFolders => const TypeFoldersPage(),
  SpecialPages.fileTypes => const FileTypesPage(),
  SpecialPages.storage => const StoragePage(),
  SpecialPages.blockLists => const BlockListsPage(),
  SpecialPages.myRules => const MyRulesPage(),
  _ => SettingsGenericPage(name, highlight: highlight),
};
