// Pieces every browser screen shares: the page view, incognito colours, safe channel calls.
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/channel/api.g.dart';
import '../../core/data/apis.dart';
import '../../core/data/events.dart';
import '../../core/errors/error_table.dart';
import '../../core/theme/app_theme.dart' hide FileKind;
import '../../core/theme/theme_settings.dart';
import '../../shared/widgets/timed_snackbar.dart';
import '../../shared/widgets/trawl_list.dart';
import '../add/kit.dart';

/// The page itself. Tests swap it for a coloured box.
final pageViewProvider = Provider<WidgetBuilder>((ref) => (_) => const _WebPage());

/// Android's WebView as the platform view `trawl/browser`, with hybrid composition.
class _WebPage extends StatelessWidget {
  const _WebPage();

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return PlatformViewLink(
    viewType: 'trawl/browser',
    surfaceFactory: (context, controller) => AndroidViewSurface(
      controller: controller as AndroidViewController,
      gestureRecognizers: {Factory<OneSequenceGestureRecognizer>(EagerGestureRecognizer.new)},
      hitTestBehavior: PlatformViewHitTestBehavior.opaque,
    ),
    onCreatePlatformView: (p) => PlatformViewsService.initExpensiveAndroidView(
      id: p.id,
      viewType: 'trawl/browser',
      layoutDirection: TextDirection.ltr,
      // The colours of the pull to refresh circle.
      creationParams: {'disc': cs.surfaceContainerHigh.toARGB32(), 'arc': cs.primary.toARGB32()},
      creationParamsCodec: const StandardMessageCodec(),
      onFocus: () => p.onFocusChanged(true),
    )
      ..addOnPlatformViewCreatedListener(p.onPlatformViewCreated)
      ..create(),
    );
  }
}

final _incognitoThemeProvider = Provider<ThemeData>(
  (ref) {
    final theme = AppTheme.incognito(ref.watch(themeSettingsProvider.select((s) => s.variant)));
    // As `Theme.of` gives the other one: text styles of the two kinds can't fade into each other.
    return ThemeData.localize(theme, theme.typography.geometryThemeFor(ScriptCategory.englishLike));
  },
);

/// The incognito colours when [incognito]. The Theme widget is always there, so switching
/// tabs never rebuilds the tree below from scratch.
class BrowserTheme extends ConsumerWidget {
  const BrowserTheme({super.key, required this.incognito, required this.child});
  final bool incognito;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      AnimatedTheme(
        data: incognito ? ref.watch(_incognitoThemeProvider) : Theme.of(context),
        duration: TrawlMotion.of(context, TrawlMotion.tabSlide),
        curve: TrawlMotion.curveEffects,
        child: child,
      );
}

/// Whether the tab in front is incognito.
final pageIncognitoProvider = Provider<bool>((ref) => ref.watch(pageStateProvider.select((a) => a.valueOrNull?.incognito ?? false)));

/// The browser pages on screen, in the order they came, each with its incognito colours or null.
/// The app paints the status bar strip, which is above the navigator, from the last one.
final statusStripProvider = StateProvider<Map<Object, ColorScheme?>>((ref) => const {});

/// Every browser page wraps itself in this. A page covered by another one has its tickers off and
/// steps back; a sheet covers nothing, so the strip keeps the page's colours under it.
class StatusStrip extends ConsumerStatefulWidget {
  const StatusStrip({super.key, required this.incognito, required this.child});
  final bool incognito;
  final Widget child;

  @override
  ConsumerState<StatusStrip> createState() => _StatusStripState();
}

class _StatusStripState extends ConsumerState<StatusStrip> {
  late final _strip = ref.read(statusStripProvider.notifier);
  var _gone = false;

  /// After the frame: a provider may not change while widgets build or unmount.
  void _tell(bool there, ColorScheme? scheme) => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!_strip.mounted || (there && _gone)) return;
    final now = _strip.state;
    if (there ? now.containsKey(this) && now[this] == scheme : !now.containsKey(this)) return;
    final next = {...now};
    there ? next[this] = scheme : next.remove(this);
    _strip.state = next;
  });

  @override
  Widget build(BuildContext context) {
    final there = TickerMode.valuesOf(context).enabled && (ModalRoute.of(context)?.isActive ?? true);
    _tell(there, widget.incognito ? ref.watch(_incognitoThemeProvider).colorScheme : null);
    return widget.child;
  }

  @override
  void dispose() {
    _gone = true;
    _tell(false, null);
    super.dispose();
  }
}

/// A sheet opened from the browser, in the browser's colours.
Future<T?> browserSheet<T>(BuildContext context, bool incognito, WidgetBuilder builder) =>
    showSheet<T>(context, (_) => BrowserTheme(incognito: incognito, child: Builder(builder: builder)));

/// Runs a channel call. A throw becomes a snack bar and null, never a crash.
Future<T?> guard<T>(BuildContext context, Future<T> Function() call) async {
  try {
    return await call();
  } catch (e) {
    // Kotlin refuses with a table id in the code or the message; anything else is our fault.
    final id = e is PlatformException ? RegExp(r'E-\d\d').firstMatch('${e.code} ${e.message}')?.group(0) : null;
    if (context.mounted) showTrawlSnackBar(context, errorFor(id).message, isError: true);
    return null;
  }
}

/// A [guard] on the browser API.
Future<T?> browse<T>(BuildContext context, WidgetRef ref, Future<T> Function(BrowserApi api) call) =>
    guard(context, () => call(ref.read(browserApiProvider)));

/// Closes a tab and offers it back. An incognito tab is gone at once, so it gets no Undo.
/// [reopened] runs after Undo, if the screen is still there.
Future<void> closeTab(BuildContext context, WidgetRef ref, int id, {required bool incognito, VoidCallback? reopened}) async {
  final overlay = Overlay.of(context, rootOverlay: true); // the last tab takes its screen with it
  final api = ref.read(browserApiProvider);
  final ok = await guard(context, () async {
    await api.closeTab(id);
    return true;
  });
  if (ok != true || !overlay.mounted) return;
  showTrawlSnackBar(
    overlay.context,
    incognito ? 'Incognito tab closed' : 'Tab closed',
    overlay: overlay,
    actionLabel: incognito ? null : 'Undo',
    onAction: incognito
        ? null
        : () async {
            await guard(overlay.context, () => api.reopenTab(id));
            if (context.mounted) reopened?.call();
          },
  );
}

/// A snack bar for a command that answered "not ok".
void showResult(BuildContext context, CommandResult? r, {String? done}) {
  if (r == null) return;
  if (r.ok) {
    if (done != null) showTrawlSnackBar(context, done);
    return;
  }
  showTrawlSnackBar(context, fillMessage(errorFor(r.errorId).template, r.errorArgs?.cast<String, String>()), isError: true);
}

/// One row of a grouped card that is built lazily: only the first and last round off.
class CardSlice extends StatelessWidget {
  const CardSlice({super.key, required this.first, required this.last, required this.child});
  final bool first;
  final bool last;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    const r = Radius.circular(TrawlShape.largeIncreased);
    return Material(
      color: cs.surfaceContainer,
      borderRadius: BorderRadius.vertical(top: first ? r : Radius.zero, bottom: last ? r : Radius.zero),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [if (!first) Divider(height: 1, thickness: 1, color: cs.outlineVariant), child],
      ),
    );
  }
}

/// A sheet row with an icon at the start, as the page tools draw them.
TrawlListRow iconRow(BuildContext context, IconData icon, String title, VoidCallback? onTap, {Widget? trailing, String? subtitle}) =>
    TrawlListRow(
      leading: Icon(icon, size: TrawlSpace.xl, color: Theme.of(context).colorScheme.onSurfaceVariant),
      title: title,
      subtitle: subtitle,
      trailing: trailing,
      onTap: onTap,
      titleLines: 2,
    );
