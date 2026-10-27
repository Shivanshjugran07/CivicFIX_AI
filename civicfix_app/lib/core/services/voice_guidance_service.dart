import 'package:flutter/services.dart';

/// Provides opt-in spoken maneuver announcements using platform TTS.
/// Gracefully falls back if TTS is not supported or when running in test environments.
class VoiceGuidanceService {
  static const MethodChannel _channel =
      MethodChannel('com.example.civicfix_app/voice_guidance');

  static bool _muted = false;
  static bool get isMuted => _muted;

  /// Test injection hook for mocking TTS announcements in unit/widget tests.
  static Future<void> Function(String text)? speakHandler;

  /// Keeps record of spoken texts for test verification and debugging.
  static final List<String> spokenHistory = [];
  static String? get lastSpokenText =>
      spokenHistory.isNotEmpty ? spokenHistory.last : null;

  /// Sets voice mute state.
  static void setMuted(bool muted) {
    _muted = muted;
    if (_muted) {
      stop();
    }
  }

  /// Toggles mute state and returns the new value.
  static bool toggleMute() {
    setMuted(!_muted);
    return _muted;
  }

  /// Speaks the given navigation instruction or alert.
  static Future<bool> speak(String text) async {
    final cleanText = text.trim();
    if (cleanText.isEmpty || _muted) {
      return false;
    }

    spokenHistory.add(cleanText);

    if (speakHandler != null) {
      try {
        await speakHandler!(cleanText);
        return true;
      } catch (_) {
        return false;
      }
    }

    try {
      final success = await _channel.invokeMethod<bool>('speak', {'text': cleanText});
      return success ?? false;
    } catch (_) {
      // Gracefully handle missing TTS support on unsupported platforms or during tests
      return false;
    }
  }

  /// Stops any currently active voice announcement.
  static Future<void> stop() async {
    if (speakHandler != null) return;
    try {
      await _channel.invokeMethod('stop');
    } catch (_) {}
  }

  /// Checks if TTS engine is initialized on the device.
  static Future<bool> isAvailable() async {
    if (speakHandler != null) return true;
    try {
      final available = await _channel.invokeMethod<bool>('isAvailable');
      return available ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Clears spoken history for tests.
  static void resetForTest() {
    spokenHistory.clear();
    _muted = false;
    speakHandler = null;
  }
}
