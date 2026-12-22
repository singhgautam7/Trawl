import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trawl/core/motion/motion.dart';
import 'package:trawl/core/theme/app_theme.dart';
import 'package:trawl/shared/widgets/animated_amount.dart';
import 'package:trawl/shared/widgets/app_button.dart';
import 'package:trawl/shared/widgets/app_icon_button.dart';
import 'package:trawl/shared/widgets/download_bar.dart';
import 'package:trawl/shared/widgets/error_banner.dart';
import 'package:trawl/shared/widgets/file_type_tile.dart';
import 'package:trawl/shared/widgets/part_map.dart';
import 'package:trawl/shared/widgets/select_field.dart';
import 'package:trawl/shared/widgets/settings_section.dart';
import 'package:trawl/shared/widgets/settings_widgets.dart';
import 'package:trawl/shared/widgets/sheet_button_section.dart';
import 'package:trawl/shared/widgets/state_button.dart';
import 'package:trawl/shared/widgets/status_tabs.dart';
import 'package:trawl/shared/widgets/timed_snackbar.dart';
import 'package:trawl/shared/widgets/trawl_bar_chart.dart';
import 'package:trawl/shared/widgets/trawl_bottom_sheet.dart';
import 'package:trawl/shared/widgets/trawl_button_group.dart';
import 'package:trawl/shared/widgets/trawl_chips.dart';
import 'package:trawl/shared/widgets/trawl_empty_state.dart';
import 'package:trawl/shared/widgets/trawl_form_widgets.dart';
import 'package:trawl/shared/widgets/trawl_list.dart';
import 'package:trawl/shared/widgets/trawl_menu.dart';
import 'package:trawl/shared/widgets/trawl_nav_bar.dart';
import 'package:trawl/shared/widgets/trawl_progress.dart';
import 'package:trawl/shared/widgets/trawl_search_pill.dart';
import 'package:trawl/shared/widgets/trawl_segmented_control.dart';
import 'package:trawl/shared/widgets/trawl_shape_loader.dart';
import 'package:trawl/shared/widgets/trawl_skeleton.dart';

import '../helpers/harness.dart';

Widget _col(List<Widget> c, {double gap = 12}) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: gap,
      children: c,
    );

void main() {
  goldenBoth('buttons', () => _col([
        AppButton(label: 'Pause all', type: AppButtonType.primary, onPressed: () {}),
        AppButton(label: 'Limit', onPressed: () {}, icon: Icons.speed_rounded),
        AppButton(label: 'Cancel', type: AppButtonType.outline, onPressed: () {}),
        AppButton(label: 'Remove', type: AppButtonType.danger, onPressed: () {}),
        const AppButton(label: 'Disabled', type: AppButtonType.primary),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final k in AppIconButtonKind.values)
            AppIconButton(
                icon: Icons.share_rounded,
                semanticLabel: k.name,
                kind: k,
                onPressed: () {}),
        ]),
      ]));

  goldenBoth('button_group_and_segmented', () => _col([
        TrawlButtonGroup<int>(
          options: const [
            TrawlButtonOption(value: 0, label: 'System'),
            TrawlButtonOption(value: 1, label: 'Light'),
            TrawlButtonOption(value: 2, label: 'Dark'),
          ],
          selected: 1,
          onChanged: (_) {},
        ),
        TrawlSegmentedControl<int>(
          values: const [0, 1, 2],
          labels: const ['Day', 'Week', 'Month'],
          selected: 0,
          onSelected: (_) {},
        ),
      ]));

  goldenBoth('chips', () => Wrap(spacing: 8, runSpacing: 8, children: [
        TrawlChip(label: 'All types', selected: true, onTap: () {}),
        TrawlChip(label: 'Videos', onTap: () {}),
        TrawlChip(label: 'Music', icon: Icons.music_note_rounded, onTap: () {}),
        TrawlDropdownChip<int>(
          value: 0,
          options: const [
            TrawlDropdownOption(0, 'Newest'),
            TrawlDropdownOption(1, 'Largest'),
          ],
          onChanged: (_) {},
        ),
      ]));

  goldenBoth('list', () => _col([
        const TrawlSectionHeader(title: 'Folders'),
        TrawlGroup(children: [
          TrawlListRow(
            title: 'Download folder',
            subtitle: 'Downloads/Trawl',
            leading: const TrawlIconTile(icon: Icons.folder_rounded),
            trailing: const TrawlChevron(),
            onTap: () {},
          ),
          TrawlListRow(
            title: 'Speed limit',
            subtitle: 'Off',
            leading: const TrawlIconTile(icon: Icons.speed_rounded),
            trailing: const TrawlChevron(),
            onTap: () {},
          ),
        ]),
        const TrawlCard(child: Text('A card')),
        Wrap(spacing: 8, children: [
          for (final t in TrawlTone.values) TrawlPill(label: t.name, tone: t),
        ]),
        TrawlStatusBanner(
          icon: Icons.notifications_off_rounded,
          title: 'Notifications are off',
          body: 'You will not see progress.',
          actionLabel: 'Turn on',
          onAction: () {},
        ),
        const TrawlInfoLine(text: 'Counted in 1024s.'),
      ]));

  goldenBoth('search_pill', () => TrawlSearchPill(
        controller: TextEditingController(text: 'ubuntu'),
        hint: 'Search',
        onChanged: (_) {},
        autofocus: false,
      ));

  goldenBoth('progress_loaders', () => _col([
        for (final s in TrawlProgressState.values)
          TrawlLinearProgress(value: .6, state: s),
        const TrawlLinearProgress(value: .4, flat: true),
        const Row(spacing: 16, children: [
          TrawlRingProgress(value: .63, child: Text('63')),
          TrawlShapeLoader(),
        ]),
        const TrawlSkeleton(height: 16, width: 200),
        const TrawlSkeleton(height: 56),
      ]));

  goldenBoth('rolling_text', () => const AnimatedValueText(
      value: 8.4,
      text: '8.4 MB/s',
      style: TextStyle(fontSize: 22, fontWeight: FontWeight.w600)));

  goldenBoth('file_type_tiles', () => Wrap(spacing: 8, runSpacing: 8, children: [
        for (final k in FileKind.values) FileTypeTile(kind: k),
        const FileTypeTile(kind: FileKind.videos, size: 56),
      ]));

  goldenBoth('empty_state', () => TrawlEmptyState(
        icon: Icons.download_done_rounded,
        title: 'Nothing here yet',
        description: 'Paste a link on Home to start.',
        actionLabel: 'Paste a link',
        onAction: () {},
      ));

  goldenBoth('forms', () => _col([
        TrawlSelectCard(
            title: 'Merge',
            subtitle: 'Adds the backup to what is here',
            selected: true,
            onTap: () {}),
        TrawlSelectCard(
            title: 'Replace',
            subtitle: 'Removes what is here first',
            selected: false,
            onTap: () {}),
      ]));

  goldenBoth('settings_rows', () => _col([
        const SettingsSectionLabel(label: 'Downloads'),
        SettingsCard(children: [
          SettingsTile(
              icon: Icons.speed_rounded,
              label: 'Speed limit',
              subtitle: 'Off',
              onTap: () {}),
          SettingsTile(
              icon: Icons.delete_outline_rounded,
              label: 'Clear list',
              destructive: true,
              onTap: () {}),
        ]),
        SettingsCardSelector<int>(
          options: const [
            SelectorOption(
                value: 0, label: 'Auto', icon: Icons.brightness_auto_rounded),
            SelectorOption(
                value: 1, label: 'Light', icon: Icons.light_mode_rounded),
          ],
          selectedValue: 0,
          onSelected: (_) {},
        ),
      ]));

  goldenBoth('bar_chart', () => TrawlBarChart(
        bars: [
          for (var i = 0; i < 7; i++)
            TrawlBar('D$i', [(i + 1) * 1.0e8, (i % 3) * 5.0e7]),
        ],
        colors: [Colors.orange, Colors.deepOrange.shade200],
        selected: 3,
        formatAxis: (v) => '${(v / 1e6).round()} MB',
      ));

  goldenBoth('nav_pill', () => _col([
        for (var i = 0; i < trawlNavItems.length; i++)
          Row(spacing: 10, children: [
            TrawlNavPill(index: i, onSelect: (_) {}),
            TrawlNavFab(onTap: () {}),
          ]),
      ]));

  // New components.
  goldenBoth('download_bar', () => _col([
        for (final m in DownloadBarMode.values.where((m) => m != DownloadBarMode.done))
          DownloadBar(mode: m, value: m == DownloadBarMode.probe ? null : .63),
        const DownloadBar(mode: DownloadBarMode.merge),
        const DownloadBar(mode: DownloadBarMode.down, value: 0),
        const DownloadBar(mode: DownloadBarMode.seed, value: 1),
      ], gap: 16));

  goldenBoth('download_bar_wave',
      () => const DownloadBar(mode: DownloadBarMode.down, value: .63),
      level: MotionLevel.expressive);

  goldenBoth('state_buttons', () => Wrap(spacing: 12, children: [
        for (final k in StateButtonKind.values)
          StateButton(kind: k, onPressed: () {}),
      ]));

  goldenBoth('status_tabs', () => const _TabsHost());

  goldenBoth('error_banner', () => _col([
        ErrorBanner(
          tone: ErrorBannerTone.warning,
          message: 'This file needs a sign-in.',
          actions: [
            ErrorBannerAction('Sign in', () {}),
            ErrorBannerAction('Open in browser to sign in', () {}),
            ErrorBannerAction('Add cookie/header', () {}),
          ],
        ),
        ErrorBanner(
          title: 'This link has expired.',
          message: 'The 44% you have is safe.',
          actions: [
            ErrorBannerAction('Refresh link', () {}, icon: Icons.refresh_rounded),
            ErrorBannerAction('Retry', () {}),
          ],
        ),
      ]));

  goldenBoth('part_map', () => _col([
        const PartMap(
            parts: [1, .88, .71, .64, .52, .47, .33, .12, .9, 1, .5, .2]),
        PiecesMap(
          pieces: [
            for (var i = 0; i < 48; i++)
              i < 20
                  ? PieceState.done
                  : i < 23
                      ? PieceState.active
                      : PieceState.pending,
          ],
          semanticLabel: '20 of 48 shown pieces done',
        ),
      ], gap: 24));

  goldenBoth('select_field', () => SelectField<int>(
        label: 'Restore strategy',
        value: 0,
        options: const [
          SelectOption(0, 'Merge', 'Adds the backup to what is here'),
          SelectOption(1, 'Replace', 'Removes what is here first'),
        ],
        onChanged: (_) {},
      ));

  goldenScreenBoth(
    'sheet',
    () => const SizedBox.expand(),
    open: (t) async {
      final ctx = t.element(find.byType(Scaffold));
      showModalBottomSheet<void>(
        context: ctx,
        isScrollControlled: true,
        builder: (_) => TrawlBottomSheet(
          title: 'ubuntu-24.04.2-desktop-amd64.iso',
          description: '3.7 of 5.9 GB',
          actions: SheetButtonSection(
            primary: SheetAction(
                label: 'Pause', icon: Icons.pause_rounded, onPressed: () {}),
            actions: [
              SheetAction(
                  label: 'Limit', icon: Icons.speed_rounded, onPressed: () {}),
              SheetAction(
                  label: 'Remove',
                  icon: Icons.delete_rounded,
                  destructive: true,
                  onPressed: () {}),
            ],
            padding: EdgeInsets.zero,
          ),
          child: const Text('Body'),
        ),
      );
      await t.pumpAndSettle();
    },
  );

  goldenScreenBoth(
    'menu',
    () => const Align(alignment: Alignment.topRight, child: _MenuAnchor()),
    open: (t) async {
      await t.tap(find.byType(IconButton));
      await t.pumpAndSettle();
    },
  );

  goldenScreenBoth(
    'snackbar',
    () => const SizedBox.expand(),
    open: (t) async {
      final ctx = t.element(find.byType(Scaffold));
      showTrawlSnackBar(ctx, 'Removed ubuntu.iso',
          actionLabel: 'Undo',
          onAction: () {},
          duration: const Duration(seconds: 1));
      await t.pump(const Duration(milliseconds: 400));
      await t.pump(const Duration(milliseconds: 400));
    },
    after: (t) => t.pump(const Duration(seconds: 2)),
  );
}

class _TabsHost extends StatefulWidget {
  const _TabsHost();
  @override
  State<_TabsHost> createState() => _TabsHostState();
}

class _TabsHostState extends State<_TabsHost> {
  int _i = 0;
  @override
  Widget build(BuildContext context) => StatusTabs(
        padding: EdgeInsets.zero,
        tabs: const [
          StatusTab('All', 10),
          StatusTab('Downloading', 3),
          StatusTab('Queued', 3),
          StatusTab('Downloaded', 2),
          StatusTab('Failed', 2),
        ],
        selected: _i,
        onSelected: (i) => setState(() => _i = i),
      );
}

class _MenuAnchor extends StatelessWidget {
  const _MenuAnchor();
  @override
  Widget build(BuildContext context) => Builder(
        builder: (c) => IconButton(
          icon: const Icon(Icons.more_vert),
          onPressed: () => showTrawlMenu<int>(context: c, entries: const [
            TrawlMenuEntry(
                value: 0, label: 'Select', icon: Icons.checklist_rounded),
            TrawlMenuEntry(value: 1, label: 'Sort', icon: Icons.sort_rounded),
            TrawlMenuEntry.divider(),
            TrawlMenuEntry(
                value: 2,
                label: 'Clear list',
                icon: Icons.delete_outline_rounded,
                destructive: true),
          ]),
        ),
      );
}
