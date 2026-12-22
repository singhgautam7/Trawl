// The new tab (boards B1 and B17).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/routes.dart';
import '../../core/channel/api.g.dart';
import '../../core/data/apis.dart';
import '../../core/settings/settings_store.dart';
import '../../core/theme/app_theme.dart' hide FileKind;
import '../../core/theme/trawl_tokens.dart' as th;
import '../../shared/widgets/trawl_empty_state.dart';
import '../../shared/widgets/trawl_ink_well.dart';
import '../../shared/widgets/trawl_list.dart';
import 'browser_state.dart';

/// The first eight bookmarks. Empty when they can't be read.
final topBookmarksProvider = FutureProvider.autoDispose<List<Bookmark>>((ref) async {
  final all = await ref.watch(browserApiProvider).bookmarks(null, null);
  return all.where((b) => !b.isFolder).take(8).toList();
});

class StartPage extends ConsumerWidget {
  const StartPage({super.key, required this.incognito});
  final bool incognito;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (incognito) {
      return const Center(
        child: SingleChildScrollView(
          child: TrawlEmptyState(
            icon: Icons.visibility_off_rounded,
            title: 'You\u2019re incognito',
            description: 'History and cookies are cleared when you close these tabs. Files you download stay.',
          ),
        ),
      );
    }
    if (ref.watch(settingProvider('br.homepage')) == 'blank') return const SizedBox.expand();
    final theme = Theme.of(context);
    final marks = ref.watch(topBookmarksProvider).valueOrNull ?? const [];
    // Four to a row, each with room for its name at any text size.
    final columns = MediaQuery.textScalerOf(context).scale(1) > 1.3 ? 2 : 4;
    return LayoutBuilder(
      builder: (context, box) => ListView(
        padding: EdgeInsets.fromLTRB(
          TrawlSpace.screenMargin,
          (box.maxHeight / 4).clamp(TrawlSpace.lg, TrawlSpace.xxxl * 2),
          TrawlSpace.screenMargin,
          TrawlSpace.xl,
        ),
        children: [
          Text(
            'Find something to download',
            textAlign: TextAlign.center,
            style: theme.textTheme.headlineMedium!.copyWith(fontWeight: FontWeight.w700),
          ),
          if (marks.isNotEmpty) ...[
            const SizedBox(height: TrawlSpace.xxl + TrawlSpace.sm),
            TrawlSectionHeader(
              title: 'Bookmarks',
              trailing: TrawlSectionAction(label: 'See all', onTap: () => context.push(Routes.bookmarks)),
            ),
            for (var i = 0; i < marks.length; i += columns)
              Padding(
                padding: const EdgeInsets.only(bottom: TrawlSpace.lg),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: TrawlSpace.sm,
                  children: [
                    for (var j = i; j < i + columns; j++)
                      Expanded(child: j < marks.length ? _Tile(marks[j], j) : const SizedBox()),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _Tile extends ConsumerWidget {
  const _Tile(this.mark, this.index);
  final Bookmark mark;
  final int index;

  /// The boards' tile colours, in order.
  static const _tones = [th.FileKind.videos, th.FileKind.programs, th.FileKind.documents, th.FileKind.music];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tone = context.trawl.tone(_tones[index % _tones.length]);
    final text = Theme.of(context).textTheme;
    return TrawlInkWell(
      borderRadius: TrawlShape.largeR,
      onTap: () => browse(context, ref, (api) => api.load(mark.url ?? mark.title)),
      child: Column(
        spacing: TrawlSpace.sm,
        children: [
          Container(
            width: TrawlSpace.listItem1,
            height: TrawlSpace.listItem1,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: tone.bg, borderRadius: BorderRadius.circular(TrawlShape.largeIncreased)),
            child: ExcludeSemantics(
              child: Text(
                mark.title.isEmpty ? '?' : mark.title.characters.first.toUpperCase(),
                textScaler: TextScaler.noScaling,
                style: text.titleLarge!.copyWith(color: tone.fg),
              ),
            ),
          ),
          Text(mark.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: text.labelMedium),
        ],
      ),
    );
  }
}
