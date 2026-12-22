// The browser's bars: address, find, loading line and the five round buttons.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/channel/api.g.dart';
import '../../core/data/apis.dart';
import '../../core/data/events.dart';
import '../../core/motion/motion.dart';
import '../../core/settings/settings_store.dart';
import '../../core/theme/app_theme.dart' hide FileKind;
import '../../core/utils/breakpoints.dart';
import '../../shared/widgets/animated_amount.dart';
import '../../shared/widgets/app_icon_button.dart';
import '../../shared/widgets/trawl_ink_well.dart';
import '../../shared/widgets/trawl_progress.dart';
import '../../shared/widgets/trawl_search_pill.dart';
import '../add/kit.dart' show hostOf;
import 'browser_state.dart';
import 'found_sheet.dart';
import 'tabs_page.dart';
import 'tools_sheet.dart';

T _pageValue<T>(WidgetRef ref, T Function(PageState? s) pick) => ref.watch(pageStateProvider.select((a) => pick(a.valueOrNull)));

/// The field with the address, and Reload beside it. A sideways swipe changes tab.
class AddressBar extends ConsumerStatefulWidget {
  const AddressBar({super.key, required this.focus, required this.typed});
  final FocusNode focus;

  /// What is being typed, for the suggestions.
  final ValueNotifier<String> typed;

  @override
  ConsumerState<AddressBar> createState() => _AddressBarState();
}

class _AddressBarState extends ConsumerState<AddressBar> {
  final _text = TextEditingController();
  var _editing = false;

  /// How many times Reload was tapped: the arrow makes one turn for each.
  var _turns = 0;

  @override
  void initState() {
    super.initState();
    widget.focus.addListener(_onFocus);
  }

  @override
  void dispose() {
    widget.focus.removeListener(_onFocus);
    _text.dispose();
    super.dispose();
  }

  void _onFocus() {
    if (!widget.focus.hasFocus && _editing) setState(() => _editing = false);
  }

  void _edit() {
    _text.text = ref.read(pageStateProvider).valueOrNull?.url ?? '';
    _text.selection = TextSelection(baseOffset: 0, extentOffset: _text.text.length);
    setState(() => _editing = true);
  }

  void _submit(String input) {
    widget.focus.unfocus();
    if (input.trim().isNotEmpty) browse(context, ref, (api) => api.load(input.trim()));
  }

  Future<void> _swipe(double velocity) async {
    if (velocity == 0 || ref.read(settingProvider('br.swipeTabs')) != true) return;
    final tabs = await browse(context, ref, (api) => api.tabs());
    if (tabs == null || !mounted) return;
    final i = tabs.indexWhere((t) => t.active);
    final next = i + (velocity < 0 ? 1 : -1);
    if (i >= 0 && next >= 0 && next < tabs.length) await browse(context, ref, (api) => api.selectTab(tabs[next].id));
  }

  @override
  Widget build(BuildContext context) {
    final (url, secure, loading, incognito) = _pageValue(
      ref,
      (s) => (s?.url ?? '', s?.secure ?? false, s?.loading ?? false, s?.incognito ?? false),
    );
    final reload = !_editing && url.isNotEmpty; // a new tab has nothing to load again
    return Padding(
      padding: EdgeInsets.fromLTRB(
        TrawlSpace.screenMargin,
        TrawlSpace.xs,
        reload ? TrawlSpace.lg : TrawlSpace.screenMargin,
        TrawlSpace.sm,
      ),
      child: Row(
        spacing: TrawlSpace.xs,
        children: [
          Expanded(
            child: _editing
                ? TrawlSearchPill(
                    controller: _text,
                    focusNode: widget.focus,
                    hint: _hint,
                    keyboardType: TextInputType.url,
                    textInputAction: TextInputAction.go,
                    incognito: incognito,
                    interceptBack: false, // the page has its own Back
                    backLabel: 'Close address',
                    onClose: widget.focus.unfocus,
                    onChanged: (v) => widget.typed.value = v,
                    onSubmitted: _submit,
                    onTapOutside: (_) {},
                  )
                : _Address(url: url, secure: secure, onTap: _edit, onSwipe: _swipe),
          ),
          if (reload)
            AnimatedRotation(
              turns: loading ? 0 : _turns.toDouble(),
              duration: loading ? Duration.zero : TrawlMotion.of(context, TrawlMotion.themeRevealSubtle),
              curve: TrawlMotion.curveEffects,
              child: AppIconButton(
                icon: loading ? Icons.close_rounded : Icons.refresh_rounded,
                semanticLabel: loading ? 'Stop' : 'Reload',
                onPressed: () {
                  if (!loading) setState(() => _turns++);
                  browse(context, ref, (api) => loading ? api.stop() : api.reload());
                },
              ),
            ),
        ],
      ),
    );
  }
}

const _hint = 'Search or type an address';

/// The address at rest: the same pill, with the site in it. It takes no text, so a swipe
/// along it changes tab.
class _Address extends StatelessWidget {
  const _Address({required this.url, required this.secure, required this.onTap, required this.onSwipe});
  final String url;
  final bool secure;
  final VoidCallback onTap;
  final ValueChanged<double> onSwipe;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Semantics(
      textField: true,
      label: url.isEmpty ? _hint : 'Address, ${hostOf(url)}',
      onTap: onTap,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        onHorizontalDragEnd: (d) => onSwipe(d.primaryVelocity ?? 0),
        child: Container(
          height: TrawlSpace.tapTarget,
          padding: const EdgeInsets.only(right: TrawlSpace.lg),
          decoration: BoxDecoration(color: cs.surfaceContainerHigh, borderRadius: TrawlShape.fullR),
          child: Row(
            children: [
              SizedBox.square(
                dimension: TrawlSpace.tapTarget,
                child: Icon(
                  url.isEmpty ? Icons.search_rounded : (secure ? Icons.lock_rounded : Icons.info_outline_rounded),
                  size: url.isEmpty ? TrawlSpace.xl : TrawlSpace.lg,
                  color: cs.onSurfaceVariant,
                ),
              ),
              Expanded(
                child: Text(
                  url.isEmpty ? _hint : hostOf(url),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodyLarge!.copyWith(color: url.isEmpty ? cs.onSurfaceVariant : cs.onSurface),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Words the search engine and history offer while typing.
class Suggestions extends ConsumerStatefulWidget {
  const Suggestions({super.key, required this.text, required this.focus});
  final String text;
  final FocusNode focus;

  @override
  ConsumerState<Suggestions> createState() => _SuggestionsState();
}

class _SuggestionsState extends ConsumerState<Suggestions> {
  var _items = const <String>[];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(Suggestions old) {
    super.didUpdateWidget(old);
    if (old.text != widget.text) _load();
  }

  Future<void> _load() async {
    final asked = widget.text;
    try {
      final r = await ref.read(browserApiProvider).suggestions(asked);
      if (mounted && asked == widget.text) setState(() => _items = r);
    } catch (_) {
      // Suggestions are a help, not a need.
      if (mounted) setState(() => _items = const []);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_items.isEmpty) return const SizedBox.shrink();
    final cs = Theme.of(context).colorScheme;
    return Material(
      color: cs.surface,
      child: ListView.builder(
        padding: const EdgeInsets.symmetric(vertical: TrawlSpace.sm),
        itemCount: _items.length,
        itemBuilder: (context, i) => TrawlInkWell(
          onTap: () {
            widget.focus.unfocus();
            browse(context, ref, (api) => api.load(_items[i]));
          },
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: TrawlSpace.tapTarget),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: TrawlSpace.screenMargin, vertical: TrawlSpace.sm),
              child: Row(
                spacing: TrawlSpace.lg,
                children: [
                  Icon(Icons.search_rounded, size: TrawlSpace.lg, color: cs.onSurfaceVariant),
                  Expanded(child: Text(_items[i], maxLines: 1, overflow: TextOverflow.ellipsis)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Find in page, in the address bar's place. No board: built like the address bar.
class FindBar extends ConsumerStatefulWidget {
  const FindBar({super.key, required this.onClose});
  final VoidCallback onClose;

  @override
  ConsumerState<FindBar> createState() => _FindBarState();
}

class _FindBarState extends ConsumerState<FindBar> {
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    void next(bool forward) => browse(context, ref, (api) => api.findNext(forward));
    return Padding(
      padding: const EdgeInsets.fromLTRB(TrawlSpace.screenMargin, TrawlSpace.xs, TrawlSpace.md, TrawlSpace.sm),
      child: Row(
        children: [
          Expanded(
            child: TrawlSearchPill(
              controller: _text,
              hint: 'Find in page',
              interceptBack: false, // the page has its own Back
              backLabel: 'Close find',
              incognito: ref.watch(pageIncognitoProvider),
              onClose: widget.onClose,
              onChanged: (v) => browse(context, ref, (api) => api.findInPage(v)),
              onSubmitted: (_) => next(true),
              onTapOutside: (_) {},
            ),
          ),
          AppIconButton(icon: Icons.keyboard_arrow_up_rounded, semanticLabel: 'Previous match', onPressed: () => next(false)),
          AppIconButton(icon: Icons.keyboard_arrow_down_rounded, semanticLabel: 'Next match', onPressed: () => next(true)),
        ],
      ),
    );
  }
}

/// The loading line. Only this rebuilds as the page loads.
class PageProgress extends ConsumerWidget {
  const PageProgress({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final progress = _pageValue(ref, (s) => s != null && s.loading ? s.progress : null);
    return progress == null
        ? const SizedBox.shrink()
        : IgnorePointer(
            child: Semantics(
              label: 'Loading',
              child: TrawlLinearProgress(value: progress / 100, flat: true),
            ),
          );
  }
}

/// Back, Forward, Found files, Tabs, Menu.
class BrowserBar extends ConsumerWidget {
  const BrowserBar({super.key, required this.onFind});

  /// Opens the find bar, asked from the page tools.
  final VoidCallback onFind;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    return ColoredBox(
      color: cs.surface,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          TrawlSpace.screenMargin,
          TrawlSpace.sm,
          TrawlSpace.screenMargin,
          TrawlSpace.lg + systemNavBarInset(context),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Consumer(
              builder: (context, ref, _) => AppIconButton(
                icon: Icons.arrow_back_rounded,
                semanticLabel: 'Back',
                onPressed: _pageValue(ref, (s) => s?.canBack ?? false) ? () => browse(context, ref, (api) => api.back()) : null,
              ),
            ),
            Consumer(
              builder: (context, ref, _) => AppIconButton(
                icon: Icons.arrow_forward_rounded,
                semanticLabel: 'Forward',
                onPressed: _pageValue(ref, (s) => s?.canForward ?? false) ? () => browse(context, ref, (api) => api.forward()) : null,
              ),
            ),
            const FoundButton(),
            const _TabsButton(),
            AppIconButton(
              icon: Icons.more_vert_rounded,
              semanticLabel: 'Page tools',
              onPressed: () => showPageTools(context, ref, onFind: onFind),
            ),
          ],
        ),
      ),
    );
  }
}

class _TabsButton extends ConsumerWidget {
  const _TabsButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final count = _pageValue(ref, (s) => s?.tabCount ?? 1);
    return Stack(
      alignment: Alignment.center,
      children: [
        AppIconButton(
          icon: Icons.crop_square_rounded,
          glyphSize: TrawlSpace.xl + TrawlSpace.xs,
          semanticLabel: '$count tabs',
          onPressed: () => openTabs(context),
        ),
        IgnorePointer(
          child: ExcludeSemantics(
            child: Text(
              count > 99 ? '99' : '$count',
              textScaler: TextScaler.noScaling,
              style: Theme.of(context).textTheme.labelSmall,
            ),
          ),
        ),
      ],
    );
  }
}

/// The found-files button. Its badge counts up at most every 2 seconds, rolling and bumping
/// (HANDOFF section 9), and only this widget rebuilds.
class FoundButton extends ConsumerStatefulWidget {
  const FoundButton({super.key});

  @override
  ConsumerState<FoundButton> createState() => _FoundButtonState();
}

class _FoundButtonState extends ConsumerState<FoundButton> with SingleTickerProviderStateMixin {
  static const _gap = Duration(seconds: 2);
  late final _bump = AnimationController(vsync: this);
  var _shown = 0, _latest = 0;
  Timer? _quiet;

  static final _scale = TweenSequence<double>([
    TweenSequenceItem(tween: Tween(begin: 1, end: 1.15), weight: 1),
    TweenSequenceItem(tween: Tween(begin: 1.15, end: 1), weight: 1),
  ]);

  @override
  void initState() {
    super.initState();
    _shown = _latest = ref.read(pageStateProvider).valueOrNull?.foundCount ?? 0;
  }

  @override
  void dispose() {
    _quiet?.cancel();
    _bump.dispose();
    super.dispose();
  }

  void _count(int n) {
    _latest = n;
    // A new page empties the count at once.
    if (n < _shown) {
      _quiet?.cancel();
      setState(() => _shown = n);
    } else if (!(_quiet?.isActive ?? false)) {
      _apply();
    }
  }

  void _apply() {
    if (!mounted || _latest == _shown) return;
    setState(() => _shown = _latest);
    _quiet = Timer(_gap, _apply);
    if (TrawlMotion.levelOf(context) == MotionLevel.expressive) {
      _bump
        ..duration = TrawlMotion.fastCurve.settle
        ..forward(from: 0);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(pageStateProvider.select((a) => a.valueOrNull?.foundCount ?? 0), (_, n) => _count(n));
    final cs = Theme.of(context).colorScheme;
    final badge = ref.watch(settingProvider('br.media.badge')) != false;
    return ScaleTransition(
      scale: _bump.drive(_scale),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          AppIconButton(
            icon: Icons.download_rounded,
            kind: _shown > 0 ? AppIconButtonKind.tonal : AppIconButtonKind.standard,
            semanticLabel: 'Found files, ${_shown == 0 ? 'none' : _shown}',
            onPressed: () => showFoundSheet(context, ref.read(pageStateProvider).valueOrNull?.incognito ?? false),
          ),
          if (badge && _shown > 0)
            Positioned(
              top: 0,
              right: 0,
              child: IgnorePointer(
                child: ExcludeSemantics(
                  child: Container(
                    constraints: const BoxConstraints(minWidth: TrawlSpace.lg + 2),
                    padding: const EdgeInsets.symmetric(horizontal: TrawlSpace.xs, vertical: 1),
                    decoration: BoxDecoration(color: cs.primary, borderRadius: TrawlShape.fullR),
                    child: AnimatedValueText(
                      value: _shown.toDouble(),
                      text: '$_shown',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.labelSmall!.copyWith(color: cs.onPrimary),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
