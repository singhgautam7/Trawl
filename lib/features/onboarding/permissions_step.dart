import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../permissions/permissions_page.dart';
import 'onboarding_flow.dart';

/// Step 3: what Trawl asks for and why. Nothing here blocks going on.
class PermissionsStep extends StatelessWidget {
  const PermissionsStep({super.key});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final note = Theme.of(context).textTheme.bodyMedium!.copyWith(color: cs.onSurfaceVariant);
    return ListView(
      padding: stepPadding,
      children: [
        const StepHeader('Permissions', 'Used only for downloads. Each one is your choice, and you can go on without it.'),
        const PermissionCards(),
        const SizedBox(height: TrawlSpace.lg),
        Text('Saving to Download/Trawl needs no permission.', style: note),
        const SizedBox(height: TrawlSpace.sm),
        Text('Draw over other apps, usage access, camera, microphone and location are asked only when you turn on what needs them.', style: note),
      ],
    );
  }
}
