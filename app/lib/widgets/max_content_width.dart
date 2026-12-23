import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_breakpoints.dart';

/// Caps the app's content at [AppBreakpoints.maxContentWidth] and centres it
/// (#600), so screens stop stretching edge to edge on wide web windows.
///
/// Installed once, around the root navigator, through [MaterialApp.builder]
/// (see [MaxContentWidth.appBuilderFor]): every route, dialog, sheet and
/// drawer renders inside the column, so no screen needs its own wrapper. On a
/// window no wider than the cap the column is the full window and nothing
/// moves, so mobile layouts (and the golden suite) are unchanged.
///
/// The cap is web-only: `MyApp` installs it enabled only when running on web.
/// Native wide windows (tablets, foldables, iPad) stay full width. The widget
/// itself is platform-agnostic ([enabled]), so tests can exercise it.
///
/// The descendant [MediaQuery] reports the column's width, so screens that
/// size themselves from `MediaQuery.sizeOf` see the space they actually get.
///
/// The widget tree has the same shape at every width: resizing a browser
/// window across the cap never rebuilds the navigator or loses route state.
class MaxContentWidth extends StatelessWidget {
  const MaxContentWidth({
    super.key,
    required this.child,
    this.maxWidth = AppBreakpoints.maxContentWidth,
    this.enabled = true,
  });

  final Widget child;

  /// Widest the column may grow.
  final double maxWidth;

  /// Whether the cap applies. When false, [child] is returned unchanged.
  final bool enabled;

  /// The [MaterialApp.builder] for the app: caps the content when [isWeb]
  /// and leaves native windows untouched. `MyApp` passes `kIsWeb`.
  static TransitionBuilder appBuilderFor({required bool isWeb}) =>
      (context, child) => MaxContentWidth(
        enabled: isWeb,
        child: child ?? const SizedBox.shrink(),
      );

  @override
  Widget build(BuildContext context) {
    if (!enabled) return child;
    // The gutters either side of the column; direction-neutral, so RTL needs
    // nothing extra.
    final gutter = Theme.of(context).colorScheme.surfaceContainer;
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = math.min(constraints.maxWidth, maxWidth);
        final media = MediaQuery.of(context);
        return ColoredBox(
          color: gutter,
          child: Center(
            child: SizedBox(
              width: width,
              height: constraints.maxHeight,
              child: MediaQuery(
                data: media.copyWith(
                  size: Size(
                    math.min(media.size.width, width),
                    media.size.height,
                  ),
                ),
                child: child,
              ),
            ),
          ),
        );
      },
    );
  }
}
