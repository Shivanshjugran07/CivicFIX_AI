import 'dart:math' as math;
import 'package:flutter/material.dart';

/// Asset paths for the 3D Civic Hero multi-pose frames
const String kCivicHeroMascotAsset = 'assets/images/civic_hero_mascot.png';
const String kCivicHeroWaveAsset = 'assets/images/civic_hero_wave.png';
const String kCivicHeroSaluteAsset = 'assets/images/civic_hero_salute.png';
const String kCivicHeroWelcomeAsset = 'assets/images/civic_hero_welcome.png';
const String kCivicHeroThumbsUpAsset = 'assets/images/civic_hero_thumbs_up.png';
const String kCivicHeroIdleAsset = 'assets/images/civic_hero_idle.png';

/// Official multi-frame poses for the Civic Hero welcome animation sequence
enum CivicHeroPose { wave, welcome, salute, thumbsUp, idle }

/// Resolves the corresponding asset path for a given [CivicHeroPose]
String getCivicHeroPoseAsset(
  CivicHeroPose? pose, {
  bool previewSettled = false,
}) {
  if (previewSettled || pose == null || pose == CivicHeroPose.wave) {
    return kCivicHeroMascotAsset;
  }
  switch (pose) {
    case CivicHeroPose.wave:
      return kCivicHeroMascotAsset;
    case CivicHeroPose.welcome:
      return kCivicHeroWelcomeAsset;
    case CivicHeroPose.salute:
      return kCivicHeroSaluteAsset;
    case CivicHeroPose.thumbsUp:
      return kCivicHeroThumbsUpAsset;
    case CivicHeroPose.idle:
      return kCivicHeroIdleAsset;
  }
}

/// Premium 3D cartoon male Civic Hero mascot widget.
///
/// Features:
/// - Friendly environmental champion wearing official CivicFix-branded attire:
///   Green safety helmet with CivicFix emblem, premium green reflective vest
///   with "CIVICFIX AI" branding and silver safety strips, white shirt with green tie,
///   utility belt, and reusable recycling bag.
/// - Multi-frame animation sequence synchronized with spoken voice greeting:
///   Wave greeting -> Welcome gesture -> Salute -> Thumbs-up -> Breathing Idle.
/// - Smooth cross-fade interpolation between poses.
/// - Entrance animation with smooth upward slide and scale settlement.
/// - Continuous harmonic floating & organic breathing idle loop.
/// - Isolated in a [RepaintBoundary] for performance.
/// - Parametric safety against NaN and Infinity.
class CivicHeroMascot extends StatelessWidget {
  const CivicHeroMascot({
    super.key,
    this.height = 300.0,
    this.entranceProgress = 1.0,
    this.saluteProgress = 0.0,
    this.idleProgress = 0.0,
    this.previewSettled = false,
    this.pose,
  });

  /// Render height of the mascot.
  final double height;

  /// Normalized entrance progress [0.0 -> 1.0].
  final double entranceProgress;

  /// Normalized salute accent motion progress [0.0 -> 1.0].
  final double saluteProgress;

  /// Continuous idle float progress [0.0 -> 1.0].
  final double idleProgress;

  /// When true, renders fully settled without entrance transformations.
  final bool previewSettled;

  /// Current active character animation pose.
  final CivicHeroPose? pose;

  @override
  Widget build(BuildContext context) {
    final effectiveEntrance = previewSettled
        ? 1.0
        : entranceProgress.clamp(0.0, 1.0);
    final effectiveSalute = previewSettled
        ? 0.0
        : saluteProgress.clamp(0.0, 1.0);
    final effectiveIdle = previewSettled ? 0.0 : idleProgress.clamp(0.0, 1.0);

    // Entrance: smooth slide up & scale
    final slideY = (1.0 - effectiveEntrance) * 36.0;
    final scale = 0.88 + 0.12 * effectiveEntrance;

    // Salute accent motion: subtle rotational salute nod & scale punch
    // Sinusoidal arc over effectiveSalute [0.0 -> 1.0]
    final saluteAngle = -0.038 * math.sin(math.pi * effectiveSalute);
    final saluteScale = 1.0 + 0.025 * math.sin(math.pi * effectiveSalute);

    // Continuous Idle: gentle vertical float (~3.2dp) and harmonic breathing
    final idleFloat = 3.2 * math.sin(2 * math.pi * effectiveIdle);
    final idleSway = 0.012 * math.sin(2 * math.pi * effectiveIdle);

    final totalTranslateY = slideY + idleFloat;
    final totalRotation = saluteAngle + idleSway;
    final totalScale = scale * saluteScale;
    final opacity = effectiveEntrance.clamp(0.0, 1.0);

    // Mascot aspect ratio is 600 : 1140 (~0.526)
    final mascotWidth = height * (600.0 / 1140.0);

    return RepaintBoundary(
      child: Opacity(
        opacity: opacity,
        child: Transform.translate(
          offset: Offset(0, totalTranslateY),
          child: Transform.rotate(
            angle: totalRotation,
            alignment: Alignment.bottomCenter,
            child: Transform.scale(
              scale: totalScale,
              alignment: Alignment.bottomCenter,
              child: SizedBox(
                width: mascotWidth,
                height: height,
                child: Stack(
                  alignment: Alignment.bottomCenter,
                  children: [
                    // Subtle eco-pedestal shadow beneath boots
                    Positioned(
                      bottom: 4,
                      child: Container(
                        width: mascotWidth * 0.72,
                        height: 12,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(20),
                          boxShadow: [
                            BoxShadow(
                              color: const Color(
                                0xFF0E4D25,
                              ).withValues(alpha: 0.18),
                              blurRadius: 16,
                              spreadRadius: 2,
                            ),
                          ],
                        ),
                      ),
                    ),
                    // 3D Cartoon Civic Hero Image with Smooth Pose Transitions
                    previewSettled
                        ? Image.asset(
                            kCivicHeroMascotAsset,
                            width: mascotWidth,
                            height: height,
                            fit: BoxFit.contain,
                            alignment: Alignment.bottomCenter,
                            filterQuality: FilterQuality.medium,
                            errorBuilder: (context, error, stackTrace) =>
                                Center(
                                  child: Icon(
                                    Icons.eco_rounded,
                                    size: 72,
                                    color: Theme.of(context).primaryColor,
                                  ),
                                ),
                          )
                        : AnimatedSwitcher(
                            duration: const Duration(milliseconds: 280),
                            switchInCurve: Curves.easeInOutCubic,
                            switchOutCurve: Curves.easeInOutCubic,
                            transitionBuilder: (child, animation) {
                              return FadeTransition(
                                opacity: animation,
                                child: child,
                              );
                            },
                            child: Image.asset(
                              getCivicHeroPoseAsset(pose),
                              key: ValueKey(getCivicHeroPoseAsset(pose)),
                              width: mascotWidth,
                              height: height,
                              fit: BoxFit.contain,
                              alignment: Alignment.bottomCenter,
                              filterQuality: FilterQuality.medium,
                              errorBuilder: (context, error, stackTrace) =>
                                  Center(
                                    child: Icon(
                                      Icons.eco_rounded,
                                      size: 72,
                                      color: Theme.of(context).primaryColor,
                                    ),
                                  ),
                            ),
                          ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
