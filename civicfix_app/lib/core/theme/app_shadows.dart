import 'package:flutter/material.dart';

/// Centralized CivicFIX subtle elevation and shadow system.
abstract final class AppShadows {
  // No shadow
  static const List<BoxShadow> none = [];

  // Subtle lift for flat cards and interactive items
  static const List<BoxShadow> subtle = [
    BoxShadow(
      color: Color(0x08000000), // 3% opacity
      offset: Offset(0, 1),
      blurRadius: 4,
      spreadRadius: 0,
    ),
    BoxShadow(
      color: Color(0x0D000000), // 5% opacity
      offset: Offset(0, 2),
      blurRadius: 8,
      spreadRadius: 0,
    ),
  ];

  // Standard card elevation
  static const List<BoxShadow> card = [
    BoxShadow(
      color: Color(0x0A000000), // 4% opacity
      offset: Offset(0, 2),
      blurRadius: 8,
      spreadRadius: 0,
    ),
    BoxShadow(
      color: Color(0x0D000000), // 5% opacity
      offset: Offset(0, 4),
      blurRadius: 16,
      spreadRadius: 0,
    ),
  ];

  // Elevated card or floating action button
  static const List<BoxShadow> elevated = [
    BoxShadow(
      color: Color(0x12000000), // 7% opacity
      offset: Offset(0, 6),
      blurRadius: 20,
      spreadRadius: 0,
    ),
  ];

  // Bottom sheet / modal upward shadow
  static const List<BoxShadow> bottomSheet = [
    BoxShadow(
      color: Color(0x14000000), // 8% opacity
      offset: Offset(0, -4),
      blurRadius: 20,
      spreadRadius: 0,
    ),
  ];

  // Primary brand colored glow (subtle)
  static const List<BoxShadow> primaryGlow = [
    BoxShadow(
      color: Color(0x281B7A3E), // 16% brand green
      offset: Offset(0, 4),
      blurRadius: 14,
      spreadRadius: 0,
    ),
  ];

  // Dark Mode Shadows & Glows
  // Subtle blue glow for dark mode primary cards & impact card
  static const List<BoxShadow> darkPrimaryGlow = [
    BoxShadow(
      color: Color(0x381687FF), // 22% CivicFix blue
      offset: Offset(0, 4),
      blurRadius: 18,
      spreadRadius: 0,
    ),
  ];

  // Dark mode card elevation
  static const List<BoxShadow> darkCard = [
    BoxShadow(
      color: Color(0x40000000), // 25% black
      offset: Offset(0, 2),
      blurRadius: 8,
      spreadRadius: 0,
    ),
    BoxShadow(
      color: Color(0x181687FF), // 9% subtle blue ambient
      offset: Offset(0, 4),
      blurRadius: 16,
      spreadRadius: 0,
    ),
  ];

  // Dark mode floating action button glow
  static const List<BoxShadow> darkFabGlow = [
    BoxShadow(
      color: Color(0x4D1687FF), // 30% CivicFix blue
      offset: Offset(0, 4),
      blurRadius: 16,
      spreadRadius: 0,
    ),
  ];

  // Dark mode bottom sheet / navigation bar shadow
  static const List<BoxShadow> darkBottomSheet = [
    BoxShadow(
      color: Color(0x66000000), // 40% black
      offset: Offset(0, -4),
      blurRadius: 20,
      spreadRadius: 0,
    ),
    BoxShadow(
      color: Color(0x141687FF), // 8% blue ambient rim
      offset: Offset(0, -1),
      blurRadius: 8,
      spreadRadius: 0,
    ),
  ];
}
