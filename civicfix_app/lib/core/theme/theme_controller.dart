import 'package:flutter/material.dart';

/// Centralized CivicFIX Theme Controller.
///
/// Provides reactive, zero-dependency theme management (Light / Dark)
/// via a [ValueNotifier] that binds cleanly with Flutter's Material 3 theme system.
abstract final class CivicThemeController {
  /// Reactive notifier for the active [ThemeMode]. Defaults to [ThemeMode.light].
  static final ValueNotifier<ThemeMode> modeNotifier =
      ValueNotifier<ThemeMode>(ThemeMode.light);

  /// Returns the current active [ThemeMode].
  static ThemeMode get currentMode => modeNotifier.value;

  /// Returns true if currently in dark theme mode.
  static bool get isDark => modeNotifier.value == ThemeMode.dark;

  /// Toggles between [ThemeMode.light] and [ThemeMode.dark].
  static void toggle() {
    modeNotifier.value =
        modeNotifier.value == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark;
  }

  /// Explicitly sets the active [ThemeMode].
  static void setThemeMode(ThemeMode mode) {
    if (modeNotifier.value != mode) {
      modeNotifier.value = mode;
    }
  }

  /// Context-aware helper checking whether the effective theme brightness is dark.
  static bool isDarkMode(BuildContext context) {
    return Theme.of(context).brightness == Brightness.dark;
  }
}
