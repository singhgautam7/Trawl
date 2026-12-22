import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../shared/widgets/trawl_list.dart';
import '../more/page_kit.dart';

const _guides = [
  (Icons.link_rounded, 'Paste a link', 'Put it in the bar on Home, or share it to Trawl from another app.'),
  (
    Icons.language_rounded,
    'Find files on a page',
    'Open the page in Trawl\u2019s browser. When the download button lights up, tap it.',
  ),
  (Icons.build_rounded, 'When a link expires', 'Tap Fix. A new link carries on from what you already have.'),
  (Icons.schedule_rounded, 'Download at night', 'Set a start and stop time in Queue, on Wi-Fi only.'),
  (
    Icons.hub_rounded,
    'Torrents',
    'Paste a magnet link or open a torrent file, choose the files you want, then start. Only share and download what you have the right to.',
  ),
  (Icons.battery_alert_rounded, 'If downloads stop by themselves', 'Let Trawl run in the background, in Permissions.'),
];

class HowToPage extends StatelessWidget {
  const HowToPage({super.key});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return SubPage(
      title: 'How to use',
      children: [
        for (final (icon, title, line) in _guides)
          Padding(
            padding: const EdgeInsets.only(bottom: TrawlSpace.cardGap),
            child: TrawlCard(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: TrawlSpace.lg,
                children: [
                  TrawlIconTile(icon: icon),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title, style: tt.titleMedium),
                        Text(line, style: tt.bodyMedium!.copyWith(color: cs.onSurfaceVariant)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
