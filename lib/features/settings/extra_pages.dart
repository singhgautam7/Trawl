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
import '../../shared/widgets/timed_snackbar.dart';
import '../../shared/widgets/trawl_bottom_sheet.dart';
import '../../shared/widgets/trawl_chips.dart';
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

/// Which extensions count as what. Only the person's changes are saved, as `ext:kind,ext:kind`.
class FileTypesPage extends ConsumerWidget {
  const FileTypesPage({super.key});

  static const _key = 'fs.typeMap';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final builtin = {
      for (final MapEntry(key: kind, value: exts) in ref.watch(catalogProvider)[_key].builtin.entries)
        for (final ext in exts.split(' ')) ext: kind,
    };
    final saved = ref.watch(settingProvider(_key)) as String? ?? '';
    final changes = {
      for (final entry in saved.split(','))
        if (entry.split(':') case [final ext, final kind]) ext: kind,
    };
    final kinds = {...builtin, ...changes};

    // Adding an extension that belongs elsewhere moves it; removing one makes it "other".
    void put(String ext, String kind) {
      final next = {...changes, ext: kind};
      if ((builtin[ext] ?? FileKind.other.name) == kind) next.remove(ext);
      writeSetting(context, ref, _key, [for (final e in next.keys.toList()..sort()) '$e:${next[e]}'].join(','));
    }

    return SettingsFrame(
      title: 'Edit file types',
      parent: 'Folders',
      bottom: AppButton(
        label: 'Reset',
        fullWidth: true,
        onPressed: saved.isEmpty ? null : () => writeSetting(context, ref, _key, ''),
      ),
      children: [
        for (final kind in FileKind.values)
          if (kind != FileKind.other)
            SettingsBlock(
              title: kindName(kind),
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: TrawlSpace.lg),
                  child: Wrap(
                    spacing: TrawlSpace.sm,
                    children: [
                      for (final ext in [for (final e in kinds.entries) if (e.value == kind.name) e.key])
                        _Tap(
                          label: 'Remove $ext from ${kindName(kind)}',
                          onTap: () => put(ext, FileKind.other.name),
                          child: TrawlChip(label: ext, onDeleted: () {}),
                        ),
                      _Tap(
                        label: 'Add to ${kindName(kind)}',
                        onTap: () => editText(context, _extension, '', (typed) {
                          final ext = (typed as String).toLowerCase().replaceFirst('.', '');
                          if (_extensionShape.hasMatch(ext)) {
                            put(ext, kind.name);
                          } else {
                            showTrawlSnackBar(context, 'That is not a file extension', isError: true);
                          }
                        }),
                        child: const TrawlChip(label: 'Add', icon: Icons.add_rounded),
                      ),
                    ],
                  ),
                ),
              ],
            ),
      ],
    );
  }
}

/// A chip with a full-height touch target and one label.
class _Tap extends StatelessWidget {
  const _Tap({required this.label, required this.onTap, required this.child});
  final String label;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    onTap: onTap,
    excludeSemantics: true,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: SizedBox(
        height: TrawlSpace.tapTarget,
        child: Center(widthFactor: 1, child: IgnorePointer(child: child)),
      ),
    ),
  );
}

final _extensionShape = RegExp(r'^[a-z0-9_+-]{1,16}$');

/// The sheet's field, shaped like a text setting.
final _extension = SettingDef.fromJson(const {
  'key': 'fs.extension',
  'label': 'Extension',
  'type': 'text',
  'maxLength': 17,
  'page': 'Folders',
  'group': 'Save to',
  'store': 'engine',
});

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
    // Kotlin writes `ad.lists`, which the row one page up counts.
    await guard(context, ref.read(settingsProvider.notifier).loadEngine);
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
