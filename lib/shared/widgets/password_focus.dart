import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Goes around every password field. OnePlus and Oppo phones swap in a keyboard of their own for passwords, and it
/// misses the request to close that comes when the field goes, so it stays over whatever is next. This asks again
/// once the swap is over, unless another field took the keyboard.
class PasswordFocus extends StatelessWidget {
  const PasswordFocus({super.key, required this.child});
  final Widget child;

  static const settle = Duration(milliseconds: 300);

  static Future<void> _left(bool focused) async {
    if (focused) return;
    await Future<void>.delayed(settle);
    final now = FocusManager.instance.primaryFocus?.context;
    if (now?.findAncestorWidgetOfExactType<EditableText>() != null) return;
    await SystemChannels.textInput.invokeMethod<void>('TextInput.hide');
  }

  @override
  Widget build(BuildContext context) => Focus(canRequestFocus: false, skipTraversal: true, onFocusChange: _left, child: child);
}
