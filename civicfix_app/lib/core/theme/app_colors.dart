import 'package:flutter/material.dart';

/// Centralized CivicFIX color system.
///
/// Contains all official brand, neutral, surface, and semantic colors
/// used across the CivicFIX application.
abstract final class AppColors {
  // Brand Colors
  static const Color primary = Color(0xFF1B7A3E);
  static const Color primaryDark = Color(0xFF0E4D25);
  static const Color primaryLight = Color(0xFFE2F3E1);
  static const Color primaryTint = Color(0xFFEFF7EE);
  static const Color accentLight = Color(0xFFC7EAC5);

  // Background & Surfaces
  static const Color background = Color(0xFFEFF7EE);
  static const Color surface = Color(0xFFFFFFFF);
  static const Color surfaceSubdued = Color(0xFFF6FAF5);
  static const Color surfaceElevated = Color(0xFFFFFFFF);

  // Typography & Content Colors
  static const Color textPrimary = Color(0xFF1B1B1B);
  static const Color textDark = Color(0xFF1B1B1B);
  static const Color textSecondary = Color(0xFF5A5A5A);
  static const Color textGrey = Color(0xFF5A5A5A);
  static const Color textMuted = Color(0xFF8E8E93);
  static const Color textHint = Color(0xFFA0A0A0);
  static const Color textOnPrimary = Color(0xFFFFFFFF);

  // Borders & Dividers
  static const Color border = Color(0xFFE0E6DF);
  static const Color borderSubtle = Color(0xFFEFF2EE);
  static const Color borderStrong = Color(0xFFC5CFC3);
  static const Color divider = Color(0xFFE5E5E5);

  // Semantic Status: Success (e.g. Resolved issues)
  static const Color success = Color(0xFF1E8E3E);
  static const Color successContainer = Color(0xFFE6F4EA);
  static const Color textOnSuccess = Color(0xFF0D652D);

  // Semantic Status: Warning / In Progress
  static const Color warning = Color(0xFFE08E1D);
  static const Color warningContainer = Color(0xFFFEF7E0);
  static const Color textOnWarning = Color(0xFFB06000);

  // Semantic Status: Error / Urgent / Rejected
  static const Color error = Color(0xFFD93025);
  static const Color errorContainer = Color(0xFFFCE8E6);
  static const Color textOnError = Color(0xFFA50E0E);

  // Semantic Status: Info / Pending
  static const Color info = Color(0xFF1A73E8);
  static const Color infoContainer = Color(0xFFE8F0FE);
  static const Color textOnInfo = Color(0xFF174EA6);

  // Overlay & Transparency
  static const Color overlay = Color(0x66000000);
  static const Color transparent = Color(0x00000000);
}

/// Centralized CivicFIX Dark Mode color system.
///
/// Implements the "Smart city at night + AI + clean technology" palette:
/// Deep navy / almost-black backgrounds, dark blue surfaces, CivicFix blue accents,
/// green brand accent, high-readability text, and subtle transparent blue borders.
abstract final class AppDarkColors {
  // Brand & Accent Colors
  static const Color primary = Color(0xFF1687FF); // CivicFix blue
  static const Color primaryDark = Color(0xFF0A58B0);
  static const Color primaryLight = Color(0xFF1A385C);
  static const Color primaryTint = Color(0xFF0E2238);
  static const Color accentLight = Color(0xFF1B4975);
  static const Color accentGreen = Color(0xFF2E8B57); // Brand green retained for sustainability

  // Background & Surfaces
  static const Color background = Color(0xFF06111F);
  static const Color backgroundSecondary = Color(0xFF081827);
  static const Color surface = Color(0xFF0D1B2A);
  static const Color surfaceSubdued = Color(0xFF0A1624);
  static const Color surfaceElevated = Color(0xFF10243A);

  // Typography & Content Colors
  static const Color textPrimary = Color(0xFFF5F7FA);
  static const Color textDark = Color(0xFFF5F7FA);
  static const Color textSecondary = Color(0xFFAAB7C5);
  static const Color textGrey = Color(0xFFAAB7C5);
  static const Color textMuted = Color(0xFF708090);
  static const Color textHint = Color(0xFF5A6B7C);
  static const Color textOnPrimary = Color(0xFFFFFFFF);

  // Borders & Dividers
  static const Color border = Color(0x281687FF);
  static const Color borderSubtle = Color(0x181687FF);
  static const Color borderStrong = Color(0x401687FF);
  static const Color divider = Color(0xFF162536);

  // Semantic Status: Success (Resolved issues)
  static const Color success = Color(0xFF2E8B57);
  static const Color successContainer = Color(0xFF0E3320);
  static const Color textOnSuccess = Color(0xFF4ADE80);

  // Semantic Status: Warning / In Progress
  static const Color warning = Color(0xFFF59E0B);
  static const Color warningContainer = Color(0xFF3B2806);
  static const Color textOnWarning = Color(0xFFFBBF24);

  // Semantic Status: Error / Urgent / Rejected
  static const Color error = Color(0xFFEF4444);
  static const Color errorContainer = Color(0xFF3E1212);
  static const Color textOnError = Color(0xFFF87171);

  // Semantic Status: Info / Pending
  static const Color info = Color(0xFF1687FF);
  static const Color infoContainer = Color(0xFF0E2A4A);
  static const Color textOnInfo = Color(0xFF60A5FA);

  // Overlay & Transparency
  static const Color overlay = Color(0x99000000);
  static const Color transparent = Color(0x00000000);
}
