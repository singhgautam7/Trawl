import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/channel/api.g.dart' hide FileKind;
import '../../../core/data/apis.dart';
import '../../../core/errors/error_table.dart';
import '../../../core/format/format.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/app_button.dart';
import '../../../shared/widgets/app_icon_button.dart';
import '../../../shared/widgets/file_type_tile.dart';
import '../../../shared/widgets/timed_snackbar.dart';
import '../../../shared/widgets/trawl_list.dart';
import '../../add/add_entry.dart';
import '../../downloads/widgets/row_text.dart';
import '../../browser/open_browser.dart';

bool looksLikeLink(String t) {
  final s = t.trim();
  if (s.contains(' ') || s.isEmpty) return false;
  final u = Uri.tryParse(s.contains('://') ? s : 'https://$s');
  return u != null && u.host.contains('.') && (!s.contains('://') || u.scheme == 'http' || u.scheme == 'https');
}

String _asUrl(String t) => t.trim().contains('://') ? t.trim() : 'https://${t.trim()}';

/// The idle field (boards H1 to H5). A tap opens [SmartSearch].
class SmartBarField extends StatelessWidget {
  const SmartBarField({super.key, required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      label: 'Paste a link or search the web',
      onTap: onTap,
      excludeSemantics: true,
      child: Material(
        color: cs.surfaceContainerHigh,
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            height: 56,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: TrawlSpace.screenMargin),
              child: Row(
                spacing: TrawlSpace.md,
                children: [
                  Icon(Icons.search_rounded, color: cs.onSurfaceVariant),
                  Expanded(
                    child: Text('Paste a link or search the web', style: Theme.of(context).textTheme.bodyLarge!.copyWith(color: cs.onSurfaceVariant), maxLines: 1, overflow: TextOverflow.ellipsis),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The smart bar while typing (boards H6, H7): suggestions for words, or a link check.
class SmartSearch extends ConsumerStatefulWidget {
  const SmartSearch({super.key, required this.onClose, this.initial = ''});
  final VoidCallback onClose;
  final String initial;

  @override
  ConsumerState<SmartSearch> createState() => _SmartSearchState();
}

class _SmartSearchState extends ConsumerState<SmartSearch> {
  late final _c = TextEditingController(text: widget.initial);
  String _text = '';
  ProbeInfo? _probe;
  bool _probing = false;
  List<String> _suggest = const [];
  List<Bookmark> _marks = const [];
  int _seq = 0;

  @override
  void initState() {
    super.initState();
    _text = widget.initial;
    if (_text.isNotEmpty) _changed(_text);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Future<void> _changed(String t) async {
    final n = ++_seq;
    setState(() {
      _text = t;
      _probe = null;
      _probing = false;
    });
    final s = t.trim();
    if (s.isEmpty) {
      setState(() {
        _suggest = const [];
        _marks = const [];
      });
      return;
    }
    if (looksLikeLink(s)) {
      setState(() => _probing = true);
      final p = await ref.read(downloadsApiProvider).probe(_asUrl(s), const [], null, null);
      if (mounted && n == _seq) setState(() => (_probe = p, _probing = false));
      return;
    }
    final b = ref.read(browserApiProvider);
    final sug = await b.suggestions(s);
    final marks = await b.bookmarks(null, s);
    if (mounted && n == _seq) setState(() => (_suggest = sug, _marks = marks));
  }

  void _browse(String what) {
    widget.onClose();
    openBrowser(GoRouter.of(context), input: what);
  }

  Future<void> _start(ProbeInfo p) async {
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    final ctx = context;
    final r = await ref.read(downloadsApiProvider).add(AddSpec(url: p.url, headers: const [], startNow: true, scheduled: false));
    if (!ctx.mounted) return;
    widget.onClose();
    showTrawlSnackBar(ctx, r.ok ? 'Download added' : fillMessage(errorFor(r.errorId).template, r.errorArgs), isError: !r.ok, overlay: overlay);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final s = _text.trim();
    final p = _probe;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: TrawlSpace.sectionGap,
      children: [
        Material(
          color: cs.surfaceContainerHigh,
          shape: const StadiumBorder(),
          child: SizedBox(
            height: 56,
            child: Row(
              children: [
                const SizedBox(width: TrawlSpace.xs),
                AppIconButton(icon: Icons.arrow_back_rounded, semanticLabel: 'Back', size: 36, kind: AppIconButtonKind.plain, onPressed: widget.onClose),
                Expanded(
                  child: TextField(
                    controller: _c,
                    autofocus: true,
                    onChanged: _changed,
                    textInputAction: TextInputAction.go,
                    onSubmitted: (t) => t.trim().isEmpty ? null : _browse(looksLikeLink(t) ? _asUrl(t) : t.trim()),
                    decoration: const InputDecoration(border: InputBorder.none, filled: false, hintText: 'Paste a link or search the web'),
                  ),
                ),
                if (_text.isNotEmpty)
                  AppIconButton(
                    icon: Icons.close_rounded,
                    semanticLabel: 'Clear',
                    size: 36,
                    kind: AppIconButtonKind.plain,
                    onPressed: () {
                      _c.clear();
                      _changed('');
                    },
                  ),
                const SizedBox(width: TrawlSpace.xs),
              ],
            ),
          ),
        ),
        if (s.isNotEmpty && looksLikeLink(s)) ...[
          if (_probing) const Center(child: Padding(padding: EdgeInsets.all(TrawlSpace.lg), child: CircularProgressIndicator()))
          else if (p != null && p.errorId == null && p.streamType == null)
            _Section(
              title: 'This link is a file',
              child: TrawlGroup(children: [
                TrawlListRow(
                  leading: FileTypeTile(kind: toneOfKind(p.kind)),
                  title: p.name,
                  subtitle: '${formatBytes(p.size)}${p.canResume ? ', can resume' : ''}',
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: TrawlSpace.lg, vertical: TrawlSpace.md),
                  child: Wrap(spacing: TrawlSpace.sm, children: [
                    AppButton(label: 'Start download', type: AppButtonType.primary, height: 40, onPressed: () => _start(p)),
                    AppButton(label: 'Open in browser', type: AppButtonType.outline, height: 40, onPressed: () => _browse(p.url)),
                  ]),
                ),
              ]),
            )
          else
            _Section(
              title: 'Link',
              child: TrawlGroup(children: [
                TrawlListRow(
                  leading: Icon(Icons.public_rounded, color: cs.onSurfaceVariant),
                  title: 'Open in browser',
                  subtitle: s,
                  onTap: () => _browse(_asUrl(s)),
                ),
                TrawlListRow(
                  leading: Icon(Icons.add_link_rounded, color: cs.onSurfaceVariant),
                  title: 'Add as a download',
                  onTap: () {
                    widget.onClose();
                    openAdd(context, text: s);
                  },
                ),
              ]),
            ),
        ] else if (s.isNotEmpty) ...[
          _Section(
            title: 'Search the web',
            child: TrawlGroup(children: [
              for (final q in {s, ..._suggest}.take(4))
                TrawlListRow(
                  leading: Icon(Icons.search_rounded, color: cs.onSurfaceVariant),
                  title: q,
                  onTap: () => _browse(q),
                ),
            ]),
          ),
          if (_marks.isNotEmpty)
            _Section(
              title: 'Bookmarks and history',
              child: TrawlGroup(children: [
                for (final b in _marks.take(3))
                  TrawlListRow(
                    leading: Icon(Icons.bookmark_border_rounded, color: cs.onSurfaceVariant),
                    title: b.title,
                    subtitle: b.url == null ? null : (Uri.tryParse(b.url!)?.host ?? b.url),
                    onTap: b.url == null ? null : () => _browse(b.url!),
                  ),
              ]),
            ),
        ] else
          Text('Paste a link to download it, or type to search.', style: text.bodyMedium!.copyWith(color: cs.onSurfaceVariant)),
      ],
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.child});
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [TrawlSectionHeader(title: title), child],
  );
}
