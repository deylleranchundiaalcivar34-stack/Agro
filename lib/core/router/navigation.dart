import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../constants/app_durations.dart';

final _destinations = Expando<Set<String>>();
final _screens = Expando<Set<(Type, Key?)>>();

Future<T?> pushPageOnce<T>(
  BuildContext context,
  AgroPageRoute<T> route, {
  bool rootNavigator = false,
}) async {
  final navigator = Navigator.of(context, rootNavigator: rootNavigator);
  final child = route.builder(context);
  final key = (child.runtimeType, child.key);
  final pending = _screens[navigator] ??= {};
  if (!pending.add(key)) return null;
  try {
    return await navigator.push<T>(
      AgroPageRoute<T>(
        builder: (_) => child,
        settings: route.settings,
        fullscreenDialog: route.fullscreenDialog,
      ),
    );
  } finally {
    pending.remove(key);
  }
}

extension DistinctRouterNavigation on GoRouter {
  /// A destination stays reserved until its page closes; no arbitrary debounce.
  Future<T?> pushOnce<T>(String location, {Object? extra}) async {
    final pending = _destinations[this] ??= <String>{};
    if (!pending.add(location)) return null;
    try {
      return await push<T>(location, extra: extra);
    } finally {
      pending.remove(location);
    }
  }
}

extension DistinctContextNavigation on BuildContext {
  Future<T?> pushOnce<T>(String location, {Object? extra}) =>
      GoRouter.of(this).pushOnce<T>(location, extra: extra);
}

Widget agroPageTransition(
  BuildContext context,
  Animation<double> animation,
  Widget child,
) {
  if (MediaQuery.disableAnimationsOf(context)) return child;
  final curved = animation.drive(CurveTween(curve: Curves.easeInOutCubic));
  // La superficie pertenece a la ruta; solo su contenido se desvanece.
  return ColoredBox(
    color: Theme.of(context).scaffoldBackgroundColor,
    child: FadeTransition(opacity: curved, child: child),
  );
}

class AgroFadeTransitionsBuilder extends PageTransitionsBuilder {
  const AgroFadeTransitionsBuilder();

  @override
  Duration get transitionDuration => AppDurations.routeTransition;
  @override
  Duration get reverseTransitionDuration => AppDurations.routeTransition;
  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => agroPageTransition(context, animation, child);
}

/// Imperative screens use the same motion as GoRouter detail pages.
class AgroPageRoute<T> extends MaterialPageRoute<T> {
  AgroPageRoute({
    required super.builder,
    super.settings,
    super.fullscreenDialog,
  });
  Duration get _duration =>
      navigator != null &&
          (MediaQuery.maybeOf(navigator!.context)?.disableAnimations ?? false)
      ? Duration.zero
      : AppDurations.routeTransition;
  @override
  Duration get transitionDuration => _duration;
  @override
  Duration get reverseTransitionDuration => _duration;
  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => agroPageTransition(context, animation, child);
}
