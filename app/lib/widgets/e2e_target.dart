import 'package:flutter/widgets.dart';

import '../core/e2e_config.dart';

/// Tags [child] for E2E suites (issue #430) with a `ValueKey<String>(id)`
/// (ids live in `AppKeys`).
///
/// * Always: the key is attached via a [KeyedSubtree], which has no render
///   object, so layout, paint and the semantics tree are untouched.
/// * Only under `--dart-define=E2E=true` ([E2EConfig.enabled]): the child is
///   additionally wrapped in a `Semantics(container: true, identifier: id)`
///   node so drivers that query the platform accessibility tree (e.g. web DOM
///   `flt-semantics-identifier`) can find it. `container: true` creates an
///   extra semantics node boundary, so it is kept out of production builds —
///   the const flag lets the compiler drop this branch entirely.
class E2ETarget extends StatelessWidget {
  const E2ETarget({super.key, required this.id, required this.child});

  final String id;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!E2EConfig.enabled) {
      return KeyedSubtree(key: ValueKey<String>(id), child: child);
    }
    return Semantics(
      key: ValueKey<String>(id),
      container: true,
      identifier: id,
      child: child,
    );
  }
}
