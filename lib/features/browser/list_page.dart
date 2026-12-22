// The frame of bookmarks, history and site settings: a back header over a lazy list.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/errors/error_table.dart';
import '../../core/theme/app_theme.dart' hide FileKind;
import '../../core/utils/breakpoints.dart';
import '../../shared/widgets/trawl_app_bar.dart';
import '../../shared/widgets/trawl_empty_state.dart';
import '../../shared/widgets/trawl_shape_loader.dart';
import 'browser_state.dart';

class BrowserListPage extends ConsumerWidget {
  const BrowserListPage({super.key, required this.title, this.actions, this.search, required this.slivers});
  final String title;
  final List<Widget>? actions;
  final TrawlHeaderSearch? search;
  final List<Widget> slivers;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final incognito = ref.watch(pageIncognitoProvider);
    return BrowserTheme(
      incognito: incognito,
      child: Scaffold(
        body: TrawlHeaderPage(
          header: TrawlAppBar(title: title, showBack: true, showBrand: false, actions: actions, search: search),
          body: CustomScrollView(
            slivers: [
              TrawlHeaderPage.sliverGap(),
              for (final s in slivers)
                SliverPadding(padding: const EdgeInsets.symmetric(horizontal: TrawlSpace.screenMargin), sliver: s),
              SliverToBoxAdapter(child: SizedBox(height: systemNavBarInset(context) + TrawlSpace.xxl)),
            ],
          ),
        ),
      ),
    );
  }
}

/// Loading, a failed read with Try again, or nothing to list.
Widget stateSliver({required bool loading, required bool failed, required VoidCallback retry, required Widget empty}) =>
    SliverToBoxAdapter(
      child: failed
          ? TrawlEmptyState(
              icon: Icons.error_outline_rounded,
              title: internalError.title,
              description: internalError.message,
              actionLabel: FixButton.tryAgain.label,
              onAction: retry,
            )
          : loading
          ? const Padding(padding: EdgeInsets.all(TrawlSpace.xxl), child: Center(child: TrawlShapeLoader(size: 40)))
          : empty,
    );
