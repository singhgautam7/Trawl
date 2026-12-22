import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/data/apis.dart';
import '../../core/theme/app_theme.dart';
import '../../shared/widgets/app_button.dart';
import '../about/about_page.dart' show privacyPolicyUrl;
import '../settings/setting_actions.dart' show guard;
import 'onboarding_flow.dart';

/// Step 4: both boxes are required, as in Kuber.
class TermsStep extends ConsumerWidget {
  const TermsStep({super.key, required this.rights, required this.local, required this.onRights, required this.onLocal});
  final bool rights, local;
  final ValueChanged<bool> onRights, onLocal;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return ListView(
      padding: stepPadding,
      children: [
        const StepHeader('Before you start', 'Tick both to go on.'),
        ConsentRow(text: 'I will only download and share what I have the right to.', value: rights, onChanged: onRights),
        const SizedBox(height: TrawlSpace.md),
        ConsentRow(
          text: 'I understand my files and list stay on this phone, and that nobody can recover them for me.',
          value: local,
          onChanged: onLocal,
        ),
        const SizedBox(height: TrawlSpace.xl),
        Text(
          'When you share a torrent, others sharing it can see your network address.',
          style: tt.bodyMedium!.copyWith(color: cs.onSurfaceVariant),
        ),
        const SizedBox(height: TrawlSpace.md),
        Align(
          alignment: Alignment.centerLeft,
          child: AppButton(
            label: 'Privacy policy',
            icon: Icons.open_in_new_rounded,
            iconAfterLabel: true,
            type: AppButtonType.outline,
            fitLabel: true,
            onPressed: () => guard(context, () => ref.read(systemApiProvider).openUrl(privacyPolicyUrl)),
          ),
        ),
      ],
    );
  }
}

/// Kuber's consent row: the whole card ticks the box.
class ConsentRow extends StatelessWidget {
  const ConsentRow({super.key, required this.text, required this.value, required this.onChanged});
  final String text;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Semantics(
      checked: value,
      label: text,
      onTap: () => onChanged(!value),
      excludeSemantics: true,
      child: Material(
        color: value ? cs.secondaryContainer : cs.surfaceContainer,
        animationDuration: TrawlMotion.of(context, TrawlMotion.fxDefault),
        shape: RoundedRectangleBorder(
          borderRadius: TrawlShape.cardR,
          side: BorderSide(color: value ? cs.secondaryContainer : cs.outlineVariant),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => onChanged(!value),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(TrawlSpace.xs, TrawlSpace.md, TrawlSpace.lg, TrawlSpace.md),
            child: Row(
              spacing: TrawlSpace.xs,
              children: [
                Checkbox(value: value, onChanged: (v) => onChanged(v ?? false)),
                Expanded(
                  child: Text(
                    text,
                    style: Theme.of(context).textTheme.bodyLarge!.copyWith(color: value ? cs.onSecondaryContainer : cs.onSurface),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
