import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import 'app_icon_button.dart';

/// M3 search bar: a 48dp full-radius pill with a leading back button, the
/// field and an animated clear button. Shared by the header search
/// (`TrawlAppBar`) and the More search screen.
///
/// Sheet mode: pass `onClose: null` for a search field inside a bottom sheet.
/// The leading slot becomes a static search icon in the same 48dp slot (text
/// stays at the same x), and there is no `PopScope` (the system back closes
/// the sheet as usual; [interceptBack] is ignored).
class TrawlSearchPill extends StatelessWidget {
  final TextEditingController controller;
  final String hint;
  final ValueChanged<String> onChanged;
  final VoidCallback? onClose;
  final bool autofocus;
  final TextInputAction textInputAction;

  /// When true, the system back gesture calls [onClose] instead of popping.
  final bool interceptBack;
  final String backLabel;

  /// Optional: the caller needs to own focus (History search).
  final FocusNode? focusNode;

  /// Keyboard search action; null keeps the default (just closes the keyboard).
  final ValueChanged<String>? onSubmitted;

  /// Optional: e.g. sheets that unfocus the field on a tap outside.
  final TapRegionCallback? onTapOutside;

  /// Optional: the browser's address field asks for the web address keyboard.
  final TextInputType? keyboardType;

  /// The keyboard learns nothing from what is typed. Never use `enableSuggestions: false`
  /// for this: Android then takes the field for a password, and some phones swap keyboards.
  final bool incognito;

  const TrawlSearchPill({
    super.key,
    required this.controller,
    required this.hint,
    required this.onChanged,
    this.onClose,
    this.autofocus = true,
    this.textInputAction = TextInputAction.search,
    this.interceptBack = true,
    this.backLabel = 'Close search',
    this.focusNode,
    this.onSubmitted,
    this.onTapOutside,
    this.keyboardType,
    this.incognito = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final pill = Container(
      height: 48,
      decoration: BoxDecoration(
        color: cs.surfaceContainerHigh,
        borderRadius: TrawlShape.fullR,
      ),
      child: Row(
        children: [
          if (onClose == null)
            SizedBox(
              width: 48,
              height: 48,
              child: Icon(Icons.search_rounded, color: cs.onSurfaceVariant),
            )
          else
            AppIconButton(
              icon: Icons.arrow_back_rounded,
              kind: AppIconButtonKind.plain,
              semanticLabel: backLabel,
              onPressed: onClose,
            ),
          Expanded(
            child: TextField(
              controller: controller,
              focusNode: focusNode,
              onSubmitted: onSubmitted,
              onTapOutside: onTapOutside,
              autofocus: autofocus,
              textAlignVertical: TextAlignVertical.center,
              textInputAction: textInputAction,
              keyboardType: keyboardType,
              autocorrect: keyboardType == null,
              enableIMEPersonalizedLearning: !incognito,
              onChanged: onChanged,
              cursorColor: cs.primary,
              style: theme.textTheme.bodyLarge!.copyWith(color: cs.onSurface),
              decoration: InputDecoration(
                isCollapsed: true,
                // The theme's inputDecorationTheme padding would push the
                // text off-centre in a 48dp pill.
                contentPadding: EdgeInsets.zero,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                filled: false,
                hintText: hint,
                hintStyle: theme.textTheme.bodyLarge!.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
            ),
          ),
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: controller,
            builder: (_, v, _) => AnimatedSwitcher(
              duration: const Duration(milliseconds: 150),
              transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
              child: v.text.isEmpty
                  ? const SizedBox(width: 8, key: ValueKey('none'))
                  : AppIconButton(
                      key: const ValueKey('clear'),
                      icon: Icons.close_rounded,
                      kind: AppIconButtonKind.plain,
                      semanticLabel: 'Clear',
                      onPressed: () {
                        controller.clear();
                        onChanged('');
                      },
                    ),
            ),
          ),
        ],
      ),
    );
    if (onClose == null || !interceptBack) return pill;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) onClose!();
      },
      child: pill,
    );
  }
}
