import 'package:flutter/material.dart';

import '../../shared/widgets/trawl_list.dart';

/// On every torrent row (decision D21).
class TorrentPill extends StatelessWidget {
  const TorrentPill({super.key});

  @override
  Widget build(BuildContext context) => const TrawlPill(label: 'Torrent');
}
