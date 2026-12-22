import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/errors/error_table.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/breakpoints.dart';
import '../../shared/widgets/trawl_app_bar.dart';
import '../../shared/widgets/trawl_bottom_sheet.dart';
import '../../shared/widgets/trawl_list.dart';
import '../add/kit.dart' show showSheet;
import '../more/page_kit.dart';

typedef Licence = ({String name, String version, String licence, String copyright, String text});

/// The bundle of `assets/licenses.json`, a test can replace it.
final licenceBundleProvider = Provider<AssetBundle>((ref) => rootBundle);

final licencesProvider = FutureProvider.autoDispose<List<Licence>>((ref) async {
  final json = jsonDecode(await ref.watch(licenceBundleProvider).loadString('assets/licenses.json', cache: false)) as Map<String, dynamic>;
  final texts = json['texts'] as Map<String, dynamic>;
  return [
    for (final i in (json['items'] as List).cast<Map<String, dynamic>>())
      (
        name: i['name'] as String,
        version: i['version'] as String? ?? '',
        licence: i['licence'] as String,
        copyright: i['copyright'] as String? ?? '',
        text: texts[i['text']] as String? ?? '',
      ),
  ];
});

class LicencesPage extends ConsumerWidget {
  const LicencesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(licencesProvider);
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      body: TrawlHeaderPage(
        header: const TrawlAppBar(title: 'Open-source licences', showBack: true, showBrand: false),
        body: items.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (_, _) => Center(
            child: ProblemView(
              title: 'Couldn\u2019t read the licences',
              line: errorFor(null).message,
              onRetry: () => ref.invalidate(licencesProvider),
            ),
          ),
          data: (list) => ListView.separated(
            padding: EdgeInsets.fromLTRB(0, 0, 0, systemNavBarInset(context) + TrawlSpace.xxl),
            itemCount: list.length + 1,
            separatorBuilder: (_, i) => i == 0 ? const SizedBox.shrink() : Divider(height: 1, color: cs.outlineVariant),
            itemBuilder: (context, i) {
              if (i == 0) return TrawlHeaderPage.gap();
              final l = list[i - 1];
              return TrawlListRow(
                title: l.name,
                titleLines: 2,
                subtitle: [l.version, l.licence].where((s) => s.isNotEmpty).join(', '),
                subtitleLines: 2,
                trailing: const TrawlChevron(),
                onTap: () => showSheet<void>(
                  context,
                  (_) => TrawlBottomSheet(
                    title: l.name,
                    description: l.licence,
                    child: Text('${l.copyright}\n\n${l.text}', style: Theme.of(context).textTheme.bodySmall),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
