import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/breakpoints.dart';
import '../../shared/widgets/trawl_app_bar.dart';

class DownloadsPage extends StatelessWidget {
  const DownloadsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return TrawlHeaderPage(
      header: const TrawlAppBar(title: 'Downloads'),
      body: ListView(
        padding: EdgeInsets.fromLTRB(TrawlSpace.screenMargin, 0,
            TrawlSpace.screenMargin, navBarBottomPadding(context)),
        children: [
          TrawlHeaderPage.gap(),
          Text('Downloads', style: Theme.of(context).textTheme.bodyMedium),
        ],
      ),
    );
  }
}
