import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/routes.dart';
import '../../core/channel/api.g.dart';
import '../../core/data/apis.dart';
import '../../core/data/downloads.dart';
import '../../core/data/events.dart';
import '../../core/errors/error_table.dart';
import '../../core/format/format.dart';
import '../../core/settings/settings_store.dart';
import '../../core/theme/app_theme.dart' hide FileKind;
import '../../shared/widgets/app_button.dart';
import '../../shared/widgets/timed_snackbar.dart';
import '../../shared/widgets/trawl_list.dart';
import '../torrent/torrent_add.dart';
import '../torrent/torrent_entry.dart';
import 'field_pages.dart';
import 'kit.dart';
import 'link_check.dart';
import 'many_view.dart';
import 'quality_sheet.dart';
import '../browser/open_browser.dart';

enum _Mode { menu, link, many, duplicate, torrent }

/// The Add sheet: choose how, paste a link, see the check, add. Many links and the
/// "already in your list" case are states of the same sheet.
class AddSheet extends ConsumerStatefulWidget {
  const AddSheet({super.key, this.text, this.shared = false});
  final String? text;
  final bool shared;

  @override
  ConsumerState<AddSheet> createState() => _AddSheetState();
}

class _AddSheetState extends ConsumerState<AddSheet> {
  final _text = TextEditingController();
  final _focus = FocusNode();
  late _Mode _mode = (widget.text ?? '').trim().isEmpty && !widget.shared ? _Mode.menu : _Mode.link;
  Timer? _debounce;
  var _seq = 0;
  var _checking = false;
  var _noLink = false;
  String? _url;
  ProbeInfo? _info;
  String? _errorId;
  Map<String, String>? _errorArgs;
  List<String> _links = const [];

  // What the person added to the check: sign-in, cookies, a certificate or web page allowance.
  String? _cookies, _user, _pass;
  var _badCert = false;
  var _allowPage = false;
  var _skipEditorNext = false;

  // What the torrent view shows, once the sheet turns into it.
  String? _torrent;
  TorrentMeta? _meta;

  @override
  void initState() {
    super.initState();
    ref.read(settingsProvider); // the engine's values load before a check answers
    final t = (widget.text ?? '').trim();
    if (t.isNotEmpty || widget.shared) {
      _text.text = t;
      _analyse(t);
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  DownloadsApi get _api => ref.read(downloadsApiProvider);

  void _onText(String t) {
    _debounce?.cancel();
    setState(() {
      _info = null;
      _errorId = null;
      _url = null;
      _checking = t.trim().isNotEmpty;
    });
    _debounce = Timer(const Duration(milliseconds: 350), () => _analyse(t));
  }

  Future<void> _analyse(String text) async {
    final seq = ++_seq;
    final t = text.trim();
    if (t.isEmpty) {
      setState(() {
        _checking = false;
        _noLink = widget.shared;
      });
      return;
    }
    final magnet = torrentSource(t);
    if (magnet != null) return _toTorrent(source: magnet);
    setState(() => _checking = true);
    final links = await _api.parseLinks(t);
    if (!mounted || seq != _seq) return;
    if (links.length > 1) {
      setState(() {
        _links = links;
        _mode = _Mode.many;
        _checking = false;
      });
      return;
    }
    if (links.isEmpty) {
      setState(() {
        _checking = false;
        _noLink = widget.shared;
        _errorId = widget.shared ? null : 'E-35';
        _errorArgs = null;
      });
      return;
    }
    _url = links.single;
    await _probe(seq);
  }

  Future<void> _probe([int? seq]) async {
    final s = seq ?? ++_seq;
    final url = _url!;
    setState(() {
      _checking = true;
      _errorId = null;
    });
    final r = await _api.probe(url, const [], _cookies, null);
    if (!mounted || s != _seq) return;
    // A link to a torrent file: the torrent sheet reads it.
    if (r.kind == FileKind.torrent && r.errorId == null) return _toTorrent(source: url);
    // `au.pageToBrowser`: a shared link that turns out to be a web page.
    final page = r.errorId == 'E-09' || (r.mime?.startsWith('text/html') ?? false);
    if (widget.shared && page && ref.read(settingProvider('au.pageToBrowser')) == true) {
      final router = GoRouter.of(context);
      Navigator.of(context).pop();
      return openBrowser(router, input: url);
    }
    final known = ref.read(settingProvider('dl.duplicateUrl'));
    if (r.duplicateOf != null && known == 'open') return _leaveFor(Routes.details(r.duplicateOf!));
    setState(() {
      _checking = false;
      _info = r;
      _errorId = _badCert && r.errorId == 'E-23' ? null : r.errorId;
      _errorArgs = r.errorArgs;
      if (r.duplicateOf != null && known != 'add') _mode = _Mode.duplicate;
    });
  }

  /// Closes the sheet and shows a screen instead.
  void _leaveFor(String route, {Object? extra}) {
    final router = GoRouter.of(context);
    Navigator.of(context).pop();
    router.push(route, extra: extra);
  }

  /// Turns this sheet into the torrent one.
  Future<void> _toTorrent({String? source, TorrentMeta? meta}) async {
    if (!torrentsOn(context)) return setState(() => _checking = false);
    final container = ProviderScope.containerOf(context, listen: false);
    if (source != null && addsAtOnce(container, source)) {
      final root = Navigator.of(context, rootNavigator: true);
      Navigator.of(context).pop();
      return addMagnet(container, root, source);
    }
    setState(() {
      _torrent = source;
      _meta = meta;
      _mode = _Mode.torrent;
    });
  }

  Future<void> _fromTorrentFile() async {
    if (!torrentsOn(context)) return;
    final meta = await ref.read(torrentsApiProvider).pickFile();
    if (meta != null && mounted) await _toTorrent(meta: meta);
  }

  Future<void> _onFix(FixButton b) async {
    final url = _url;
    switch (b) {
      case FixButton.retryNow || FixButton.retry:
        return _probe();
      case FixButton.editLink || FixButton.pasteAgain || FixButton.edit:
        return _focus.requestFocus();
      case FixButton.copyLink:
        if (url != null) await copyText(url);
      case FixButton.openInBrowser || FixButton.openLinkInBrowser || FixButton.signInInBrowser:
        if (url == null) return;
        final router = GoRouter.of(context);
        Navigator.of(context).pop();
        openBrowser(router, input: url);
      case FixButton.saveWebPage:
        setState(() {
          _allowPage = true;
          _errorId = null;
        });
      case FixButton.allowCertOnce:
        setState(() {
          _badCert = true;
          _errorId = null;
        });
      case FixButton.signIn:
        final v = await showFieldPage(
          context,
          title: 'Sign in',
          action: 'Sign in',
          fields: [const FieldSpec('User name'), const FieldSpec('Password', obscure: true)],
        );
        if (v == null) return;
        setState(() {
          _user = v[0];
          _pass = v[1];
          _errorId = null;
        });
      case FixButton.addCookie:
        final v = await showFieldPage(context, title: 'Cookies', fields: [const FieldSpec('Cookies', mono: true, lines: 4)]);
        if (v == null) return;
        _cookies = v.first;
        return _probe();
      default:
        return;
    }
  }

  bool get _quiet => const {'E-16a', 'E-16b', 'E-21', 'E-22', 'E-01'}.contains(_errorId);
  bool get _canAdd => !_checking && _url != null && (_errorId == null || _quiet);

  AddSpec _spec({StreamChoice? stream}) => AddSpec(
    url: _url!,
    headers: const [],
    startNow: ref.read(settingProvider('dl.autoStart')) == true,
    scheduled: false,
    cookies: _cookies,
    username: _user,
    password: _pass,
    allowBadCert: _badCert ? true : null,
    allowWebPage: _allowPage ? true : null,
    stream: stream,
  );

  /// A stream asks for its quality first. Null means the person backed out.
  Future<(bool, StreamChoice?)> _choose() async {
    if (_info?.streamType == null) return (true, null);
    final c = await showQualitySheet(context, url: _url!, cookies: _cookies, title: _info?.name, folder: _info?.folderLabel);
    return (c != null, c);
  }

  Future<void> _add() async {
    final (go, choice) = await _choose();
    if (!go || !mounted) return;
    final root = Navigator.of(context, rootNavigator: true);
    final r = await _api.add(_spec(stream: choice));
    if (!mounted) return;
    if (!r.ok) {
      return showTrawlSnackBar(context, errorFor(r.errorId).message, isError: true);
    }
    if (_skipEditorNext) await ref.read(settingsProvider.notifier).setSetting('dl.skipEditor', true);
    if (!mounted) return;
    Navigator.of(context).pop();
    showAddedSnack(root, _api, [?r.id]);
  }

  Future<void> _review() async {
    final (go, choice) = await _choose();
    if (!go || !mounted) return;
    final router = GoRouter.of(context);
    final plain = _cookies == null && _user == null && !_badCert && !_allowPage && choice == null;
    final extra = plain && _info != null ? _info! : _spec(stream: choice);
    Navigator.of(context).pop();
    router.push(Routes.editor, extra: extra);
  }

  Future<void> _fromClipboard() async {
    final t = (await ref.read(systemApiProvider).readClipboard())?.trim() ?? '';
    if (!mounted) return;
    setState(() => _mode = _Mode.link);
    if (t.isEmpty) return _focus.requestFocus();
    _text.text = t;
    _analyse(t);
  }

  Future<void> _fromFile() async {
    final t = await ref.read(systemApiProvider).pickTextFile();
    if (t == null || !mounted) return;
    setState(() => _mode = _Mode.link);
    _text.text = t.trim();
    _analyse(t);
  }

  @override
  Widget build(BuildContext context) {
    return switch (_mode) {
      _Mode.menu => _menu(context),
      _Mode.many => ManyView(links: _links, onClose: () => Navigator.of(context).pop()),
      _Mode.duplicate => _duplicate(context),
      _Mode.link => widget.shared ? _share(context) : _link(context),
      _Mode.torrent => TorrentAddView(source: _torrent, meta: _meta),
    };
  }

  Widget _menu(BuildContext context) => KitSheet(
    title: 'Add download',
    child: group([
      KitRow(
        leading: const TrawlIconTile(icon: Icons.link_rounded),
        title: 'Add link',
        subtitle: 'One link, or many at once',
        trailing: const TrawlChevron(),
        onTap: () {
          setState(() => _mode = _Mode.link);
          WidgetsBinding.instance.addPostFrameCallback((_) => _focus.requestFocus());
        },
      ),
      KitRow(
        leading: const TrawlIconTile(icon: Icons.content_paste_rounded),
        title: 'From clipboard',
        subtitle: 'Reads it only when you tap',
        trailing: const TrawlChevron(),
        onTap: _fromClipboard,
      ),
      KitRow(
        leading: const TrawlIconTile(icon: Icons.upload_file_rounded),
        title: 'Import from text file',
        subtitle: 'One link per line',
        trailing: const TrawlChevron(),
        onTap: _fromFile,
      ),
      KitRow(
        leading: const TrawlIconTile(icon: Icons.swap_vert_rounded),
        title: 'Add torrent file',
        subtitle: 'Choose a .torrent file',
        trailing: const TrawlChevron(),
        onTap: _fromTorrentFile,
      ),
    ]),
  );

  Widget _link(BuildContext context) => KitSheet(
    title: 'Add link',
    actions: sheetButtons(
      secondary: 'Review and add',
      tonalSecondary: _info != null && _errorId == null,
      onSecondary: _checking || _url == null ? null : _review,
      primary: 'Add now',
      onPrimary: _canAdd ? _add : null,
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: TrawlSpace.lg,
      children: [
        KitField(
          label: 'Link',
          controller: _text,
          focusNode: _focus,
          mono: true,
          lines: 2,
          hint: 'Paste a link',
          autofocus: true,
          onChanged: _onText,
        ),
        LinkCheck(checking: _checking && _text.text.trim().isNotEmpty, info: _info, errorId: _errorId, errorArgs: _errorArgs, onFix: _onFix),
      ],
    ),
  );

  /// Boards A14 and A15: a link from another app's share sheet.
  Widget _share(BuildContext context) {
    if (_noLink) {
      return KitSheet(
        title: 'No link found.',
        actions: AppButton(
          label: 'Close',
          type: AppButtonType.normal,
          fullWidth: true,
          onPressed: () => Navigator.of(context).pop(),
        ),
        child: Text(
          'Trawl looked for a web, magnet or stream link in what you shared.',
          style: Theme.of(context).textTheme.bodyMedium!.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
      );
    }
    // A failed check knows no folder.
    final system = ref.watch(systemStateProvider).valueOrNull;
    final known = _info != null && _info!.folderLabel.isNotEmpty;
    final folder = known ? _info!.folderLabel : system?.folderLabel ?? '';
    final free = known ? _info!.freeBytes : system?.freeBytes;
    return KitSheet(
      title: 'Add to Trawl',
      actions: sheetButtons(
        secondary: 'More options',
        onSecondary: _checking || _url == null ? null : _review,
        primary: 'Add',
        onPrimary: _canAdd ? _add : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: TrawlSpace.lg,
        children: [
          LinkCheck(checking: _checking, info: _info, errorId: _errorId, errorArgs: _errorArgs, onFix: _onFix),
          group([
            KitRow(
              leading: const TrawlIconTile(icon: Icons.folder_rounded),
              title: folder,
              subtitle: free == null ? null : '${formatBytes(free)} free',
            ),
          ]),
          KitCheck(
            value: _skipEditorNext,
            label: 'Don\u2019t ask again for links from other apps',
            onChanged: (v) => setState(() => _skipEditorNext = v),
          ),
        ],
      ),
    );
  }

  /// Board A13: the link is already a download.
  Widget _duplicate(BuildContext context) {
    final id = _info?.duplicateOf;
    final row = id == null ? null : ref.watch(rowProvider(id));
    return KitSheet(
      title: 'Already in your list',
      actions: sheetButtons(
        secondary: 'Add again',
        onSecondary: _add,
        primary: 'Open it',
        onPrimary: id == null
            ? null
            : () {
                final router = GoRouter.of(context);
                Navigator.of(context).pop();
                router.push(Routes.details(id));
              },
      ),
      child: group([
        if (row != null)
          KitRow(leading: kindTile(row.kind), title: row.name, subtitle: statusLine(row))
        else
          KitRow(
            leading: kindTile(_info?.kind ?? FileKind.other),
            title: _info?.existingFileName ?? _info?.name ?? '',
          ),
      ]),
    );
  }
}

/// "Queued 2nd \u00b7 58 MB": where a download is, and its size.
String statusLine(DlRow r) {
  final state = switch (r.state) {
    DlState.queued || DlState.scheduled || DlState.waitingForSlot => r.queuePos == null ? 'Queued' : 'Queued ${_ordinal(r.queuePos!)}',
    DlState.waitingForNetwork => 'Waiting',
    DlState.paused => 'Paused',
    DlState.completed => 'Downloaded',
    DlState.failed || DlState.needsAction => 'Needs a fix',
    DlState.merging => 'Merging',
    DlState.verifying => 'Checking',
    _ => r.percent < 0 ? 'Downloading' : 'Downloading ${(r.percent / 10).round()}%',
  };
  return r.totalBytes >= 0 ? '$state \u00b7 ${formatBytes(r.totalBytes)}' : state;
}

String _ordinal(int n) {
  final s = n % 100 >= 11 && n % 100 <= 13
      ? 'th'
      : switch (n % 10) {
          1 => 'st',
          2 => 'nd',
          3 => 'rd',
          _ => 'th',
        };
  return '$n$s';
}
