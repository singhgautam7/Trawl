import 'package:flutter/widgets.dart';

import 'refresh_link_sheet.dart';

/// The Refresh link sheet for download [id]. Used by the Downloads item menu.
Future<void> showRefreshSheet(BuildContext context, int id) => showRefreshLinkSheet(context, id);
