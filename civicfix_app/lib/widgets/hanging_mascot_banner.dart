import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'operational_portal_ui.dart' show isRunningUnderWidgetTest;

/// Asset paths for the 3D cartoon child mascot animations
const String kHangingMascotAsset = 'assets/images/hanging_mascot.png';
const String kPeekingMascotAsset = 'assets/images/peeking_mascot.png';

/// Identifies which mascot appearance phase to preview during testing
enum MascotSequencePhase {
  topHanging,
  bottomRightPeeking,
}

/// Playful 3D cartoon child mascot that engages users across multiple screen directions
/// with social-awareness boards:
///
/// SEQUENCE A (Top Hanging):
///   - 2-second initial screen open delay
///   - Enters from top-center, hanging upside down from a stylized green vine
///   - Displays "CLEAN CITY, PROUD CITY / Report Issues on CivicFix!" board
///   - Swings naturally like a pendulum for ~4.5 seconds
///   - Smoothly ascends upward off-screen
///
/// SEQUENCE B (Bottom-Right Peeking):
///   - Short rest of ~1.5 seconds
///   - Peeks smoothly into view from the bottom-right edge
///   - Displays "SPOT AN ISSUE? / REPORT IT ON CIVICFIX!" board
///   - Subtle gentle peeking sway for ~3.8 seconds
///   - Retracts smoothly toward the bottom-right corner off-screen
///
/// SEQUENCE C (Continuous Repeating Cycle):
///   - Short pause of ~2.3 seconds
///   - Cycle repeats seamlessly: Top -> Pause -> Bottom-Right -> Pause -> Repeat
///
/// Safety guarantees:
///   - Non-blocking (IgnorePointer)
///   - Keyboard-evasive (hides immediately when typing)
///   - Strict parametric mathematical safety against division-by-zero, NaN, and Infinity
///   - Responsive and accessible (respects disableAnimations)
class HangingMascotBanner extends StatefulWidget {
  const HangingMascotBanner({
    super.key,
    this.customTopPadding,
    this.isKeyboardVisible,
    this.autoAnimate,
    this.previewSettled = false,
    this.previewPhase,
  });

  /// Optional override for top offset below the status bar.
  final double? customTopPadding;

  /// Explicit flag indicating software keyboard is active.
  final bool? isKeyboardVisible;

  /// Whether the animation cycle should run automatically.
  /// Defaults to false in widget tests, true in production.
  final bool? autoAnimate;

  /// When true, renders a settled mascot immediately without waiting for timers.
  final bool previewSettled;

  /// Selects which mascot phase to preview in testing.
  final MascotSequencePhase? previewPhase;

  @override
  State<HangingMascotBanner> createState() => _HangingMascotBannerState();
}

class _HangingMascotBannerState extends State<HangingMascotBanner>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  Timer? _initialTimer;
  bool _isInitialDelay = true;

  // Exact durations in milliseconds for a complete, continuous multi-directional cycle:
  // Phase 1 (Top Entry):         1,500 ms (1.5s)
  // Phase 2 (Top Display):       4,500 ms (4.5s)
  // Phase 3 (Top Exit):          1,500 ms (1.5s)
  // Phase 4 (Pause 1):           1,500 ms (1.5s)
  // Phase 5 (Bottom-Right Entry):1,200 ms (1.2s)
  // Phase 6 (Bottom-Right Disp): 3,800 ms (3.8s)
  // Phase 7 (Bottom-Right Exit): 1,200 ms (1.2s)
  // Phase 8 (Pause 2):           2,300 ms (2.3s)
  // Total Cycle Duration:       17,500 ms (17.5s)
  static const int _kTopEntryMs = 1500;
  static const int _kTopDisplayMs = 4500;
  static const int _kTopExitMs = 1500;
  static const int _kPause1Ms = 1500;
  static const int _kBottomEntryMs = 1200;
  static const int _kBottomDisplayMs = 3800;
  static const int _kBottomExitMs = 1200;
  static const int _kPause2Ms = 2300;

  static const int _kTotalCycleMs = _kTopEntryMs +
      _kTopDisplayMs +
      _kTopExitMs +
      _kPause1Ms +
      _kBottomEntryMs +
      _kBottomDisplayMs +
      _kBottomExitMs +
      _kPause2Ms; // 17,500 ms

  // Normalized phase boundary markers in [0.0, 1.0]:
  static const double _kTopEntryEnd = _kTopEntryMs / _kTotalCycleMs; // ~0.08571
  static const double _kTopDisplayEnd =
      (_kTopEntryMs + _kTopDisplayMs) / _kTotalCycleMs; // ~0.34286
  static const double _kTopExitEnd =
      (_kTopEntryMs + _kTopDisplayMs + _kTopExitMs) / _kTotalCycleMs; // ~0.42857
  static const double _kPause1End =
      (_kTopEntryMs + _kTopDisplayMs + _kTopExitMs + _kPause1Ms) /
          _kTotalCycleMs; // ~0.51429
  static const double _kBottomEntryEnd = (_kTopEntryMs +
          _kTopDisplayMs +
          _kTopExitMs +
          _kPause1Ms +
          _kBottomEntryMs) /
      _kTotalCycleMs; // ~0.58286
  static const double _kBottomDisplayEnd = (_kTopEntryMs +
          _kTopDisplayMs +
          _kTopExitMs +
          _kPause1Ms +
          _kBottomEntryMs +
          _kBottomDisplayMs) /
      _kTotalCycleMs; // ~0.80000
  static const double _kBottomExitEnd = (_kTopEntryMs +
          _kTopDisplayMs +
          _kTopExitMs +
          _kPause1Ms +
          _kBottomEntryMs +
          _kBottomDisplayMs +
          _kBottomExitMs) /
      _kTotalCycleMs; // ~0.86857

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: _kTotalCycleMs),
    );

    if (widget.previewSettled || widget.previewPhase != null) {
      _isInitialDelay = false;
      if (widget.previewPhase == MascotSequencePhase.bottomRightPeeking) {
        _controller.value = (_kBottomEntryEnd + _kBottomDisplayEnd) / 2.0;
      } else {
        _controller.value = (_kTopEntryEnd + _kTopDisplayEnd) / 2.0;
      }
      return;
    }

    final shouldAnimate = widget.autoAnimate ?? !isRunningUnderWidgetTest();
    if (shouldAnimate) {
      _startInitialSequence();
    } else {
      // In test mode without explicit autoAnimate, freeze in top display
      // to permit assertions without scheduling infinite frames.
      _isInitialDelay = false;
      _controller.value = (_kTopEntryEnd + _kTopDisplayEnd) / 2.0;
    }
  }

  void _startInitialSequence() {
    _initialTimer?.cancel();
    _isInitialDelay = true;

    // Initial 2.0-second delay: mascot remains completely hidden on screen open
    _initialTimer = Timer(const Duration(seconds: 2), () {
      if (!mounted) return;
      setState(() {
        _isInitialDelay = false;
      });

      final disableAnimations =
          MediaQuery.maybeOf(context)?.disableAnimations ?? false;
      if (!disableAnimations) {
        _controller.repeat();
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final disableAnimations =
        MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    if (disableAnimations) {
      _initialTimer?.cancel();
      if (_controller.isAnimating) _controller.stop();
    } else {
      final shouldAnimate = widget.autoAnimate ?? !isRunningUnderWidgetTest();
      if (shouldAnimate && !_isInitialDelay && !_controller.isAnimating) {
        _controller.repeat();
      }
    }
  }

  @override
  void didUpdateWidget(HangingMascotBanner oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.previewPhase != oldWidget.previewPhase ||
        widget.previewSettled != oldWidget.previewSettled) {
      if (widget.previewSettled || widget.previewPhase != null) {
        _initialTimer?.cancel();
        _isInitialDelay = false;
        if (widget.previewPhase == MascotSequencePhase.bottomRightPeeking) {
          _controller.value = (_kBottomEntryEnd + _kBottomDisplayEnd) / 2.0;
        } else {
          _controller.value = (_kTopEntryEnd + _kTopDisplayEnd) / 2.0;
        }
      }
    }
  }

  @override
  void dispose() {
    _initialTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  /// Calculates normalized [0.0, 1.0] progress within an interval [start, end],
  /// strictly guaranteed against zero-division, NaN, Infinity, and out-of-range values.
  double _safeParametricProgress(double current, double start, double end) {
    final span = end - start;
    if (span <= 0.0 || !span.isFinite) return 0.0;
    final raw = (current - start) / span;
    if (!raw.isFinite) return 0.0;
    return raw.clamp(0.0, 1.0);
  }

  @override
  Widget build(BuildContext context) {
    // 1. Initial 2-second delay: keep mascot completely hidden
    if (_isInitialDelay) {
      return const SizedBox.shrink();
    }

    // 2. Tucking mascot away if software keyboard is active
    final keyboardVisible = widget.isKeyboardVisible ??
        (MediaQuery.viewInsetsOf(context).bottom > 0);
    if (keyboardVisible) {
      return const SizedBox.shrink();
    }

    final mediaQuery = MediaQuery.of(context);
    final screenHeight = mediaQuery.size.height;
    final screenWidth = mediaQuery.size.width;

    // Gracefully hide on extremely compact / landscape viewports to prevent crowding
    if (screenHeight < 550 || screenWidth < 300) {
      return const SizedBox.shrink();
    }

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final t = _controller.value;

        // Sequence A: Top Hanging Mascot (t < _kPause1End)
        if (t < _kPause1End) {
          return _buildTopHangingMascot(
            context: context,
            t: t,
            screenHeight: screenHeight,
            mediaQuery: mediaQuery,
          );
        }

        // Sequence B: Bottom-Right Peeking Mascot (_kPause1End <= t < _kBottomExitEnd)
        if (t < _kBottomExitEnd) {
          return _buildBottomRightMascot(
            context: context,
            t: t,
            screenWidth: screenWidth,
            mediaQuery: mediaQuery,
          );
        }

        // Sequence C: Pause 2 (End of cycle rest before next top entry)
        return const SizedBox.shrink();
      },
    );
  }

  // ============================================================================
  // SEQUENCE A: TOP HANGING MASCOT
  // ============================================================================
  Widget _buildTopHangingMascot({
    required BuildContext context,
    required double t,
    required double screenHeight,
    required MediaQueryData mediaQuery,
  }) {
    // Dynamic sizing based on available viewport above the centered login card
    final availableTopSpace = math.max(60.0, (screenHeight - 560.0) / 2.0);
    final mascotHeight = availableTopSpace.clamp(120.0, 168.0);
    final mascotWidth = mascotHeight * (896.0 / 1200.0);
    final topInset = widget.customTopPadding ?? mediaQuery.padding.top;

    double translateY;
    double rotationAngle; // Radians

    if (t < _kTopEntryEnd) {
      // Phase 1: Entry animation (1.5s smooth descent + natural swinging oscillation)
      final p = _safeParametricProgress(t, 0.0, _kTopEntryEnd);
      final curvedP = Curves.easeOutBack.transform(p);
      final startY = -mascotHeight - 35.0;
      const settleY = 0.0;
      translateY = startY + (settleY - startY) * curvedP;

      // Natural pendulum swing settling down
      rotationAngle = 0.065 * math.sin(3 * math.pi * p) * (1.0 - p);
    } else if (t < _kTopDisplayEnd) {
      // Phase 2: Message Display & Idle Pendulum Sway (4.5s display)
      final p = _safeParametricProgress(t, _kTopEntryEnd, _kTopDisplayEnd);
      // Subtle gentle breathing float (1.5 dp)
      translateY = 1.5 * math.sin(4 * math.pi * p);
      // Gentle pendulum sway (amplitude ~2.2 degrees, 2 cycles over 4.5s)
      rotationAngle = 0.038 * math.sin(4 * math.pi * p);
    } else if (t < _kTopExitEnd) {
      // Phase 3: Exit animation (1.5s smooth upward ascent)
      final p = _safeParametricProgress(t, _kTopDisplayEnd, _kTopExitEnd);
      final curvedP = Curves.easeInOutCubic.transform(p);
      const startY = 0.0;
      final exitY = -mascotHeight - 35.0;
      translateY = startY + (exitY - startY) * curvedP;
      rotationAngle = 0.02 * math.sin(math.pi * (1.0 - p)) * (1.0 - p);
    } else {
      // Phase 4: Intermediate Pause (1.5s off-screen)
      translateY = -mascotHeight - 40.0;
      rotationAngle = 0.0;
    }

    if (t >= _kTopExitEnd || translateY <= -mascotHeight - 20.0) {
      return const SizedBox.shrink();
    }

    return Positioned(
      top: topInset,
      left: 0,
      right: 0,
      child: IgnorePointer(
        child: RepaintBoundary(
          child: Center(
            child: Transform.rotate(
              angle: rotationAngle,
              alignment: Alignment.topCenter,
              child: Transform.translate(
                offset: Offset(0, translateY),
                child: SizedBox(
                  width: mascotWidth,
                  height: mascotHeight,
                  child: Stack(
                    clipBehavior: Clip.none,
                    alignment: Alignment.topCenter,
                    children: [
                      // Stylized Vine connecting to the top edge if translated down
                      if (translateY > 0)
                        Positioned(
                          top: -translateY,
                          bottom: mascotHeight - 20,
                          width: 6,
                          child: CustomPaint(
                            painter: _VineConnectorPainter(),
                          ),
                        ),
                      // High-quality transparent 3D cartoon child mascot image
                      Image.asset(
                        kHangingMascotAsset,
                        width: mascotWidth,
                        height: mascotHeight,
                        fit: BoxFit.contain,
                        alignment: Alignment.topCenter,
                        filterQuality: FilterQuality.medium,
                        errorBuilder: (context, error, stackTrace) =>
                            const SizedBox.shrink(),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ============================================================================
  // SEQUENCE B: BOTTOM-RIGHT PEEKING MASCOT
  // ============================================================================
  Widget _buildBottomRightMascot({
    required BuildContext context,
    required double t,
    required double screenWidth,
    required MediaQueryData mediaQuery,
  }) {
    // Sizing for bottom-right corner presence
    const mascotSize = 148.0;
    final bottomInset = mediaQuery.padding.bottom + 12.0;

    double progress;
    double translateX;
    double translateY;
    double rotationAngle; // Radians

    if (t < _kBottomEntryEnd) {
      // Phase 5: Bottom-right entry animation (1.2s smooth slide & tilt in)
      progress = _safeParametricProgress(t, _kPause1End, _kBottomEntryEnd);
      final curvedP = Curves.easeOutCubic.transform(progress);

      // Slide in from off-screen bottom-right (+160 dp X, +50 dp Y)
      translateX = (1.0 - curvedP) * 160.0;
      translateY = (1.0 - curvedP) * 50.0;
      // Slight playful lean as if peeking around corner
      rotationAngle = (1.0 - curvedP) * 0.12 - 0.05 * curvedP;
    } else if (t < _kBottomDisplayEnd) {
      // Phase 6: Display & Peek Sway (3.8s visible presentation)
      progress =
          _safeParametricProgress(t, _kBottomEntryEnd, _kBottomDisplayEnd);
      translateX = 0.0;
      // Subtle float / breathing motion
      translateY = 1.8 * math.sin(4 * math.pi * progress);
      // Gentle curiosity sway (-3.5 deg +/- 1.5 deg)
      rotationAngle = -0.05 + 0.025 * math.sin(4 * math.pi * progress);
    } else {
      // Phase 7: Bottom-right exit animation (1.2s smooth retreat)
      progress =
          _safeParametricProgress(t, _kBottomDisplayEnd, _kBottomExitEnd);
      final curvedP = Curves.easeInCubic.transform(progress);

      translateX = curvedP * 160.0;
      translateY = curvedP * 50.0;
      rotationAngle = -0.05 + curvedP * 0.12;
    }

    if (translateX >= 150.0) {
      return const SizedBox.shrink();
    }

    return Positioned(
      bottom: bottomInset,
      right: 0,
      child: IgnorePointer(
        child: RepaintBoundary(
          child: Transform.translate(
            offset: Offset(translateX, translateY),
            child: Transform.rotate(
              angle: rotationAngle,
              alignment: Alignment.bottomRight,
              child: SizedBox(
                width: mascotSize,
                height: mascotSize,
                child: Image.asset(
                  kPeekingMascotAsset,
                  width: mascotSize,
                  height: mascotSize,
                  fit: BoxFit.contain,
                  alignment: Alignment.bottomRight,
                  filterQuality: FilterQuality.medium,
                  errorBuilder: (context, error, stackTrace) =>
                      // Fallback to existing asset if peeking asset fails
                      Image.asset(
                    kHangingMascotAsset,
                    width: mascotSize,
                    height: mascotSize,
                    fit: BoxFit.contain,
                    alignment: Alignment.bottomRight,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Draws an upper vine segment connecting the top of the viewport
/// to the mascot's vine if any gap occurs during vertical movement.
class _VineConnectorPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xFF138808)
      ..strokeWidth = 3.5
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    final path = Path();
    path.moveTo(size.width / 2, 0);
    path.quadraticBezierTo(
      size.width / 2 + 2,
      size.height / 2,
      size.width / 2,
      size.height,
    );

    canvas.drawPath(path, paint);

    // Subtle leaf accent
    final leafPaint = Paint()
      ..color = const Color(0xFF07865A)
      ..style = PaintingStyle.fill;
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(size.width / 2 + 4, size.height * 0.4),
        width: 6,
        height: 10,
      ),
      leafPaint,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
