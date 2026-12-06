import 'package:flutter/material.dart';

/// Decorative motion is immediate; Material feedback still identifies taps.
abstract final class AppDurations {
  static const Duration tapFeedback = Duration.zero;
  static const Duration stateChange = Duration.zero;
  static const Duration routeTransition = Duration.zero;
  static const Duration accountTransition = Duration.zero;

  /// Resolves motion against the operating-system reduced-motion preference.
  static Duration resolve(BuildContext context, Duration duration) =>
      MediaQuery.disableAnimationsOf(context) ? Duration.zero : duration;
}
