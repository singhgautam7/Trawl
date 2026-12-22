// The browser screen (boards B1, B2, B15, B17): the page with its bars over it.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/routes.dart';
import '../../core/channel/api.g.dart';
import '../../core/data/events.dart';
import '../../core/errors/error_table.dart';
import '../../core/settings/settings_store.dart';
import '../../core/theme/app_theme.dart' hide FileKind;
import '../../core/utils/breakpoints.dart';
import '../../shared/widgets/app_button.dart';
import '../../shared/widgets/trawl_empty_state.dart';
import '../../shared/widgets/trawl_list.dart';
import 'bars.dart';
import 'browser_state.dart';
import 'found_sheet.dart';
import 'prompts.dart';
import 'start_page.dart';

/// Height of the address row: 4 above the 48 field and 8 below.
const _addressHeight = TrawlSpace.xs + TrawlSpace.tapTarget + TrawlSpace.sm;

class BrowserPage extends ConsumerStatefulWidget {
  const BrowserPage({super.key, this.input});

  /// An address or search words to open, or `newTab` / `incognito` from a shortcut.
  final String? input;

  @override
  ConsumerState<BrowserPage> createState() => _BrowserPageState();
}

class _BrowserPageState extends ConsumerState<BrowserPage> {
  /// Built once: a rebuild of this screen never rebuilds the web view.
  late final Widget _page = Builder(builder: ref.read(pageViewProvider));
  final _address = FocusNode();
  final _typed = ValueNotifier<String>('');
  var _barsHidden = false;
  var _finding = false;
  BrowserPromptEvent? _popup;
  Future<void> _prompts = Future.value();
  var _down = 0.0, _up = 0.0;

  @override
  void initState() {
    super.initState();
    _address.addListener(_addressFocus);
    final input = widget.input;
    if (input != null && input.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        browse(context, ref, (api) async {
          switch (input) {
            case 'newTab' || 'incognito':
              await api.openTab(null, input == 'incognito', false);
            default:
              await api.load(input);
          }
        });
      });
    }
  }

  @override
  void dispose() {
    _address.dispose();
    _typed.dispose();
    super.dispose();
  }

  void _addressFocus() => setState(() {
    if (!_address.hasFocus) _typed.value = '';
  });

  void _showBars() {
    _down = _up = 0;
    if (_barsHidden) setState(() => _barsHidden = false);
  }

  /// The page is a platform view, so its scrolling is read from the finger.
  void _onDrag(PointerMoveEvent e) {
    final dy = e.delta.dy;
    if (dy < 0) {
      _up = 0;
      _down -= dy;
      if (!_barsHidden && !_finding && _down > TrawlSpace.xl && !_address.hasFocus) setState(() => _barsHidden = true);
    } else if (dy > 0) {
      _down = 0;
      _up += dy;
      if (_up > TrawlSpace.xs) _showBars();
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
      await browse(context, ref, (api) => api.closeTab(s.tabId));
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
    if (old.foundCount == 0 && now.foundCount > 0 && old.tabId == now.tabId && ref.read(settingProvider('br.media.sheetAuto')) == true) {
      if (ModalRoute.of(context)?.isCurrent ?? false) showFoundSheet(context, now.incognito);
    }
  }

  @override
  Widget build(BuildContext context) {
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
      child: BrowserTheme(
        incognito: incognito,
        child: Builder(
          builder: (context) => Scaffold(
            resizeToAvoidBottomInset: false,
            body: failed ? _noBrowser() : _body(context, url, errorCode, incognito, ready),
          ),
        ),
      ),
    );
  }

  /// `state()` itself failed: there is no page to show.
  Widget _noBrowser() => Center(
    child: SingleChildScrollView(
      child: TrawlEmptyState(
        icon: Icons.error_outline_rounded,
        title: internalError.title,
        description: internalError.message,
        actionLabel: FixButton.tryAgain.label,
        onAction: () => ref.invalidate(pageStateProvider),
      ),
    ),
  );

  Widget _body(BuildContext context, String url, String? errorCode, bool incognito, bool ready) {
    final cs = Theme.of(context).colorScheme;
    final addressLow = ref.watch(settingProvider('br.addressBottom')) == true;
    final inset = systemNavBarInset(context);
    final bar = TrawlSpace.sm + TrawlSpace.tapTarget + TrawlSpace.lg + inset;
    // The keyboard resizes the page only when it types into the page itself, not into the
    // address field, the find bar or a sheet.
    final typingInPage = !_address.hasFocus && !_finding && (ModalRoute.of(context)?.isCurrent ?? true);
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final pageTop = addressLow || _barsHidden ? 0.0 : _addressHeight;
    final pageBottom = typingInPage && keyboard > 0
        ? keyboard
        : _barsHidden
        ? inset
        : bar + (addressLow ? _addressHeight : 0);
    // The address field and find bar sit above the keyboard when the address is at the bottom.
    final lowSlot = keyboard > bar ? keyboard : bar;
    final slide = TrawlMotion.of(context, TrawlMotion.fxDefault);
    final hidden = _barsHidden && !_finding;

    Widget away(Widget child, double dy) => IgnorePointer(
      ignoring: hidden,
      child: ExcludeSemantics(
        excluding: hidden,
        child: AnimatedSlide(offset: Offset(0, hidden ? dy : 0), duration: slide, curve: TrawlMotion.curveEffects, child: child),
      ),
    );

    final address = ColoredBox(
      color: cs.surface,
      child: _finding ? FindBar(onClose: _closeFind) : AddressBar(focus: _address, typed: _typed),
    );

    return Stack(
      children: [
        Positioned(
          left: 0,
          right: 0,
          top: pageTop,
          bottom: pageBottom,
          child: Listener(onPointerDown: (_) => _down = _up = 0, onPointerMove: _onDrag, child: _page),
        ),
        if (ready && (errorCode != null || url.isEmpty))
          Positioned(
            left: 0,
            right: 0,
            top: pageTop,
            bottom: pageBottom,
            child: ColoredBox(
              color: cs.surface,
              child: errorCode != null ? CantLoad(errorCode: errorCode) : StartPage(incognito: incognito),
            ),
          ),
        Positioned(left: 0, right: 0, top: pageTop, child: const PageProgress()),
        ListenableBuilder(
          listenable: _typed,
          builder: (context, _) => _typed.value.trim().isEmpty
              ? const SizedBox.shrink()
              : Positioned(
                  left: 0,
                  right: 0,
                  top: addressLow ? 0 : _addressHeight,
                  bottom: addressLow ? lowSlot + _addressHeight : (keyboard > 0 ? keyboard : bar),
                  child: Suggestions(text: _typed.value.trim(), focus: _address),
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
            bottom: (hidden ? inset : bar + (addressLow ? _addressHeight : 0)) + TrawlSpace.sm,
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

/// The page could not be opened (board B15), with words from the error table.
class CantLoad extends ConsumerWidget {
  const CantLoad({super.key, required this.errorCode});
  final String errorCode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final e = errorFor(errorCode);
    return Center(
      child: SingleChildScrollView(
        child: TrawlEmptyState(
          icon: Icons.public_off_rounded,
          title: e.title,
          description: fillMessage(e.message),
          actionLabel: FixButton.tryAgain.label,
          onAction: () => browse(context, ref, (api) => api.reload()),
        ),
      ),
    );
  }
}
