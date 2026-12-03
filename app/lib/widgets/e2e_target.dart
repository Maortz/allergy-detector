import 'package:flutter/widgets.dart';

/// Tags [child] for E2E suites (issue #430) with a `ValueKey<String>(id)` and
/// a `Semantics.identifier` of [id] (ids live in `AppKeys`).
///
/// No paint or layout effect: [Semantics] is a pass-through render object,
/// and `identifier` is not announced by screen readers (no `label` is set), so
/// accessibility output is unchanged.
class E2ETarget extends StatelessWidget {
  const E2ETarget({super.key, required this.id, required this.child});

  final String id;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      key: ValueKey<String>(id),
      container: true,
      identifier: id,
      child: child,
    );
  }
}
