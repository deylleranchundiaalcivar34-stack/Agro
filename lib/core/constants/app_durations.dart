import 'package:flutter/material.dart';

/// Immediate control feedback with a brief, shared navigation transition.
abstract final class AppDurations {
  static const Duration tapFeedback = Duration.zero;
  static const Duration stateChange = Duration.zero;
  static const Duration routeTransition = Duration(milliseconds: 240);
  static const Duration accountTransition = routeTransition;

  /// Resolves motion against the operating-system reduced-motion preference.
  static Duration resolve(BuildContext context, Duration duration) =>
      MediaQuery.disableAnimationsOf(context) ? Duration.zero : duration;
}
