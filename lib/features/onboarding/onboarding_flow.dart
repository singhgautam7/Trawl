import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/routes.dart';
import '../../core/motion/motion.dart';
import '../../core/settings/settings_store.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/breakpoints.dart';
import '../../shared/widgets/app_button.dart';
import '../../shared/widgets/screen_entrance.dart';
import 'permissions_step.dart';
import 'setup_page.dart';
import 'terms_page.dart';
import 'welcome_page.dart';

/// The side padding every step shares.
const stepPadding = EdgeInsets.fromLTRB(TrawlSpace.screenMargin, TrawlSpace.xxl, TrawlSpace.screenMargin, TrawlSpace.xl);

/// First run: welcome, set up, permissions and terms in one pager (decision D22), with
/// Kuber's page slide, entrance, dots and Back.
class OnboardingFlow extends ConsumerStatefulWidget {
  const OnboardingFlow({super.key});

  @override
  ConsumerState<OnboardingFlow> createState() => _OnboardingFlowState();
}

class _OnboardingFlowState extends ConsumerState<OnboardingFlow> {
  static const _count = 4;
  static const _labels = ['Get started', 'Next', 'Next', 'Agree and start'];

  final _pages = PageController();
  var _page = 0;
  var _rights = false, _local = false;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _go(int page) {
    if (TrawlMotion.levelOf(context) == MotionLevel.off) {
      _pages.jumpToPage(page);
    } else {
      _pages.animateToPage(page, duration: TrawlMotion.tabSlide, curve: TrawlMotion.decelerate);
    }
  }

  Future<void> _finish() async {
    // The flag is set at once, the write follows. Go home before the next frame: a
    // waiting link opens on that frame, and going home later would close it again.
    final saved = ref.read(onboardedProvider.notifier).finish();
    context.go(Routes.home);
    await saved;
  }

  @override
  Widget build(BuildContext context) {
    final last = _page == _count - 1;
    final ready = !last || (_rights && _local);
    final steps = [
      const WelcomeStep(),
      const SetupStep(),
      const PermissionsStep(),
      TermsStep(
        rights: _rights,
        local: _local,
        onRights: (v) => setState(() => _rights = v),
        onLocal: (v) => setState(() => _local = v),
      ),
    ];
    return PopScope(
      canPop: _page == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _go(_page - 1);
      },
      child: Scaffold(
        body: SafeArea(
          bottom: false,
          child: Column(
            children: [
              Expanded(
                child: PageView(
                  controller: _pages,
                  onPageChanged: (p) => setState(() => _page = p),
                  children: [for (final (i, step) in steps.indexed) ScreenEntrance(id: 'onboarding.$i', child: step)],
                ),
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(
                  TrawlSpace.screenMargin,
                  TrawlSpace.md,
                  TrawlSpace.screenMargin,
                  systemNavBarInset(context) + TrawlSpace.xl,
                ),
                child: Column(
                  spacing: TrawlSpace.lg,
                  children: [
                    _Dots(page: _page, count: _count),
                    Row(
                      spacing: TrawlSpace.sm,
                      children: [
                        if (_page > 0) AppButton(label: 'Back', type: AppButtonType.outline, onPressed: () => _go(_page - 1)),
                        Expanded(
                          child: AppButton(
                            label: _labels[_page],
                            type: AppButtonType.primary,
                            fullWidth: true,
                            fitLabel: true,
                            onPressed: !ready ? null : (last ? _finish : () => _go(_page + 1)),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Dots extends StatelessWidget {
  const _Dots({required this.page, required this.count});
  final int page, count;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Semantics(
      label: 'Step ${page + 1} of $count',
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        spacing: TrawlSpace.sm,
        children: [
          for (var i = 0; i < count; i++)
            AnimatedContainer(
              duration: TrawlMotion.of(context, TrawlMotion.navIndicator),
              curve: TrawlMotion.decelerate,
              width: i == page ? TrawlSpace.xl : TrawlSpace.sm,
              height: TrawlSpace.sm,
              decoration: BoxDecoration(color: i == page ? cs.primary : cs.outlineVariant, borderRadius: TrawlShape.fullR),
            ),
        ],
      ),
    );
  }
}

/// A step's title and the line under it.
class StepHeader extends StatelessWidget {
  const StepHeader(this.title, this.text, {super.key});
  final String title, text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: TrawlSpace.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: TrawlSpace.sm,
        children: [
          Semantics(header: true, child: Text(title, style: theme.textTheme.headlineMedium)),
          Text(text, style: theme.textTheme.bodyMedium!.copyWith(color: theme.colorScheme.onSurfaceVariant)),
        ],
      ),
    );
  }
}
