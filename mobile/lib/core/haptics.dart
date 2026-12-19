import 'package:flutter/services.dart';

/// Every vibration the app makes, so they stay consistent and few.
abstract final class RideHaptics {
  /// A finger went down on something that needs holding.
  static void press() => HapticFeedback.selectionClick();

  /// The rider tapped Start ride.
  static void startTapped() => HapticFeedback.mediumImpact();

  /// A hold was completed: the action is happening.
  static void confirmed() => HapticFeedback.heavyImpact();

  /// Fast movement was seen; a ride may be starting.
  static void movementSeen() => HapticFeedback.lightImpact();

  /// Two pulses: a ride started without the rider touching the phone.
  static Future<void> rideDetected() async {
    await HapticFeedback.mediumImpact();
    await Future<void>.delayed(const Duration(milliseconds: 150));
    await HapticFeedback.mediumImpact();
  }

  /// A ride ended on its own after the rider stopped.
  static void rideEndedAutomatically() => HapticFeedback.heavyImpact();
}
