// The browser screen (boards B1, B2, B15, B17): the page with its bars over it.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/launch.dart' show wantsMessage;
import '../../app/routes.dart';
import '../../core/channel/api.g.dart';
import '../../core/data/events.dart';
import '../../core/errors/error_table.dart';
import '../../core/settings/settings_store.dart';
import '../../core/motion/motion.dart';
import '../../core/theme/app_theme.dart' hide FileKind;
import '../../core/utils/breakpoints.dart';
import '../../shared/widgets/app_button.dart';
import '../../shared/widgets/trawl_list.dart';
import '../more/page_kit.dart' show ProblemView;
import 'bars.dart';
import '../../shared/widgets/timed_snackbar.dart';
import 'browser_state.dart';
import 'found_sheet.dart';
import 'prompts.dart';
import 'start_page.dart';
import 'open_browser.dart';

/// Height of the address row: 4 above the 48 field and 8 below.
const _addressHeight = TrawlSpace.xs + TrawlSpace.tapTarget + TrawlSpace.sm;

class BrowserPage extends ConsumerStatefulWidget {
  const BrowserPage({super.key, this.input});

  /// An address or search words to open, or `newTab` / `incognito` from a shortcut.
  final String? input;

  @override
  ConsumerState<BrowserPage> createState() => _BrowserPageState();
}

class _BrowserPageState extends ConsumerState<BrowserPage> with TickerProviderStateMixin {
  /// Another tab came to the front: it slides in a little from its side while a cover fades off it.
  /// The web view is one native view, so there is no old page left to slide out.
  late final _turn = AnimationController(vsync: this, value: 1, duration: TrawlMotion.tabSlide);
  late final _turnIn = CurvedAnimation(parent: _turn, curve: TrawlMotion.curveEffects);
  var _from = 1;

  /// Built once: a rebuild of this screen never rebuilds the web view.
  late final Widget _page = Builder(builder: ref.read(pageViewProvider));
  final _address = FocusNode();
  final _typed = ValueNotifier<String>('');
  var _barsHidden = false;

  /// 0 with the bars there, 1 with them away. The page is resized once, while a bar covers the
  /// change: before they leave and after they are back. In between it only moves.
  late final _away = AnimationController(vsync: this, duration: TrawlMotion.fxDefault);
  late final _awayIn = CurvedAnimation(parent: _away, curve: TrawlMotion.curveEffects);

  /// The finger that scrolls. A second one means a pinch, which moves no bars.
  int? _finger;
  var _finding = false;
  BrowserPromptEvent? _popup;
  Future<void> _prompts = Future.value();
  var _down = 0.0, _up = 0.0;

  void _open(String input) {
    if (!mounted) return;
    browse(context, ref, (api) async {
      switch (input) {
        case 'newTab' || 'incognito':
          final private = input == 'incognito' || ref.read(settingProvider('br.incognitoDefault')) == true;
          await api.openTab(null, private, false);
        default:
          await api.load(input);
      }
    });
  }

  @override
  void initState() {
    super.initState();
    _address.addListener(_addressFocus);
    final input = widget.input;
    if (input != null && input.isNotEmpty) WidgetsBinding.instance.addPostFrameCallback((_) => _open(input));
  }

  @override
  void dispose() {
    if (_statusHidden) SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    _awayIn.dispose();
    _away.dispose();
    _turnIn.dispose();
    _turn.dispose();
    _address.dispose();
    _typed.dispose();
    super.dispose();
  }

  void _addressFocus() => setState(() {
    if (!_address.hasFocus) _typed.value = '';
  });

  void _showBars() {
    _down = _up = 0;
    if (_barsHidden) _setHidden(false);
  }

  var _statusHidden = false;

  /// With `br.fullscreen` the status bar goes and comes with the bars.
  void _setHidden(bool hidden) {
    final status = hidden && ref.read(settingProvider('br.fullscreen')) == true;
    if (status != _statusHidden) {
      _statusHidden = status;
      SystemChrome.setEnabledSystemUIMode(status ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge);
    }
    _away.duration = TrawlMotion.of(context, TrawlMotion.fxDefault);
    setState(() => _barsHidden = hidden);
    hidden ? _away.forward() : _away.reverse();
  }

  void _onDown(PointerDownEvent e) {
    _finger = _finger == null ? e.pointer : -1;
    _down = _up = 0;
  }

  /// The page is a platform view, so its scrolling is read from the finger.
  void _onDrag(PointerMoveEvent e) {
    if (e.pointer != _finger) return;
    final dy = e.delta.dy;
    if (dy.abs() < e.delta.dx.abs()) return;
    if (dy < 0) {
      _up = 0;
      _down -= dy;
      // A screen reader can't scroll the bars back, so they stay for it.
      if (!_barsHidden && !_finding && _down > TrawlSpace.xl && !_address.hasFocus && !MediaQuery.accessibleNavigationOf(context)) {
        _setHidden(true);
      }
    } else if (dy > 0) {
      _down = 0;
      _up += dy;
      if (_up > TrawlSpace.md) _showBars();
    }
  }

  void _onPrompt(BrowserPromptEvent e) {
    if (e.type == 'popup') {
      setState(() => _popup = e);
      return;
    }
    // One sheet at a time, in the order they came.
    _prompts = _prompts.then((_) async {
      if (mounted) await showBrowserPrompt(context, ref, e);
    });
  }

  Future<void> _back(PageState? s) async {
    if (_finding) return _closeFind();
    if (_address.hasFocus) return _address.unfocus();
    if (s != null && s.canBack) {
      await browse(context, ref, (api) => api.back());
      return;
    }
    switch (ref.read(settingProvider('br.backNoHistory'))) {
      case 'nothing':
        return;
      case 'downloads':
        context.go(Routes.downloads);
        return;
    }
    // ponytail: the contract has no "opened by" tab id, so any tab but the last is closed.
    if (s != null && s.tabCount > 1) {
      await closeTab(context, ref, s.tabId, incognito: s.incognito);
    } else {
      context.canPop() ? context.pop() : context.go(Routes.home);
    }
  }

  void _closeFind() {
    setState(() => _finding = false);
    browse(context, ref, (api) => api.clearFind());
  }

  void _find() {
    if (mounted) setState(() => _finding = true);
  }

  void _onPageChange(PageState? old, PageState now) {
    if (old == null) return;
    if (old.url != now.url || old.tabId != now.tabId) {
      _showBars();
      if (_finding) _closeFind();
      if (_popup != null) setState(() => _popup = null);
    }
    if (old.tabId != now.tabId && (ModalRoute.of(context)?.isCurrent ?? false) && TrawlMotion.levelOf(context) != MotionLevel.off) {
      // ponytail: ids grow with each new tab, so they stand for the order; send positions if tabs can be moved.
      _from = now.tabId > old.tabId ? 1 : -1;
      _turn.forward(from: 0);
    }
    if (old.foundCount == 0 && now.foundCount > 0 && old.tabId == now.tabId && ref.read(settingProvider('br.media.sheetAuto')) == true) {
      if (ModalRoute.of(context)?.isCurrent ?? false) showFoundSheet(context, now.incognito);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(browserInputProvider, (_, input) {
      if (input == null) return;
      ref.read(browserInputProvider.notifier).state = null;
      _open(input);
    });
    ref.listen(messageProvider, (_, e) {
      final v = e.valueOrNull;
      if (v == null || !wantsMessage(ref.read(settingProvider('nt.messages')), v)) return;
      final def = errorFor(v.id);
      final args = v.args.cast<String, String>();
      final line = args.containsKey('scheme') ? def.variants['scheme'] ?? def.message : def.message;
      showTrawlSnackBar(context, fillMessage(line, args), isError: true);
    });
    ref.listen(browserPromptProvider, (_, e) {
      final v = e.valueOrNull;
      if (v != null) _onPrompt(v);
    });
    ref.listen(pageStateProvider, (old, now) {
      final v = now.valueOrNull;
      if (v != null) _onPageChange(old?.valueOrNull, v);
    });
    final (url, errorCode, incognito, failed, ready) = ref.watch(
      pageStateProvider.select((a) {
        final s = a.valueOrNull;
        return (s?.url ?? '', s?.errorCode, s?.incognito ?? false, a.hasError && s == null, s != null);
      }),
    );

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back(ref.read(pageStateProvider).valueOrNull);
      },
      child: StatusStrip(
        incognito: incognito,
        child: BrowserTheme(
          incognito: incognito,
          child: Builder(
            builder: (context) => Scaffold(
              resizeToAvoidBottomInset: false,
              body: failed ? _noBrowser() : _body(context, url, errorCode, incognito, ready),
            ),
          ),
        ),
      ),
    );
  }

  /// `state()` itself failed: there is no page to show.
  Widget _noBrowser() => _problem(Icons.error_outline_rounded, internalError, () => ref.invalidate(pageStateProvider));

  Widget _body(BuildContext context, String url, String? errorCode, bool incognito, bool ready) {
    final cs = Theme.of(context).colorScheme;
    final addressLow = ref.watch(settingProvider('br.addressBottom')) == true;
    final inset = systemNavBarInset(context);
    final bar = TrawlSpace.sm + TrawlSpace.tapTarget + TrawlSpace.lg + inset;
    // The keyboard resizes the page only when it types into the page itself, not into the
    // address field, the find bar or a sheet.
    final typingInPage = !_address.hasFocus && !_finding && (ModalRoute.of(context)?.isCurrent ?? true);
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final top = addressLow ? 0.0 : _addressHeight;
    final barsBelow = bar + (addressLow ? _addressHeight : 0);
    // The address field and find bar sit above the keyboard when the address is at the bottom.
    final lowSlot = keyboard > bar ? keyboard : bar;
    final hidden = _barsHidden && !_finding;

    Widget away(Widget child, double dy) => IgnorePointer(
      ignoring: hidden,
      child: ExcludeSemantics(
        excluding: hidden,
        child: AnimatedBuilder(
          animation: _awayIn,
          builder: (_, child) => FractionalTranslation(translation: Offset(0, _awayIn.value * dy), child: child),
          child: child,
        ),
      ),
    );

    final address = ColoredBox(
      color: cs.surface,
      child: _finding ? FindBar(onClose: _closeFind) : AddressBar(focus: _address, typed: _typed),
    );

    Widget turning(Widget child) => AnimatedBuilder(
      animation: _turnIn,
      builder: (_, child) => FractionalTranslation(translation: Offset((1 - _turnIn.value) * _from / 4, 0), child: child),
      child: child,
    );

    /// Something in the page's place: between the bars, or the whole screen once they start to leave.
    Widget inPage(Widget child) => AnimatedBuilder(
      animation: _awayIn,
      builder: (_, child) {
        final whole = _barsHidden || _awayIn.value > 0;
        final at = top * (1 - _awayIn.value);
        // The full height from the start, so its foot is below the screen until it has moved up.
        var below = whole ? inset - at : barsBelow;
        if (typingInPage && keyboard > 0 && keyboard > below) below = keyboard;
        return Positioned(left: 0, right: 0, top: at, bottom: below, child: child!);
      },
      child: child,
    );

    return Stack(
      children: [
        inPage(
          turning(
            Listener(
              onPointerDown: _onDown,
              onPointerMove: _onDrag,
              onPointerUp: (_) => _finger = null,
              onPointerCancel: (_) => _finger = null,
              child: _page,
            ),
          ),
        ),
        if (ready && (errorCode != null || url.isEmpty))
          inPage(
            turning(
              ColoredBox(
                color: cs.surface,
                child: errorCode != null ? CantLoad(errorCode: errorCode) : StartPage(incognito: incognito),
              ),
            ),
          ),
        inPage(
          IgnorePointer(
            child: AnimatedBuilder(
              animation: _turnIn,
              builder: (_, _) => _turnIn.value == 1
                  ? const SizedBox.shrink()
                  : ColoredBox(color: cs.surface.withValues(alpha: 1 - _turnIn.value)),
            ),
          ),
        ),
        AnimatedBuilder(
          animation: _awayIn,
          builder: (_, child) => Positioned(left: 0, right: 0, top: top * (1 - _awayIn.value), child: child!),
          child: const PageProgress(),
        ),
        Positioned(
          left: 0,
          right: 0,
          top: addressLow ? 0 : _addressHeight,
          bottom: addressLow ? lowSlot + _addressHeight : (keyboard > 0 ? keyboard : bar),
          child: ListenableBuilder(
            listenable: _typed,
            builder: (context, _) => _typed.value.trim().isEmpty
                ? const SizedBox.shrink()
                : Suggestions(text: _typed.value.trim(), focus: _address),
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          top: addressLow ? null : 0,
          bottom: addressLow ? lowSlot : null,
          child: away(address, addressLow ? 3 : -1),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: away(BrowserBar(onFind: _find), 1),
        ),
        if (_popup != null)
          Positioned(
            left: TrawlSpace.screenMargin,
            right: TrawlSpace.screenMargin,
            bottom: (hidden ? inset : barsBelow) + TrawlSpace.sm,
            child: _popupBar(_popup!),
          ),
      ],
    );
  }

  Widget _popupBar(BrowserPromptEvent e) {
    void answer(bool allow) {
      setState(() => _popup = null);
      browse(context, ref, (api) => api.answerPrompt(e.promptId, allow, false));
    }

    return TrawlCard(
      padding: const EdgeInsets.fromLTRB(TrawlSpace.lg, TrawlSpace.xs, TrawlSpace.xs, TrawlSpace.xs),
      child: Builder(
        builder: (context) => Row(
          spacing: TrawlSpace.sm,
          children: [
            Expanded(
              child: Text('Pop-up blocked from ${e.host}', maxLines: 2, overflow: TextOverflow.ellipsis),
            ),
            AppButton(label: 'Allow', height: 40, onPressed: () => answer(true)),
            CloseButton(onPressed: () => answer(false)),
          ],
        ),
      ),
    );
  }
}

/// A centred problem with Try again, with words from the error table.
Widget _problem(IconData icon, ErrorDef e, VoidCallback retry) => Center(
  child: SingleChildScrollView(
    padding: const EdgeInsets.symmetric(horizontal: TrawlSpace.screenMargin),
    child: ProblemView(icon: icon, title: e.title, line: fillMessage(e.template), onRetry: retry),
  ),
);

/// The page could not be opened (board B15).
class CantLoad extends ConsumerWidget {
  const CantLoad({super.key, required this.errorCode});
  final String errorCode;

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      _problem(Icons.public_off_rounded, errorFor(errorCode), () => browse(context, ref, (api) => api.reload()));
}
