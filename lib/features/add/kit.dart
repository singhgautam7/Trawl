// Small pieces shared by the add, details, queue, first-run and permission screens.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../../core/channel/api.g.dart';
import '../../core/motion/motion.dart';
import '../../core/theme/app_theme.dart' hide FileKind;
import '../../core/theme/app_theme.dart' as th show FileKind;
import '../../core/utils/locale_font.dart';
import '../../shared/widgets/app_button.dart';
import '../../shared/widgets/file_type_tile.dart';
import '../../shared/widgets/timed_snackbar.dart';
import '../../shared/widgets/trawl_bottom_sheet.dart';
import '../../shared/widgets/trawl_list.dart';

/// The design's tone set for a contract kind.
th.FileKind toneKind(FileKind k) => switch (k) {
  FileKind.video => th.FileKind.videos,
  FileKind.music => th.FileKind.music,
  FileKind.photo => th.FileKind.photos,
  FileKind.document => th.FileKind.documents,
  FileKind.compressed => th.FileKind.compressed,
  FileKind.program => th.FileKind.programs,
  FileKind.subtitle => th.FileKind.subtitles,
  FileKind.torrent => th.FileKind.torrents,
  FileKind.stream => th.FileKind.streams,
  FileKind.other => th.FileKind.others,
};

/// The category name used on the boards.
String kindName(FileKind k) => switch (k) {
  FileKind.video => 'Videos',
  FileKind.music => 'Music',
  FileKind.photo => 'Photos',
  FileKind.document => 'Documents',
  FileKind.compressed => 'Compressed',
  FileKind.program => 'Programs',
  FileKind.subtitle => 'Subtitles',
  FileKind.torrent => 'Torrents',
  FileKind.stream => 'Streams',
  FileKind.other => 'Others',
};

Widget kindTile(FileKind k, {double size = 40}) => FileTypeTile(kind: toneKind(k), size: size);

/// A bottom sheet with Trawl's motion. Pops with the sheet's own result.
Future<T?> showSheet<T>(BuildContext context, WidgetBuilder builder) => showModalBottomSheet<T>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  backgroundColor: Colors.transparent,
  elevation: 0,
  sheetAnimationStyle: trawlSheetStyle(context),
  builder: builder,
);

/// A route page that shows a sheet over the page below, for routes that open as a sheet.
Page<T> sheetPage<T>(BuildContext context, GoRouterState state, Widget sheet) => CustomTransitionPage<T>(
  key: state.pageKey,
  opaque: false,
  barrierDismissible: true,
  barrierColor: Theme.of(context).colorScheme.scrim.withValues(alpha: 0.32),
  transitionDuration: TrawlMotion.sheet,
  reverseTransitionDuration: TrawlMotion.sheet,
  child: Material(
    type: MaterialType.transparency,
    child: SafeArea(
      bottom: false,
      child: Align(alignment: Alignment.bottomCenter, child: sheet),
    ),
  ),
  transitionsBuilder: (context, a, _, child) => SlideTransition(
    position: Tween(begin: const Offset(0, 1), end: Offset.zero).animate(CurvedAnimation(parent: a, curve: TrawlMotion.decelerate)),
    child: child,
  ),
);

/// Width of the sheet's two bottom buttons: both on one line, or stacked.
Widget buttonRow(List<Widget> buttons) => Row(
  spacing: TrawlSpace.sm,
  children: [for (final b in buttons) Expanded(child: b)],
);

/// The sheet's pinned buttons: [secondary] outlined, [primary] filled, side by side.
Widget sheetButtons({
  String? secondary,
  VoidCallback? onSecondary,
  required String primary,
  required VoidCallback? onPrimary,
  bool tonalSecondary = false,
}) => Row(
  spacing: TrawlSpace.sm,
  children: [
    if (secondary != null)
      Expanded(
        child: AppButton(
          label: secondary,
          type: tonalSecondary ? AppButtonType.normal : AppButtonType.outline,
          onPressed: onSecondary,
          fitLabel: true,
        ),
      ),
    Expanded(
      child: AppButton(label: primary, type: AppButtonType.primary, onPressed: onPrimary, fitLabel: true),
    ),
  ],
);

/// Full-width buttons stacked with an 8 dp gap, first one filled, then tonal or outlined (rule 5).
Widget stackedButtons(List<(String, VoidCallback?)> items, {bool tonal = false}) => Column(
  crossAxisAlignment: CrossAxisAlignment.stretch,
  spacing: TrawlSpace.sm,
  children: [
    for (final (i, b) in items.indexed)
      AppButton(
        label: b.$1,
        type: i == 0 ? AppButtonType.primary : (tonal && i == 1 ? AppButtonType.normal : AppButtonType.outline),
        onPressed: b.$2,
        fullWidth: true,
      ),
  ],
);

/// Sheet with a title, an optional line under it and a body, as the boards draw it.
class KitSheet extends StatelessWidget {
  const KitSheet({
    super.key,
    required this.title,
    this.description,
    this.leading,
    this.headerAction,
    required this.child,
    this.actions,
  });
  final String title;
  final String? description;
  final Widget? leading;
  final Widget? headerAction;
  final Widget child;
  final Widget? actions;

  @override
  Widget build(BuildContext context) => TrawlBottomSheet(
    title: title,
    description: description,
    leadingIcon: leading,
    headerAction: headerAction,
    actions: actions,
    child: child,
  );
}

/// One file or folder line in a grouped card: a tile, a title and a detail line.
class KitRow extends StatelessWidget {
  const KitRow({super.key, required this.title, this.subtitle, this.leading, this.trailing, this.onTap, this.titleLines = 1});
  final String title;
  final String? subtitle;
  final Widget? leading;
  final Widget? trailing;
  final VoidCallback? onTap;
  final int titleLines;

  @override
  Widget build(BuildContext context) => TrawlListRow(
    title: title,
    subtitle: subtitle,
    leading: leading,
    trailing: trailing,
    onTap: onTap,
    titleLines: titleLines,
  );
}

/// A row with a switch, in the board's 52 x 32 size.
class SwitchRow extends StatelessWidget {
  const SwitchRow({super.key, required this.title, this.subtitle, required this.value, required this.onChanged});
  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) => TrawlListRow(
    title: title,
    subtitle: subtitle,
    onTap: onChanged == null ? null : () => onChanged!(!value),
    trailing: ExcludeSemantics(child: Switch(value: value, onChanged: onChanged)),
  );
}

/// A text field in the boards' form style: small caps label, 16 dp squircle, 2 dp focus ring.
class KitField extends StatefulWidget {
  const KitField({
    super.key,
    required this.label,
    required this.controller,
    this.hint,
    this.mono = false,
    this.lines = 1,
    this.suffix,
    this.trailing,
    this.onChanged,
    this.errorText,
    this.obscure = false,
    this.autofocus = false,
    this.keyboardType,
    this.focusNode,
  });
  final String label;
  final TextEditingController controller;
  final String? hint;
  final bool mono;
  final int lines;
  final String? suffix;
  final Widget? trailing;
  final ValueChanged<String>? onChanged;
  final String? errorText;
  final bool obscure;
  final bool autofocus;
  final TextInputType? keyboardType;
  final FocusNode? focusNode;

  @override
  State<KitField> createState() => _KitFieldState();
}

class _KitFieldState extends State<KitField> {
  late final FocusNode _focus = widget.focusNode ?? FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    if (widget.focusNode == null) _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final err = widget.errorText != null;
    final style = widget.mono
        ? monoFont(fontSize: 13, height: 20 / 13, color: cs.onSurface)
        : tt.bodyLarge!.copyWith(color: cs.onSurface);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: TrawlSpace.sm),
          child: Text(
            widget.label.toUpperCase(),
            style: tt.labelMedium!.copyWith(letterSpacing: 0.8, color: cs.onSurfaceVariant),
          ),
        ),
        AnimatedContainer(
          duration: TrawlMotion.of(context, TrawlMotion.fast),
          constraints: const BoxConstraints(minHeight: 56),
          padding: EdgeInsets.fromLTRB(14, widget.lines > 1 ? 12 : 0, widget.trailing == null ? 14 : 4, widget.lines > 1 ? 12 : 0),
          decoration: BoxDecoration(
            color: cs.surfaceContainerHigh,
            borderRadius: TrawlShape.largeR,
            border: Border.all(
              width: 2,
              color: err ? cs.error : (_focus.hasFocus ? cs.primary : Colors.transparent),
            ),
          ),
          child: Row(
            crossAxisAlignment: widget.lines > 1 ? CrossAxisAlignment.start : CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Semantics(
                  label: widget.label,
                  child: TextField(
                    controller: widget.controller,
                    focusNode: _focus,
                    autofocus: widget.autofocus,
                    obscureText: widget.obscure,
                    minLines: widget.lines,
                    maxLines: widget.lines,
                    keyboardType: widget.keyboardType ?? (widget.lines > 1 ? TextInputType.multiline : null),
                    onChanged: widget.onChanged,
                    style: style,
                    cursorColor: cs.primary,
                    decoration: InputDecoration(
                      // The theme's field borders and padding are for stand-alone fields.
                      isCollapsed: true,
                      contentPadding: EdgeInsets.zero,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      filled: false,
                      hintText: widget.hint,
                      hintStyle: style.copyWith(color: cs.onSurfaceVariant),
                    ),
                  ),
                ),
              ),
              if (widget.suffix != null)
                Padding(
                  padding: const EdgeInsets.only(left: TrawlSpace.sm),
                  child: Text(widget.suffix!, style: tt.bodyLarge!.copyWith(color: cs.onSurfaceVariant)),
                ),
              ?widget.trailing,
            ],
          ),
        ),
        if (err)
          Padding(
            padding: const EdgeInsets.only(top: TrawlSpace.xs, left: TrawlSpace.xs),
            child: Text(widget.errorText!, style: tt.bodySmall!.copyWith(color: cs.error)),
          ),
      ],
    );
  }
}

/// A grouped card of rows. Empty children draw nothing.
Widget group(List<Widget> children) => TrawlGroup(children: children);

/// A title in small capitals above a group, with an optional action at the end.
Widget sectionHeader(String title, {Widget? trailing}) => TrawlSectionHeader(title: title, trailing: trailing);

Future<void> copyText(String text) => Clipboard.setData(ClipboardData(text: text));

/// A host from a link, or the whole text when it is not one.
String hostOf(String url) => Uri.tryParse(url)?.host.isNotEmpty == true ? Uri.parse(url).host : url;

/// File name from a link's last segment.
String nameFromUrl(String url) {
  final segs = Uri.tryParse(url)?.pathSegments.where((s) => s.isNotEmpty) ?? const [];
  return segs.isEmpty ? hostOf(url) : Uri.decodeComponent(segs.last);
}

/// Splits "map-tiles.zip" into ("map-tiles", ".zip").
(String, String) splitExtension(String name) {
  final i = name.lastIndexOf('.');
  if (i <= 0 || name.length - i > 8) return (name, '');
  return (name.substring(0, i), name.substring(i));
}

/// The "Added" snack bar with Undo, shown after a sheet closed. [overlay] is taken from the
/// root navigator before the sheet pops, so it outlives the sheet.
void showAddedSnack(NavigatorState root, DownloadsApi api, List<int> ids, {String message = 'Added'}) {
  final overlay = root.overlay;
  if (overlay == null || ids.isEmpty) return;
  showTrawlSnackBar(
    root.context,
    message,
    overlay: overlay,
    actionLabel: 'Undo',
    onAction: () => api.remove(ids, true),
  );
}

/// A checkbox with a label on one 48 dp line, as the sheets draw it.
class KitCheck extends StatelessWidget {
  const KitCheck({super.key, required this.value, required this.label, required this.onChanged});
  final bool value;
  final String label;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => Material(
    type: MaterialType.transparency,
    child: InkWell(
      borderRadius: TrawlShape.mediumR,
      onTap: () => onChanged(!value),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: TrawlSpace.tapTarget),
        child: Row(
          spacing: TrawlSpace.md,
          children: [
            ExcludeSemantics(child: Checkbox(value: value, onChanged: (v) => onChanged(v ?? false))),
            Expanded(child: Text(label, style: Theme.of(context).textTheme.bodyMedium)),
          ],
        ),
      ),
    ),
  );
}

/// A folder path that may break after each slash, so "Download/Trawl/Compressed" wraps
/// at a slash instead of cutting a name.
String softPath(String path) => path.replaceAll('/', '/\u200b');
