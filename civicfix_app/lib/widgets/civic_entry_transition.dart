import 'package:flutter/material.dart';
import '../core/theme/app_colors.dart';
import '../core/theme/app_text_styles.dart';

/// Reusable CivicFIX AI Premium Entry Transition.
///
/// Executes the signature entry animation sequence:
/// 1. Sequential Letter Reveal: C -> I -> V -> I -> C -> F -> I -> X (~180-220ms per letter)
/// 2. AI Badge Reveal with soft green glow
/// 3. Ambient Natural Drifting Leaves in the background
/// 4. Final Official CivicFIX Logo Reveal (scale & upward settle)
/// 5. Smooth crossfade/unmask into the underlying [child] or callback [onCompleted].
class CivicFixEntryTransition extends StatefulWidget {
  const CivicFixEntryTransition({
    super.key,
    required this.child,
    this.playOnStart = true,
    this.onCompleted,
    this.duration = const Duration(milliseconds: 2800),
  });

  /// The child content (e.g. Home Dashboard) revealed upon completion.
  final Widget child;

  /// Whether the transition animation should play immediately on widget mount.
  final bool playOnStart;

  /// Optional callback invoked when the transition settles completely.
  final VoidCallback? onCompleted;

  /// Total duration of the entrance sequence.
  final Duration duration;

  @override
  State<CivicFixEntryTransition> createState() => _CivicFixEntryTransitionState();
}

class _CivicFixEntryTransitionState extends State<CivicFixEntryTransition>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  // 8 Letter Stagger Intervals (0.00 to 0.52 of timeline)
  // Each letter has ~180-220ms duration with smooth overlap
  late final List<Animation<double>> _letterAnimations;

  // AI Badge Stagger (0.46 to 0.68)
  late final Animation<double> _aiBadgeAnimation;

  // Logo Reveal Animation (0.64 to 0.86)
  late final Animation<double> _logoRevealAnimation;

  // Transition Crossfade / Unmask into Home (0.86 to 1.00)
  late final Animation<double> _crossfadeAnimation;

  // Ambient Leaf Progress
  late final Animation<double> _leafProgressAnimation;

  static const String _letters = 'CIVICFIX';

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: widget.duration,
    );

    // Staggered letter intervals
    // 8 letters mapped across [0.00, 0.52]
    const double letterStep = 0.052;
    const double letterDuration = 0.16;

    _letterAnimations = List.generate(_letters.length, (index) {
      final start = (index * letterStep).clamp(0.0, 0.80);
      final end = (start + letterDuration).clamp(0.0, 0.85);
      return CurvedAnimation(
        parent: _controller,
        curve: Interval(start, end, curve: Curves.easeOutCubic),
      );
    });

    // AI Badge Reveal
    _aiBadgeAnimation = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.46, 0.68, curve: Curves.easeOutCubic),
    );

    // Final Logo Reveal
    _logoRevealAnimation = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.64, 0.86, curve: Curves.easeOutCubic),
    );

    // Smooth settle & crossfade into child
    _crossfadeAnimation = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.86, 1.00, curve: Curves.easeInOut),
    );

    // Ambient natural leaf movement across entire sequence
    _leafProgressAnimation = CurvedAnimation(
      parent: _controller,
      curve: Curves.linear,
    );

    _controller.addStatusListener((status) {
      if (status == AnimationStatus.completed) {
        widget.onCompleted?.call();
      }
    });

    if (widget.playOnStart) {
      _controller.forward();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void skip() {
    if (_controller.isAnimating) {
      _controller.stop();
      _controller.value = 1.0;
      widget.onCompleted?.call();
    }
  }

  @override
  Widget build(BuildContext context) {
    // Respect reduced-motion accessibility preference
    final disableAnimations = MediaQuery.of(context).disableAnimations;
    if (disableAnimations) {
      return widget.child;
    }

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final progress = _controller.value;
        final crossfade = _crossfadeAnimation.value;

        // When fully completed, return child directly to avoid any overhead
        if (progress >= 1.0) {
          return widget.child;
        }

        return Stack(
          fit: StackFit.expand,
          children: [
            // Underlying Child (reveals as crossfade progresses)
            if (crossfade > 0.01)
              Opacity(
                opacity: crossfade,
                child: widget.child,
              ),

            // Premium Transition Overlay
            if (crossfade < 0.99)
              Opacity(
                opacity: (1.0 - crossfade).clamp(0.0, 1.0),
                child: GestureDetector(
                  onTap: skip,
                  behavior: HitTestBehavior.opaque,
                  child: Container(
                    color: AppColors.background,
                    child: Stack(
                      children: [
                        // 1. Natural Drifting Leaves Ambient Painter
                        Positioned.fill(
                          child: CustomPaint(
                            painter: _TransitionLeavesPainter(
                              progress: _leafProgressAnimation.value,
                              primaryColor: AppColors.primary,
                            ),
                          ),
                        ),

                        // 2. Center Content: Letters, AI Badge, and Final Logo
                        Center(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 24.0),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                // Stage 1 & 2: Sequential CIVICFIX letters + AI Badge
                                if (_logoRevealAnimation.value < 0.95)
                                  Opacity(
                                    opacity: (1.0 - _logoRevealAnimation.value).clamp(0.0, 1.0),
                                    child: Transform.scale(
                                      scale: 1.0 - (_logoRevealAnimation.value * 0.15),
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          // CIVICFIX Sequential Letters
                                          Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: List.generate(_letters.length, (i) {
                                              return _buildAnimatedLetter(
                                                letter: _letters[i],
                                                animation: _letterAnimations[i],
                                              );
                                            }),
                                          ),
                                          const SizedBox(height: 14),

                                          // AI Badge Reveal
                                          _buildAiBadge(_aiBadgeAnimation),
                                        ],
                                      ),
                                    ),
                                  ),

                                // Stage 3: Official CivicFIX Logo Reveal
                                if (_logoRevealAnimation.value > 0.01)
                                  Opacity(
                                    opacity: _logoRevealAnimation.value.clamp(0.0, 1.0),
                                    child: Transform.scale(
                                      scale: 0.75 + (_logoRevealAnimation.value * 0.25),
                                      child: Transform.translate(
                                        offset: Offset(0, (1.0 - _logoRevealAnimation.value) * 18),
                                        child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Image.asset(
                                              'assets/images/logo.png',
                                              width: 140,
                                              height: 140,
                                              fit: BoxFit.contain,
                                            ),
                                            const SizedBox(height: 16),
                                            Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Text(
                                                  'CIVIC',
                                                  style: AppTextStyles.hero.copyWith(
                                                    fontSize: 26,
                                                    fontWeight: FontWeight.w800,
                                                    color: AppColors.primary,
                                                    letterSpacing: 2.0,
                                                  ),
                                                ),
                                                Text(
                                                  'FIX',
                                                  style: AppTextStyles.hero.copyWith(
                                                    fontSize: 26,
                                                    fontWeight: FontWeight.w800,
                                                    color: AppColors.textDark,
                                                    letterSpacing: 2.0,
                                                  ),
                                                ),
                                                const SizedBox(width: 8),
                                                Container(
                                                  padding: const EdgeInsets.symmetric(
                                                    horizontal: 8,
                                                    vertical: 3,
                                                  ),
                                                  decoration: BoxDecoration(
                                                    color: AppColors.primary,
                                                    borderRadius: BorderRadius.circular(8),
                                                    boxShadow: const [
                                                      BoxShadow(
                                                        color: Color(0x281B7A3E),
                                                        blurRadius: 8,
                                                        offset: Offset(0, 2),
                                                      ),
                                                    ],
                                                  ),
                                                  child: const Text(
                                                    'AI',
                                                    style: TextStyle(
                                                      color: Colors.white,
                                                      fontSize: 13,
                                                      fontWeight: FontWeight.w800,
                                                      letterSpacing: 1.0,
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                            const SizedBox(height: 6),
                                            Text(
                                              'Report • Detect • Resolve',
                                              style: AppTextStyles.bodySmall.copyWith(
                                                color: AppColors.textSecondary,
                                                fontWeight: FontWeight.w500,
                                                letterSpacing: 0.5,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _buildAnimatedLetter({
    required String letter,
    required Animation<double> animation,
  }) {
    final val = animation.value.clamp(0.0, 1.0);
    final isGreen = 'CIVIC'.contains(letter); // Brand green for CIVIC, dark for FIX

    return Opacity(
      opacity: val,
      child: Transform.scale(
        scale: 0.85 + (val * 0.15),
        child: Transform.translate(
          offset: Offset(0, (1.0 - val) * 14),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2.0),
            child: Text(
              letter,
              style: TextStyle(
                fontSize: 32,
                fontWeight: FontWeight.w900,
                color: isGreen ? AppColors.primary : AppColors.textDark,
                letterSpacing: 1.5,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildAiBadge(Animation<double> animation) {
    final val = animation.value.clamp(0.0, 1.0);
    return Opacity(
      opacity: val,
      child: Transform.scale(
        scale: 0.80 + (val * 0.20),
        child: Transform.translate(
          offset: Offset(0, (1.0 - val) * 10),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            decoration: BoxDecoration(
              color: AppColors.primaryLight,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: AppColors.primary.withValues(alpha: 0.35),
                width: 1.2,
              ),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x181B7A3E),
                  blurRadius: 12,
                  offset: Offset(0, 3),
                ),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.auto_awesome,
                  size: 16,
                  color: AppColors.primary,
                ),
                const SizedBox(width: 6),
                Text(
                  'CIVIC INTELLIGENCE',
                  style: AppTextStyles.labelMedium.copyWith(
                    color: AppColors.primaryDark,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.2,
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Renders 14 natural drifting organic leaves during transition sequence.
/// Leaves follow varied multi-directional trajectories (top->bottom, diagonal, cross-breeze, curved).
class _TransitionLeavesPainter extends CustomPainter {
  _TransitionLeavesPainter({
    required this.progress,
    required this.primaryColor,
  });

  final double progress;
  final Color primaryColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;

    final w = size.width;
    final h = size.height;

    // 14 Leaves with varied natural trajectories, sizes, harmonic sway, and rotation
    final leafConfigs = [
      // 1. Top-Left -> Bottom-Right diagonal
      (0.08, 0.10, 0.32, 0.38, 14.0, 0.4, 1.2),
      // 2. Top-Right -> Bottom-Left diagonal
      (0.90, 0.15, 0.65, 0.42, 16.0, -0.6, -1.0),
      // 3. Left -> Right cross breeze (upper)
      (-0.05, 0.22, 0.45, 0.34, 11.0, 0.8, 1.5),
      // 4. Top -> Bottom steady drift
      (0.48, 0.05, 0.54, 0.48, 13.0, 0.2, 0.9),
      // 5. Right -> Left cross breeze (mid)
      (1.05, 0.32, 0.55, 0.46, 15.0, -0.8, -1.3),
      // 6. Top-Left -> Bottom-Right (mid)
      (0.15, 0.38, 0.42, 0.68, 12.0, 0.5, 1.1),
      // 7. Right flank steady descent
      (0.85, 0.40, 0.78, 0.72, 15.0, -0.3, -0.8),
      // 8. Left flank downward curve
      (0.05, 0.48, 0.25, 0.82, 13.5, 0.7, 1.4),
      // 9. Top-Right -> Bottom-Left (lower mid)
      (0.88, 0.52, 0.52, 0.78, 12.5, -0.5, -1.2),
      // 10. Center flutter descent
      (0.50, 0.45, 0.56, 0.80, 10.5, 0.3, 1.0),
      // 11. Left -> Right cross breeze (lower)
      (-0.02, 0.65, 0.40, 0.76, 14.0, 0.9, 1.3),
      // 12. Right -> Left cross breeze (lower)
      (1.02, 0.70, 0.60, 0.84, 12.0, -0.7, -1.1),
      // 13. Left-mid inward curve
      (0.20, 0.62, 0.38, 0.92, 15.5, 0.4, 0.9),
      // 14. Lower right graceful glide
      (0.80, 0.68, 0.68, 0.95, 13.0, -0.4, -1.0),
    ];

    for (final leaf in leafConfigs) {
      final startX = leaf.$1;
      final startY = leaf.$2;
      final endX = leaf.$3;
      final endY = leaf.$4;
      final s = leaf.$5;
      final rotOffset = leaf.$6;
      final swaySign = leaf.$7;

      final p = progress.clamp(0.0, 1.0);
      final sway = (1.0 - (2.0 * p - 1.0).abs()) * 18.0 * (swaySign > 0 ? 1.0 : -1.0);
      final x = ((startX + (endX - startX) * p) * w) + sway;
      final y = (startY + (endY - startY) * p) * h;
      final rot = rotOffset + (p * 0.75 * swaySign);

      // Natural opacity envelope
      final alpha = (p < 0.15 ? (p / 0.15) : (p > 0.85 ? ((1.0 - p) / 0.15) : 1.0)) * 0.18;
      if (alpha <= 0.01) continue;

      final leafPaint = Paint()
        ..color = primaryColor.withValues(alpha: alpha.clamp(0.0, 1.0))
        ..style = PaintingStyle.fill;

      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(rot);

      final path = Path()
        ..moveTo(0, -s)
        ..quadraticBezierTo(s * 0.65, -s * 0.2, 0, s)
        ..quadraticBezierTo(-s * 0.65, -s * 0.2, 0, -s)
        ..close();

      canvas.drawPath(path, leafPaint);

      // Delicate leaf center vein
      final veinPaint = Paint()
        ..color = primaryColor.withValues(alpha: (alpha * 1.3).clamp(0.0, 1.0))
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8;
      canvas.drawLine(Offset(0, -s * 0.75), Offset(0, s * 0.75), veinPaint);

      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _TransitionLeavesPainter oldDelegate) {
    return oldDelegate.progress != progress;
  }
}
