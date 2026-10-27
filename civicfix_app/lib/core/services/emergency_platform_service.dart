import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Platform integration service for emergency calling and trip sharing.
/// Never auto-dials emergency numbers; delegates to platform dialer intent.
/// Provides mock hooks for unit and widget testing without native runtime crashes.
class EmergencyPlatformService {
  static const MethodChannel _channel =
      MethodChannel('com.example.civicfix_app/emergency_safety');

  /// Test hook for phone dialing in tests
  static Future<bool> Function(String number)? onDialOverride;

  /// Test hook for trip sharing in tests
  static Future<bool> Function(String text, String? subject)? onShareOverride;

  /// Opens the device phone dialer with the specified phone number.
  /// Does NOT automatically place the call. Requires explicit user action in dialer.
  static Future<bool> dialPhoneNumber(String phoneNumber) async {
    final cleaned = phoneNumber.trim();
    if (cleaned.isEmpty) return false;

    if (onDialOverride != null) {
      return onDialOverride!(cleaned);
    }

    try {
      final res = await _channel.invokeMethod<bool>('dialPhoneNumber', {
        'phoneNumber': cleaned,
      });
      return res ?? false;
    } catch (e) {
      debugPrint('[EmergencyPlatformService] dial error: $e');
      return false;
    }
  }

  /// Opens the system share sheet for consent-based trip sharing.
  static Future<bool> shareTripProgress({
    required String text,
    String? subject,
  }) async {
    final cleaned = text.trim();
    if (cleaned.isEmpty) return false;

    if (onShareOverride != null) {
      return onShareOverride!(cleaned, subject);
    }

    try {
      final res = await _channel.invokeMethod<bool>('shareTripText', {
        'text': cleaned,
        'subject': subject ?? 'My CivicFix Trip Progress',
      });
      return res ?? false;
    } catch (e) {
      debugPrint('[EmergencyPlatformService] share error: $e');
      return false;
    }
  }
}
