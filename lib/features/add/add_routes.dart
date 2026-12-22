import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/routes.dart';
import '../../core/channel/api.g.dart';
import 'editor_sheet.dart';
import 'kit.dart';
import 'many_view.dart';

/// `extra` for the editor is a `ProbeInfo` (link already checked) or an `AddSpec` (from the browser).
/// `extra` for many links is a `List<String>`.
final List<RouteBase> addRoutes = [
  GoRoute(
    path: Routes.editor,
    redirect: (_, state) => state.extra is ProbeInfo || state.extra is AddSpec ? null : Routes.downloads,
    pageBuilder: (context, state) {
      final x = state.extra;
      return sheetPage(context, state, EditorSheet(info: x is ProbeInfo ? x : null, base: x is AddSpec ? x : null));
    },
  ),
  GoRoute(
    path: Routes.addMany,
    pageBuilder: (context, state) => sheetPage(
      context,
      state,
      // The builder's own context is above the navigator, so it can't close the page.
      Builder(
        builder: (page) => ManyView(links: (state.extra as List?)?.cast<String>() ?? const [], onClose: () => Navigator.of(page).pop()),
      ),
    ),
  ),
];
