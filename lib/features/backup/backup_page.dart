import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/channel/api.g.dart';
import '../../core/data/apis.dart';
import '../../core/errors/error_table.dart';
import '../../core/format/format.dart';
import '../../core/settings/setting_def.dart';
import '../../core/settings/settings_store.dart';
import '../../core/theme/app_theme.dart';
import '../../shared/widgets/app_button.dart';
import '../../shared/widgets/timed_snackbar.dart';
import '../../shared/widgets/trawl_list.dart';
import '../add/kit.dart' show showSheet;
import '../more/page_kit.dart';
import '../settings/setting_actions.dart';
import '../settings/setting_rows.dart';
import 'backup_sheets.dart';

final lastBackupProvider = FutureProvider.autoDispose<BackupInfo?>((ref) => ref.watch(backupApiProvider).lastBackup());

class BackupPage extends ConsumerStatefulWidget {
  const BackupPage({super.key});

  @override
  ConsumerState<BackupPage> createState() => _BackupPageState();
}

class _BackupPageState extends ConsumerState<BackupPage> {
  var _busy = false;

  BackupApi get _api => ref.read(backupApiProvider);

  Future<void> _run(Future<void> Function() job) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await job();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// True when [r] worked. A cancelled file picker has no error and says nothing.
  bool _ok(BackupResult? r) {
    if (r == null || !mounted) return false;
    if (!r.ok && r.errorId != null) showTrawlSnackBar(context, errorFor(r.errorId).message, isError: true);
    return r.ok;
  }

  /// The chosen sections, without sign-ins unless the file is encrypted.
  List<String> _sections() {
    final chosen = (ref.read(settingProvider('bk.include')) as List?) ?? const [];
    final encrypt = ref.read(settingProvider('bk.encrypt')) == true;
    return [for (final s in chosen) if (s != 'signins' || encrypt) s as String];
  }

  Future<void> _export() => _run(() async {
    String? password;
    if (ref.read(settingProvider('bk.encrypt')) == true) {
      password = await showSheet<String>(context, (_) => const PasswordSheet(confirm: true));
      if (password == null || !mounted) return;
    }
    final ui = {
      for (final d in ref.read(catalogProvider).byKey.values)
        if (d.store == SettingStore.ui && d.hasValue) d.key: ref.read(settingProvider(d.key)),
    };
    final r = await guard(context, () => _api.export(_sections(), password, ui));
    if (!_ok(r) || !mounted) return;
    ref.invalidate(lastBackupProvider);
    showTrawlSnackBar(context, 'Backup saved');
  });

  Future<String?> _askPassword() => showSheet<String>(context, (_) => const PasswordSheet());

  Future<void> _restore() => _run(() async {
    String? password;
    var preview = await guard(context, () => _api.pickAndPreview(null));
    if (preview != null && !preview.ok && preview.info?.encrypted == true && mounted) {
      password = await _askPassword();
      if (password == null || !mounted) return;
      preview = await guard(context, () => _api.pickAndPreview(password));
    }
    if (!_ok(preview)) return;
    final info = preview!.info;
    if (info == null || !mounted) return;
    final choice = await showSheet<(List<String>, bool)>(context, (_) => RestoreSheet(info));
    if (choice == null || !mounted) return;
    if (info.encrypted && password == null) {
      password = await _askPassword();
      if (password == null || !mounted) return;
    }
    final (sections, replace) = choice;
    final r = await guard(context, () => _api.restore(sections, replace, password));
    if (!_ok(r) || !mounted) return;
    final settings = ref.read(settingsProvider.notifier);
    for (final e in (r!.uiSettings ?? const <String, Object?>{}).entries) {
      await settings.setSetting(e.key, e.value);
    }
    if (!mounted) return;
    await guard(context, settings.loadEngine);
    if (mounted) showTrawlSnackBar(context, 'Restored');
  });

  Future<void> _import() => _run(() async {
    final r = await guard(context, _api.importFromOtherApp);
    // A cancelled file picker has no error and says nothing.
    if (mounted && r != null && (r.ok || r.errorId != null)) sayResult(context, r, 'Links added, paused');
  });

  @override
  Widget build(BuildContext context) {
    final def = ref.watch(catalogProvider);
    final include = def['bk.include'];
    final chosen = (ref.watch(settingProvider('bk.include')) as List?) ?? const [];
    final encrypt = ref.watch(settingProvider('bk.encrypt')) == true;
    final folder = ref.watch(settingProvider('bk.autoFolder')) as String? ?? '';
    final canExport = chosen.any((s) => s != 'signins' || encrypt);
    return SubPage(
      title: 'Backup and restore',
      children: [
        const _LastBackupCard(),
        const SizedBox(height: TrawlSpace.xl),
        buttonPair(
          context,
          AppButton(
            label: 'Back up now',
            type: AppButtonType.primary,
            fitLabel: true,
            fullWidth: true,
            onPressed: _busy || !canExport ? null : _export,
          ),
          AppButton(label: 'Restore', fitLabel: true, fullWidth: true, onPressed: _busy ? null : _restore),
        ),
        const SizedBox(height: TrawlSpace.sectionGap),
        TrawlSectionHeader(title: include.label),
        TrawlGroup(
          children: [
            for (final o in include.options)
              CheckRow(
                title: o.label,
                subtitle: o.value == 'signins' && !encrypt ? 'Turn on a password first' : null,
                value: chosen.contains(o.value) && (o.value != 'signins' || encrypt),
                onChanged: o.value == 'signins' && !encrypt
                    ? null
                    : (v) => writeSetting(context, ref, 'bk.include', [
                        for (final other in include.options)
                          if (other.value == o.value ? v : chosen.contains(other.value)) other.value,
                      ]),
              ),
          ],
        ),
        const SizedBox(height: TrawlSpace.sectionGap),
        const TrawlSectionHeader(title: 'Automatic'),
        TrawlGroup(
          children: [
            SettingRow(def['bk.auto']),
            RowShell(
              label: def['bk.autoFolder'].label,
              onTap: () async {
                final uri = await pickFolder(context, ref);
                if (uri != null && context.mounted) await writeSetting(context, ref, 'bk.autoFolder', uri);
              },
              trailing: _Trailing(folder.isEmpty ? 'Not set' : _folderName(folder)),
            ),
            SettingRow(def['bk.keep']),
          ],
        ),
        const SizedBox(height: TrawlSpace.sectionGap),
        const TrawlSectionHeader(title: 'Protect'),
        TrawlGroup(
          children: [
            SettingRow(def['bk.encrypt']),
            RowShell(
              label: 'Import from another app',
              line: 'Links from its export file',
              onTap: _busy ? null : _import,
              trailing: const TrawlChevron(),
            ),
          ],
        ),
      ],
    );
  }
}

/// The last part of a folder's content address, such as "Backups".
String _folderName(String uri) => Uri.decodeComponent(uri.split('/').last).split(RegExp('[:/]')).last;

class _Trailing extends StatelessWidget {
  const _Trailing(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    spacing: TrawlSpace.xs,
    children: [
      Flexible(
        child: Text(
          text,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.bodyMedium!.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
      ),
      const TrawlChevron(),
    ],
  );
}

class _LastBackupCard extends ConsumerWidget {
  const _LastBackupCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final last = ref.watch(lastBackupProvider);
    final now = ref.watch(pageNowProvider);
    final cs = Theme.of(context).colorScheme;
    final t = context.trawl;
    final (icon, title, line, done) = last.when(
      skipLoadingOnRefresh: true,
      loading: () => (Icons.history_rounded, 'Checking for a backup', '', false),
      error: (_, _) => (Icons.error_outline_rounded, 'Couldn\u2019t read the last backup', errorFor(null).message, false),
      data: (b) => b == null
          ? (Icons.cloud_off_rounded, 'No backup yet', 'Back up to keep your setup safe.', false)
          : (Icons.check_circle_rounded, 'Backed up ${dateTimeLine(b.createdAt, now: now)}', '${b.fileName}, ${formatBytes(b.bytes)}', true),
    );
    final fg = done ? t.onCompletedContainer : cs.onSurface;
    final tt = Theme.of(context).textTheme;
    return TrawlCard(
      color: done ? t.completedContainer : null,
      borderColor: done ? t.completedContainer : null,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: TrawlSpace.lg,
        children: [
          Icon(icon, color: fg),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: tt.titleMedium!.copyWith(color: fg)),
                if (line.isNotEmpty) Text(line, style: tt.bodyMedium!.copyWith(color: fg)),
              ],
            ),
          ),
          if (last.hasError)
            TextButton(onPressed: () => ref.invalidate(lastBackupProvider), child: const Text('Try again')),
        ],
      ),
    );
  }
}
