import 'package:flutter/widgets.dart';

import 'add_sheet.dart';
import 'kit.dart';

/// Opens the Add sheet. Called by the round Add button, Home and shared links.
/// [text] is a link or free text to start with. [shared] is true when it came from another
/// app's share sheet: the sheet then shows the short "Add to Trawl" form (boards A14, A15).
void openAdd(BuildContext context, {String? text, bool shared = false}) {
  showSheet<void>(context, (_) => AddSheet(text: text, shared: shared));
}
