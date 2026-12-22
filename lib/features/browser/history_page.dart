// History (board B12), read 50 at a time and grouped by day.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/channel/api.g.dart';
import '../../core/data/apis.dart';
import '../../core/format/format.dart';
import '../../core/theme/app_theme.dart' hide FileKind;
import '../../shared/widgets/app_icon_button.dart';
import '../../shared/widgets/trawl_app_bar.dart';
import '../../shared/widgets/trawl_empty_state.dart';
import '../../shared/widgets/trawl_list.dart';
import '../add/kit.dart' show hostOf;
import '../more/page_kit.dart' show pageNowProvider;
import 'browser_state.dart';
import 'list_page.dart';
import 'tools_sheet.dart';

const _pageSize = 50;

class HistoryPage extends ConsumerStatefulWidget {
  const HistoryPage({super.key});

  @override
  ConsumerState<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends ConsumerState<HistoryPage> {
  final _search = TextEditingController();
  final _items = <HistoryItem>[];

  /// A day name, or a visit with where it sits in the day's card.
  var _rows = <Object>[];
  var _loaded = false, _failed = false, _loading = false, _end = false;

  /// Bumped by a new search, so a late answer to the old one is dropped.
  var _query = 0;

  @override
  void initState() {
    super.initState();
    _more();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _reload() {
    _query++;
    _items.clear();
    _end = _loading = _failed = _loaded = false;
    _rows = [];
    _more();
  }

  Future<void> _more() async {
    if (_loading || _end || _failed) return;
    _loading = true;
    final asked = _query;
    try {
      final next = await ref.read(browserApiProvider).history(_search.text.isEmpty ? null : _search.text, _items.length, _pageSize);
      if (!mounted || asked != _query) return;
      setState(() {
        _items.addAll(next);
        _end = next.length < _pageSize;
        _loading = false;
        _loaded = true;
        _group();
      });
    } catch (_) {
      if (mounted && asked == _query) {
        setState(() {
          _failed = true;
          _loading = false;
        });
      }
    }
  }

  void _group() {
    final now = ref.read(pageNowProvider);
    final today = DateUtils.dateOnly(now);
    final yesterday = DateTime(today.year, today.month, today.day - 1);
    String day(HistoryItem h) {
      final d = DateUtils.dateOnly(DateTime.fromMillisecondsSinceEpoch(h.visitedAt));
      return d == today ? 'Today' : (d == yesterday ? 'Yesterday' : formatDate(h.visitedAt, now: now));
    }

    final days = [for (final h in _items) day(h)];
    _rows = [
      for (final (i, h) in _items.indexed) ...[
        if (i == 0 || days[i] != days[i - 1]) days[i],
        (h, i == 0 || days[i] != days[i - 1], i == _items.length - 1 || days[i] != days[i + 1]),
      ],
    ];
  }

  Future<void> _delete(HistoryItem h) async {
    final ok = await browse(context, ref, (api) async {
      await api.deleteHistory([h.id]);
      return true;
    });
    if (ok == true && mounted) {
      setState(() {
        _items.remove(h);
        _group();
      });
    }
  }

  Future<void> _open(HistoryItem h) async {
    final router = GoRouter.of(context);
    await browse(context, ref, (api) => api.load(h.url));
    if (router.canPop()) router.pop();
  }

  @override
  Widget build(BuildContext context) => BrowserListPage(
    title: 'History',
    search: TrawlHeaderSearch(controller: _search, onChanged: (_) => setState(_reload), hint: 'Search history'),
    actions: [
      Builder(
        builder: (c) => AppIconButton(
          icon: Icons.delete_sweep_outlined,
          semanticLabel: 'Clear history',
          onPressed: () async {
            await showClearData(c, ref.read(pageIncognitoProvider));
            if (mounted) setState(_reload);
          },
        ),
      ),
    ],
    slivers: [
      if (!_loaded || _rows.isEmpty)
        stateSliver(
          loading: !_loaded,
          failed: _failed,
          retry: () => setState(_reload),
          empty: TrawlEmptyState(
            icon: Icons.history_rounded,
            title: _search.text.isEmpty ? 'No history yet' : 'Nothing matches',
            description: _search.text.isEmpty ? 'Pages you visit are listed here.' : 'Try other words.',
          ),
        )
      else
        SliverList.builder(
          itemCount: _rows.length,
          itemBuilder: (context, i) {
            if (i >= _rows.length - 8) WidgetsBinding.instance.addPostFrameCallback((_) => _more());
            final row = _rows[i];
            if (row is String) {
              return Padding(
                padding: EdgeInsets.only(top: i == 0 ? 0 : TrawlSpace.sectionGap - TrawlSpace.sm),
                child: TrawlSectionHeader(title: row),
              );
            }
            final (h, first, last) = row as (HistoryItem, bool, bool);
            return CardSlice(
              key: ValueKey(h.id),
              first: first,
              last: last,
              child: TrawlListRow(
                title: h.title.isEmpty ? hostOf(h.url) : h.title,
                subtitle: '${hostOf(h.url)} \u00b7 ${formatClock(h.visitedAt)}',
                onTap: () => _open(h),
                trailing: AppIconButton(
                  icon: Icons.close_rounded,
                  size: 36,
                  semanticLabel: 'Delete from history',
                  onPressed: () => _delete(h),
                ),
              ),
            );
          },
        ),
    ],
  );
}
