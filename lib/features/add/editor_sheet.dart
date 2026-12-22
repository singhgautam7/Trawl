import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/channel/api.g.dart';
import '../../core/data/apis.dart';
import '../../core/errors/error_table.dart';
import '../../core/format/format.dart';
import '../../core/settings/settings_store.dart';
import '../../core/theme/app_theme.dart' hide FileKind;
import '../../shared/widgets/app_button.dart';
import '../../shared/widgets/error_banner.dart';
import '../../shared/widgets/select_field.dart';
import '../../shared/widgets/timed_snackbar.dart';
import '../../shared/widgets/trawl_list.dart';
import '../../shared/widgets/trawl_menu.dart';
import '../../shared/widgets/trawl_segmented_control.dart';
import 'field_pages.dart';
import 'kit.dart';
import 'link_check.dart';

/// The download editor (boards A8 to A12): name, folder, category, switches, and More options.
/// Opened with a finished link check ([info]) or, from the browser, with a ready [base] spec
/// that the sheet checks first.
class EditorSheet extends ConsumerStatefulWidget {
  const EditorSheet({super.key, this.info, this.base}) : assert(info != null || base != null);
  final ProbeInfo? info;
  final AddSpec? base;

  @override
  ConsumerState<EditorSheet> createState() => _EditorSheetState();
}

class _EditorSheetState extends ConsumerState<EditorSheet> {
  ProbeInfo? _info;
  final _name = TextEditingController();
  final _checksum = TextEditingController();
  var _ext = '';
  FolderPick? _folder;
  FileKind? _kind;
  late bool _wifi = ref.read(settingProvider('net.wifiOnly')) == true;
  late bool _start = ref.read(settingProvider('dl.autoStart')) == true;
  var _more = false;
  var _choice = 'number';

  // More options
  int? _parts, _speed, _retries;
  var _headers = '', _cookies = '', _referer = '', _agent = '', _user = '', _pass = '';
  var _badCert = false;
  var _sum = 'sha256';
  var _scheduled = false;

  @override
  void initState() {
    super.initState();
    final b = widget.base;
    if (b != null) {
      _cookies = b.cookies ?? '';
      _referer = b.pageUrl ?? '';
      _agent = b.userAgent ?? '';
      _headers = [for (final h in b.headers) '${h.name}: ${h.value}'].join('\n');
      _scheduled = b.scheduled;
      _start = b.startNow;
    }
    if (widget.info != null) {
      _adopt(widget.info!);
    } else {
      ref
          .read(downloadsApiProvider)
          .probe(b!.url, b.headers, b.cookies, b.userAgent)
          .then((r) => mounted ? setState(() => _adopt(r, name: b.name)) : null);
    }
  }

  void _adopt(ProbeInfo i, {String? name}) {
    _info = i;
    final (n, e) = splitExtension(name ?? i.name);
    _name.text = n;
    _ext = e;
  }

  @override
  void dispose() {
    _name.dispose();
    _checksum.dispose();
    super.dispose();
  }

  FileKind get _theKind => _kind ?? _info?.kind ?? FileKind.other;
  int get _free => _folder?.freeBytes ?? _info?.freeBytes ?? 0;
  String get _folderLabel => _folder?.label ?? _info?.folderLabel ?? '';

  /// E-03 from the sizes, E-04 from the check; changing the folder clears E-04.
  String? get _problem {
    final i = _info;
    if (i == null) return null;
    if (i.size >= 0 && i.size > _free) return 'E-03';
    if (i.errorId == 'E-04' && _folder == null) return 'E-04';
    return null;
  }

  String? get _checksumErrorId => checksumError(_sum, _checksum.text.trim());

  List<HeaderPair> _headerPairs() => [
    for (final l in _headers.split('\n'))
      if (l.contains(':'))
        HeaderPair(name: l.substring(0, l.indexOf(':')).trim(), value: l.substring(l.indexOf(':') + 1).trim()),
  ];

  AddSpec _spec() {
    final i = _info!;
    final b = widget.base;
    final full = _name.text.trim() + _ext;
    final settingWifi = ref.read(settingProvider('net.wifiOnly')) == true;
    return AddSpec(
      url: b?.url ?? i.url,
      headers: _headerPairs(),
      startNow: _start,
      scheduled: _scheduled,
      name: full == i.name ? null : full,
      folderUri: _folder?.uri ?? b?.folderUri,
      kind: _kind ?? b?.kind,
      pageUrl: _referer.isEmpty ? null : _referer,
      cookies: _cookies.isEmpty ? null : _cookies,
      userAgent: _agent.isEmpty ? null : _agent,
      username: _user.isEmpty ? null : _user,
      password: _pass.isEmpty ? null : _pass,
      parts: _parts,
      speedLimit: _speed,
      wifiOnly: _wifi == settingWifi ? null : _wifi,
      maxAttempts: _retries,
      checksumType: _checksum.text.trim().isEmpty ? null : _sum,
      checksum: _checksum.text.trim().isEmpty ? null : _checksum.text.trim().toLowerCase(),
      allowBadCert: _badCert ? true : null,
      allowWebPage: b?.allowWebPage,
      onDuplicateFile: i.existingFileName == null ? null : _choice,
      stream: b?.stream,
    );
  }

  Future<void> _add() async {
    final root = Navigator.of(context, rootNavigator: true);
    final api = ref.read(downloadsApiProvider);
    if (_info?.existingFileName != null && _choice == 'skip') {
      final id = _info?.duplicateOf;
      if (id != null) await api.open(id);
      if (mounted) Navigator.of(context).pop();
      return;
    }
    final r = await api.add(_spec());
    if (!mounted) return;
    if (!r.ok) return showTrawlSnackBar(context, errorFor(r.errorId).message, isError: true);
    Navigator.of(context).pop();
    showAddedSnack(root, api, [?r.id]);
  }

  Future<void> _pickFolder() async {
    final p = await ref.read(systemApiProvider).pickFolder();
    if (p != null && mounted) setState(() => _folder = p);
  }

  Future<void> _text(String title, String current, void Function(String) set, {int lines = 1, bool mono = false, String? hint, String? Function(String)? validator}) async {
    final v = await showFieldPage(
      context,
      title: title,
      fields: [FieldSpec(title, initial: current, lines: lines, mono: mono, hint: hint, validator: validator)],
    );
    if (v != null && mounted) setState(() => set(v.first));
  }

  Future<void> _kindMenu(BuildContext anchor) async {
    final k = await showTrawlMenu<FileKind>(
      context: anchor,
      entries: [
        for (final k in FileKind.values)
          if (k != FileKind.stream && k != FileKind.torrent)
            TrawlMenuEntry<FileKind>(value: k, label: kindName(k), selected: k == _theKind),
      ],
    );
    if (k != null && mounted) setState(() => _kind = k);
  }

  @override
  Widget build(BuildContext context) {
    final i = _info;
    final host = i == null ? hostOf(widget.base!.url) : hostOf(i.url);
    if (i == null) {
      return KitSheet(
        title: 'New download',
        description: host,
        child: const LinkCheck(checking: true, onFix: _noop),
      );
    }
    if (i.existingFileName != null) return _exists(context, i);
    final problem = _problem;
    final cs = Theme.of(context).colorScheme;
    final blocked = problem != null || _checksumErrorId != null;
    return KitSheet(
      title: 'New download',
      description: [if (i.size >= 0) formatBytes(i.size), host].join(' \u00b7 '),
      actions: Row(
        spacing: TrawlSpace.sm,
        children: [
          Expanded(
            child: AppButton(
              label: 'Cancel',
              type: AppButtonType.outline,
              fullWidth: true,
              onPressed: () => Navigator.of(context).pop(),
            ),
          ),
          Expanded(
            child: AppButton(
              label: 'Add',
              type: AppButtonType.primary,
              fullWidth: true,
              onPressed: blocked ? null : _add,
            ),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: TrawlSpace.lg,
        children: [
          KitField(label: 'Name', controller: _name, suffix: _ext.isEmpty ? null : _ext),
          if (problem == 'E-03')
            ErrorBanner(
              message: fillMessage(errorFor('E-03').template, {'size': '${i.size}', 'free': '$_free'}),
              actions: [
                ErrorBannerAction(FixButton.freeUpSpace.label, () => ref.read(systemApiProvider).openSettings('storage')),
                ErrorBannerAction(FixButton.changeFolder.label, _pickFolder),
              ],
            )
          else if (problem == 'E-04')
            ErrorBanner(message: errorFor('E-04').message, actions: [ErrorBannerAction(FixButton.changeFolder.label, _pickFolder)])
          else if (i.errorId != null)
            ErrorBanner(message: errorFor(i.errorId).message, tone: ErrorBannerTone.warning),
          group([
            KitRow(
              leading: const TrawlIconTile(icon: Icons.folder_rounded),
              title: softPath(_folderLabel),
              titleLines: 2,
              subtitle: '${formatBytes(_free)} free',
              trailing: const TrawlChevron(),
              onTap: _pickFolder,
            ),
            Builder(
              builder: (c) => KitRow(
                leading: kindTile(_theKind),
                title: kindName(_theKind),
                subtitle: 'Category',
                trailing: const TrawlChevron(),
                onTap: () => _kindMenu(c),
              ),
            ),
          ]),
          group([
            SwitchRow(
              title: 'Wi-Fi only',
              subtitle: 'Wait for Wi-Fi to download',
              value: _wifi,
              onChanged: (v) => setState(() => _wifi = v),
            ),
            SwitchRow(title: 'Start now', subtitle: 'Or add it paused', value: _start, onChanged: (v) => setState(() => _start = v)),
            if (!_more)
              KitRow(
                title: 'More options',
                subtitle: 'Parts, speed, headers, schedule',
                trailing: const TrawlChevron(),
                onTap: () => setState(() => _more = true),
              ),
          ]),
          if (_more) ..._moreOptions(context, cs),
        ],
      ),
    );
  }

  static void _noop(FixButton _) {}

  // Board A12: the name is taken.
  Widget _exists(BuildContext context, ProbeInfo i) {
    final (n, e) = splitExtension(i.name);
    Widget opt(String v, String title, String sub) => TrawlListRow(
      minHeight: 72,
      onTap: () => setState(() => _choice = v),
      leading: Icon(
        _choice == v ? Icons.radio_button_checked_rounded : Icons.radio_button_unchecked_rounded,
        size: 20,
        color: _choice == v ? Theme.of(context).colorScheme.primary : Theme.of(context).colorScheme.outline,
      ),
      title: title,
      subtitle: sub,
    );
    return KitSheet(
      title: fillMessage(errorFor('E-18').template, {'name': i.existingFileName ?? i.name}),
      actions: sheetButtons(
        secondary: 'Cancel',
        onSecondary: () => Navigator.of(context).pop(),
        primary: switch (_choice) {
          'replace' => FixButton.replace.label,
          'skip' => FixButton.openExisting.label,
          _ => FixButton.keepBoth.label,
        },
        onPrimary: _add,
      ),
      child: group([
        opt('number', FixButton.keepBoth.label, 'Saves as $n (1)$e'),
        opt('replace', FixButton.replace.label, 'The old file is deleted'),
        opt('skip', FixButton.openExisting.label, i.size >= 0 ? formatBytes(i.size) : 'Already in this folder'),
      ]),
    );
  }

  List<Widget> _moreOptions(BuildContext context, ColorScheme cs) {
    final cat = ref.read(catalogProvider);
    final parts = cat['dl.parts'];
    final speed = cat['dl.speedLimit'];
    final tt = Theme.of(context).textTheme;
    final partsNow = _parts ?? (ref.read(settingProvider('dl.parts')) as num).round();
    Widget value(String? v, {String empty = 'None'}) => Row(
      mainAxisSize: MainAxisSize.min,
      spacing: TrawlSpace.xs,
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 140),
          child: Text(
            v == null || v.isEmpty ? empty : v,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: tt.bodyMedium!.copyWith(color: cs.onSurfaceVariant),
          ),
        ),
        const TrawlChevron(),
      ],
    );
    return [
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          sectionHeader('Speed'),
          group([
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(child: Text('Parts', style: tt.titleMedium)),
                      Text('$partsNow', style: tt.titleMedium),
                    ],
                  ),
                  Semantics(
                    label: 'Parts',
                    child: Slider(
                      value: partsNow.toDouble(),
                      min: parts.min!.toDouble(),
                      max: parts.max!.toDouble(),
                      divisions: (parts.max! - parts.min!).round(),
                      onChanged: (v) => setState(() => _parts = v.round()),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(12),
              child: SelectField<int>(
                label: 'Speed limit',
                value: _speed ?? 0,
                options: [
                  for (final p in speed.presets)
                    SelectOption<int>(p.round(), p == 0 ? 'Off' : formatSpeed(p.round()), p == 0 ? 'As fast as it goes' : 'Slower, kinder to the network'),
                ],
                onChanged: (v) => setState(() => _speed = v == 0 ? null : v),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(12),
              child: SelectField<int>(
                label: 'Retries',
                value: _retries ?? -1,
                options: [
                  const SelectOption<int>(-1, 'Default', 'As set in Settings'),
                  for (final n in const [0, 3, 5, 10])
                    SelectOption<int>(n, n == 0 ? 'None' : countWord(n, 'try', plural: 'tries'), 'Then it stops and asks'),
                ],
                onChanged: (v) => setState(() => _retries = v < 0 ? null : v),
              ),
            ),
          ]),
        ],
      ),
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          sectionHeader('Request'),
          group([
            KitRow(
              title: 'Headers',
              trailing: value(_headers.isEmpty ? null : countWord(_headerPairs().length, 'header')),
              onTap: () => _text('Headers', _headers, (v) => _headers = v, lines: 5, mono: true, hint: 'Name: value', validator: headerLinesError),
            ),
            KitRow(
              title: 'Cookies',
              trailing: value(_cookies.isEmpty ? null : 'Set'),
              onTap: () => _text('Cookies', _cookies, (v) => _cookies = v, lines: 4, mono: true),
            ),
            KitRow(
              title: 'Referer',
              trailing: value(_referer.isEmpty ? null : hostOf(_referer)),
              onTap: () => _text('Referer', _referer, (v) => _referer = v, mono: true),
            ),
            KitRow(
              title: 'User agent',
              trailing: value(_agent.isEmpty ? null : _agent, empty: 'Default'),
              onTap: () => _text('User agent', _agent, (v) => _agent = v, lines: 2, mono: true),
            ),
            KitRow(
              title: 'Sign-in',
              trailing: value(_user.isEmpty ? null : _user),
              onTap: () async {
                final v = await showFieldPage(
                  context,
                  title: 'Sign-in',
                  fields: [FieldSpec('User name', initial: _user), FieldSpec('Password', initial: _pass, obscure: true)],
                );
                if (v != null && mounted) {
                  setState(() {
                    _user = v[0];
                    _pass = v[1];
                  });
                }
              },
            ),
            SwitchRow(
              title: 'Allow untrusted certificate',
              subtitle: 'For this file only',
              value: _badCert,
              onChanged: (v) => setState(() => _badCert = v),
            ),
          ]),
        ],
      ),
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: TrawlSpace.md,
        children: [
          sectionHeader('Checksum'),
          TrawlSegmentedControl<String>(
            values: const ['md5', 'sha1', 'sha256'],
            labels: const ['MD5', 'SHA-1', 'SHA-256'],
            selected: _sum,
            height: 40,
            showCheck: false,
            onSelected: (v) => setState(() => _sum = v),
          ),
          KitField(
            label: 'Expected value',
            controller: _checksum,
            mono: true,
            hint: 'Paste the checksum',
            errorText: _checksumErrorId == null ? null : errorFor(_checksumErrorId).message,
            onChanged: (_) => setState(() {}),
          ),
        ],
      ),
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          sectionHeader('Schedule'),
          TrawlSegmentedControl<bool>(
            values: const [false, true],
            labels: const ['None', 'Use the schedule'],
            selected: _scheduled,
            height: 40,
            onSelected: (v) => setState(() => _scheduled = v),
          ),
        ],
      ),
    ];
  }
}
