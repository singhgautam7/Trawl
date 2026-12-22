// Site settings: the list of sites with their own choices, and one site's page. No board.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/channel/api.g.dart';
import '../../core/data/apis.dart';
import '../../core/theme/app_theme.dart' hide FileKind;
import '../../shared/widgets/app_button.dart';
import '../../shared/widgets/select_field.dart';
import '../../shared/widgets/trawl_empty_state.dart';
import '../../shared/widgets/trawl_list.dart';
import 'browser_state.dart';
import 'list_page.dart';

const _kinds = {'camera': 'Camera', 'microphone': 'Microphone', 'location': 'Location'};

/// Stored as `camera=allow,microphone=block`.
Map<String, String> _permissions(String? saved) => {
  for (final part in (saved ?? '').split(','))
    if (part.split('=') case [final kind, final value]) kind: value,
};

String _summary(SiteRule r) {
  final set = [
    if (r.desktop != null) r.desktop! ? 'Desktop site' : 'Mobile site',
    if (r.blocking != null) r.blocking! ? 'Ads blocked' : 'Ads allowed',
    if (r.popups != null) 'Pop-ups: ${r.popups}',
    for (final e in _permissions(r.permissions).entries) '${_kinds[e.key] ?? e.key}: ${e.value == 'allow' ? 'allowed' : 'blocked'}',
  ];
  return set.isEmpty ? 'Uses your settings' : set.join(' \u00b7 ');
}

class SitesPage extends ConsumerStatefulWidget {
  const SitesPage({super.key});

  @override
  ConsumerState<SitesPage> createState() => _SitesPageState();
}

class _SitesPageState extends ConsumerState<SitesPage> {
  List<SiteRule>? _rules;
  var _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final rules = await ref.read(browserApiProvider).siteRules();
      if (mounted) {
        setState(() {
          _rules = rules;
          _failed = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final rules = _rules ?? const <SiteRule>[];
    return BrowserListPage(
      title: 'Site settings',
      slivers: [
        if (rules.isEmpty || _failed)
          stateSliver(
            loading: _rules == null,
            failed: _failed,
            retry: _load,
            empty: const TrawlEmptyState(
              icon: Icons.tune_rounded,
              title: 'No site settings yet',
              description: 'Your choices for a site are listed here.',
            ),
          )
        else
          SliverList.builder(
            itemCount: rules.length,
            itemBuilder: (context, i) => CardSlice(
              key: ValueKey(rules[i].host),
              first: i == 0,
              last: i == rules.length - 1,
              child: TrawlListRow(
                title: rules[i].host,
                subtitle: _summary(rules[i]),
                subtitleLines: 2,
                trailing: const TrawlChevron(),
                onTap: () async {
                  await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => SitePage(rule: rules[i])));
                  await _load();
                },
              ),
            ),
          ),
      ],
    );
  }
}

/// One site. Each change is saved at once; "Default" means use the setting.
class SitePage extends ConsumerStatefulWidget {
  const SitePage({super.key, required this.rule});
  final SiteRule rule;

  @override
  ConsumerState<SitePage> createState() => _SitePageState();
}

class _SitePageState extends ConsumerState<SitePage> {
  late var _rule = widget.rule;

  Future<void> _save({String? desktop, String? blocking, String? popups, String? permissions}) async {
    bool? flag(String? v, bool? old) => v == null ? old : (v == '' ? null : v == 'on');
    String? word(String? v, String? old) => v == null ? old : (v == '' ? null : v);
    final next = SiteRule(
      host: _rule.host,
      desktop: flag(desktop, _rule.desktop),
      blocking: flag(blocking, _rule.blocking),
      popups: word(popups, _rule.popups),
      permissions: word(permissions, _rule.permissions),
      parts: _rule.parts,
      maxDownloads: _rule.maxDownloads,
    );
    final old = _rule;
    setState(() => _rule = next);
    final ok = await browse(context, ref, (api) async {
      await api.saveSiteRule(next);
      return true;
    });
    if (ok != true && mounted) setState(() => _rule = old);
  }

  Future<void> _setPermission(String kind, String value) {
    final all = _permissions(_rule.permissions)..remove(kind);
    if (value.isNotEmpty) all[kind] = value;
    return _save(permissions: [for (final e in all.entries) '${e.key}=${e.value}'].join(','));
  }

  Future<void> _reset() async {
    final ok = await browse(context, ref, (api) async {
      await api.deleteSiteRule(_rule.host);
      return true;
    });
    if (ok == true && mounted) Navigator.of(context).pop();
  }

  Widget _choice(String label, String value, Map<String, String> options, ValueChanged<String> set) => SelectField<String>(
    label: label,
    value: value,
    onChanged: set,
    options: [
      const SelectOption('', 'Default', 'Follows your settings'),
      for (final o in options.entries) SelectOption(o.key, o.value, 'Only on this site'),
    ],
  );

  @override
  Widget build(BuildContext context) {
    String flag(bool? v) => v == null ? '' : (v ? 'on' : 'off');
    const onOff = {'on': 'On', 'off': 'Off'};
    return BrowserListPage(
      title: _rule.host,
      slivers: [
        SliverList.list(
          children: [
            _choice('Desktop site', flag(_rule.desktop), onOff, (v) => _save(desktop: v)),
            const SizedBox(height: TrawlSpace.lg),
            _choice('Block ads', flag(_rule.blocking), onOff, (v) => _save(blocking: v)),
            const SizedBox(height: TrawlSpace.lg),
            _choice('Pop-ups', _rule.popups ?? '', const {'block': 'Block', 'ask': 'Ask', 'allow': 'Allow'}, (v) => _save(popups: v)),
            for (final k in _kinds.entries) ...[
              const SizedBox(height: TrawlSpace.lg),
              _choice(k.value, _permissions(_rule.permissions)[k.key] ?? '', const {'allow': 'Allow', 'block': 'Block'}, (v) => _setPermission(k.key, v)),
            ],
            const SizedBox(height: TrawlSpace.xl),
            AppButton(label: 'Reset this site', type: AppButtonType.outline, fullWidth: true, onPressed: _reset),
          ],
        ),
      ],
    );
  }
}
