// Site grabber (boards G1 to G4): what to look for, looking, the files, nothing found.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/channel/api.g.dart';
import '../../core/data/apis.dart';
import '../../core/data/events.dart';
import '../../core/errors/error_table.dart';
import '../../core/format/format.dart';
import '../../core/theme/app_theme.dart' hide FileKind;
import '../../core/utils/breakpoints.dart';
import '../../shared/widgets/app_button.dart';
import '../../shared/widgets/app_icon_button.dart';
import '../../shared/widgets/error_banner.dart';
import '../../shared/widgets/trawl_app_bar.dart';
import '../../shared/widgets/trawl_chips.dart';
import '../../shared/widgets/trawl_empty_state.dart';
import '../../shared/widgets/trawl_list.dart';
import '../../shared/widgets/trawl_menu.dart';
import '../../shared/widgets/trawl_progress.dart';
import '../../shared/widgets/trawl_segmented_control.dart';
import '../add/kit.dart';

enum _Step { setup, looking, results }

const _types = [
  (FileKind.document, 'Documents'),
  (FileKind.video, 'Videos'),
  (FileKind.music, 'Music'),
  (FileKind.photo, 'Photos'),
  (FileKind.compressed, 'Compressed'),
  (FileKind.program, 'Programs'),
];
const _sizes = [null, 10 << 20, 100 << 20, 1 << 30];
const _counts = [50, 200, 500, 1000];

class GrabberPage extends ConsumerStatefulWidget {
  const GrabberPage({super.key, this.url});
  final String? url;

  @override
  ConsumerState<GrabberPage> createState() => _GrabberPageState();
}

class _GrabberPageState extends ConsumerState<GrabberPage> {
  late final _link = TextEditingController(text: widget.url);
  late final _api = ref.read(grabberApiProvider);
  final _kinds = {FileKind.document, FileKind.video};
  var _everything = false;
  var _depth = 1;
  var _sameSite = true;
  int? _maxBytes;
  var _maxFiles = 200;

  var _step = _Step.setup;
  String? _error;

  /// Why the start page could not be read.
  PlatformException? _problem;
  var _files = const <GrabFile>[];
  var _found = 0, _read = 0, _total = 0;
  final _picked = <String>{};
  final _seen = <String>{};
  FileKind? _tab;
  var _bySize = false;
  var _adding = false;

  @override
  void dispose() {
    if (_step == _Step.looking) _api.stop();
    _link.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    final urls = _link.text.split(RegExp(r'\s+')).where((u) => u.isNotEmpty).toList();
    if (urls.isEmpty) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _step = _Step.looking;
      _error = null;
      _problem = null;
      _files = const [];
      _found = _read = _total = 0;
      _picked.clear();
      _seen.clear();
      _tab = null;
    });
    try {
      await _api.start(
        GrabSpec(
          urls: urls,
          kinds: _everything ? FileKind.values : _kinds.toList(),
          depth: _depth,
          sameSite: _sameSite,
          maxFiles: _maxFiles,
          maxBytes: _maxBytes,
        ),
      );
    } catch (_) {
      _fail();
    }
  }

  void _fail() {
    if (mounted) {
      setState(() {
        _step = _Step.setup;
        _error = internalError.message;
      });
    }
  }

  /// Reads the list found so far; new files are ticked unless already in the list.
  Future<void> _take({required bool done}) async {
    try {
      final files = await _api.results();
      if (!mounted || _step == _Step.setup) return;
      setState(() {
        _files = files;
        for (final f in files) {
          if (_seen.add(f.url) && !f.inList) _picked.add(f.url);
        }
        if (done) _step = _Step.results;
      });
    } on PlatformException catch (e) {
      // results() throws the table id when the start page could not be read.
      if (errorFor(e.code) == internalError && e.code != internalError.id) return _fail();
      if (mounted && _step != _Step.setup) {
        setState(() {
          _problem = e;
          _step = _Step.results;
        });
      }
    } catch (_) {
      _fail();
    }
  }

  Future<void> _stop() async {
    try {
      await _api.stop();
    } catch (_) {
      return _fail();
    }
    await _take(done: true);
  }

  Future<void> _download(List<GrabFile> files) async {
    final downloads = ref.read(downloadsApiProvider);
    final root = Navigator.of(context, rootNavigator: true);
    setState(() => _adding = true);
    try {
      final results = await downloads.addMany([
        for (final f in files)
          AddSpec(url: f.url, name: f.name, kind: f.kind, pageUrl: widget.url, headers: [], startNow: true, scheduled: false),
      ]);
      final ids = [for (final r in results) if (r.ok && r.id != null) r.id!];
      showAddedSnack(root, downloads, ids, message: 'Added ${countWord(ids.length, 'file')}');
      if (mounted) Navigator.of(context).maybePop();
    } catch (_) {
      if (mounted) {
        setState(() {
          _adding = false;
          _error = internalError.message;
        });
      }
    }
  }

  List<GrabFile> get _shown {
    final list = [for (final f in _files) if (_tab == null || f.kind == _tab) f];
    if (_bySize) list.sort((a, b) => b.size.compareTo(a.size));
    return list;
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(grabProvider, (_, next) {
      final e = next.valueOrNull;
      if (e == null || _step != _Step.looking) return;
      setState(() {
        _found = e.files;
        _read = e.pagesRead;
        _total = e.pagesTotal;
      });
      _take(done: !e.running);
    });

    final shown = _shown;
    final chosen = [for (final f in shown) if (_picked.contains(f.url)) f];
    final bytes = chosen.fold<int>(0, (s, f) => s + (f.size > 0 ? f.size : 0));
    final results = _step == _Step.results && _files.isNotEmpty;
    final inset = systemNavBarInset(context);

    final button = switch (_step) {
      _Step.setup => ListenableBuilder(
        listenable: _link,
        builder: (context, _) => AppButton(
          label: 'Find files',
          icon: Icons.travel_explore_rounded,
          type: AppButtonType.primary,
          fullWidth: true,
          onPressed: _link.text.trim().isEmpty || (!_everything && _kinds.isEmpty) ? null : _start,
        ),
      ),
      _Step.looking => AppButton(label: 'Stop and pick', fullWidth: true, onPressed: _stop),
      _Step.results when results => AppButton(
        label: chosen.isEmpty
            ? 'Download'
            : 'Download ${countWord(chosen.length, 'file')}${bytes > 0 ? ', ${formatBytes(bytes)}' : ''}',
        type: AppButtonType.primary,
        fullWidth: true,
        isLoading: _adding,
        onPressed: chosen.isEmpty ? null : () => _download(chosen),
      ),
      _ => null,
    };

    return Scaffold(
      body: TrawlHeaderPage(
        header: TrawlAppBar(
          title: results ? countWord(_files.length, 'file') : 'Site grabber',
          subtitle: results ? hostOf(_files.first.url) : null,
          showBack: true,
          showBrand: false,
          // Back from the files returns to the form.
          onBack: _step == _Step.setup ? null : _toSetup,
          actions: !results
              ? null
              : [
                  Builder(
                    builder: (c) => AppIconButton(
                      icon: Icons.sort_rounded,
                      semanticLabel: 'Sort',
                      onPressed: () async {
                        final v = await showTrawlMenu<bool>(
                          context: c,
                          entries: [
                            TrawlMenuEntry(value: false, label: 'Order found', selected: !_bySize),
                            TrawlMenuEntry(value: true, label: 'Largest first', selected: _bySize),
                          ],
                        );
                        if (v != null && mounted) setState(() => _bySize = v);
                      },
                    ),
                  ),
                  AppIconButton(
                    icon: Icons.done_all_rounded,
                    semanticLabel: 'Select all',
                    onPressed: () => setState(() {
                      final all = [for (final f in shown) if (!f.inList) f.url];
                      all.every(_picked.contains) ? _picked.removeAll(all) : _picked.addAll(all);
                    }),
                  ),
                ],
        ),
        body: PopScope(
          canPop: _step == _Step.setup,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) _toSetup();
          },
          child: Column(
            children: [
              Expanded(
                child: CustomScrollView(
                  slivers: [
                    TrawlHeaderPage.sliverGap(),
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(
                        TrawlSpace.screenMargin, 0, TrawlSpace.screenMargin, TrawlSpace.lg),
                      sliver: SliverMainAxisGroup(slivers: _slivers(shown)),
                    ),
                  ],
                ),
              ),
              if (button != null)
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    TrawlSpace.screenMargin, TrawlSpace.sm, TrawlSpace.screenMargin, inset + TrawlSpace.xl),
                  child: button,
                ),
            ],
          ),
        ),
      ),
    );
  }

  void _toSetup() {
    if (_step == _Step.looking) _api.stop();
    setState(() => _step = _Step.setup);
  }

  List<Widget> _slivers(List<GrabFile> shown) {
    switch (_step) {
      case _Step.setup:
        return [SliverList.list(children: _form())];
      case _Step.results when _files.isEmpty:
        return [
          SliverList.list(
            children: [
              if (_problem case final p?)
                _cantRead(p)
              else
                const TrawlEmptyState(
                  icon: Icons.search_off_rounded,
                  title: 'No files of these types',
                  description: 'Look one link deeper, or choose more file types.',
                ),
              Center(child: AppButton(label: 'Change what to look for', height: 40, onPressed: _toSetup)),
            ],
          ),
        ];
      case _Step.looking:
        return [SliverToBoxAdapter(child: _progress()), _fileList(shown)];
      case _Step.results:
        final kinds = [for (final (k, label) in _types) if (_files.any((f) => f.kind == k)) (k, label)];
        return [
          SliverList.list(
            children: [
              if (_error != null) ...[ErrorBanner(message: _error!), const SizedBox(height: TrawlSpace.lg)],
              if (kinds.length > 1) ...[
                Wrap(
                  spacing: TrawlSpace.sm,
                  runSpacing: TrawlSpace.sm,
                  children: [
                    TrawlChip(label: 'All ${_files.length}', selected: _tab == null, onTap: () => setState(() => _tab = null)),
                    for (final (k, label) in kinds)
                      TrawlChip(
                        label: '$label ${_files.where((f) => f.kind == k).length}',
                        selected: _tab == k,
                        onTap: () => setState(() => _tab = k),
                      ),
                  ],
                ),
                const SizedBox(height: TrawlSpace.lg),
              ],
            ],
          ),
          _fileList(shown),
        ];
    }
  }

  Widget _cantRead(PlatformException p) {
    final def = errorFor(p.code);
    final args = (p.details as Map?)?.cast<String, String>() ?? const {};
    final line = args.containsKey('scheme') ? def.variants['scheme']! : def.template;
    return TrawlEmptyState(
      icon: Icons.public_off_rounded,
      title: def.title,
      // These two promise another try, which the grabber does not make.
      description: const {'E-16a', 'E-22'}.contains(def.id) ? '' : fillMessage(line, args),
    );
  }

  Widget _progress() {
    final theme = Theme.of(context);
    final part = _total > 0 ? (_read / _total).clamp(0.0, 1.0) : 0.0;
    const tabular = [FontFeature.tabularFigures()];
    return Padding(
      padding: const EdgeInsets.only(bottom: TrawlSpace.sectionGap),
      child: TrawlCard(
        hero: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: TrawlSpace.lg,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${countWord(_found, 'file')} so far', style: theme.textTheme.titleLarge!.copyWith(fontFeatures: tabular)),
                Text(
                  _total > 0 ? 'Read $_read of ${countWord(_total, 'page')}' : 'Reading the page',
                  style: theme.textTheme.bodyMedium!.copyWith(color: theme.colorScheme.onSurfaceVariant, fontFeatures: tabular),
                ),
              ],
            ),
            Semantics(label: '${(part * 100).round()} percent', child: TrawlLinearProgress(value: part)),
          ],
        ),
      ),
    );
  }

  Widget _fileList(List<GrabFile> files) => SliverList.builder(
    itemCount: files.length,
    itemBuilder: (context, i) {
      final f = files[i];
      final theme = Theme.of(context);
      final cs = theme.colorScheme;
      final on = _picked.contains(f.url);
      void toggle() => setState(() => on ? _picked.remove(f.url) : _picked.add(f.url));
      const r = Radius.circular(TrawlShape.largeIncreased);
      return Material(
        key: ValueKey(f.url),
        color: cs.surfaceContainer,
        borderRadius: BorderRadius.vertical(top: i == 0 ? r : Radius.zero, bottom: i == files.length - 1 ? r : Radius.zero),
        clipBehavior: Clip.antiAlias,
        child: MergeSemantics(
          child: InkWell(
            onTap: f.inList ? null : toggle,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: TrawlSpace.sm, vertical: TrawlSpace.xs),
              child: Row(
                spacing: TrawlSpace.xs,
                children: [
                  SizedBox.square(
                    dimension: TrawlSpace.tapTarget,
                    child: f.inList
                        ? Icon(Icons.check_rounded, color: cs.onSurfaceVariant)
                        : Checkbox(value: on, onChanged: (_) => toggle()),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          f.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleSmall!.copyWith(color: f.inList ? cs.onSurfaceVariant : null),
                        ),
                        Text(
                          f.inList ? 'Already in your list' : formatBytes(f.size),
                          style: theme.textTheme.bodySmall!.copyWith(color: cs.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );

  List<Widget> _form() {
    void kind(FileKind k) => setState(() {
      _everything = false;
      _kinds.remove(k) || _kinds.add(k);
    });
    Widget pick<T>(String title, String value, List<T> values, String Function(T) label, T current, ValueChanged<T> set) => Builder(
      builder: (c) => TrawlListRow(
        title: title,
        trailing: Text(
          value,
          style: Theme.of(c).textTheme.bodyMedium!.copyWith(color: Theme.of(c).colorScheme.onSurfaceVariant),
        ),
        onTap: () async {
          final v = await showTrawlMenu<(T,)>(
            context: c,
            entries: [for (final o in values) TrawlMenuEntry(value: (o,), label: label(o), selected: o == current)],
          );
          if (v != null && mounted) setState(() => set(v.$1));
        },
      ),
    );
    String size(int? b) => b == null ? 'Any size' : formatBytes(b);

    return [
      if (_error != null) ...[ErrorBanner(message: _error!), const SizedBox(height: TrawlSpace.lg)],
      KitField(label: 'Page link', controller: _link, mono: true, hint: 'https://'),
      const SizedBox(height: TrawlSpace.sectionGap),
      sectionHeader('File types'),
      Wrap(
        spacing: TrawlSpace.sm,
        runSpacing: TrawlSpace.sm,
        children: [
          for (final (k, label) in _types) TrawlChip(label: label, selected: !_everything && _kinds.contains(k), onTap: () => kind(k)),
          TrawlChip(label: 'Everything', selected: _everything, onTap: () => setState(() => _everything = !_everything)),
        ],
      ),
      const SizedBox(height: TrawlSpace.sectionGap),
      sectionHeader('How far to look'),
      TrawlSegmentedControl<int>(
        values: const [0, 1, 2],
        labels: const ['This page', '1 link deep', '2 deep'],
        selected: _depth,
        showCheck: false,
        height: 40,
        onSelected: (v) => setState(() => _depth = v),
      ),
      const SizedBox(height: TrawlSpace.sectionGap),
      group([
        SwitchRow(
          title: 'Stay on this site',
          subtitle: 'Skip links to other sites',
          value: _sameSite,
          onChanged: (v) => setState(() => _sameSite = v),
        ),
        pick<int?>('Smaller than', size(_maxBytes), _sizes, size, _maxBytes, (v) => _maxBytes = v),
        pick<int>('Stop after', countWord(_maxFiles, 'file'), _counts, (n) => countWord(n, 'file'), _maxFiles, (v) => _maxFiles = v),
      ]),
    ];
  }
}
