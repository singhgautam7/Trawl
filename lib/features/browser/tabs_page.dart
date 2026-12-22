// Tabs (boards B9 and B10).
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/channel/api.g.dart';
import '../../core/data/apis.dart';
import '../../core/data/events.dart';
import '../../core/motion/motion.dart';
import '../../core/theme/app_theme.dart' hide FileKind;
import '../../core/utils/breakpoints.dart';
import '../../shared/widgets/app_icon_button.dart';
import '../../shared/widgets/trawl_app_bar.dart';
import '../../shared/widgets/trawl_ink_well.dart';
import '../../shared/widgets/trawl_menu.dart';
import '../../shared/widgets/trawl_segmented_control.dart';
import '../add/kit.dart' show hostOf;
import 'browser_state.dart';
import 'list_page.dart';

/// Height of a card's title row and of its picture.
const _cardHead = TrawlSpace.tapTarget - TrawlSpace.xs;
const _cardPicture = TrawlSpace.listItem3 + TrawlSpace.cardPadding + TrawlSpace.sectionGap;

void openTabs(BuildContext context) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const TabsPage()));

class TabsPage extends ConsumerStatefulWidget {
  const TabsPage({super.key});

  @override
  ConsumerState<TabsPage> createState() => _TabsPageState();
}

class _TabsPageState extends ConsumerState<TabsPage> with SingleTickerProviderStateMixin {
  /// The cards of the other side come in from it: incognito from the right, tabs from the left.
  late final _side = AnimationController(vsync: this, value: 1, duration: TrawlMotion.tabSlide);
  late final _in = CurvedAnimation(parent: _side, curve: TrawlMotion.curveEffects);
  List<BrowserTab>? _tabs;
  var _failed = false;
  late var _incognito = ref.read(pageStateProvider).valueOrNull?.incognito ?? false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _in.dispose();
    _side.dispose();
    super.dispose();
  }

  void _show(bool incognito) {
    if (incognito == _incognito) return;
    setState(() => _incognito = incognito);
    if (TrawlMotion.levelOf(context) != MotionLevel.off) _side.forward(from: 0);
  }

  Widget _slid(Widget child) => AnimatedBuilder(
    animation: _in,
    builder: (_, child) => Transform.translate(
      offset: Offset((1 - _in.value) * (_incognito ? 1 : -1) * TrawlSpace.listItem3, 0),
      child: child,
    ),
    child: child,
  );

  Future<void> _load() async {
    try {
      final tabs = await ref.read(browserApiProvider).tabs();
      if (mounted) {
        setState(() {
          _tabs = tabs;
          _failed = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  /// [last]: no tab of this kind is left after it. The last tab leads to the start page, the last
  /// incognito one back to the tabs, if there are any.
  Future<void> _close(Future<void> Function() call, {required bool last}) async {
    final others = (_tabs ?? const []).any((t) => t.incognito != _incognito);
    await call();
    if (!mounted) return;
    if (!last || (_incognito && others)) {
      if (last) _show(false);
      return _load();
    }
    // With no tab at all Android has opened an empty one. With incognito ones left, it has not.
    if (others) await browse(context, ref, (api) => api.openTab(null, false, false));
    if (mounted) Navigator.of(context).pop();
  }

  /// A command that ends on the page.
  Future<void> _leave(Future<void> Function(BrowserApi api) call) async {
    await browse(context, ref, call);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final all = _tabs ?? const <BrowserTab>[];
    final shown = [for (final t in all) if (t.incognito == _incognito) t];
    final privateCount = all.where((t) => t.incognito).length;
    return StatusStrip(
      incognito: _incognito,
      child: BrowserTheme(
        incognito: _incognito,
        child: Builder(
          builder: (context) {
            final cs = Theme.of(context).colorScheme;
            return Scaffold(
              body: TrawlHeaderPage(
                header: TrawlAppBar(
                  title: 'Tabs',
                  showBack: true,
                  showBrand: false,
                  actions: [
                    AppIconButton(
                      icon: Icons.add_rounded,
                      semanticLabel: 'New tab',
                      onPressed: () => _leave((api) => api.openTab(null, _incognito, false)),
                    ),
                    Builder(
                      builder: (c) => AppIconButton(
                        icon: Icons.more_vert_rounded,
                        semanticLabel: 'Tab options',
                        onPressed: () async {
                          final v = await showTrawlMenu<bool>(
                            context: c,
                            entries: [
                              TrawlMenuEntry(
                                value: true,
                                label: _incognito ? 'Close all incognito tabs' : 'Close all tabs',
                                icon: Icons.close_rounded,
                                destructive: true,
                              ),
                            ],
                          );
                          if (v == true && mounted) await _close(() => browse(context, ref, (api) => api.closeAllTabs(_incognito)), last: true);
                        },
                      ),
                    ),
                  ],
                ),
                body: CustomScrollView(
                  slivers: [
                    TrawlHeaderPage.sliverGap(),
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(
                        TrawlSpace.screenMargin, 0, TrawlSpace.screenMargin, TrawlSpace.lg),
                      sliver: SliverList.list(
                        children: [
                          TrawlSegmentedControl<bool>(
                            values: const [false, true],
                            labels: ['Tabs ${all.length - privateCount}', 'Incognito $privateCount'],
                            selected: _incognito,
                            showCheck: false,
                            height: 40,
                            onSelected: _show,
                          ),
                          if (_incognito)
                            Padding(
                              padding: const EdgeInsets.only(top: TrawlSpace.lg),
                              child: Text(
                                'Incognito tabs keep no history or cookies once closed.',
                                style: Theme.of(context).textTheme.bodyMedium!.copyWith(color: cs.onSurfaceVariant),
                              ),
                            ),
                        ],
                      ),
                    ),
                    SliverFadeTransition(
                      opacity: _in,
                      sliver: SliverPadding(
                      padding: const EdgeInsets.symmetric(horizontal: TrawlSpace.screenMargin),
                      sliver: _failed || shown.isEmpty
                          ? stateSliver(
                              loading: _tabs == null,
                              failed: _failed,
                              retry: _load,
                              empty: _slid(
                                Padding(
                                  padding: const EdgeInsets.all(TrawlSpace.xxl),
                                  child: Text(_incognito ? 'No incognito tabs' : 'No tabs open', textAlign: TextAlign.center),
                                ),
                              ),
                            )
                          : SliverGrid.builder(
                              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: 2,
                                crossAxisSpacing: TrawlSpace.md,
                                mainAxisSpacing: TrawlSpace.md,
                                mainAxisExtent: _cardHead + _cardPicture,
                              ),
                              itemCount: shown.length,
                              itemBuilder: (context, i) {
                                final t = shown[i];
                                void close() => _close(
                                  () => closeTab(context, ref, t.id, incognito: t.incognito, reopened: _load),
                                  last: shown.length == 1,
                                );
                                return _SwipeAway(
                                  key: ValueKey(t.id),
                                  onGone: () {
                                    close();
                                    // A swiped card has to leave the list at once.
                                    setState(() => _tabs = [for (final o in all) if (o.id != t.id) o]);
                                  },
                                  child: _slid(
                                    _TabCard(
                                      tab: t,
                                      onTap: () => _leave((api) => api.selectTab(t.id)),
                                      onClose: close,
                                    ),
                                  ),
                                );
                              },
                            ),
                      ),
                    ),
                    SliverToBoxAdapter(child: SizedBox(height: systemNavBarInset(context) + TrawlSpace.xxl)),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// A sideways swipe takes the card away. It fades as it goes, as it crosses the card beside it.
class _SwipeAway extends StatefulWidget {
  const _SwipeAway({super.key, required this.onGone, required this.child});
  final VoidCallback onGone;
  final Widget child;

  @override
  State<_SwipeAway> createState() => _SwipeAwayState();
}

class _SwipeAwayState extends State<_SwipeAway> {
  final _gone = ValueNotifier(0.0);

  @override
  void dispose() {
    _gone.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Dismissible(
    key: widget.key!,
    resizeDuration: null,
    movementDuration: TrawlMotion.levelOf(context) == MotionLevel.off ? Duration.zero : TrawlMotion.fxDefault,
    onUpdate: (d) {
      _gone.value = d.progress;
      if (d.reached && !d.previousReached) TrawlHaptics.threshold();
    },
    onDismissed: (_) => widget.onGone(),
    child: ValueListenableBuilder(
      valueListenable: _gone,
      builder: (_, gone, child) => Opacity(opacity: 1 - gone, child: child),
      child: widget.child,
    ),
  );
}

class _TabCard extends StatelessWidget {
  const _TabCard({required this.tab, required this.onTap, required this.onClose});
  final BrowserTab tab;
  final VoidCallback onTap;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final title = tab.title.isNotEmpty ? tab.title : (tab.url.isEmpty ? 'New tab' : hostOf(tab.url));
    // Grey lines stand in until there is a picture of the page.
    final lines = ColoredBox(
      color: cs.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.all(TrawlSpace.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: TrawlSpace.sm,
          children: [
            for (final w in const [0.4, 0.9, 0.85, 0.7, 0.88, 0.5])
              FractionallySizedBox(
                widthFactor: w,
                child: Container(
                  height: TrawlSpace.sm,
                  decoration: BoxDecoration(color: cs.surfaceContainerHighest, borderRadius: TrawlShape.fullR),
                ),
              ),
          ],
        ),
      ),
    );
    return Material(
      color: cs.surfaceContainer,
      shape: RoundedRectangleBorder(
        borderRadius: TrawlShape.cardR,
        side: tab.active ? BorderSide(color: cs.primary, width: 2) : BorderSide.none,
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          Positioned.fill(
            child: TrawlInkWell(
              onTap: onTap,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    height: _cardHead,
                    alignment: Alignment.centerLeft,
                    padding: const EdgeInsets.only(left: TrawlSpace.md, right: TrawlSpace.tapTarget),
                    child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.labelMedium),
                  ),
                  Expanded(
                    child: ExcludeSemantics(
                      child: tab.thumbPath == null
                          ? lines
                          : Image.file(
                              File(tab.thumbPath!),
                              fit: BoxFit.cover,
                              alignment: Alignment.topCenter,
                              cacheWidth: 400,
                              errorBuilder: (_, _, _) => lines,
                            ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Positioned(
            top: 0,
            right: 0,
            child: SizedBox.square(
              dimension: TrawlSpace.tapTarget,
              child: IconButton(
                tooltip: 'Close tab',
                padding: EdgeInsets.zero,
                onPressed: onClose,
                icon: CircleAvatar(
                  radius: TrawlSpace.md + 2,
                  backgroundColor: cs.surfaceContainerHigh,
                  child: Icon(Icons.close_rounded, size: TrawlSpace.lg, color: cs.onSurface),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
