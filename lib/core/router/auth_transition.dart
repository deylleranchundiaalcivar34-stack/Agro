import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../constants/app_durations.dart';
import 'navigation.dart';

/// Entrada y salida simetricas, limitadas a las pantallas de autenticacion.
CustomTransitionPage<void> authTransitionPage({
  required BuildContext context,
  required LocalKey key,
  required Widget child,
}) {
  final reduced = MediaQuery.disableAnimationsOf(context);
  return CustomTransitionPage<void>(
    key: key,
    child: Theme(
      data: Theme.of(context).copyWith(splashFactory: InkRipple.splashFactory),
      child: child,
    ),
    transitionDuration: reduced ? Duration.zero : AppDurations.routeTransition,
    reverseTransitionDuration: reduced
        ? Duration.zero
        : AppDurations.routeTransition,
    transitionsBuilder: (context, animation, secondaryAnimation, child) {
      return agroPageTransition(context, animation, child);
    },
  );
}
