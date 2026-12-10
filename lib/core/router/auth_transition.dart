import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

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
    transitionDuration: reduced
        ? Duration.zero
        : const Duration(milliseconds: 300),
    reverseTransitionDuration: reduced
        ? Duration.zero
        : const Duration(milliseconds: 300),
    transitionsBuilder: (context, animation, secondaryAnimation, child) {
      if (MediaQuery.disableAnimationsOf(context)) return child;
      final motion = animation.drive(CurveTween(curve: Curves.easeInOutCubic));
      return FadeTransition(
        opacity: motion,
        child: SlideTransition(
          position: motion.drive(
            Tween(begin: const Offset(.08, 0), end: Offset.zero),
          ),
          child: child,
        ),
      );
    },
  );
}
