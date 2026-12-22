import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/locale_font.dart';
import 'trawl_menu.dart';

/// One option of a [SelectField]: a name and a line saying what it does.
class SelectOption<T> {
  const SelectOption(this.value, this.title, this.subtitle);
  final T value;
  final String title;
  final String subtitle;
}

/// A dropdown inside a form where every option has a line of explanation
/// (boards M7, M15): a labelled field showing the chosen option, and a menu
/// of all of them.
class SelectField<T> extends StatefulWidget {
  const SelectField({
    super.key,
    required this.label,
    required this.options,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final List<SelectOption<T>> options;
  final T value;
  final ValueChanged<T> onChanged;

  @override
  State<SelectField<T>> createState() => _SelectFieldState<T>();
}

class _SelectFieldState<T> extends State<SelectField<T>> {
  bool _open = false;

  SelectOption<T> get _current => widget.options.firstWhere(
        (o) => o.value == widget.value,
        orElse: () => widget.options.first,
      );

  Future<void> _show(BuildContext anchor) async {
    setState(() => _open = true);
    final picked = await showTrawlMenu<T>(
      context: anchor,
      minWidth: (anchor.findRenderObject()! as RenderBox).size.width,
      entries: [
        for (final o in widget.options)
          TrawlMenuEntry<T>(
            value: o.value,
            label: o.title,
            subtitle: o.subtitle,
            selected: o.value == widget.value,
          ),
      ],
    );
    if (mounted) setState(() => _open = false);
    if (picked != null && picked != widget.value) widget.onChanged(picked);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final cur = _current;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: TrawlSpace.sm),
          child: Text(widget.label.toUpperCase(),
              style: sectionHeaderStyle(context)),
        ),
        Builder(
          builder: (anchor) => Semantics(
            button: true,
            expanded: _open,
            label: '${widget.label}, ${cur.title}',
            hint: cur.subtitle,
            onTap: () => _show(anchor),
            excludeSemantics: true,
            child: Material(
              color: cs.surfaceContainerHigh,
              shape: RoundedRectangleBorder(
                borderRadius: TrawlShape.largeR,
                side: BorderSide(
                    color: _open ? cs.primary : Colors.transparent, width: 2),
              ),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => _show(anchor),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 64),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                        horizontal: TrawlSpace.lg, vertical: TrawlSpace.sm),
                    child: Row(
                      spacing: TrawlSpace.md,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(cur.title,
                                  style: tt.titleMedium!
                                      .copyWith(color: cs.onSurface)),
                              Text(cur.subtitle,
                                  style: tt.bodyMedium!
                                      .copyWith(color: cs.onSurfaceVariant)),
                            ],
                          ),
                        ),
                        Icon(
                          _open
                              ? Icons.expand_less_rounded
                              : Icons.expand_more_rounded,
                          color: cs.onSurfaceVariant,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
