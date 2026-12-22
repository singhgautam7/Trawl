import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/routes.dart';
import '../../core/data/apis.dart';
import '../../core/data/events.dart';
import '../../core/theme/app_theme.dart';
import '../../shared/widgets/timed_snackbar.dart';
import '../../shared/widgets/trawl_list.dart';
import '../more/page_kit.dart';
import '../settings/setting_actions.dart' show guard;

/// Decision D17.
const contactEmail = 'singhgautam.dev@gmail.com';

/// Decision D17: `PRIVACY_POLICY.md` in the GitHub repository. The repository has no
/// address yet, so this stays empty until it is published.
const privacyPolicyUrl = '';

class AboutPage extends ConsumerWidget {
  const AboutPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final version = ref.watch(systemStateProvider.select((s) => s.valueOrNull?.version));
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final system = ref.read(systemApiProvider);
    Future<void> open(String url) => guard(context, () => system.openUrl(url));
    return SubPage(
      title: 'About',
      children: [
        Row(
          spacing: TrawlSpace.lg,
          children: [
            Container(
              width: TrawlSpace.listItem2,
              height: TrawlSpace.listItem2,
              decoration: BoxDecoration(color: cs.primaryContainer, borderRadius: TrawlShape.cardR),
              child: CustomPaint(painter: _LogoPainter(cs.onPrimaryContainer, cs.primary)),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Trawl', style: tt.headlineSmall),
                  if (version != null)
                    Text('Version $version', style: tt.bodyMedium!.copyWith(color: cs.onSurfaceVariant)),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: TrawlSpace.sectionGap),
        const _WhyCard(),
        const SizedBox(height: TrawlSpace.sectionGap),
        const TrawlSectionHeader(title: 'Private by design'),
        const TrawlGroup(
          children: [
            TrawlListRow(
              leading: TrawlIconTile(icon: Icons.person_off_rounded),
              title: 'No account',
              subtitle: 'Nothing to sign up for',
              titleLines: 2,
              subtitleLines: 3,
            ),
            TrawlListRow(
              leading: TrawlIconTile(icon: Icons.block_rounded),
              title: 'No ads, no tracking',
              subtitle: 'Your numbers stay on this phone',
              titleLines: 2,
              subtitleLines: 3,
            ),
          ],
        ),
        const SizedBox(height: TrawlSpace.sectionGap),
        const TrawlSectionHeader(title: 'More'),
        TrawlGroup(
          children: [
            TrawlGroupRow(
              icon: Icons.mail_rounded,
              title: 'Send feedback',
              subtitle: 'Opens your mail app',
              onTap: () => open('mailto:$contactEmail'),
            ),
            TrawlGroupRow(
              icon: Icons.help_rounded,
              title: 'Help and FAQ',
              subtitle: 'Short answers, on this phone',
              onTap: () => context.push(Routes.howTo),
            ),
            TrawlGroupRow(
              icon: Icons.description_rounded,
              title: 'Open-source licences',
              subtitle: 'The work Trawl is built on',
              onTap: () => context.push(Routes.licences),
            ),
            TrawlGroupRow(
              icon: Icons.shield_rounded,
              title: 'Privacy policy',
              subtitle: 'What stays on your phone',
              onTap: () => privacyPolicyUrl.isEmpty
                  ? showTrawlSnackBar(context, 'The privacy policy isn\u2019t published yet')
                  : open(privacyPolicyUrl),
            ),
          ],
        ),
      ],
    );
  }
}

class _WhyCard extends StatelessWidget {
  const _WhyCard();

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final on = cs.onPrimaryContainer;
    return Container(
      padding: const EdgeInsets.all(TrawlSpace.xl),
      decoration: BoxDecoration(color: cs.primaryContainer, borderRadius: TrawlShape.cardR),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: TrawlSpace.md,
        children: [
          Text('WHY \u201cTRAWL\u201d', style: tt.labelMedium!.copyWith(letterSpacing: 0.8, color: on)),
          Text(
            'A net, drawn slowly',
            style: tt.displaySmall!.copyWith(
              fontFamily: 'InstrumentSerif',
              fontStyle: FontStyle.italic,
              // The bundled face has one weight.
              fontVariations: const [],
              fontWeight: FontWeight.w400,
              color: on,
            ),
          ),
          Text(
            'A trawl is a net pulled slowly through the water. It gathers everything in its path. '
            'Trawl does the same with a web page: it gathers the files.',
            style: tt.bodyLarge!.copyWith(color: on),
          ),
          ExcludeSemantics(
            child: CustomPaint(size: const Size(double.infinity, TrawlSpace.xxxl), painter: _NetPainter(on)),
          ),
        ],
      ),
    );
  }
}

/// The board's net: a sagging rope with a few strands.
class _NetPainter extends CustomPainter {
  _NetPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size s) {
    final w = s.width, h = s.height;
    final rope = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5
      ..strokeCap = StrokeCap.round;
    canvas.drawPath(Path()..moveTo(3, h * 0.15)..quadraticBezierTo(w / 2, h * 0.75, w - 3, h * 0.15), rope);
    final strand = Paint()
      ..color = color.withValues(alpha: 0.4)
      ..strokeWidth = 1.5;
    for (final (from, to) in const [(0.07, 0.22), (0.21, 0.37), (0.37, 0.50), (0.63, 0.50), (0.79, 0.63), (0.93, 0.78)]) {
      canvas.drawLine(Offset(w * from, h * 0.3), Offset(w * to, h), strand);
    }
  }

  @override
  bool shouldRepaint(_NetPainter old) => old.color != color;
}

/// Placeholder mark until the icon export arrives (decision D9).
class _LogoPainter extends CustomPainter {
  _LogoPainter(this.stem, this.arrow);
  final Color stem, arrow;

  @override
  void paint(Canvas canvas, Size s) {
    Offset at(double x, double y) => Offset(s.width * x, s.height * y);
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = s.width * 0.11
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = stem;
    canvas.drawLine(at(0.28, 0.24), at(0.72, 0.24), p);
    canvas.drawLine(at(0.5, 0.24), at(0.5, 0.68), p);
    canvas.drawPath(
      Path()
        ..moveTo(s.width * 0.32, s.height * 0.6)
        ..lineTo(s.width * 0.5, s.height * 0.76)
        ..lineTo(s.width * 0.68, s.height * 0.6),
      p..color = arrow,
    );
  }

  @override
  bool shouldRepaint(_LogoPainter old) => old.stem != stem || old.arrow != arrow;
}
