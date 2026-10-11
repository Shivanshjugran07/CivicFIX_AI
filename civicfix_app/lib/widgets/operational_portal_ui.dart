import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
export 'gis_command_center_map_screen.dart';

// ============================================================================
// CIVICFIX AI — OPERATIONAL COMMAND CENTER COLOR PALETTE
// ============================================================================
// APPROVED OPERATIONAL COMMAND CENTER COLOR PALETTE (WARM NATURE-TECH)
// ============================================================================
const opCreamBg = Color(0xFFF7F5EF); // Warm cream base #F7F5EF
const opSurface = Color(0xFFFFFFFF); // Pure white content surface
const opSurfaceElevated = Color(0xFFF8FAF9); // Subtle elevated surface
const opBorder = Color(0xFFE2DFD2); // Subtle neutral border #E2DFD2
const opForestGreen = Color(0xFF064E3B); // Deep forest green #064E3B
const opBrandGreen = Color(0xFF07865A); // Brand emerald #07865A
const opFlagGreen = Color(0xFF138808); // Authentic Indian flag green #138808
const opFlagSaffron = Color(0xFFFF9933); // Indian flag saffron #FF9933
const opMutedGold = Color(0xFFC9A34E); // Muted gold #C9A34E
const opDarkText = Color(0xFF0F172A); // High-contrast primary text
const opSlateText = Color(0xFF5F6662); // Secondary text
const opActiveBlue = Color(0xFF2563EB); // Field active blue
const opHighRed = Color(0xFFDC2626); // High severity red
const opMedAmber = Color(0xFFD97706); // Medium severity amber

// Existing / Backwards-compatible constants for legacy components and splash
const operationalNavy = Color(0xFF071A24); // Deep midnight navy background
const operationalSurface = Color(0xFF102A33); // Primary operational surface
const operationalSurfaceElevated = Color(0xFF173640); // Secondary / elevated surface
const operationalCyan = Color(0xFF2A9DCC); // Operational Cyan / Teal accent
const brightCyan = Color(0xFF5DD9FF); // Bright Cyan telemetry / highlight
const operationalGold = Color(0xFFE6B84A); // Tactical Gold highlight
const warmSun = Color(0xFFF4D58D); // Warm Sun dawn illumination
const operationalText = Color(0xFFF5F7F6); // High contrast primary text
const operationalTextSecondary = Color(0xFFB8C8CB); // Crisp secondary telemetry text

// Semantic accents (used minimally where semantically required)
const operationalSemanticGreen = Color(0xFF10B981); // Resolved / Active Production
const operationalSemanticRed = Color(0xFFEF4444); // Critical / High Severity
const operationalSemanticAmber = Color(0xFFF59E0B); // Attention / Gated Retraining

// Backwards-compatible aliases for existing references
const operationalTeal = operationalNavy;
const operationalGreen = operationalSemanticGreen;

/// Checks if running under Flutter widget testing
bool isRunningUnderWidgetTest() {
  return WidgetsBinding.instance.runtimeType
      .toString()
      .contains('TestWidgetsFlutterBinding');
}

// ============================================================================
// 1. CINEMATIC OPERATIONAL BACKGROUND WITH AMBIENT SUNLIGHT CYCLE
// ============================================================================
/// Living digital map / urban terrain environment with an infinite
/// 30-second ambient sunlight cycle (low -> brighter -> bright -> brightest -> dim -> low).
class OperationalBackground extends StatefulWidget {
  const OperationalBackground({
    super.key,
    this.children = const [],
    this.splash = false,
    this.sunlightOnly = false,
    this.lightTheme = false,
  });

  final List<Widget> children;
  final bool splash;
  final bool sunlightOnly;
  final bool lightTheme;

  @override
  State<OperationalBackground> createState() => _OperationalBackgroundState();
}

class _OperationalBackgroundState extends State<OperationalBackground>
    with SingleTickerProviderStateMixin {
  late final AnimationController _cycle;

  @override
  void initState() {
    super.initState();
    _cycle = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 30),
    );
  }

  @override
  void dispose() {
    _cycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.lightTheme) {
      return RepaintBoundary(
        child: Stack(
          fit: StackFit.expand,
          children: [
            const ColoredBox(color: opCreamBg),
            Positioned(
              top: -80,
              right: -80,
              width: 320,
              height: 320,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      opMutedGold.withValues(alpha: 0.10),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
            ...widget.children,
          ],
        ),
      );
    }

    final reduceMotion =
        MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    final underTest = isRunningUnderWidgetTest();

    if (!reduceMotion && !underTest && !_cycle.isAnimating) {
      _cycle.repeat();
    } else if ((reduceMotion || underTest) && _cycle.isAnimating) {
      _cycle.stop();
    }

    return RepaintBoundary(
      child: Stack(
        fit: StackFit.expand,
        children: [
          // 1. Midnight navy foundation
          const ColoredBox(color: operationalNavy),

          // 2. High-resolution cinematic mountain + city + highway background asset with subtle motion
          AnimatedBuilder(
            animation: _cycle,
            builder: (context, _) {
              final phase = reduceMotion || underTest ? 0.0 : _cycle.value;
              final cameraBreath = reduceMotion || underTest
                  ? 1.0
                  : 1.0 + 0.015 * math.sin(phase * math.pi * 2);
              final sunIntensity = reduceMotion || underTest
                  ? 0.16
                  : 0.12 + 0.08 * math.sin(phase * math.pi * 2);

              return Stack(
                fit: StackFit.expand,
                children: [
                  // Cinematic high-resolution landscape asset matching the reference composition
                  Transform.scale(
                    scale: cameraBreath,
                    alignment: const Alignment(0.35, -0.2),
                    child: Image.asset(
                      'assets/images/login_bg.png',
                      fit: BoxFit.cover,
                      alignment: Alignment.center,
                      errorBuilder: (context, error, stackTrace) =>
                          const SizedBox.expand(),
                    ),
                  ),

                  // Atmospheric golden sunset flare illumination on the RIGHT
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: RadialGradient(
                          center: const Alignment(0.88, -0.62),
                          radius: 0.95,
                          colors: [
                            operationalGold.withValues(alpha: sunIntensity),
                            warmSun.withValues(alpha: sunIntensity * 0.5),
                            Colors.transparent,
                          ],
                          stops: const [0.0, 0.35, 1.0],
                        ),
                      ),
                    ),
                  ),

                  // Subtle operational telemetry route illumination shimmer
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: RadialGradient(
                          center: const Alignment(-0.25, 0.45),
                          radius: 0.70,
                          colors: [
                            brightCyan.withValues(
                              alpha: reduceMotion || underTest
                                  ? 0.05
                                  : 0.04 + 0.04 * math.cos(phase * math.pi * 2),
                            ),
                            Colors.transparent,
                          ],
                        ),
                      ),
                    ),
                  ),

                  // Subtle telemetry pulse radar rings on anchor coordinates
                  if (!reduceMotion && !underTest)
                    CustomPaint(
                      painter: _TelemetryPulsePainter(phase: phase),
                      isComplex: false,
                    ),

                  // Atmospheric contrast vignette to ensure 100% legibility of UI cards
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            operationalNavy.withValues(alpha: 0.40),
                            operationalNavy.withValues(alpha: 0.08),
                            operationalNavy.withValues(alpha: 0.22),
                            operationalNavy.withValues(alpha: 0.65),
                          ],
                          stops: const [0.0, 0.22, 0.62, 1.0],
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),

          // 3. Foreground content / screens
          ...widget.children,
        ],
      ),
    );
  }
}

/// Subtle expanding telemetry radar pulses anchored over geographic location pins.
class _TelemetryPulsePainter extends CustomPainter {
  const _TelemetryPulsePainter({required this.phase});
  final double phase;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    // Geographic location coordinates aligned with operational_login_bg.jpg pins
    final pins = [
      Offset(w * 0.13, h * 0.68), // foreground left
      Offset(w * 0.86, h * 0.65), // foreground right
      Offset(w * 0.82, h * 0.48), // midground right
      Offset(w * 0.50, h * 0.38), // midground center
    ];

    for (int i = 0; i < pins.length; i++) {
      final pin = pins[i];
      final localPhase = (phase + i * 0.25) % 1.0;
      final radius = 8.0 + localPhase * 22.0;
      final alpha = (1.0 - localPhase) * 0.40;

      final paint = Paint()
        ..color = (i.isEven ? brightCyan : operationalGold)
            .withValues(alpha: alpha)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2;

      canvas.drawCircle(pin, radius, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _TelemetryPulsePainter oldDelegate) =>
      oldDelegate.phase != phase;
}

// ============================================================================
// 2. OPERATIONAL CARD (PREMIUM GLASSMORPHIC COMMAND SURFACE)
// ============================================================================
class OperationalCard extends StatelessWidget {
  const OperationalCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(22),
    this.borderColor,
    this.backgroundColor,
    this.highlight = false,
    this.glassmorphic = false,
    this.lightTheme = false,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? borderColor;
  final Color? backgroundColor;
  final bool highlight;
  final bool glassmorphic;
  final bool lightTheme;

  @override
  Widget build(BuildContext context) {
    Color cardColor;
    if (backgroundColor != null) {
      cardColor = backgroundColor!;
    } else if (lightTheme) {
      cardColor = opSurface;
    } else if (glassmorphic) {
      cardColor = const Color(0xDE0B2631);
    } else {
      cardColor = operationalSurface.withValues(alpha: 0.94);
    }

    final effectiveBorderColor = borderColor ??
        (lightTheme
            ? (highlight ? opForestGreen : opBorder)
            : (highlight
                ? operationalGold.withValues(alpha: 0.55)
                : operationalCyan.withValues(alpha: 0.24)));

    final cardContent = Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: effectiveBorderColor,
          width: highlight ? 1.4 : 1.0,
        ),
        boxShadow: lightTheme
            ? [
                const BoxShadow(
                  color: Color(0x0C000000),
                  blurRadius: 12,
                  offset: Offset(0, 4),
                ),
                if (highlight)
                  BoxShadow(
                    color: opForestGreen.withValues(alpha: 0.12),
                    blurRadius: 16,
                  ),
              ]
            : [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.45),
                  blurRadius: 28,
                  offset: const Offset(0, 12),
                ),
                if (highlight) ...[
                  BoxShadow(
                    color: operationalCyan.withValues(alpha: 0.16),
                    blurRadius: 20,
                    spreadRadius: -2,
                  ),
                  BoxShadow(
                    color: operationalGold.withValues(alpha: 0.12),
                    blurRadius: 16,
                  ),
                ],
              ],
      ),
      child: child,
    );

    if (glassmorphic) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 16, sigmaY: 16),
          child: cardContent,
        ),
      );
    }
    return cardContent;
  }
}

// ============================================================================
// 3. AUTHORIZED OFFICER ACCESS BUTTON (CITIZEN LOGIN INTEGRATION)
// ============================================================================
class OfficerAccessButton extends StatefulWidget {
  const OfficerAccessButton({super.key, required this.onPressed});
  final VoidCallback? onPressed;

  @override
  State<OfficerAccessButton> createState() => _OfficerAccessButtonState();
}

class _OfficerAccessButtonState extends State<OfficerAccessButton> {
  bool _pressed = false;

  void _activate() {
    final callback = widget.onPressed;
    if (callback == null) return;
    try {
      HapticFeedback.mediumImpact();
    } catch (_) {}
    try {
      SystemSound.play(SystemSoundType.click);
    } catch (_) {}
    callback();
  }

  @override
  Widget build(BuildContext context) => AnimatedScale(
    scale: _pressed ? 0.975 : 1.0,
    duration: const Duration(milliseconds: 100),
    child: Material(
      color: operationalSurfaceElevated.withValues(alpha: 0.94),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: widget.onPressed == null ? null : _activate,
        onHighlightChanged: (value) => setState(() => _pressed = value),
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: operationalGold.withValues(alpha: 0.36),
              width: 1.1,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.28),
                blurRadius: 16,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: operationalSurface,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: operationalCyan.withValues(alpha: 0.40),
                  ),
                ),
                child: const Icon(
                  Icons.shield_outlined,
                  size: 19,
                  color: operationalGold,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Authorized Officer',
                      style: TextStyle(
                        color: operationalTextSecondary,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.4,
                      ),
                    ),
                    const SizedBox(height: 2),
                    const Text(
                      'CivicFix AI Operational Portal',
                      style: TextStyle(
                        color: operationalText,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              const Icon(
                Icons.arrow_forward_rounded,
                size: 18,
                color: operationalGold,
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

// ============================================================================
// 4. CINEMATIC OFFICER ACCESS SPLASH SEQUENCE (2.5–3.2s)
// ============================================================================
/// Multi-step cinematic transition sequence:
/// Step 1: Dark digital map environment
/// Step 2: Warm sun rising on horizon
/// Step 3: Warm light spreads across terrain
/// Step 4: Road/network lines begin activating
/// Step 5: Location nodes illuminate
/// Step 6: Data layers & telemetry scanlines appear
/// Step 7: CivicFix AI branding appears
/// Step 8: Transition into: CIVICFIX AI OPERATIONAL COMMAND CENTER
// ============================================================================
// 4. APPROVED CIVICFIX AI OPERATIONAL PORTAL OPENING ANIMATION (PORTAL SPLASH)
// ============================================================================
/// Flow:
/// Citizen Login -> Tap Authorized Officer -> Portal Activation Animation
/// -> Official CivicFix Logo Reveal -> CivicFix AI Branding Reveal
/// -> Secure Municipal Access transition -> Existing Officer Login Screen
class OperationalPortalOpeningSplash extends StatefulWidget {
  const OperationalPortalOpeningSplash({
    super.key,
    required this.onComplete,
    this.forceReplay = false,
  });

  final ValueChanged<BuildContext> onComplete;
  final bool forceReplay;

  /// Splash presentation counter tracking how many times the splash opened.
  static int presentationCount = 0;

  /// Maintained for legacy compatibility.
  static bool hasShownInSession = false;

  /// Resets session presentation tracking.
  static void resetSession() {
    hasShownInSession = false;
    presentationCount = 0;
  }

  @override
  State<OperationalPortalOpeningSplash> createState() =>
      _OperationalPortalOpeningSplashState();
}

/// Backwards-compatible alias for existing code
typedef OperationalSplash = OperationalPortalOpeningSplash;

class _OperationalPortalOpeningSplashState
    extends State<OperationalPortalOpeningSplash>
    with SingleTickerProviderStateMixin {
  late final AnimationController _animController;
  Timer? _completeTimer;
  bool _completed = false;

  @override
  void initState() {
    super.initState();
    OperationalPortalOpeningSplash.hasShownInSession = true;
    OperationalPortalOpeningSplash.presentationCount++;

    final underTest = isRunningUnderWidgetTest();
    final duration = underTest
        ? const Duration(milliseconds: 300)
        : const Duration(milliseconds: 2500);

    _animController = AnimationController(
      vsync: this,
      duration: duration,
    );

    _animController.forward();
    _completeTimer = Timer(
      duration + const Duration(milliseconds: 50),
      _triggerComplete,
    );
  }

  void _triggerComplete() {
    if (!mounted || _completed) return;
    _completed = true;
    _completeTimer?.cancel();
    widget.onComplete(context);
  }

  void _skipImmediately() {
    if (_completed) return;
    _completed = true;
    _completeTimer?.cancel();
    _animController.stop();
    if (mounted) widget.onComplete(context);
  }

  @override
  void dispose() {
    _completeTimer?.cancel();
    _animController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: operationalNavy,
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _skipImmediately,
        child: Stack(
          fit: StackFit.expand,
          children: [
            // 1. Midnight Navy Foundation
            const ColoredBox(color: operationalNavy),

            // 2. High-res Atmospheric Urban Landscape Foundation
            Positioned.fill(
              child: Opacity(
                opacity: 0.18,
                child: Image.asset(
                  'assets/images/login_bg.png',
                  fit: BoxFit.cover,
                  errorBuilder: (context, error, stackTrace) =>
                      const SizedBox.expand(),
                ),
              ),
            ),

            // 3. Digital Vignette & Atmospheric Glow
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: Alignment.center,
                    radius: 1.15,
                    colors: [
                      operationalNavy.withValues(alpha: 0.25),
                      operationalNavy.withValues(alpha: 0.88),
                    ],
                  ),
                ),
              ),
            ),

            // 4. Central Portal Activation Stage
            SafeArea(
              child: Center(
                child: AnimatedBuilder(
                  animation: _animController,
                  builder: (context, _) {
                    final v = _animController.value;

                    // 4-Phase Telemetry Sequence
                    String telemetryStatus;
                    if (v < 0.28) {
                      telemetryStatus = 'PORTAL ACTIVATION INITIALIZED…';
                    } else if (v < 0.55) {
                      telemetryStatus = 'CONNECTING ENCRYPTED TELEMETRY…';
                    } else if (v < 0.82) {
                      telemetryStatus = 'VERIFYING SECURE MUNICIPAL ACCESS…';
                    } else {
                      telemetryStatus = 'SECURE MUNICIPAL ACCESS GRANTED';
                    }

                    // Logo Reveal Animation (Phase 2)
                    final logoScale = 0.80 +
                        0.20 *
                            Curves.easeOutBack.transform(
                              (v / 0.70).clamp(0.0, 1.0),
                            );
                    final logoOpacity = Curves.easeOut.transform(
                      (v / 0.40).clamp(0.0, 1.0),
                    );

                    // Branding Reveal Animation (Phase 3)
                    final brandOpacity = Curves.easeOutCubic.transform(
                      ((v - 0.28) / 0.50).clamp(0.0, 1.0),
                    );

                    // Telemetry Readout & Progress (Phase 4)
                    final telemetryOpacity = Curves.easeOut.transform(
                      ((v - 0.45) / 0.40).clamp(0.0, 1.0),
                    );

                    return Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 28),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          // 1. Official CivicFix Circular Emblem Reveal with Halo
                          Transform.scale(
                            scale: logoScale,
                            child: Opacity(
                              opacity: logoOpacity,
                              child: Container(
                                width: 96,
                                height: 96,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  boxShadow: [
                                    BoxShadow(
                                      color: operationalGold.withValues(
                                        alpha: 0.35 * v,
                                      ),
                                      blurRadius: 28,
                                      spreadRadius: 2,
                                    ),
                                    BoxShadow(
                                      color: brightCyan.withValues(
                                        alpha: 0.25 * v,
                                      ),
                                      blurRadius: 36,
                                    ),
                                  ],
                                ),
                                child: Image.asset(
                                  'assets/images/operational_portal_logo.png',
                                  fit: BoxFit.contain,
                                  errorBuilder: (context, error, stackTrace) =>
                                      Image.asset(
                                    'assets/images/logo.png',
                                    fit: BoxFit.contain,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 24),

                          // 2. CivicFix AI Branding Reveal
                          Opacity(
                            opacity: brandOpacity,
                            child: Column(
                              children: [
                                Text.rich(
                                  const TextSpan(
                                    children: [
                                      TextSpan(
                                        text: 'CivicFix ',
                                        style: TextStyle(
                                          color: operationalText,
                                          fontSize: 26,
                                          fontWeight: FontWeight.w900,
                                          letterSpacing: 2.0,
                                        ),
                                      ),
                                      TextSpan(
                                        text: 'AI',
                                        style: TextStyle(
                                          color: Color(0xFF18B86A),
                                          fontSize: 26,
                                          fontWeight: FontWeight.w900,
                                          letterSpacing: 2.0,
                                        ),
                                      ),
                                    ],
                                  ),
                                  textAlign: TextAlign.center,
                                ),
                                const SizedBox(height: 6),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Container(
                                      width: 24,
                                      height: 1.2,
                                      color: operationalGold,
                                    ),
                                    const SizedBox(width: 8),
                                    const Text(
                                      'OPERATIONAL PORTAL',
                                      style: TextStyle(
                                        color: operationalGold,
                                        fontSize: 12,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: 3.0,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Container(
                                      width: 24,
                                      height: 1.2,
                                      color: operationalGold,
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: operationalSurfaceElevated,
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color: operationalGold.withValues(
                                        alpha: 0.30,
                                      ),
                                      width: 0.8,
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Container(
                                        width: 6,
                                        height: 6,
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: v > 0.82
                                              ? operationalSemanticGreen
                                              : operationalGold,
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      const Text(
                                        'SECURE MUNICIPAL ACCESS',
                                        style: TextStyle(
                                          color: operationalTextSecondary,
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w700,
                                          letterSpacing: 1.0,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 32),

                          // 3. Telemetry Readout & Progress Meter (Phase 4)
                          Opacity(
                            opacity: telemetryOpacity,
                            child: Column(
                              children: [
                                Text(
                                  telemetryStatus,
                                  style: const TextStyle(
                                    color: operationalTextSecondary,
                                    fontSize: 11,
                                    fontFamily: 'monospace',
                                    letterSpacing: 1.4,
                                    fontWeight: FontWeight.w600,
                                  ),
                                  textAlign: TextAlign.center,
                                ),
                                const SizedBox(height: 12),
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(4),
                                  child: SizedBox(
                                    width: 220,
                                    height: 3.5,
                                    child: LinearProgressIndicator(
                                      value: v,
                                      color: operationalGold,
                                      backgroundColor:
                                          operationalSurfaceElevated
                                              .withValues(alpha: 0.70),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ============================================================================
// 4B. CANONICAL CIVIC CATEGORY & MARKER BADGE SPECIFICATION
// ============================================================================
class CivicCategoryInfo {
  final String key;
  final String name;
  final String emoji;
  final IconData icon;

  const CivicCategoryInfo({
    required this.key,
    required this.name,
    required this.emoji,
    required this.icon,
  });

  static const List<CivicCategoryInfo> all = [
    CivicCategoryInfo(
      key: 'pothole',
      name: 'Pothole / Road Damage',
      emoji: '🕳️',
      icon: Icons.construction_rounded,
    ),
    CivicCategoryInfo(
      key: 'road_crack',
      name: 'Road Crack',
      emoji: '🛣️',
      icon: Icons.route_rounded,
    ),
    CivicCategoryInfo(
      key: 'garbage',
      name: 'Garbage / Waste',
      emoji: '🗑️',
      icon: Icons.delete_sweep_rounded,
    ),
    CivicCategoryInfo(
      key: 'street_light',
      name: 'Street Light',
      emoji: '💡',
      icon: Icons.lightbulb_rounded,
    ),
    CivicCategoryInfo(
      key: 'water_leakage',
      name: 'Water Leakage',
      emoji: '💧',
      icon: Icons.water_drop_rounded,
    ),
    CivicCategoryInfo(
      key: 'waterlogging',
      name: 'Waterlogging',
      emoji: '🌊',
      icon: Icons.waves_rounded,
    ),
    CivicCategoryInfo(
      key: 'traffic_light',
      name: 'Traffic Light',
      emoji: '🚦',
      icon: Icons.traffic_rounded,
    ),
    CivicCategoryInfo(
      key: 'other',
      name: 'Other Civic Issue',
      emoji: '⚠️',
      icon: Icons.report_problem_rounded,
    ),
  ];

  static CivicCategoryInfo forCategory(String? category) {
    if (category == null || category.trim().isEmpty) {
      return all.last;
    }
    final lower = category.toLowerCase().trim();
    if (lower.contains('pothole') || lower.contains('road damage')) {
      return all[0];
    } else if (lower.contains('crack')) {
      return all[1];
    } else if (lower.contains('garbage') || lower.contains('waste')) {
      return all[2];
    } else if (lower.contains('light') || lower.contains('street light')) {
      return all[3];
    } else if (lower.contains('leak') || lower.contains('water leakage')) {
      return all[4];
    } else if (lower.contains('waterlog') || lower.contains('drainage') || lower.contains('flood')) {
      return all[5];
    } else if (lower.contains('traffic') || lower.contains('signal')) {
      return all[6];
    }
    return all[7];
  }

  static Color priorityColor(String? priority, {String? severity}) {
    final p = (priority ?? severity ?? '').toString().toLowerCase().trim();
    if (p == 'high') return opHighRed;
    if (p == 'medium' || p == 'med') return opMedAmber;
    if (p == 'low') return opBrandGreen;
    return const Color(0xFF94A3B8);
  }
}

class OperationalCategoryMarkerBadge extends StatelessWidget {
  final Map<String, dynamic> complaint;
  final bool isSelected;
  final VoidCallback? onTap;
  final double size;

  const OperationalCategoryMarkerBadge({
    super.key,
    required this.complaint,
    this.isSelected = false,
    this.onTap,
    this.size = 38.0,
  });

  @override
  Widget build(BuildContext context) {
    final categoryStr = complaint['category']?.toString();
    final priorityStr = complaint['priority']?.toString();
    final severityStr = complaint['severity']?.toString();
    final info = CivicCategoryInfo.forCategory(categoryStr);
    final ringColor = CivicCategoryInfo.priorityColor(priorityStr, severity: severityStr);

    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Center(
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          width: isSelected ? size + 8 : size,
          height: isSelected ? size + 8 : size,
          decoration: BoxDecoration(
            color: Colors.white,
            shape: BoxShape.circle,
            border: Border.all(
              color: ringColor,
              width: isSelected ? 3.5 : 2.5,
            ),
            boxShadow: [
              BoxShadow(
                color: isSelected
                    ? ringColor.withValues(alpha: 0.45)
                    : Colors.black.withValues(alpha: 0.22),
                blurRadius: isSelected ? 10 : 5,
                offset: const Offset(0, 2),
                spreadRadius: isSelected ? 2 : 0,
              ),
            ],
          ),
          child: Center(
            child: Text(
              info.emoji,
              style: TextStyle(
                fontSize: isSelected ? (size * 0.48) : (size * 0.44),
                height: 1.0,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ============================================================================
// 5. INTERACTIVE OPERATIONAL MAP (REQUIREMENTS 9, 10, 11, 13, 14)
// ============================================================================
/// Renders the real-time digital municipal operations map with:
/// - Smooth camera zoom, pan, and node focus transitions
/// - Real complaint coordinate projections (never fake coordinates)
/// - Glowing pulsed nodes matching active filters
/// - Selected node reticle & radar pulse
/// - Touch pan & pinch gestures
class InteractiveOperationalMap extends StatefulWidget {
  const InteractiveOperationalMap({
    super.key,
    required this.complaints,
    required this.activeFilter,
    required this.onComplaintSelected,
    this.selectedComplaintId,
    this.height = 330,
    this.lightTheme = false,
    this.onOpenFullScreenMap,
  });

  final List<Map<String, dynamic>> complaints;
  final String activeFilter;
  final ValueChanged<Map<String, dynamic>> onComplaintSelected;
  final String? selectedComplaintId;
  final double height;
  final bool lightTheme;
  final VoidCallback? onOpenFullScreenMap;

  @override
  State<InteractiveOperationalMap> createState() =>
      InteractiveOperationalMapState();
}

class InteractiveOperationalMapState extends State<InteractiveOperationalMap>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulseController = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 2),
  );

  // Camera Transformation
  double _zoom = 1.0;
  Offset _panOffset = Offset.zero;

  @override
  void initState() {
    super.initState();
    final underTest = isRunningUnderWidgetTest();
    if (!underTest) {
      _pulseController.repeat();
    } else {
      _pulseController.value = 0.5;
    }
  }

  @override
  void dispose() {
    _pulseController.dispose();
    super.dispose();
  }

  /// Centers the map camera smoothly on all active nodes or selected node
  void resetCamera() {
    setState(() {
      _zoom = 1.0;
      _panOffset = Offset.zero;
    });
  }

  void zoomIn() {
    setState(() {
      _zoom = (_zoom * 1.35).clamp(0.8, 3.5);
    });
    HapticFeedback.selectionClick();
  }

  void zoomOut() {
    setState(() {
      _zoom = (_zoom / 1.35).clamp(0.8, 3.5);
    });
    HapticFeedback.selectionClick();
  }

  /// Focus camera on a specific coordinate
  void focusOnCoordinate(double normX, double normY) {
    setState(() {
      _zoom = 1.8;
      // Center the normalized point in viewport
      _panOffset = Offset(
        (0.5 - normX) * 200,
        (0.5 - normY) * 160,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    // Filter complaints matching current filter
    final activeComplaints = widget.complaints.where((c) {
      return _matchesFilter(c, widget.activeFilter);
    }).toList();

    // Collect valid coordinates (real data only)
    final validCoords = <_ComplaintMapPoint>[];
    for (final c in widget.complaints) {
      final lat = (c['latitude'] as num?)?.toDouble();
      final lng = (c['longitude'] as num?)?.toDouble();
      if (lat != null && lng != null) {
        validCoords.add(_ComplaintMapPoint(
          complaint: c,
          lat: lat,
          lng: lng,
          isActiveInFilter: _matchesFilter(c, widget.activeFilter),
          isSelected: c['id'] == widget.selectedComplaintId,
        ));
      }
    }

    final mapBg = widget.lightTheme ? opSurface : operationalNavy;
    final mapBorder = widget.lightTheme
        ? Border.all(color: opBorder, width: 1.0)
        : Border.all(color: operationalCyan.withValues(alpha: 0.35), width: 1.2);
    final mapShadow = widget.lightTheme
        ? const [
            BoxShadow(
              color: Color(0x0C000000),
              blurRadius: 14,
              offset: Offset(0, 4),
            )
          ]
        : [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.35),
              blurRadius: 20,
              offset: const Offset(0, 8),
            )
          ];

    return Container(
      height: widget.height,
      width: double.infinity,
      decoration: BoxDecoration(
        color: mapBg,
        borderRadius: BorderRadius.circular(18),
        border: mapBorder,
        boxShadow: mapShadow,
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          // 1. Interactive Gestures Layer
          GestureDetector(
            onScaleUpdate: (details) {
              setState(() {
                _panOffset += details.focalPointDelta;
                if (details.scale != 1.0) {
                  _zoom = (_zoom * details.scale).clamp(0.8, 3.5);
                }
              });
            },
            onTapUp: (details) {
              final RenderBox? box = context.findRenderObject() as RenderBox?;
              if (box == null) return;
              final localPos = details.localPosition;
              final w = box.size.width;
              final h = widget.height;
              final unscaledX =
                  (localPos.dx - (w / 2 + _panOffset.dx)) / _zoom + w / 2;
              final unscaledY =
                  (localPos.dy - (h / 2 + _panOffset.dy)) / _zoom + h / 2;
              final worldTap = Offset(unscaledX, unscaledY);

              _ComplaintMapPoint? closest;
              double closestDist = 28.0;

              if (validCoords.isNotEmpty) {
                double minLat = validCoords.first.lat;
                double maxLat = validCoords.first.lat;
                double minLng = validCoords.first.lng;
                double maxLng = validCoords.first.lng;
                for (final p in validCoords) {
                  if (p.lat < minLat) minLat = p.lat;
                  if (p.lat > maxLat) maxLat = p.lat;
                  if (p.lng < minLng) minLng = p.lng;
                  if (p.lng > maxLng) maxLng = p.lng;
                }
                final dLat = (maxLat - minLat).abs();
                final dLng = (maxLng - minLng).abs();
                for (final pt in validCoords) {
                  double normX =
                      dLng > 0.0001 ? (pt.lng - minLng) / dLng : 0.5;
                  double normY =
                      dLat > 0.0001 ? 1.0 - ((pt.lat - minLat) / dLat) : 0.5;
                  final px = (w * 0.15) + normX * (w * 0.70);
                  final py = (h * 0.18) + normY * (h * 0.64);
                  final dist = (worldTap - Offset(px, py)).distance;
                  if (dist < closestDist) {
                    closestDist = dist;
                    closest = pt;
                  }
                }
              }
              if (closest != null) {
                HapticFeedback.selectionClick();
                widget.onComplaintSelected(closest.complaint);
              }
            },
            child: AnimatedBuilder(
              animation: _pulseController,
              builder: (context, _) {
                return CustomPaint(
                  size: Size(double.infinity, widget.height),
                  painter: _MapCanvasPainter(
                    points: validCoords,
                    pulseValue: _pulseController.value,
                    zoom: _zoom,
                    panOffset: _panOffset,
                    onNodeTapped: (complaint) {
                      HapticFeedback.selectionClick();
                      widget.onComplaintSelected(complaint);
                    },
                    lightTheme: widget.lightTheme,
                  ),
                );
              },
            ),
          ),

          // 2. HUD Overlay Top Bar: Filter & Operational Mode & Full Map Button
          Positioned(
            top: 10,
            left: 12,
            right: 12,
            child: LayoutBuilder(
              builder: (context, constraints) {
                return FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minWidth: constraints.maxWidth,
                      maxWidth: math.max(constraints.maxWidth, 340.0),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Container(
                            padding:
                                const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                            decoration: BoxDecoration(
                              color: widget.lightTheme
                                  ? Colors.white
                                  : operationalSurface.withValues(alpha: 0.92),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: widget.lightTheme
                                    ? opBorder
                                    : operationalCyan.withValues(alpha: 0.40),
                              ),
                              boxShadow: widget.lightTheme
                                  ? const [
                                      BoxShadow(
                                        color: Color(0x0A000000),
                                        blurRadius: 6,
                                        offset: Offset(0, 2),
                                      )
                                    ]
                                  : null,
                            ),
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: Row(
                                children: [
                                  Container(
                                    width: 7,
                                    height: 7,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: widget.lightTheme ? opFlagGreen : brightCyan,
                                    ),
                                  ),
                                  const SizedBox(width: 7),
                                  Text(
                                    'GIS INCIDENT MAP • ${widget.activeFilter.toUpperCase().replaceAll('_', ' ')}',
                                    style: TextStyle(
                                      color: widget.lightTheme
                                          ? opForestGreen
                                          : operationalText,
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: 0.6,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          padding:
                              const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                          decoration: BoxDecoration(
                            color: widget.lightTheme
                                ? Colors.white
                                : operationalSurface.withValues(alpha: 0.92),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: widget.lightTheme
                                  ? opBorder
                                  : operationalGold.withValues(alpha: 0.40),
                            ),
                            boxShadow: widget.lightTheme
                                ? const [
                                    BoxShadow(
                                      color: Color(0x0A000000),
                                      blurRadius: 6,
                                      offset: Offset(0, 2),
                                    )
                                  ]
                                : null,
                          ),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              '${activeComplaints.length} INCIDENTS',
                              style: TextStyle(
                                color: widget.lightTheme
                                    ? opForestGreen
                                    : operationalGold,
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                                fontFamily: 'monospace',
                              ),
                            ),
                          ),
                        ),
                        if (widget.onOpenFullScreenMap != null) ...[
                          const SizedBox(width: 6),
                          InkWell(
                            onTap: widget.onOpenFullScreenMap,
                            borderRadius: BorderRadius.circular(10),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: widget.lightTheme ? opForestGreen : brightCyan,
                                borderRadius: BorderRadius.circular(10),
                                boxShadow: const [
                                  BoxShadow(
                                    color: Color(0x1F000000),
                                    blurRadius: 4,
                                    offset: Offset(0, 1.5),
                                  ),
                                ],
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.open_in_full_rounded,
                                    size: 12,
                                    color: widget.lightTheme
                                        ? Colors.white
                                        : operationalNavy,
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    'Full Map',
                                    style: TextStyle(
                                      color: widget.lightTheme
                                          ? Colors.white
                                          : operationalNavy,
                                      fontSize: 10,
                                      fontWeight: FontWeight.w900,
                                      letterSpacing: 0.2,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              },
            ),
          ),

          // 3. Camera HUD Controls (Zoom In, Zoom Out, Re-center, Full Map Expand)
          Positioned(
            bottom: 10,
            right: 12,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (widget.onOpenFullScreenMap != null) ...[
                  _buildMapButton(
                    icon: Icons.fullscreen_rounded,
                    onTap: widget.onOpenFullScreenMap!,
                    tooltip: 'Full-Screen Map View',
                  ),
                  const SizedBox(height: 6),
                ],
                _buildMapButton(
                  icon: Icons.add,
                  onTap: zoomIn,
                  tooltip: 'Zoom In',
                ),
                const SizedBox(height: 6),
                _buildMapButton(
                  icon: Icons.remove,
                  onTap: zoomOut,
                  tooltip: 'Zoom Out',
                ),
                const SizedBox(height: 6),
                _buildMapButton(
                  icon: Icons.center_focus_strong_rounded,
                  onTap: resetCamera,
                  tooltip: 'Reset Camera',
                ),
              ],
            ),
          ),

          // 4. Severity Legend (Bottom Left)
          Positioned(
            bottom: 10,
            left: 12,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: widget.lightTheme
                    ? Colors.white
                    : operationalSurface.withValues(alpha: 0.90),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: widget.lightTheme
                      ? opBorder
                      : operationalGold.withValues(alpha: 0.35),
                ),
                boxShadow: widget.lightTheme
                    ? const [
                        BoxShadow(
                          color: Color(0x0A000000),
                          blurRadius: 6,
                          offset: Offset(0, 2),
                        )
                      ]
                    : null,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 6,
                    height: 6,
                    decoration: const BoxDecoration(
                      color: opHighRed,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Text(
                    'High',
                    style: TextStyle(
                      color: widget.lightTheme
                          ? opSlateText
                          : operationalTextSecondary,
                      fontSize: 9.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Container(
                    width: 6,
                    height: 6,
                    decoration: const BoxDecoration(
                      color: opMedAmber,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Text(
                    'Med',
                    style: TextStyle(
                      color: widget.lightTheme
                          ? opSlateText
                          : operationalTextSecondary,
                      fontSize: 9.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Container(
                    width: 6,
                    height: 6,
                    decoration: const BoxDecoration(
                      color: opFlagGreen,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Text(
                    'Low',
                    style: TextStyle(
                      color: widget.lightTheme
                          ? opSlateText
                          : operationalTextSecondary,
                      fontSize: 9.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ),

          // 5. Coordinates Notice if Empty
          if (validCoords.isEmpty)
            Positioned(
              top: 50,
              left: 12,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: widget.lightTheme
                      ? Colors.white
                      : operationalSurface.withValues(alpha: 0.90),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: widget.lightTheme ? opBorder : operationalGold.withValues(alpha: 0.35),
                  ),
                ),
                child: Text(
                  'GPS NODES: PENDING SERVER GEO-LOCK',
                  style: TextStyle(
                    color: widget.lightTheme ? opMutedGold : operationalGold,
                    fontSize: 9.5,
                    fontFamily: 'monospace',
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildMapButton({
    required IconData icon,
    required VoidCallback onTap,
    required String tooltip,
  }) {
    return Material(
      color: widget.lightTheme
          ? Colors.white
          : operationalSurfaceElevated.withValues(alpha: 0.92),
      borderRadius: BorderRadius.circular(8),
      elevation: widget.lightTheme ? 2 : 0,
      shadowColor: const Color(0x1F000000),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: widget.lightTheme
                  ? opBorder
                  : operationalCyan.withValues(alpha: 0.30),
            ),
          ),
          child: Icon(
            icon,
            size: 18,
            color: widget.lightTheme ? opForestGreen : operationalText,
          ),
        ),
      ),
    );
  }

  bool _matchesFilter(Map<String, dynamic> c, String flt) {
    final status = (c['status'] ?? '').toString().toLowerCase();
    final prio = (c['priority'] ?? '').toString().toLowerCase();
    final sev = (c['severity'] ?? '').toString().toLowerCase();
    final aiStatus =
        (c['ai_validation_status'] ?? '').toString().toUpperCase();
    final isLabeled = c['is_labeled'] == true;
    final hrReq = c['human_review_required'] == true;

    switch (flt.toLowerCase().replaceAll(' ', '_')) {
      case 'pending':
      case 'pending_review':
        return status == 'submitted' || status == 'pending' || !isLabeled;
      case 'in_progress':
        return status == 'in progress';
      case 'resolved':
        return status == 'resolved';
      case 'high_priority':
        return prio == 'high';
      case 'high_severity':
        return sev == 'high';
      case 'human_review_required':
      case 'human_review':
        return hrReq || !isLabeled;
      case 'ai_validated':
      case 'ai_issues':
        return aiStatus == 'VALIDATED' || aiStatus == 'VALID';
      default:
        return true;
    }
  }
}

class _ComplaintMapPoint {
  _ComplaintMapPoint({
    required this.complaint,
    required this.lat,
    required this.lng,
    required this.isActiveInFilter,
    required this.isSelected,
  });

  final Map<String, dynamic> complaint;
  final double lat;
  final double lng;
  final bool isActiveInFilter;
  final bool isSelected;
}

/// Canvas painter projecting normalized GPS coordinates onto the terrain map
class _MapCanvasPainter extends CustomPainter {
  _MapCanvasPainter({
    required this.points,
    required this.pulseValue,
    required this.zoom,
    required this.panOffset,
    required this.onNodeTapped,
    this.lightTheme = false,
  });

  final List<_ComplaintMapPoint> points;
  final double pulseValue;
  final double zoom;
  final Offset panOffset;
  final ValueChanged<Map<String, dynamic>> onNodeTapped;
  final bool lightTheme;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    if (lightTheme) {
      canvas.drawRect(
        Rect.fromLTWH(0, 0, w, h),
        Paint()..color = const Color(0xFFF8FAF9),
      );
    }

    // Apply Camera Transform
    canvas.save();
    canvas.translate(w / 2 + panOffset.dx, h / 2 + panOffset.dy);
    canvas.scale(zoom);
    canvas.translate(-w / 2, -h / 2);

    // 1. Tactical Map Background Grid & Radar Sweep Arcs
    final gridPaint = Paint()
      ..color = lightTheme
          ? const Color(0xFFE2E8F0)
          : operationalCyan.withValues(alpha: 0.08)
      ..strokeWidth = 0.9;
    for (var x = 0.0; x < w; x += 40) {
      canvas.drawLine(Offset(x, 0), Offset(x, h), gridPaint);
    }
    for (var y = 0.0; y < h; y += 40) {
      canvas.drawLine(Offset(0, y), Offset(w, y), gridPaint);
    }

    // 2. Municipal Arterial Network
    final roadPaint = Paint()
      ..color = lightTheme
          ? const Color(0xFFCBD5E1)
          : operationalCyan.withValues(alpha: 0.22)
      ..strokeWidth = 2.0
      ..style = PaintingStyle.stroke;
    canvas.drawLine(Offset(0, h * 0.4), Offset(w, h * 0.45), roadPaint);
    canvas.drawLine(Offset(w * 0.3, 0), Offset(w * 0.35, h), roadPaint);
    canvas.drawLine(Offset(0, h * 0.8), Offset(w, h * 0.72), roadPaint);
    canvas.drawLine(Offset(w * 0.7, 0), Offset(w * 0.65, h), roadPaint);

    if (lightTheme) {
      // Sector circles
      final sectorPaint = Paint()
        ..color = const Color(0xFFE2E8F0)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2;
      canvas.drawCircle(Offset(w * 0.5, h * 0.46), h * 0.36, sectorPaint);
      canvas.drawCircle(Offset(w * 0.5, h * 0.46), h * 0.20, sectorPaint);

      // Central Municipal Depot Marker
      canvas.drawCircle(
        Offset(w * 0.5, h * 0.46),
        5.5,
        Paint()..color = opActiveBlue,
      );
      canvas.drawCircle(
        Offset(w * 0.5, h * 0.46),
        9.0,
        Paint()
          ..color = opActiveBlue.withValues(alpha: 0.25)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
    }

    // 3. Project Complaint Coordinates
    if (points.isNotEmpty) {
      double minLat = points.first.lat;
      double maxLat = points.first.lat;
      double minLng = points.first.lng;
      double maxLng = points.first.lng;

      for (final p in points) {
        if (p.lat < minLat) minLat = p.lat;
        if (p.lat > maxLat) maxLat = p.lat;
        if (p.lng < minLng) minLng = p.lng;
        if (p.lng > maxLng) maxLng = p.lng;
      }

      final dLat = (maxLat - minLat).abs();
      final dLng = (maxLng - minLng).abs();

      for (final pt in points) {
        // Project lat/lng into viewport bounds with safe padding
        double normX = dLng > 0.0001
            ? (pt.lng - minLng) / dLng
            : 0.5;
        double normY = dLat > 0.0001
            ? 1.0 - ((pt.lat - minLat) / dLat)
            : 0.5;

        final px = (w * 0.15) + normX * (w * 0.70);
        final py = (h * 0.18) + normY * (h * 0.64);
        final pos = Offset(px, py);

        // Determine node color according to priority / severity
        Color nodeColor = lightTheme ? opForestGreen : operationalCyan;
        final prio = (pt.complaint['priority'] ?? '').toString().toLowerCase();
        final sev = (pt.complaint['severity'] ?? '').toString().toLowerCase();
        if (prio == 'high' || sev == 'high') {
          nodeColor = opHighRed;
        } else if (prio == 'medium' || sev == 'medium') {
          nodeColor = opMedAmber;
        } else if (prio == 'low' || sev == 'low') {
          nodeColor = opFlagGreen;
        }

        final alphaMult = pt.isActiveInFilter ? 1.0 : 0.35;

        // Category emoji and priority border ring
        final categoryStr = pt.complaint['category']?.toString();
        final emoji = CivicCategoryInfo.forCategory(categoryStr).emoji;
        final double radius = pt.isSelected ? 13.5 : 11.0;

        // Base circular white badge with shadow
        canvas.drawCircle(
          pos,
          radius,
          Paint()..color = Colors.white,
        );
        // Priority ring border
        canvas.drawCircle(
          pos,
          radius,
          Paint()
            ..color = nodeColor.withValues(alpha: alphaMult)
            ..style = PaintingStyle.stroke
            ..strokeWidth = pt.isSelected ? 3.0 : 2.2,
        );
        // Category emoji text
        final textPainter = TextPainter(
          text: TextSpan(
            text: emoji,
            style: TextStyle(
              fontSize: pt.isSelected ? 12.0 : 10.0,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        textPainter.paint(
          canvas,
          Offset(pos.dx - textPainter.width / 2, pos.dy - textPainter.height / 2),
        );

        if (pt.isSelected) {
          // Pulsing focus ring
          canvas.drawCircle(
            pos,
            radius + 4.0 + pulseValue * 6.0,
            Paint()
              ..color = nodeColor.withValues(alpha: 0.45 * (1 - pulseValue))
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2.0,
          );
          // Callout ID Tag
          final idText = (pt.complaint['id'] ?? '').toString();
          final idPainter = TextPainter(
            text: TextSpan(
              text: idText,
              style: TextStyle(
                color: Colors.white,
                fontSize: 9.5,
                fontWeight: FontWeight.w800,
                backgroundColor: lightTheme
                    ? opForestGreen
                    : operationalSurfaceElevated,
                fontFamily: 'monospace',
              ),
            ),
            textDirection: TextDirection.ltr,
          )..layout();
          idPainter.paint(canvas, Offset(pos.dx + 10, pos.dy - 12));
        } else if (pt.isActiveInFilter) {
          // Active matching node subtle ambient ring
          canvas.drawCircle(
            pos,
            radius + 3.0 + pulseValue * 3.0,
            Paint()
              ..color = nodeColor.withValues(
                alpha: 0.25 * (1 - pulseValue) * alphaMult,
              )
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.0,
          );
        }
      }
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _MapCanvasPainter oldDelegate) =>
      oldDelegate.pulseValue != pulseValue ||
      oldDelegate.zoom != zoom ||
      oldDelegate.panOffset != panOffset ||
      oldDelegate.points != points ||
      oldDelegate.lightTheme != lightTheme;
}

// ============================================================================
// 6. OPERATIONAL METRIC MODULE (INTERACTIVE FLOATING STATISTIC)
// ============================================================================
class OperationalMetricModule extends StatefulWidget {
  const OperationalMetricModule({
    super.key,
    required this.title,
    required this.count,
    required this.color,
    required this.icon,
    required this.onTap,
    this.isSelected = false,
    this.lightTheme = false,
  });

  final String title;
  final int count;
  final Color color;
  final IconData icon;
  final VoidCallback onTap;
  final bool isSelected;
  final bool lightTheme;

  @override
  State<OperationalMetricModule> createState() =>
      _OperationalMetricModuleState();
}

class _OperationalMetricModuleState extends State<OperationalMetricModule> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: AnimatedScale(
        scale: _pressed ? 0.96 : 1.0,
        duration: const Duration(milliseconds: 90),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: () {
              HapticFeedback.selectionClick();
              widget.onTap();
            },
            onHighlightChanged: (val) => setState(() => _pressed = val),
            borderRadius: BorderRadius.circular(14),
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
              decoration: BoxDecoration(
                color: widget.lightTheme
                    ? (widget.isSelected ? const Color(0xFFF0FDF4) : opSurface)
                    : (widget.isSelected
                        ? operationalSurfaceElevated
                        : operationalSurface),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: widget.isSelected
                      ? widget.color
                      : (widget.lightTheme
                          ? opBorder
                          : operationalCyan.withValues(alpha: 0.20)),
                  width: widget.isSelected ? 1.6 : 1.0,
                ),
                boxShadow: widget.lightTheme
                    ? [
                        const BoxShadow(
                          color: Color(0x0A000000),
                          blurRadius: 10,
                          offset: Offset(0, 3),
                        ),
                        if (widget.isSelected)
                          BoxShadow(
                            color: widget.color.withValues(alpha: 0.16),
                            blurRadius: 8,
                            offset: const Offset(0, 2),
                          ),
                      ]
                    : [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.25),
                          blurRadius: 12,
                          offset: const Offset(0, 5),
                        ),
                        if (widget.isSelected)
                          BoxShadow(
                            color: widget.color.withValues(alpha: 0.22),
                            blurRadius: 10,
                            offset: const Offset(0, 2),
                          ),
                      ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(widget.icon, size: 16, color: widget.color),
                      if (widget.isSelected) ...[
                        const SizedBox(width: 4),
                        Container(
                          width: 5,
                          height: 5,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: widget.color,
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 5),
                  Text(
                    '${widget.count}',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w900,
                      color: widget.lightTheme
                          ? (widget.isSelected ? widget.color : opDarkText)
                          : (widget.isSelected ? widget.color : operationalText),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    widget.title,
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      color: widget.lightTheme
                          ? (widget.isSelected ? widget.color : opSlateText)
                          : (widget.isSelected
                              ? operationalText
                              : operationalTextSecondary),
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ============================================================================
// 7. ML MODEL VISUAL IDENTITY MOTIFS (REQUIREMENTS 15, 17)
// ============================================================================
/// Custom visual motifs for the 4 ML models:
/// - YOLO: Defect detection reticle & bounding box
/// - Random Forest: Decision tree branches
/// - XGBoost: Boosted gradient cascade vectors
/// - Logistic Regression: Calibrated sigmoid curve
class ModelVisualMotif extends StatelessWidget {
  const ModelVisualMotif({
    super.key,
    required this.modelId,
    this.size = 36.0,
  });

  final String modelId;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: operationalSurfaceElevated,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: operationalCyan.withValues(alpha: 0.35),
        ),
      ),
      child: CustomPaint(
        painter: _ModelMotifPainter(modelId: modelId),
      ),
    );
  }
}

class _ModelMotifPainter extends CustomPainter {
  _ModelMotifPainter({required this.modelId});
  final String modelId;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    if (modelId.contains('yolo')) {
      // Bounding Box Reticle
      final reticlePaint = Paint()
        ..color = brightCyan
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4;
      final pad = w * 0.22;
      final rect = Rect.fromLTWH(pad, pad, w - pad * 2, h - pad * 2);
      canvas.drawRect(rect, reticlePaint);

      final cornerPaint = Paint()
        ..color = operationalGold
        ..style = PaintingStyle.fill;
      canvas.drawCircle(rect.topLeft, 1.8, cornerPaint);
      canvas.drawCircle(rect.bottomRight, 1.8, cornerPaint);
    } else if (modelId.contains('forest') || modelId.contains('random')) {
      // Decision Tree Branches
      final treePaint = Paint()
        ..color = operationalGold
        ..strokeWidth = 1.2
        ..style = PaintingStyle.stroke;
      final root = Offset(w * 0.5, h * 0.22);
      final left = Offset(w * 0.28, h * 0.54);
      final right = Offset(w * 0.72, h * 0.54);
      final lLeaf = Offset(w * 0.20, h * 0.80);
      final rLeaf = Offset(w * 0.80, h * 0.80);

      canvas.drawLine(root, left, treePaint);
      canvas.drawLine(root, right, treePaint);
      canvas.drawLine(left, lLeaf, treePaint);
      canvas.drawLine(right, rLeaf, treePaint);

      final nodePaint = Paint()..color = brightCyan;
      canvas.drawCircle(root, 2.0, nodePaint);
      canvas.drawCircle(left, 1.8, nodePaint);
      canvas.drawCircle(right, 1.8, nodePaint);
    } else if (modelId.contains('xgboost')) {
      // Boosted Vector Flow
      final boostPaint = Paint()
        ..color = brightCyan
        ..strokeWidth = 1.3
        ..style = PaintingStyle.stroke;
      final path = Path()
        ..moveTo(w * 0.2, h * 0.75)
        ..lineTo(w * 0.45, h * 0.55)
        ..lineTo(w * 0.60, h * 0.45)
        ..lineTo(w * 0.82, h * 0.25);
      canvas.drawPath(path, boostPaint);

      final arrowPaint = Paint()..color = operationalGold;
      canvas.drawCircle(Offset(w * 0.82, h * 0.25), 2.2, arrowPaint);
    } else {
      // Sigmoid Curve (Logistic Regression)
      final sigPaint = Paint()
        ..color = operationalGold
        ..strokeWidth = 1.4
        ..style = PaintingStyle.stroke;
      final path = Path()..moveTo(w * 0.2, h * 0.80);
      path.cubicTo(
        w * 0.4,
        h * 0.80,
        w * 0.6,
        h * 0.20,
        w * 0.82,
        h * 0.20,
      );
      canvas.drawPath(path, sigPaint);

      final ptPaint = Paint()..color = brightCyan;
      canvas.drawCircle(Offset(w * 0.51, h * 0.50), 2.0, ptPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _ModelMotifPainter oldDelegate) =>
      oldDelegate.modelId != modelId;
}

// ============================================================================
// 8. DATASET READINESS CIRCULAR DATA RING (REQUIREMENT 16)
// ============================================================================
class CircularReadinessRing extends StatelessWidget {
  const CircularReadinessRing({
    super.key,
    required this.current,
    required this.target,
    required this.color,
    this.size = 46.0,
  });

  final int current;
  final int target;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    final double pct = (current / target).clamp(0.0, 1.0);
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          CustomPaint(
            size: Size(size, size),
            painter: _ReadinessRingPainter(
              progress: pct,
              color: color,
            ),
          ),
          Text(
            '${(pct * 100).toInt()}%',
            style: TextStyle(
              color: color,
              fontSize: 10,
              fontWeight: FontWeight.w800,
              fontFamily: 'monospace',
            ),
          ),
        ],
      ),
    );
  }
}

class _ReadinessRingPainter extends CustomPainter {
  _ReadinessRingPainter({required this.progress, required this.color});
  final double progress;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2 - 3.5;

    // Track
    final trackPaint = Paint()
      ..color = operationalSurfaceElevated
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.5;
    canvas.drawCircle(center, radius, trackPaint);

    // Glowing Progress Arc
    final arcPaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 3.5;
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -math.pi / 2,
      math.pi * 2 * progress,
      false,
      arcPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _ReadinessRingPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.color != color;
}
