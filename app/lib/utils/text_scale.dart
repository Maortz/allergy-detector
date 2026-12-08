import 'package:flutter/widgets.dart';

/// Body-text size the factor is sampled at (`AppTypography.bodySm` /
/// `labelBold`).
const double _kReferenceFontSize = 14;

/// Effective system text-scale factor for [context] (1.0 = default size).
///
/// Sampled through [TextScaler.scale] at a 14 pt reference size instead of
/// the deprecated linear `textScaleFactor`, so Android 14+'s non-linear font
/// scaling is honoured. Layouts use it to grow fixed-ratio tiles or reflow
/// rows at large text sizes (issue #454) — never to clamp the text itself.
double textScaleOf(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(_kReferenceFontSize) /
    _kReferenceFontSize;
