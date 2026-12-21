import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/routes.dart';
import '../../core/data/apis.dart';
import '../../core/data/downloads.dart';
import '../../core/errors/error_table.dart';
import '../../shared/widgets/timed_snackbar.dart';
import '../add/kit.dart';

/// Asks for a user name and password for download [id] (board I-SignIn).
Future<void> showSignInSheet(BuildContext context, int id) =>
    showSheet<void>(context, (_) => SignInSheet(id: id));

class SignInSheet extends ConsumerStatefulWidget {
  const SignInSheet({super.key, required this.id});
  final int id;

  @override
  ConsumerState<SignInSheet> createState() => _SignInSheetState();
}

class _SignInSheetState extends ConsumerState<SignInSheet> {
  final _user = TextEditingController();
  final _pass = TextEditingController();
  var _save = true;
  var _busy = false;

  @override
  void dispose() {
    _user.dispose();
    _pass.dispose();
    super.dispose();
  }

  Future<void> _go() async {
    setState(() => _busy = true);
    final r = await ref.read(downloadsApiProvider).setSignIn(widget.id, _user.text.trim(), _pass.text, _save);
    if (!mounted) return;
    if (r.ok) return Navigator.of(context).pop();
    setState(() => _busy = false);
    showTrawlSnackBar(context, errorFor(r.errorId).message, isError: true);
  }

  @override
  Widget build(BuildContext context) {
    final row = ref.watch(rowProvider(widget.id));
    final host = row?.host ?? '';
    final tt = Theme.of(context).textTheme;
    return KitSheet(
      title: errorFor('E-08').message,
      description: host,
      actions: sheetButtons(
        secondary: 'Open in browser to sign in',
        onSecondary: () {
          final router = GoRouter.of(context);
          Navigator.of(context).pop();
          ref.read(downloadsApiProvider).details(widget.id).then((d) {
            if (d != null) router.push(Routes.browser, extra: d.url);
          });
        },
        primary: 'Sign in',
        onPrimary: _busy || _user.text.trim().isEmpty ? null : _go,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 16,
        children: [
          KitField(label: 'User name', controller: _user, autofocus: true, onChanged: (_) => setState(() {})),
          KitField(label: 'Password', controller: _pass, obscure: true),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            dense: true,
            value: _save,
            onChanged: (v) => setState(() => _save = v ?? false),
            title: Text('Save for $host', style: tt.bodyMedium),
          ),
        ],
      ),
    );
  }
}
