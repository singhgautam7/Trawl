// What a page may ask: camera, microphone, location, another app, a download, a sign-in, a block list.
// Also the picture a long press picked.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/channel/api.g.dart';
import '../../core/data/apis.dart';
import '../../core/data/events.dart';
import '../../core/format/format.dart';
import '../../core/settings/settings_store.dart';
import '../../core/theme/app_theme.dart' hide FileKind;
import '../add/editor_sheet.dart';
import '../add/kit.dart';
import 'browser_state.dart';

/// Shows the sheet for [e] and answers it. Closing the sheet is a No.
Future<void> showBrowserPrompt(BuildContext context, WidgetRef ref, BrowserPromptEvent e) async {
  final api = ref.read(browserApiProvider);
  final incognito = ref.read(pageStateProvider).valueOrNull?.incognito ?? false;
  Future<void> answer(bool allow, bool remember) async {
    if (context.mounted) await guard(context, () => api.answerPrompt(e.promptId, allow, remember));
  }

  switch (e.type) {
    case 'download':
      await _download(context, ref, e, incognito, answer);
    case 'image':
      // The long press already asked for it; closing the editor is the No.
      await answer(true, false);
      final spec = e.spec;
      if (spec == null || !context.mounted) return;
      if (_skips(ref, 'image')) {
        await _add(context, ref, spec);
      } else {
        await browserSheet<void>(context, incognito, (_) => EditorSheet(base: spec));
      }
    case 'signIn':
      final who = await browserSheet<(String, String, bool)>(context, incognito, (_) => _SignInSheet(host: e.host, incognito: incognito));
      if (who == null) return answer(false, false);
      if (context.mounted) await browse(context, ref, (a) => a.signIn(e.promptId, who.$1, who.$2, who.$3));
    case 'blockList':
      // Asked once (D12): either answer is remembered.
      final yes = await browserSheet<bool>(context, incognito, (c) => KitSheet(
        title: 'Download a block list?',
        description: 'It blocks ads and trackers in this browser. It is downloaded only if you say yes.',
        actions: sheetButtons(
          secondary: 'Not now',
          onSecondary: () => Navigator.of(c).pop(false),
          primary: 'Download',
          onPrimary: () => Navigator.of(c).pop(true),
        ),
        child: const SizedBox.shrink(),
      ));
      await answer(yes ?? false, true);
    default:
      final other = e.type == 'externalApp';
      var remember = false;
      final what = switch (e.type) {
        'camera' => 'camera',
        'microphone' => 'microphone',
        'location' => 'location',
        _ => e.type,
      };
      final yes = await browserSheet<bool>(context, incognito, (_) => StatefulBuilder(
        builder: (c, set) => KitSheet(
          title: other ? 'Open another app?' : 'Use your $what?',
          description: other ? '${e.host} wants to open another app.' : '${e.host} wants to use your $what.',
          actions: sheetButtons(
            secondary: other ? 'Cancel' : 'Block',
            onSecondary: () => Navigator.of(c).pop(false),
            primary: other ? 'Open' : 'Allow',
            onPrimary: () => Navigator.of(c).pop(true),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: TrawlSpace.md,
            children: [
              if (e.detail != null) Text(softPath(e.detail!), maxLines: 3, overflow: TextOverflow.ellipsis),
              // Nothing is remembered for an incognito tab.
              if (!incognito) KitCheck(value: remember, label: 'Remember for this site', onChanged: (v) => set(() => remember = v)),
            ],
          ),
        ),
      ));
      await answer(yes ?? false, yes != null && remember);
  }
}

/// Board B14: the site started a download.
Future<void> _download(
  BuildContext context,
  WidgetRef ref,
  BrowserPromptEvent e,
  bool incognito,
  Future<void> Function(bool, bool) answer,
) async {
  final spec = e.spec;
  if (spec == null) return answer(false, false);
  if (_skips(ref, 'site')) {
    await answer(true, false);
    if (context.mounted) await _add(context, ref, spec);
    return;
  }
  final name = spec.name ?? nameFromUrl(spec.url);
  final system = ref.read(systemStateProvider).valueOrNull;
  // true: add. false: more options. null: closed.
  final how = await browserSheet<bool>(context, incognito, (c) => KitSheet(
    title: 'Download this file?',
    description: '${e.host} started a download.',
    actions: sheetButtons(
      secondary: 'More options',
      onSecondary: () => Navigator.of(c).pop(false),
      primary: 'Add',
      onPrimary: () => Navigator.of(c).pop(true),
    ),
    child: group([
      KitRow(leading: kindTile(spec.kind ?? FileKind.other), title: name, titleLines: 2, subtitle: e.detail == name ? null : e.detail),
      if (system != null)
        KitRow(
          leading: const Icon(Icons.folder_rounded, size: TrawlSpace.xl),
          title: softPath(system.folderLabel),
          titleLines: 2,
          subtitle: '${formatBytes(system.freeBytes)} free',
        ),
    ]),
  ));
  await answer(how != null, false);
  if (how == null || !context.mounted) return;
  if (how) {
    await _add(context, ref, spec);
  } else {
    await browserSheet<void>(context, incognito, (_) => EditorSheet(base: spec));
  }
}

/// Whether `br.skipEditorFor` says this tap adds without asking.
bool _skips(WidgetRef ref, String tap) {
  final skip = ref.read(settingProvider('br.skipEditorFor'));
  return skip is List && skip.contains(tap);
}

Future<void> _add(BuildContext context, WidgetRef ref, AddSpec spec) async {
  final downloads = ref.read(downloadsApiProvider);
  final root = Navigator.of(context, rootNavigator: true);
  final r = await guard(context, () => downloads.add(spec));
  if (r == null) return;
  if (r.ok) {
    showAddedSnack(root, downloads, [if (r.id != null) r.id!]);
  } else if (context.mounted) {
    showResult(context, r);
  }
}

/// A page asks for a user name and password. Pops them, or null when closed.
class _SignInSheet extends StatefulWidget {
  const _SignInSheet({required this.host, required this.incognito});
  final String host;
  final bool incognito;

  @override
  State<_SignInSheet> createState() => _SignInSheetState();
}

class _SignInSheetState extends State<_SignInSheet> {
  final _user = TextEditingController();
  final _password = TextEditingController();
  var _save = false;

  @override
  void dispose() {
    _user.dispose();
    _password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => KitSheet(
    title: 'Sign in',
    description: '${widget.host} asks for a user name and password.',
    actions: sheetButtons(
      secondary: 'Cancel',
      onSecondary: () => Navigator.of(context).pop(),
      primary: 'Sign in',
      onPrimary: () => Navigator.of(context).pop((_user.text, _password.text, _save)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: TrawlSpace.md,
      children: [
        KitField(label: 'User name', controller: _user, autofocus: true),
        KitField(label: 'Password', controller: _password, obscure: true),
        // Nothing is kept from an incognito tab.
        if (!widget.incognito) KitCheck(value: _save, label: 'Save password', onChanged: (v) => setState(() => _save = v)),
      ],
    ),
  );
}
