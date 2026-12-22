import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/motion/motion.dart';
import '../../../core/theme/app_theme.dart';
import 'row_motion.dart';

/// One line of the list: a download, or the name of a group.
class ListEntry {
  const ListEntry.row(int this.id) : header = null;
  const ListEntry.header(String this.header) : id = null;
  final int? id;
  final String? header;
  Object get key => id ?? header!;
}

/// A lazy list whose rows grow in when they are new and shrink out when they go.
///
/// Only a change to [entries] under the same [scope] animates: opening the page, a new
/// tab, filter or sort, and scrolling never do. A row that is not built just comes or goes.
class AnimatedRows extends StatefulWidget {
  const AnimatedRows({
    super.key,
    required this.scope,
    required this.entries,
    required this.hold,
    required this.builder,
    required this.empty,
    this.padding = const EdgeInsets.symmetric(horizontal: TrawlSpace.screenMargin),
  });

  final EdgeInsetsGeometry padding;

  final Object scope;
  final List<ListEntry> entries;

  /// Whether a leaving entry stays for [TrawlMotion.finishHold] first.
  final bool Function(ListEntry) hold;

  /// [first] and [last] say where the entry sits in its card.
  final Widget Function(BuildContext context, ListEntry entry, bool first, bool last) builder;

  /// The sliver when nothing is left to show.
  final Widget empty;

  @override
  State<AnimatedRows> createState() => _AnimatedRowsState();
}

class _AnimatedRowsState extends State<AnimatedRows> {
  /// [AnimatedRows.entries] plus the ones still on their way out.
  late List<ListEntry> _shown = widget.entries;
  final _built = <Object>{};
  final _entering = <Object>{};
  final _leaving = <Object>{};
  final _holding = <Object, Timer>{};

  /// Raised when an entry comes in, so it gets a fresh item.
  final _generation = <Object, int>{};

  @override
  void didUpdateWidget(AnimatedRows old) {
    super.didUpdateWidget(old);
    if (old.scope != widget.scope || !rowOnScreen(context)) {
      _reset();
    } else if (!identical(old.entries, widget.entries)) {
      _apply();
    }
  }

  void _reset() {
    for (final t in _holding.values) {
      t.cancel();
    }
    _holding.clear();
    _leaving.clear();
    _entering.clear();
    _shown = widget.entries;
  }

  void _apply() {
    final next = widget.entries;
    final nextKeys = {for (final e in next) e.key};
    final oldKeys = {for (final e in _shown) e.key};
    for (final k in nextKeys) {
      final returned = _leaving.remove(k) | _cancelHold(k);
      if (returned || !oldKeys.contains(k)) {
        _entering.add(k);
        _generation[k] = (_generation[k] ?? 0) + 1;
      }
    }
    final out = [...next];
    Object? after;
    for (final e in _shown) {
      if (!nextKeys.contains(e.key)) {
        if (!_built.contains(e.key)) continue;
        out.insert(after == null ? 0 : out.indexWhere((x) => x.key == after) + 1, e);
        _leave(e);
      }
      after = e.key;
    }
    _shown = out;
    if (_entering.isNotEmpty) WidgetsBinding.instance.addPostFrameCallback((_) => _entering.clear());
  }

  bool _cancelHold(Object k) {
    final t = _holding.remove(k);
    t?.cancel();
    return t != null;
  }

  void _leave(ListEntry e) {
    final k = e.key;
    if (_leaving.contains(k) || _holding.containsKey(k)) return;
    if (TrawlMotion.levelOf(context) != MotionLevel.off && widget.hold(e)) {
      _holding[k] = Timer(TrawlMotion.finishHold, () {
        _holding.remove(k);
        setState(() => _leaving.add(k));
      });
    } else {
      _leaving.add(k);
    }
  }

  void _drop(Object k) {
    if (!mounted) return;
    setState(() {
      _cancelHold(k);
      _leaving.remove(k);
      _shown = [for (final e in _shown) if (e.key != k) e];
    });
  }

  /// A leaving row that scrolls away is finished with.
  void _unbuilt(Object k) {
    _built.remove(k);
    if (_leaving.contains(k) || _holding.containsKey(k)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!_built.contains(k)) _drop(k);
      });
    }
  }

  @override
  void dispose() {
    for (final t in _holding.values) {
      t.cancel();
    }
    _holding.clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final list = _shown;
    if (list.isEmpty) return widget.empty;
    return SliverPadding(
      padding: widget.padding,
      sliver: SliverList.builder(
        itemCount: list.length,
        findChildIndexCallback: (key) {
          if (key is! ValueKey<Object>) return null;
          final i = list.indexWhere((e) => e.key == key.value);
          return i < 0 ? null : i;
        },
        itemBuilder: (context, i) {
          final e = list[i];
          final k = e.key;
          return _Tracked(
            key: ValueKey<Object>(k),
            onBuilt: () => _built.add(k),
            onGone: () => _unbuilt(k),
            child: TrawlAnimatedListItem(
              key: ValueKey(_generation[k] ?? 0),
              present: !_leaving.contains(k),
              animateIn: _entering.contains(k),
              onRemoved: () => _drop(k),
              child: widget.builder(
                context,
                e,
                i == 0 || list[i - 1].header != null,
                i == list.length - 1 || list[i + 1].header != null,
              ),
            ),
          );
        },
      ),
    );
  }
}

class _Tracked extends StatefulWidget {
  const _Tracked({super.key, required this.onBuilt, required this.onGone, required this.child});
  final VoidCallback onBuilt;
  final VoidCallback onGone;
  final Widget child;

  @override
  State<_Tracked> createState() => _TrackedState();
}

class _TrackedState extends State<_Tracked> {
  @override
  void initState() {
    super.initState();
    widget.onBuilt();
  }

  @override
  void dispose() {
    widget.onGone();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
