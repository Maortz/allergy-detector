/// Layout helpers for allergen grids (onboarding, manage-allergens and the
/// add-product wizard).
///
/// Kept out of the widgets so the column math is unit-testable and shared by
/// both screens (issue #335).
library;

/// Target side length (logical px) for a single allergen tile. The available
/// width is divided by this to decide how many columns fit.
const double _kAllergenTileTarget = 150;

/// Number of columns for the allergen grid given the available [width].
///
/// Phones keep the original 3-column layout (clamped lower bound) so existing
/// mobile sizing is unchanged; wider tablet/web viewports gain columns so each
/// card stays a consistent, design-conformant size instead of stretching to
/// fill a third of a wide window (issue #335).
int allergenGridColumns(double width) =>
    (width / _kAllergenTileTarget).floor().clamp(3, 8);

/// Target tile width (logical px) for the add-product wizard's step 3/4
/// allergen grids, whose tiles are wider than the onboarding ones.
const double _kWizardAllergenTileTarget = 240;

/// Number of columns for the wizard's step 3/4 allergen grids at [width].
///
/// Phones keep the 2-column layout (clamped lower bound); wide viewports add
/// columns so each tile keeps its phone size instead of stretching to half
/// the window (issue #473).
int wizardAllergenGridColumns(double width) =>
    (width / _kWizardAllergenTileTarget).floor().clamp(2, 6);

/// Grid `childAspectRatio` for allergen tiles at the given [textScale]
/// (see `textScaleOf`): shrunk as text grows so a tile gets taller instead
/// of overflowing its label (issue #454). At 1.0x — or a scale that shrinks
/// text — [baseRatio] is returned unchanged, so the default design is
/// pixel-identical.
double allergenTileAspectRatio(double baseRatio, double textScale) =>
    textScale <= 1 ? baseRatio : baseRatio / textScale;
