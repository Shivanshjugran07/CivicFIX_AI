import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'operational_portal_ui.dart' show isRunningUnderWidgetTest;

/// Asset paths for the Citizen Dashboard 3D cartoon boy mascot
const String kCitizenBoyTopAsset = 'assets/images/citizen_boy_top.png';
const String kCitizenBoyRightAsset = 'assets/images/citizen_boy_right.png';
const String kCitizenBoyLeftAsset = 'assets/images/citizen_boy_left.png';

/// Identifies which mascot appearance phase to preview during testing
enum CitizenMascotPhase { topEntrance, bottomRight, bottomLeft }

/// Premium animated 3D cartoon BOY mascot for the CivicFix AI Citizen Dashboard:
///
/// PHASE 1 — TOP ENTRANCE:
///   - 2-second initial screen open delay
///   - Descends from top-center on green leafy vine
///   - Displays "MAKE YOUR CITY BETTER! / REPORT ISSUES ON CIVICFIX." board
///   - Floats and gently swings like a pendulum for ~3.5 seconds
///   - Smoothly ascends upward off-screen
///
/// PHASE 2 — BOTTOM-RIGHT CORNER:
///   - Short pause of ~1.5 seconds
///   - Peeks into view from bottom-right corner with a playful leaning pose
///   - Displays "SPOTTED AN ISSUE? / REPORT IT ON CIVICFIX!" board
///   - Gentle curiosity sway for ~3.0 seconds
///   - Smoothly retreats toward the corner
///
/// PHASE 3 — BOTTOM-LEFT CORNER:
///   - Short pause of ~1.5 seconds
///   - Peeks into view from bottom-left corner with cheerful thumbs-up pose
///   - Displays "YOUR CITY, YOUR VOICE. / REPORT IT. IMPROVE IT." board
///   - Cheerful sway for ~3.0 seconds
///   - Smoothly retreats toward the corner
///
/// PHASE 4 — REPEAT:
///   - Brief pause of ~2.2 seconds before repeating Phase 1
///   - Strictly sequential (never displays two mascots simultaneously)
///
/// Safety & Usability:
///   - Completely non-blocking (IgnorePointer)
///   - Preserves all dashboard controls, FAB, and bottom navigation
///   - Evasive when software keyboard is open
///   - Strict parametric boundary safety (No NaN, Infinity, or zero-division)
///   - Respects MediaQuery.disableAnimations
class CitizenDashboardMascot extends StatefulWidget {
  const CitizenDashboardMascot({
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
  final CitizenMascotPhase? previewPhase;

  @override
  State<CitizenDashboardMascot> createState() => _CitizenDashboardMascotState();
}

class _CitizenDashboardMascotState extends State<CitizenDashboardMascot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  Timer? _initialTimer;
  bool _isInitialDelay = true;

  // Exact durations in milliseconds for the complete 3-phase sequence:
  // Phase 1 (Top Entry):         1,500 ms (1.5s)
  // Phase 2 (Top Display):       3,500 ms (3.5s)
  // Phase 3 (Top Exit):          1,500 ms (1.5s)
  // Phase 4 (Pause 1):           1,500 ms (1.5s)
  // Phase 5 (Bottom-Right Entry):1,200 ms (1.2s)
  // Phase 6 (Bottom-Right Disp): 3,000 ms (3.0s)
  // Phase 7 (Bottom-Right Exit): 1,200 ms (1.2s)
  // Phase 8 (Pause 2):           1,500 ms (1.5s)
  // Phase 9 (Bottom-Left Entry): 1,200 ms (1.2s)
  // Phase 10 (Bottom-Left Disp): 3,000 ms (3.0s)
  // Phase 11 (Bottom-Left Exit): 1,200 ms (1.2s)
  // Phase 12 (Pause 3):          2,200 ms (2.2s)
  // Total Cycle Duration:       23,000 ms (23.0s)
  static const int _kTopEntryMs = 1500;
  static const int _kTopDisplayMs = 3500;
  static const int _kTopExitMs = 1500;
  static const int _kPause1Ms = 1500;
  static const int _kRightEntryMs = 1200;
  static const int _kRightDisplayMs = 3000;
  static const int _kRightExitMs = 1200;
  static const int _kPause2Ms = 1500;
  static const int _kLeftEntryMs = 1200;
  static const int _kLeftDisplayMs = 3000;
  static const int _kLeftExitMs = 1200;
  static const int _kPause3Ms = 2200;

  static const int _kTotalCycleMs =
      _kTopEntryMs +
      _kTopDisplayMs +
      _kTopExitMs +
      _kPause1Ms +
      _kRightEntryMs +
      _kRightDisplayMs +
      _kRightExitMs +
      _kPause2Ms +
      _kLeftEntryMs +
      _kLeftDisplayMs +
      _kLeftExitMs +
      _kPause3Ms; // 23,000 ms

  // Normalized phase boundary markers in [0.0, 1.0]:
  static const double _kTopEntryEnd = _kTopEntryMs / _kTotalCycleMs; // ~0.0652
  static const double _kTopDisplayEnd =
      (_kTopEntryMs + _kTopDisplayMs) / _kTotalCycleMs; // ~0.2174
  static const double _kTopExitEnd =
      (_kTopEntryMs + _kTopDisplayMs + _kTopExitMs) / _kTotalCycleMs; // ~0.2826
  static const double _kPause1End =
      (_kTopEntryMs + _kTopDisplayMs + _kTopExitMs + _kPause1Ms) /
      _kTotalCycleMs; // ~0.3478

  static const double _kRightEntryEnd =
      (_kTopEntryMs +
          _kTopDisplayMs +
          _kTopExitMs +
          _kPause1Ms +
          _kRightEntryMs) /
      _kTotalCycleMs; // ~0.4000
  static const double _kRightDisplayEnd =
      (_kTopEntryMs +
          _kTopDisplayMs +
          _kTopExitMs +
          _kPause1Ms +
          _kRightEntryMs +
          _kRightDisplayMs) /
      _kTotalCycleMs; // ~0.5304
  static const double _kRightExitEnd =
      (_kTopEntryMs +
          _kTopDisplayMs +
          _kTopExitMs +
          _kPause1Ms +
          _kRightEntryMs +
          _kRightDisplayMs +
          _kRightExitMs) /
      _kTotalCycleMs; // ~0.5826
  static const double _kPause2End =
      (_kTopEntryMs +
          _kTopDisplayMs +
          _kTopExitMs +
          _kPause1Ms +
          _kRightEntryMs +
          _kRightDisplayMs +
          _kRightExitMs +
          _kPause2Ms) /
      _kTotalCycleMs; // ~0.6478

  static const double _kLeftEntryEnd =
      (_kTopEntryMs +
          _kTopDisplayMs +
          _kTopExitMs +
          _kPause1Ms +
          _kRightEntryMs +
          _kRightDisplayMs +
          _kRightExitMs +
          _kPause2Ms +
          _kLeftEntryMs) /
      _kTotalCycleMs; // ~0.7000
  static const double _kLeftDisplayEnd =
      (_kTopEntryMs +
          _kTopDisplayMs +
          _kTopExitMs +
          _kPause1Ms +
          _kRightEntryMs +
          _kRightDisplayMs +
          _kRightExitMs +
          _kPause2Ms +
          _kLeftEntryMs +
          _kLeftDisplayMs) /
      _kTotalCycleMs; // ~0.8304
  static const double _kLeftExitEnd =
      (_kTopEntryMs +
          _kTopDisplayMs +
          _kTopExitMs +
          _kPause1Ms +
          _kRightEntryMs +
          _kRightDisplayMs +
          _kRightExitMs +
          _kPause2Ms +
          _kLeftEntryMs +
          _kLeftDisplayMs +
          _kLeftExitMs) /
      _kTotalCycleMs; // ~0.8826
  // _kPause3End is 1.0

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: _kTotalCycleMs),
    );

    if (widget.previewSettled || widget.previewPhase != null) {
      _isInitialDelay = false;
      _applyPreviewPhase(widget.previewPhase ?? CitizenMascotPhase.topEntrance);
      return;
    }

    final shouldAnimate = widget.autoAnimate ?? !isRunningUnderWidgetTest();
    if (shouldAnimate) {
      _startInitialSequence();
    } else {
      // In test mode without explicit autoAnimate, freeze in top display
      _isInitialDelay = false;
      _controller.value = (_kTopEntryEnd + _kTopDisplayEnd) / 2.0;
    }
  }

  void _applyPreviewPhase(CitizenMascotPhase phase) {
    switch (phase) {
      case CitizenMascotPhase.topEntrance:
        _controller.value = (_kTopEntryEnd + _kTopDisplayEnd) / 2.0;
        break;
      case CitizenMascotPhase.bottomRight:
        _controller.value = (_kRightEntryEnd + _kRightDisplayEnd) / 2.0;
        break;
      case CitizenMascotPhase.bottomLeft:
        _controller.value = (_kLeftEntryEnd + _kLeftDisplayEnd) / 2.0;
        break;
    }
  }

  void _startInitialSequence() {
    _initialTimer?.cancel();
    _isInitialDelay = true;

    // Initial 2.0-second delay: mascot remains completely hidden on dashboard open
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
  void didUpdateWidget(CitizenDashboardMascot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.previewPhase != oldWidget.previewPhase ||
        widget.previewSettled != oldWidget.previewSettled) {
      if (widget.previewSettled || widget.previewPhase != null) {
        _initialTimer?.cancel();
        _isInitialDelay = false;
        _applyPreviewPhase(
          widget.previewPhase ?? CitizenMascotPhase.topEntrance,
        );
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
    final keyboardVisible =
        widget.isKeyboardVisible ??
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

        // Phase 1: Top Hanging Mascot (t < _kPause1End)
        if (t < _kPause1End) {
          return _buildTopEntranceMascot(
            context: context,
            t: t,
            screenHeight: screenHeight,
            mediaQuery: mediaQuery,
          );
        }

        // Phase 2: Bottom-Right Peeking Mascot (_kPause1End <= t < _kPause2End)
        if (t < _kPause2End) {
          return _buildBottomRightMascot(
            context: context,
            t: t,
            mediaQuery: mediaQuery,
          );
        }

        // Phase 3: Bottom-Left Peeking Mascot (_kPause2End <= t < _kLeftExitEnd)
        if (t < _kLeftExitEnd) {
          return _buildBottomLeftMascot(
            context: context,
            t: t,
            mediaQuery: mediaQuery,
          );
        }

        // Phase 4: End-of-cycle Pause (_kLeftExitEnd <= t <= 1.0)
        return const SizedBox.shrink();
      },
    );
  }

  // ============================================================================
  // PHASE 1: TOP ENTRANCE BOY MASCOT
  // ============================================================================
  Widget _buildTopEntranceMascot({
    required BuildContext context,
    required double t,
    required double screenHeight,
    required MediaQueryData mediaQuery,
  }) {
    const mascotHeight = 156.0;
    const mascotWidth = mascotHeight * (896.0 / 1200.0); // ~116 dp
    final topInset = widget.customTopPadding ?? mediaQuery.padding.top;

    double translateY;
    double rotationAngle; // Radians

    if (t < _kTopEntryEnd) {
      // Entry: 1.5s smooth descent + natural swinging oscillation
      final p = _safeParametricProgress(t, 0.0, _kTopEntryEnd);
      final curvedP = Curves.easeOutBack.transform(p);
      final startY = -mascotHeight - 35.0;
      const settleY = 0.0;
      translateY = startY + (settleY - startY) * curvedP;

      // Natural pendulum swing settling down
      rotationAngle = 0.060 * math.sin(3 * math.pi * p) * (1.0 - p);
    } else if (t < _kTopDisplayEnd) {
      // Display: 3.5s floating and gentle swing
      final p = _safeParametricProgress(t, _kTopEntryEnd, _kTopDisplayEnd);
      translateY = 1.6 * math.sin(4 * math.pi * p);
      rotationAngle = 0.035 * math.sin(4 * math.pi * p);
    } else if (t < _kTopExitEnd) {
      // Exit: 1.5s smooth upward ascent
      final p = _safeParametricProgress(t, _kTopDisplayEnd, _kTopExitEnd);
      final curvedP = Curves.easeInOutCubic.transform(p);
      const startY = 0.0;
      final exitY = -mascotHeight - 35.0;
      translateY = startY + (exitY - startY) * curvedP;
      rotationAngle = 0.02 * math.sin(math.pi * (1.0 - p)) * (1.0 - p);
    } else {
      // Pause 1: completely off-screen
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
                            painter: _BoyVineConnectorPainter(),
                          ),
                        ),
                      Image.asset(
                        kCitizenBoyTopAsset,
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
  // PHASE 2: BOTTOM-RIGHT CORNER BOY MASCOT
  // ============================================================================
  Widget _buildBottomRightMascot({
    required BuildContext context,
    required double t,
    required MediaQueryData mediaQuery,
  }) {
    const mascotSize = 142.0;
    // Stationed above the bottom navigation bar and clear of the central FAB
    final bottomInset = mediaQuery.padding.bottom + 20.0;

    double progress;
    double translateX;
    double translateY;
    double rotationAngle; // Radians

    if (t < _kRightEntryEnd) {
      // Entry: 1.2s smooth slide & playful lean into view
      progress = _safeParametricProgress(t, _kPause1End, _kRightEntryEnd);
      final curvedP = Curves.easeOutCubic.transform(progress);

      translateX = (1.0 - curvedP) * 150.0;
      translateY = (1.0 - curvedP) * 45.0;
      rotationAngle = (1.0 - curvedP) * 0.10 - 0.045 * curvedP;
    } else if (t < _kRightDisplayEnd) {
      // Display: 3.0s presentation & curiosity sway
      progress = _safeParametricProgress(t, _kRightEntryEnd, _kRightDisplayEnd);
      translateX = 0.0;
      translateY = 1.5 * math.sin(4 * math.pi * progress);
      rotationAngle = -0.045 + 0.02 * math.sin(4 * math.pi * progress);
    } else {
      // Exit: 1.2s smooth retreat
      progress = _safeParametricProgress(t, _kRightDisplayEnd, _kRightExitEnd);
      final curvedP = Curves.easeInCubic.transform(progress);

      translateX = curvedP * 150.0;
      translateY = curvedP * 45.0;
      rotationAngle = -0.045 + curvedP * 0.10;
    }

    if (translateX >= 140.0) {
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
                  kCitizenBoyRightAsset,
                  width: mascotSize,
                  height: mascotSize,
                  fit: BoxFit.contain,
                  alignment: Alignment.bottomRight,
                  filterQuality: FilterQuality.medium,
                  errorBuilder: (context, error, stackTrace) =>
                      const SizedBox.shrink(),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ============================================================================
  // PHASE 3: BOTTOM-LEFT CORNER BOY MASCOT
  // ============================================================================
  Widget _buildBottomLeftMascot({
    required BuildContext context,
    required double t,
    required MediaQueryData mediaQuery,
  }) {
    const mascotSize = 142.0;
    // Stationed above the bottom navigation bar and clear of the central FAB
    final bottomInset = mediaQuery.padding.bottom + 20.0;

    double progress;
    double translateX;
    double translateY;
    double rotationAngle; // Radians

    if (t < _kLeftEntryEnd) {
      // Entry: 1.2s smooth slide & cheerful thumbs-up lean from bottom-left
      progress = _safeParametricProgress(t, _kPause2End, _kLeftEntryEnd);
      final curvedP = Curves.easeOutCubic.transform(progress);

      translateX = -(1.0 - curvedP) * 150.0;
      translateY = (1.0 - curvedP) * 45.0;
      rotationAngle = -(1.0 - curvedP) * 0.10 + 0.045 * curvedP;
    } else if (t < _kLeftDisplayEnd) {
      // Display: 3.0s presentation & cheerful sway
      progress = _safeParametricProgress(t, _kLeftEntryEnd, _kLeftDisplayEnd);
      translateX = 0.0;
      translateY = 1.5 * math.sin(4 * math.pi * progress);
      rotationAngle = 0.045 - 0.02 * math.sin(4 * math.pi * progress);
    } else {
      // Exit: 1.2s smooth retreat
      progress = _safeParametricProgress(t, _kLeftDisplayEnd, _kLeftExitEnd);
      final curvedP = Curves.easeInCubic.transform(progress);

      translateX = -curvedP * 150.0;
      translateY = curvedP * 45.0;
      rotationAngle = 0.045 - curvedP * 0.10;
    }

    if (translateX <= -140.0) {
      return const SizedBox.shrink();
    }

    return Positioned(
      bottom: bottomInset,
      left: 0,
      child: IgnorePointer(
        child: RepaintBoundary(
          child: Transform.translate(
            offset: Offset(translateX, translateY),
            child: Transform.rotate(
              angle: rotationAngle,
              alignment: Alignment.bottomLeft,
              child: SizedBox(
                width: mascotSize,
                height: mascotSize,
                child: Image.asset(
                  kCitizenBoyLeftAsset,
                  width: mascotSize,
                  height: mascotSize,
                  fit: BoxFit.contain,
                  alignment: Alignment.bottomLeft,
                  filterQuality: FilterQuality.medium,
                  errorBuilder: (context, error, stackTrace) =>
                      const SizedBox.shrink(),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Stylized connector vine for the citizen boy mascot
class _BoyVineConnectorPainter extends CustomPainter {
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
