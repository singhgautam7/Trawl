import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app.dart' show wallpaperSeedProvider;
import '../../core/motion/motion.dart';
import '../../core/settings/settings_store.dart';
import '../../core/theme/app_theme.dart' hide FileKind;
import '../../core/theme/theme_families.dart';
import '../../core/theme/theme_settings.dart';
import '../../shared/widgets/app_button.dart';
import '../../shared/widgets/download_bar.dart';
import '../../shared/widgets/file_type_tile.dart';
import '../../shared/widgets/settings_anchor.dart';
import '../../shared/widgets/settings_section.dart';
import '../../shared/widgets/trawl_button_group.dart';
import '../../shared/widgets/trawl_ink_well.dart';
import '../../shared/widgets/trawl_list.dart';
import '../../core/theme/trawl_tokens.dart' show FileKind;
import 'setting_actions.dart';
import 'setting_rows.dart';
import 'settings_pages.dart';

/// Appearance, Theme: Kuber's theme screen (D3, D4) with Trawl's families and no
/// locks. Every change reveals from where the finger went down.
class ThemePage extends ConsumerStatefulWidget {
  const ThemePage({super.key, this.highlight});
  final String? highlight;

  @override
  ConsumerState<ThemePage> createState() => _ThemePageState();
}

class _ThemePageState extends ConsumerState<ThemePage> {
  var _down = Offset.zero;

  void _change(Future<void> Function() apply) => ThemeRipple.of(context).run(_down, apply);

  Future<void> _write(String key, Object value) => writeSetting(context, ref, key, value);

  void _wallpaper(bool on) {
    TrawlHaptics.tick();
    _change(() => _write('ui.dynamicColor', on));
  }

  @override
  Widget build(BuildContext context) {
    final theme = ref.watch(themeSettingsProvider);
    final cat = ref.watch(catalogProvider);
    final cs = Theme.of(context).colorScheme;
    final brightness = Theme.of(context).brightness;
    final seed = ref.watch(wallpaperSeedProvider).valueOrNull;
    final dynamicOn = theme.dynamicColor && seed != null;

    Widget row(String key) => SettingsAnchor(key, child: SettingRow(cat[key], apply: (v) => _change(() => _write(key, v))));

    final families = [
      for (final v in kSelectableVariants)
        _FamilyCard(
          name: themeFamilyName(v),
          blurb: themeFamilyBlurb(v),
          // Each card previews its theme under the current switches.
          scheme: AppTheme.schemeOf(v, brightness, expressive: theme.expressive, pureBlack: theme.pureBlack),
          selected: !dynamicOn && v == theme.variant,
          onTap: () {
            TrawlHaptics.tick();
            _change(() async {
              await _write('ui.dynamicColor', false);
              await _write('ui.accent', TrawlFamily.of(v).id);
            });
          },
        ),
    ];

    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (e) => _down = e.position,
      child: SettingsFrame(
        title: 'Theme',
        parent: 'Appearance',
        highlight: widget.highlight,
        children: [
          SettingsAnchor(
            'ui.theme',
            child: TrawlButtonGroup<ThemeMode>(
              options: const [
                TrawlButtonOption(value: ThemeMode.light, label: 'Light', icon: Icons.light_mode_rounded),
                TrawlButtonOption(value: ThemeMode.dark, label: 'Dark', icon: Icons.dark_mode_rounded),
                TrawlButtonOption(value: ThemeMode.system, label: 'System', icon: Icons.brightness_auto_rounded),
              ],
              selected: theme.mode,
              showCheck: false,
              height: TrawlSpace.tapTarget,
              onChanged: (m) => _change(() => _write('ui.theme', m.name)),
            ),
          ),
          const SizedBox(height: TrawlSpace.lg),
          SettingsBlock(
            title: 'Colour',
            children: [
              // First, as it decides whether the accents below matter.
              SettingsAnchor(
                'ui.dynamicColor',
                child: RowShell(
                  label: cat['ui.dynamicColor'].label,
                  line: cat['ui.dynamicColor'].sub,
                  // Below Android 12 there is no wallpaper colour to use.
                  enabled: seed != null,
                  leading: seed == null
                      ? Icon(Icons.wallpaper_rounded, color: cs.onSurfaceVariant)
                      : _WallpaperDots(AppTheme.schemeOf(theme.variant, brightness, seed: seed)),
                  onTap: seed == null ? null : () => _wallpaper(!dynamicOn),
                  trailing: Switch(value: dynamicOn, onChanged: seed == null ? null : _wallpaper),
                ),
              ),
              row('ui.expressive'),
              row('ui.black'),
            ],
          ),
          SettingsAnchor(
            'ui.accent',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TrawlSectionHeader(title: 'Accent'),
                for (var i = 0; i < families.length; i += 2)
                  Padding(
                    padding: const EdgeInsets.only(bottom: TrawlSpace.cardGap),
                    child: IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: TrawlSpace.cardGap,
                        children: [
                          Expanded(child: families[i]),
                          Expanded(child: i + 1 < families.length ? families[i + 1] : const SizedBox.shrink()),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const TrawlSectionHeader(title: 'Preview'),
          TrawlGroup(
            children: [
              Padding(
                padding: const EdgeInsets.all(TrawlSpace.lg),
                child: Row(
                  spacing: TrawlSpace.md,
                  children: [
                    const FileTypeTile(kind: FileKind.programs),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'ubuntu-24.04.2-desktop-amd64.iso',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const DownloadBar(mode: DownloadBarMode.down, value: 0.63),
                          Text(
                            '8.4 MB/s, 4 min left',
                            style: Theme.of(context).textTheme.bodySmall!.copyWith(color: cs.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(TrawlSpace.md),
                child: Row(
                  spacing: TrawlSpace.sm,
                  children: [
                    for (final (label, type) in const [
                      ('Primary', AppButtonType.primary),
                      ('Tonal', AppButtonType.normal),
                      ('Outline', AppButtonType.outline),
                    ])
                      Expanded(
                        child: AppButton(
                          label: label,
                          type: type,
                          height: TrawlSpace.tapTarget,
                          horizontalPadding: TrawlSpace.sm,
                          onPressed: () {},
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The two colours the wallpaper gives, as Kuber shows them.
class _WallpaperDots extends StatelessWidget {
  const _WallpaperDots(this.scheme);
  final ColorScheme scheme;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    spacing: TrawlSpace.xs,
    children: [
      for (final c in [scheme.primary, scheme.primaryContainer])
        Container(
          width: TrawlSpace.xl,
          height: TrawlSpace.xl,
          decoration: BoxDecoration(
            color: c,
            shape: BoxShape.circle,
            border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
          ),
        ),
    ],
  );
}

/// Three swatches, the name and the blurb. Selected: a 2 dp primary border.
class _FamilyCard extends StatelessWidget {
  const _FamilyCard({
    required this.name,
    required this.blurb,
    required this.scheme,
    required this.selected,
    required this.onTap,
  });

  final String name;
  final String blurb;
  final ColorScheme scheme;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return Semantics(
      button: true,
      selected: selected,
      label: '$name theme',
      child: TrawlInkWell(
        material: true,
        onTap: onTap,
        borderRadius: TrawlShape.cardR,
        child: Ink(
          padding: const EdgeInsets.all(TrawlSpace.lg),
          decoration: BoxDecoration(
            color: cs.surfaceContainer,
            borderRadius: TrawlShape.cardR,
            border: Border.all(color: selected ? cs.primary : cs.outlineVariant, width: selected ? 2 : 1),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: TrawlSpace.sm,
                children: [
                  for (final c in [scheme.primary, scheme.primaryContainer, scheme.surfaceContainerHigh])
                    Container(
                      width: TrawlSpace.xxl,
                      height: TrawlSpace.xxl,
                      decoration: BoxDecoration(
                        color: c,
                        shape: BoxShape.circle,
                        border: Border.all(color: cs.outlineVariant),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: TrawlSpace.md),
              Text(name, style: tt.titleMedium!.copyWith(color: cs.onSurface)),
              Text(blurb, style: tt.bodySmall!.copyWith(color: cs.onSurfaceVariant)),
            ],
          ),
        ),
      ),
    );
  }
}
