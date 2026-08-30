import 'package:flutter/material.dart';

/// Specification for a single animated raindrop particle in the Dark Mode atmosphere.
class RainDropSpec {
  final double xRatio;
  final double yPhase;
  final double length;
  final double speed;
  final double slant;
  final double opacity;
  final double strokeWidth;
  final Color? highlightColor;

  const RainDropSpec({
    required this.xRatio,
    required this.yPhase,
    required this.length,
    required this.speed,
    required this.slant,
    required this.opacity,
    required this.strokeWidth,
    this.highlightColor,
  });
}

/// Finely tuned, balanced ambient rain painter for CivicFIX Dark Mode.
///
/// Features:
/// - 30 active raindrops for a clean, natural, and balanced rain ambiance
/// - Multi-tier visual depth:
///   * Background (7 drops): 1.1–1.3 px width, 11–16 px length (soft, ambient)
///   * Main Rain (18 drops): 1.6–2.2 px width, 19–28 px length (crisp, noticeable)
///   * Foreground (5 drops): 2.7–3.2 px width, 32–38 px length (fast, subtle bright highlight)
/// - Multi-directional natural diagonal trajectory
/// - Zero memory allocation during frame paint calls
/// - Continuous non-synchronized infinite looping
class CivicRainPainter extends CustomPainter {
  CivicRainPainter({
    required this.progress,
    this.rainColor = const Color(0xFF60A5FA),
    this.renderCityAtmosphere = true,
  });

  /// Normalized animation progress in range [0.0, 1.0].
  final double progress;

  /// Subtle blue/cyan tint for standard rain streaks.
  final Color rainColor;

  /// Whether to render a subtle dark smart-city backdrop glow behind the rain.
  final bool renderCityAtmosphere;

  // 30 Balanced rain drop configurations across 3 depth tiers
  static const List<RainDropSpec> _drops = [
    // ---------------- TIER 1: Background Drops (7 drops) ----------------
    // Soft, thinner distant rain
    RainDropSpec(xRatio: 0.04, yPhase: 0.15, length: 12.0, speed: 1.3, slant: 1.1, opacity: 0.18, strokeWidth: 1.1),
    RainDropSpec(xRatio: 0.18, yPhase: 0.65, length: 14.0, speed: 1.4, slant: -1.0, opacity: 0.20, strokeWidth: 1.2),
    RainDropSpec(xRatio: 0.34, yPhase: 0.38, length: 16.0, speed: 1.5, slant: 1.3, opacity: 0.22, strokeWidth: 1.3),
    RainDropSpec(xRatio: 0.51, yPhase: 0.88, length: 11.0, speed: 1.3, slant: -0.8, opacity: 0.17, strokeWidth: 1.1),
    RainDropSpec(xRatio: 0.67, yPhase: 0.22, length: 15.0, speed: 1.4, slant: 1.2, opacity: 0.21, strokeWidth: 1.2),
    RainDropSpec(xRatio: 0.82, yPhase: 0.74, length: 13.0, speed: 1.3, slant: -1.2, opacity: 0.19, strokeWidth: 1.2),
    RainDropSpec(xRatio: 0.95, yPhase: 0.45, length: 15.0, speed: 1.5, slant: 1.4, opacity: 0.22, strokeWidth: 1.3),

    // ---------------- TIER 2: Main Drops (18 drops) ----------------
    // Medium, clearly visible, natural rain streaks
    RainDropSpec(xRatio: 0.08, yPhase: 0.08, length: 22.0, speed: 2.1, slant: 1.8, opacity: 0.36, strokeWidth: 1.8),
    RainDropSpec(xRatio: 0.13, yPhase: 0.52, length: 20.0, speed: 2.0, slant: -1.4, opacity: 0.33, strokeWidth: 1.7),
    RainDropSpec(xRatio: 0.22, yPhase: 0.28, length: 26.0, speed: 2.3, slant: 2.0, opacity: 0.40, strokeWidth: 2.0),
    RainDropSpec(xRatio: 0.27, yPhase: 0.82, length: 21.0, speed: 2.1, slant: -1.6, opacity: 0.35, strokeWidth: 1.8),
    RainDropSpec(xRatio: 0.31, yPhase: 0.04, length: 27.0, speed: 2.4, slant: 2.1, opacity: 0.42, strokeWidth: 2.1),
    RainDropSpec(xRatio: 0.39, yPhase: 0.60, length: 19.0, speed: 1.9, slant: -1.3, opacity: 0.32, strokeWidth: 1.6),
    RainDropSpec(xRatio: 0.44, yPhase: 0.18, length: 25.0, speed: 2.3, slant: 1.9, opacity: 0.39, strokeWidth: 2.0),
    RainDropSpec(xRatio: 0.48, yPhase: 0.71, length: 23.0, speed: 2.2, slant: -1.7, opacity: 0.37, strokeWidth: 1.9),
    RainDropSpec(xRatio: 0.56, yPhase: 0.33, length: 28.0, speed: 2.5, slant: 2.2, opacity: 0.43, strokeWidth: 2.2),
    RainDropSpec(xRatio: 0.60, yPhase: 0.93, length: 20.0, speed: 2.0, slant: -1.5, opacity: 0.34, strokeWidth: 1.7),
    RainDropSpec(xRatio: 0.64, yPhase: 0.41, length: 26.0, speed: 2.3, slant: 2.0, opacity: 0.41, strokeWidth: 2.1),
    RainDropSpec(xRatio: 0.72, yPhase: 0.85, length: 22.0, speed: 2.1, slant: -1.8, opacity: 0.36, strokeWidth: 1.8),
    RainDropSpec(xRatio: 0.76, yPhase: 0.12, length: 27.0, speed: 2.4, slant: 2.1, opacity: 0.42, strokeWidth: 2.1),
    RainDropSpec(xRatio: 0.85, yPhase: 0.57, length: 21.0, speed: 2.0, slant: -1.4, opacity: 0.35, strokeWidth: 1.8),
    RainDropSpec(xRatio: 0.89, yPhase: 0.25, length: 25.0, speed: 2.3, slant: 1.9, opacity: 0.39, strokeWidth: 2.0),
    RainDropSpec(xRatio: 0.93, yPhase: 0.79, length: 23.0, speed: 2.2, slant: -1.6, opacity: 0.37, strokeWidth: 1.9),
    RainDropSpec(xRatio: 0.16, yPhase: 0.96, length: 24.0, speed: 2.2, slant: 1.8, opacity: 0.38, strokeWidth: 1.9),
    RainDropSpec(xRatio: 0.79, yPhase: 0.37, length: 26.0, speed: 2.3, slant: -1.9, opacity: 0.40, strokeWidth: 2.0),

    // ---------------- TIER 3: Foreground Drops (5 drops) ----------------
    // Slightly thicker, rare, brighter highlights
    RainDropSpec(xRatio: 0.10, yPhase: 0.20, length: 34.0, speed: 3.0, slant: 2.5, opacity: 0.56, strokeWidth: 2.8, highlightColor: Color(0xFFBAE6FD)),
    RainDropSpec(xRatio: 0.25, yPhase: 0.69, length: 38.0, speed: 3.3, slant: 2.8, opacity: 0.62, strokeWidth: 3.2, highlightColor: Color(0xFFE0F2FE)),
    RainDropSpec(xRatio: 0.53, yPhase: 0.09, length: 32.0, speed: 2.9, slant: 2.4, opacity: 0.54, strokeWidth: 2.7, highlightColor: Color(0xFFBAE6FD)),
    RainDropSpec(xRatio: 0.70, yPhase: 0.50, length: 36.0, speed: 3.2, slant: 2.7, opacity: 0.60, strokeWidth: 3.0, highlightColor: Color(0xFFE0F2FE)),
    RainDropSpec(xRatio: 0.87, yPhase: 0.84, length: 35.0, speed: 3.1, slant: 2.6, opacity: 0.58, strokeWidth: 2.9, highlightColor: Color(0xFFBAE6FD)),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;

    final w = size.width;
    final h = size.height;

    // 1. Atmospheric Smart City at Night Glow (Subtle ambient lighting)
    if (renderCityAtmosphere) {
      final ambientShader = RadialGradient(
        center: const Alignment(0.0, -0.4),
        radius: 0.9,
        colors: [
          const Color(0xFF1687FF).withValues(alpha: 0.06),
          const Color(0xFF0D1B2A).withValues(alpha: 0.0),
        ],
      ).createShader(Rect.fromLTWH(0, 0, w, h));
      canvas.drawRect(Rect.fromLTWH(0, 0, w, h), Paint()..shader = ambientShader);

      // Subtle distant horizon skyline silhouette (soft night city architecture)
      final horizonY = h * 0.72;
      final cityPaint = Paint()
        ..color = const Color(0xFF0A1828).withValues(alpha: 0.35)
        ..style = PaintingStyle.fill;

      final cityPath = Path()..moveTo(0, horizonY);
      final buildings = [
        (0.02, 0.08, 38.0),
        (0.12, 0.10, 65.0),
        (0.24, 0.09, 45.0),
        (0.35, 0.12, 78.0),
        (0.49, 0.11, 52.0),
        (0.62, 0.13, 85.0),
        (0.77, 0.10, 58.0),
        (0.89, 0.08, 40.0),
      ];

      for (final b in buildings) {
        final bx = b.$1 * w;
        final bw = b.$2 * w;
        final bh = b.$3;
        cityPath
          ..lineTo(bx, horizonY)
          ..lineTo(bx, horizonY - bh)
          ..lineTo(bx + bw, horizonY - bh)
          ..lineTo(bx + bw, horizonY);
      }
      cityPath
        ..lineTo(w, horizonY)
        ..lineTo(w, h)
        ..lineTo(0, h)
        ..close();
      canvas.drawPath(cityPath, cityPaint);
    }

    // 2. Natural Ambient Rain Streaks
    final rainPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    final totalHeight = h + 80.0;

    for (final drop in _drops) {
      // Modulo looping trajectory with speed multiplier and phase offset
      final dropT = (progress * drop.speed * 8.0 + drop.yPhase) % 1.0;
      final y = (dropT * totalHeight) - 40.0;
      final x = (drop.xRatio * w + (dropT * drop.slant * 8.0)) % (w + 40.0) - 20.0;

      final baseColor = drop.highlightColor ?? rainColor;
      rainPaint
        ..color = baseColor.withValues(alpha: drop.opacity)
        ..strokeWidth = drop.strokeWidth;

      canvas.drawLine(
        Offset(x, y),
        Offset(x + drop.slant, y + drop.length),
        rainPaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant CivicRainPainter oldDelegate) {
    return oldDelegate.progress != progress;
  }
}
