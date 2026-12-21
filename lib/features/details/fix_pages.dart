// The three fixes that concern several downloads, drawn as pages (E8 to E10).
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
import '../../core/theme/app_theme.dart';
import '../../core/utils/breakpoints.dart';
import '../../shared/widgets/trawl_list.dart';
import '../add/kit.dart';
import 'fix_sheet.dart';

Future<void> showStorageFull(BuildContext context) =>
    Navigator.of(context, rootNavigator: true).push(MaterialPageRoute<void>(builder: (_) => const StorageFullPage()));

Future<void> showFolderLost(BuildContext context) =>
    Navigator.of(context, rootNavigator: true).push(MaterialPageRoute<void>(builder: (_) => const FolderLostPage()));

Future<void> showListReset(BuildContext context) =>
    Navigator.of(context, rootNavigator: true).push(MaterialPageRoute<void>(builder: (_) => const ListResetPage()));

/// Icon tile, big title, a line, then the page's cards and stacked buttons.
class FixPage extends StatelessWidget {
  const FixPage({super.key, required this.title, required this.body, required this.buttons, required this.children});
  final String title;
  final String body;
  final Widget buttons;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: cs.surface,
      body: SafeArea(
        child: ListView(
          padding: EdgeInsets.fromLTRB(
            TrawlSpace.screenMargin,
            TrawlSpace.xxxl - TrawlSpace.sm,
            TrawlSpace.screenMargin,
            systemNavBarInset(context) + TrawlSpace.xl,
          ),
          children: [
            const Align(
              alignment: Alignment.centerLeft,
              child: TrawlIconTile(icon: Icons.error_outline_rounded, tone: TrawlTone.error, size: 72, radius: 24, glyph: 36),
            ),
            const SizedBox(height: 20),
            Text(title, style: tt.headlineMedium),
            const SizedBox(height: TrawlSpace.sm),
            Text(body, style: tt.bodyLarge!.copyWith(color: cs.onSurfaceVariant)),
            for (final c in children) ...[const SizedBox(height: 20), c],
            const SizedBox(height: 20),
            buttons,
          ],
        ),
      ),
    );
  }
}

class StorageFullPage extends ConsumerWidget {
  const StorageFullPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rows = affectedBy(ref.watch(rowsStoreProvider).values, 'E-03');
    final free = ref.watch(systemStateProvider).valueOrNull?.freeBytes ?? 0;
    final need = [for (final r in rows) r.totalBytes < 0 ? 0 : r.totalBytes - r.doneBytes];
    final ids = [for (final r in rows) r.id];
    final api = ref.read(downloadsApiProvider);
    final cs = Theme.of(context).colorScheme;
    return FixPage(
      title: errorFor('E-03').title,
      body: '${countWord(rows.length, 'download')} paused. What you have so far is safe.',
      buttons: stackedButtons([
        (FixButton.freeUpSpace.label, () => ref.read(systemApiProvider).openSettings('storage')),
        (
          FixButton.changeFolder.label,
          () async {
            final p = await ref.read(systemApiProvider).pickFolder();
            if (p == null) return;
            for (final id in ids) {
              await api.move(id, p.uri);
            }
          },
        ),
        (
          FixButton.resume.label,
          () async {
            await api.start(ids);
            if (context.mounted) Navigator.of(context).pop();
          },
        ),
      ], tonal: true),
      children: [
        group([
          for (final (i, r) in rows.indexed)
            KitRow(leading: kindTile(r.kind), title: r.name, subtitle: 'Needs ${formatBytes(need[i])} more'),
        ]),
        Text(
          'Together they need ${formatBytes(need.fold(0, (a, b) => a + b))}, and ${formatBytes(free)} is free.',
          style: Theme.of(context).textTheme.bodyMedium!.copyWith(color: cs.onSurfaceVariant),
        ),
      ],
    );
  }
}

class FolderLostPage extends ConsumerWidget {
  const FolderLostPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final all = ref.watch(rowsStoreProvider).values;
    final rows = [...affectedBy(all, 'E-14'), ...affectedBy(all, 'E-39')];
    final folder = ref.watch(systemStateProvider).valueOrNull?.folderLabel ?? '';
    final api = ref.read(downloadsApiProvider);
    final ids = [for (final r in rows) r.id];
    Future<void> moveAll(String uri) async {
      for (final id in ids) {
        await api.move(id, uri);
      }
      if (context.mounted) Navigator.of(context).pop();
    }

    return FixPage(
      title: errorFor('E-14').message,
      body: '${countWord(rows.length, 'download')} ${rows.length == 1 ? 'is' : 'are'} paused. Nothing is lost.',
      buttons: stackedButtons([
        (
          FixButton.chooseFolder.label,
          () async {
            final p = await ref.read(systemApiProvider).pickFolder();
            if (p != null) await moveAll(p.uri);
          },
        ),
        // ponytail: an empty uri means "the default folder"; Kotlin resolves it.
        (FixButton.useDefaultFolder.label, () => moveAll('')),
        (
          FixButton.pause.label,
          () async {
            await api.pause(ids);
            if (context.mounted) Navigator.of(context).pop();
          },
        ),
      ], tonal: true),
      children: [
        group([
          KitRow(leading: const TrawlIconTile(icon: Icons.folder_off_rounded), title: folder, subtitle: 'Not found'),
          for (final r in rows)
            KitRow(
              leading: kindTile(r.kind),
              title: r.name,
              subtitle: r.totalBytes > 0 ? formatPair(r.doneBytes, r.totalBytes) : r.host,
            ),
        ]),
      ],
    );
  }
}

class ListResetPage extends ConsumerWidget {
  const ListResetPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final backup = ref.watch(_lastBackupProvider).valueOrNull;
    return FixPage(
      title: errorFor('E-61').message,
      body: 'The list couldn\u2019t be opened, so Trawl started a new one. Your finished files are still in your folder.',
      buttons: stackedButtons([
        if (backup != null)
          (
            FixButton.restoreBackup.label,
            () {
              final router = GoRouter.of(context);
              Navigator.of(context).pop();
              router.push(Routes.backup);
            },
          ),
        (FixButton.okGotIt.label, () => Navigator.of(context).pop()),
      ], tonal: true),
      children: [
        if (backup != null)
          group([
            KitRow(
              leading: const TrawlIconTile(icon: Icons.history_rounded),
              title: 'Backup from ${formatDate(backup.createdAt)}',
              subtitle: '${countWord(backup.counts['downloads'] ?? 0, 'download')}, ${formatBytes(backup.bytes)}',
            ),
          ]),
      ],
    );
  }
}

final _lastBackupProvider = FutureProvider.autoDispose<BackupInfo?>((ref) => ref.read(backupApiProvider).lastBackup());
