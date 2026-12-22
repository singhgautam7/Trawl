import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/channel/api.g.dart';
import '../../core/data/apis.dart';
import '../../core/data/events.dart';
import '../../core/errors/error_table.dart';
import '../../core/format/format.dart';
import '../../core/theme/app_theme.dart' hide FileKind;
import '../../shared/widgets/app_button.dart';
import '../../shared/widgets/error_banner.dart';
import '../../shared/widgets/trawl_chips.dart';
import '../../shared/widgets/trawl_list.dart';
import '../../shared/widgets/trawl_shape_loader.dart';
import 'kit.dart';

/// Asks which video, audio and subtitles to take from a stream (board B7). Returns the
/// choice, or null when the person closes the sheet. The browser's Found list uses it too.
Future<StreamChoice?> showQualitySheet(
  BuildContext context, {
  required String url,
  List<HeaderPair> headers = const [],
  String? cookies,
  String? userAgent,
  String? title,
  String? folder,
}) => showSheet<StreamChoice>(
  context,
  (_) => QualitySheet(url: url, headers: headers, cookies: cookies, userAgent: userAgent, title: title, folder: folder),
);

class QualitySheet extends ConsumerStatefulWidget {
  const QualitySheet({super.key, required this.url, this.headers = const [], this.cookies, this.userAgent, this.title, this.folder});
  final String url;
  final List<HeaderPair> headers;
  final String? cookies;
  final String? userAgent;
  final String? title;

  /// Where it will be saved, when the caller knows; else the main folder is shown.
  final String? folder;

  @override
  ConsumerState<QualitySheet> createState() => _QualitySheetState();
}

class _QualitySheetState extends ConsumerState<QualitySheet> {
  StreamInfo? _info;
  var _failed = false;
  String? _video;
  String? _audio;
  final _subs = <String>{};

  @override
  void initState() {
    super.initState();
    ref
        .read(streamsApiProvider)
        .inspect(widget.url, widget.headers, widget.cookies, widget.userAgent)
        .then((i) {
          if (!mounted) return;
          setState(() {
            _info = i;
            _video = (i.video.where((o) => o.selected).firstOrNull ?? i.video.firstOrNull)?.id;
            _audio = (i.audio.where((o) => o.selected).firstOrNull ?? i.audio.firstOrNull)?.id;
            _subs.addAll([for (final o in i.subtitles) if (o.selected) o.id]);
          });
        })
        .catchError((_) {
          if (mounted) setState(() => _failed = true);
        });
  }

  int _bytes() {
    final i = _info;
    if (i == null) return -1;
    final v = i.video.where((o) => o.id == _video).firstOrNull?.bytes ?? 0;
    final a = i.audio.where((o) => o.id == _audio).firstOrNull?.bytes ?? 0;
    return v < 0 || a < 0 ? -1 : v + a;
  }

  @override
  Widget build(BuildContext context) {
    final i = _info;
    final err = _failed ? 'E-53' : i?.errorId;
    final cs = Theme.of(context).colorScheme;
    final bytes = _bytes();
    final free = ref.watch(systemStateProvider).valueOrNull;
    return KitSheet(
      title: 'Choose quality',
      description: widget.title ?? i?.title,
      actions: err != null || i == null
          ? null
          : AppButton(
              label: bytes < 0 ? 'Download' : 'Download ${formatBytes(bytes)}',
              type: AppButtonType.primary,
              fullWidth: true,
              onPressed: () => Navigator.of(context).pop(
                StreamChoice(type: i.type, subtitleIds: _subs.toList(), videoId: _video, audioId: _audio),
              ),
            ),
      child: err != null
          ? ErrorBanner(message: errorFor(err).message)
          : i == null
          ? const Padding(
              padding: EdgeInsets.symmetric(vertical: TrawlSpace.xl),
              child: Center(child: TrawlShapeLoader(size: 40)),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: TrawlSpace.lg,
              children: [
                if (i.video.isNotEmpty)
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      sectionHeader('Video'),
                      group([
                        for (final o in i.video)
                          TrawlListRow(
                            minHeight: 60,
                            onTap: () => setState(() => _video = o.id),
                            leading: Icon(
                              _video == o.id ? Icons.radio_button_checked_rounded : Icons.radio_button_unchecked_rounded,
                              size: 20,
                              color: _video == o.id ? cs.primary : cs.outline,
                            ),
                            title: o.label,
                            subtitle: o.bytes < 0 ? null : formatBytes(o.bytes),
                          ),
                      ]),
                    ],
                  ),
                if (i.audio.length > 1) _chips('Audio', i.audio, (o) => _audio == o.id, (o) => setState(() => _audio = o.id)),
                if (i.subtitles.isNotEmpty)
                  _chips('Subtitles', i.subtitles, (o) => _subs.contains(o.id), (o) => setState(() => _subs.contains(o.id) ? _subs.remove(o.id) : _subs.add(o.id))),
                if (free != null)
                  group([
                    KitRow(
                      leading: const TrawlIconTile(icon: Icons.folder_rounded),
                      title: widget.folder ?? free.folderLabel,
                      subtitle: '${formatBytes(free.freeBytes)} free',
                    ),
                  ]),
              ],
            ),
    );
  }

  Widget _chips(String title, List<StreamOption> opts, bool Function(StreamOption) on, void Function(StreamOption) tap) =>
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          sectionHeader(title),
          Wrap(
            spacing: TrawlSpace.sm,
            runSpacing: TrawlSpace.sm,
            children: [for (final o in opts) TrawlChip(label: o.label, selected: on(o), onTap: () => tap(o))],
          ),
        ],
      );
}
