import 'package:flutter/material.dart';
import '../core/app_keys.dart';
import '../models/allergen.dart';
import '../models/user_profile.dart';
import '../theme/app_gradients.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../utils/grid_layout.dart';
import '../utils/text_scale.dart';
import '../widgets/allergen_card.dart';
import '../widgets/e2e_target.dart';
import 'onboarding_step_2_screen.dart';

/// Largest text scale (see `textScaleOf`) at which the intro block — headline,
/// step progress and hero — stays fixed above the scrolling allergen grid, as
/// the spec prescribes (onboarding-allergen-selection §2). Above it the intro
/// scrolls with the grid so the pinned disclaimer + CTA footer can't be
/// pushed off-screen by large text (issue #454). 1.0x and 1.3x keep the spec
/// layout.
const double kOnboardingFixedIntroMaxTextScale = 1.35;

/// Key of the decorative hero band (onboarding-allergen-selection §4.4):
/// a brand gradient, no photo (#468; real photo tracked in #576).
const Key kOnboardingHeroKey = ValueKey<String>('onboarding_hero');

class OnboardingScreen extends StatefulWidget {
  final List<Allergen> allergens;
  final UserProfile userProfile;
  final ValueChanged<UserProfile> onProfileUpdated;

  const OnboardingScreen({
    super.key,
    required this.allergens,
    required this.userProfile,
    required this.onProfileUpdated,
  });

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  late UserProfile _profile;

  @override
  void initState() {
    super.initState();
    _profile = widget.userProfile;
  }

  void _toggleAllergen(Allergen allergen) {
    setState(() {
      _profile = _profile.toggleAllergen(allergen);
    });
  }

  void _complete() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => OnboardingStep2Screen(
          userProfile: _profile,
          onProfileUpdated: widget.onProfileUpdated,
        ),
      ),
    );
  }

  int get _selectedCount => _profile.selectedAllergenIds.length;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final textScale = textScaleOf(context);
    final introScrolls = textScale > kOnboardingFixedIntroMaxTextScale;
    final intro = _OnboardingIntro(selectedCount: _selectedCount);
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: cs.surface,
        body: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.margin,
                  AppSpacing.sm,
                  AppSpacing.margin,
                  0,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  // RTL: children[0] renders at the visual right, children[1]
                  // at the visual left. Spec §4.1 wants ✕ at RTL-leading
                  // (visual right) and SafeBite at RTL-trailing (visual left).
                  children: [
                    IconButton(
                      onPressed: () => Navigator.maybePop(context),
                      icon: const Icon(Icons.close),
                      color: cs.onSurfaceVariant,
                      tooltip: 'סגור',
                    ),
                    Text(
                      'SafeBite',
                      style: AppTypography.labelMd.copyWith(
                        color: cs.primary,
                      ),
                    ),
                  ],
                ),
              ),
              // Spec layout: intro fixed, only the grid scrolls. At large text
              // scales the intro joins the scroll view instead, so it can't
              // push the fixed footer off-screen (#454).
              if (!introScrolls) intro,
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) => CustomScrollView(
                    slivers: [
                      if (introScrolls) SliverToBoxAdapter(child: intro),
                      SliverPadding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.margin,
                        ),
                        sliver: SliverGrid.builder(
                          gridDelegate:
                              SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount:
                                allergenGridColumns(constraints.maxWidth),
                            mainAxisSpacing: AppSpacing.md,
                            crossAxisSpacing: AppSpacing.md,
                            childAspectRatio:
                                allergenTileAspectRatio(1, textScale),
                          ),
                          itemCount: widget.allergens.length,
                          itemBuilder: (context, index) {
                            final allergen = widget.allergens[index];
                            final isSelected =
                                _profile.isAllergenSelected(allergen.id);
                            return E2ETarget(
                              id: AppKeys.onboardingAllergen(allergen.id),
                              child: AllergenCard(
                                allergen: allergen,
                                isSelected: isSelected,
                                onTap: () => _toggleAllergen(allergen),
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.margin,
                  AppSpacing.md,
                  AppSpacing.margin,
                  AppSpacing.sm,
                ),
                child: Text(
                  'בלחיצה על המשך, אתם מאשרים כי המידע המוצג באפליקציה אינו מהווה תחליף לייעוץ רפואי',
                  style: AppTypography.labelSm.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(AppSpacing.margin),
                child: SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: E2ETarget(
                    id: AppKeys.onboardingContinue,
                    child: ElevatedButton(
                      onPressed:
                          _selectedCount > 0 ? _complete : null,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: cs.primary,
                        foregroundColor: cs.onPrimary,
                        disabledBackgroundColor: cs.surfaceContainerHigh,
                        disabledForegroundColor: cs.onSurfaceVariant,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: Text(
                        'המשך',
                        style: AppTypography.labelBold.copyWith(
                          color: _selectedCount > 0
                              ? cs.onPrimary
                              : cs.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Welcome copy, step progress and hero band above the allergen grid.
class _OnboardingIntro extends StatelessWidget {
  const _OnboardingIntro({required this.selectedCount});

  final int selectedCount;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.margin,
            AppSpacing.lg,
            AppSpacing.margin,
            0,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'ברוכים הבאים ל-SafeBite',
                style: AppTypography.titleLg.copyWith(
                  color: cs.onSurface,
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                'בחרו את האלרגנים שאתם רוצים להימנע מהם ואנחנו נוודא שתמיד תדעו מה בטוח לאכול.',
                style: AppTypography.bodySm.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.margin,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(
                    child: Text(
                      'שלב 1 מתוך 2',
                      style: AppTypography.labelSm.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Flexible(
                    child: Text(
                      'בחרו אלרגנים ($selectedCount נבחרו)',
                      textAlign: TextAlign.end,
                      style: AppTypography.labelSm.copyWith(
                        color: selectedCount > 0
                            ? cs.primary
                            : cs.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: 0.5,
                  minHeight: 6,
                  backgroundColor: cs.surfaceContainerHigh,
                  valueColor: AlwaysStoppedAnimation<Color>(cs.primary),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        SizedBox(
          key: kOnboardingHeroKey,
          width: double.infinity,
          height: 192,
          // §4.4 (#468): gradient-only hero, no photo. The community hub's
          // hero scrim over a primaryContainer fill; the real photo (#576)
          // will slot between the two layers, as on the community card.
          child: ColoredBox(
            color: cs.primaryContainer,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: AppGradients.heroScrim(cs),
              ),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
      ],
    );
  }
}
