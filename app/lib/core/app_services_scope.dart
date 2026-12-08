import 'package:flutter/widgets.dart';

import 'app_services.dart';

/// Provides the app's [AppServices] to the widget tree (issue #430).
class AppServicesScope extends InheritedWidget {
  const AppServicesScope({
    super.key,
    required this.services,
    required super.child,
  });

  final AppServices services;

  /// Never registers a dependency (services are fixed for the app's lifetime),
  /// so it is safe in initState. Falls back to `const ProductionAppServices()`
  /// when no scope is mounted (plain widget tests).
  static AppServices of(BuildContext context) {
    return context.getInheritedWidgetOfExactType<AppServicesScope>()?.services ??
        const ProductionAppServices();
  }

  @override
  bool updateShouldNotify(AppServicesScope oldWidget) =>
      !identical(services, oldWidget.services);
}
