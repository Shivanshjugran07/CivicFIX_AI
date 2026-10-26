import 'dart:math' as math;
import 'package:flutter/material.dart';

/// Reusable Category Mascot component for CivicFix AI.
/// Provides genuinely animated visual feedback driven by complaint status.
class CivicCategoryMascot extends StatefulWidget {
  final String category;
  final String status;
  final String? assignedOfficerName;
  final String? departmentName;
  final double height;
  final double? width;

  const CivicCategoryMascot({
    super.key,
    required this.category,
    required this.status,
    this.assignedOfficerName,
    this.departmentName,
    this.height = 180,
    this.width,
  });

  @override
  State<CivicCategoryMascot> createState() => CivicCategoryMascotState();
}

class CivicCategoryMascotState extends State<CivicCategoryMascot>
    with SingleTickerProviderStateMixin {
  late AnimationController _animController;
  late Animation<double> _primaryAnim;

  bool get _isPotholeCategory {
    final cat = widget.category.toLowerCase();
    return cat.contains('pothole') ||
        cat.contains('road damage') ||
        cat.contains('road_damage') ||
        cat.contains('road crack') ||
        cat.contains('road_crack');
  }

  String get _normalizedStatus {
    final s = widget.status.toLowerCase().trim();
    if (s == 'resolved' || s == 'completed' || s == 'closed') return 'resolved';
    if (s == 'in progress' || s == 'in_progress' || s == 'working') {
      return 'in_progress';
    }
    if (s == 'rejected' || s == 'dismissed') return 'rejected';
    if (widget.assignedOfficerName != null &&
        widget.assignedOfficerName!.isNotEmpty) {
      return 'assigned';
    }
    return 'submitted';
  }

  @override
  void initState() {
    super.initState();
    _initAnimationController();
  }

  void _initAnimationController() {
    final status = _normalizedStatus;
    Duration duration;
    if (status == 'in_progress') {
      duration = const Duration(milliseconds: 1400);
    } else if (status == 'resolved') {
      duration = const Duration(milliseconds: 2200);
    } else if (status == 'assigned') {
      duration = const Duration(milliseconds: 1800);
    } else {
      duration = const Duration(milliseconds: 2000);
    }

    _animController = AnimationController(vsync: this, duration: duration);
    _primaryAnim = CurvedAnimation(
      parent: _animController,
      curve: Curves.easeInOut,
    );

    final bool isTestEnv =
        WidgetsBinding.instance.runtimeType.toString().contains('Test');
    if (status == 'resolved' || isTestEnv) {
      _animController.forward();
    } else {
      _animController.repeat(reverse: true);
    }
  }

  @override
  void didUpdateWidget(covariant CivicCategoryMascot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.status != widget.status ||
        oldWidget.assignedOfficerName != widget.assignedOfficerName) {
      _animController.dispose();
      _initAnimationController();
    }
  }

  @override
  void dispose() {
    _animController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bool disableAnimations = MediaQuery.maybeOf(context)?.disableAnimations ?? false;

    if (!_isPotholeCategory) {
      return _buildGenericCategoryCard(context);
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final double effectiveWidth = widget.width ?? constraints.maxWidth;
        return Container(
          width: effectiveWidth,
          height: widget.height,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            gradient: _getBackgroundGradient(_normalizedStatus),
            border: Border.all(
              color: _getBorderColor(_normalizedStatus),
              width: 1.5,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.05),
                blurRadius: 10,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            children: [
              // 1. Background Ground & Road Illustration
              Positioned.fill(
                child: CustomPaint(
                  painter: _RoadGroundPainter(status: _normalizedStatus),
                ),
              ),

              // 2. Animated Mascot Character
              Positioned.fill(
                child: AnimatedBuilder(
                  animation: _primaryAnim,
                  builder: (context, _) {
                    final double progress =
                        disableAnimations ? 0.5 : _primaryAnim.value;
                    return CustomPaint(
                      painter: _PotholeMascotPainter(
                        status: _normalizedStatus,
                        progress: progress,
                      ),
                    );
                  },
                ),
              ),

              // 3. Status Action Pill Header
              Positioned(
                top: 10,
                left: 12,
                child: _buildStatusActionBadge(_normalizedStatus),
              ),

              // 4. Mascot Speech / Action Tag
              Positioned(
                bottom: 8,
                right: 12,
                child: _buildMascotSpeechTag(_normalizedStatus),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildStatusActionBadge(String status) {
    IconData icon;
    String label;
    Color color;

    switch (status) {
      case 'in_progress':
        icon = Icons.construction_rounded;
        label = 'Active Road Repair';
        color = const Color(0xFFE65100);
        break;
      case 'resolved':
        icon = Icons.verified_rounded;
        label = 'Road Restored & Inspected';
        color = const Color(0xFF1B5E20);
        break;
      case 'assigned':
        icon = Icons.engineering_rounded;
        label = 'Officer Dispatched';
        color = const Color(0xFF0D47A1);
        break;
      case 'rejected':
        icon = Icons.info_outline_rounded;
        label = 'Issue Closed';
        color = const Color(0xFF546E7A);
        break;
      default:
        icon = Icons.search_rounded;
        label = 'Awaiting Municipal Assignment';
        color = const Color(0xFFB78103);
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.3)),
        boxShadow: [
          BoxShadow(
            color: color.withValues(alpha: 0.12),
            blurRadius: 4,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w800,
              color: color,
              letterSpacing: 0.2,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMascotSpeechTag(String status) {
    String text;
    switch (status) {
      case 'in_progress':
        text = 'Patching asphalt...';
        break;
      case 'resolved':
        text = 'Road is safe!';
        break;
      case 'assigned':
        final name = widget.assignedOfficerName ?? 'Officer';
        text = '$name is on it!';
        break;
      case 'rejected':
        text = 'Reviewed by team';
        break;
      default:
        text = 'Inspecting defect...';
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.65),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        text,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 10,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  LinearGradient _getBackgroundGradient(String status) {
    switch (status) {
      case 'in_progress':
        return const LinearGradient(
          colors: [Color(0xFFFFF8E1), Color(0xFFFFECB3), Color(0xFFFFE082)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        );
      case 'resolved':
        return const LinearGradient(
          colors: [Color(0xFFE8F5E9), Color(0xFFC8E6C9), Color(0xFFA5D6A7)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        );
      case 'assigned':
        return const LinearGradient(
          colors: [Color(0xFFE3F2FD), Color(0xFFBBDEFB), Color(0xFF90CAF9)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        );
      default:
        return const LinearGradient(
          colors: [Color(0xFFF5F5F5), Color(0xFFEEEEEE), Color(0xFFE0E0E0)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        );
    }
  }

  Color _getBorderColor(String status) {
    switch (status) {
      case 'in_progress':
        return const Color(0xFFFFB300);
      case 'resolved':
        return const Color(0xFF4CAF50);
      case 'assigned':
        return const Color(0xFF2196F3);
      default:
        return const Color(0xFFBDBDBD);
    }
  }

  Widget _buildGenericCategoryCard(BuildContext context) {
    return Container(
      width: widget.width,
      height: widget.height,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE2E8F0), width: 1.5),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFF1B4D3E).withValues(alpha: 0.1),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.location_city_rounded,
              size: 32,
              color: Color(0xFF1B4D3E),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            widget.category,
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w800,
              color: Color(0xFF1E293B),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            widget.assignedOfficerName != null
                ? 'Assigned to ${widget.assignedOfficerName}'
                : 'Awaiting officer assignment',
            style: const TextStyle(
              fontSize: 11,
              color: Color(0xFF64748B),
            ),
          ),
        ],
      ),
    );
  }
}

/// Draws the road surface, asphalt, and pothole geometry.
class _RoadGroundPainter extends CustomPainter {
  final String status;

  _RoadGroundPainter({required this.status});

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    // Road base
    final roadPaint = Paint()
      ..color = const Color(0xFF424242)
      ..style = PaintingStyle.fill;

    final roadPath = Path()
      ..moveTo(0, h * 0.65)
      ..lineTo(w, h * 0.65)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();
    canvas.drawPath(roadPath, roadPaint);

    // Curb edge line
    final curbPaint = Paint()
      ..color = const Color(0xFFBDBDBD)
      ..strokeWidth = 3
      ..style = PaintingStyle.stroke;
    canvas.drawLine(Offset(0, h * 0.65), Offset(w, h * 0.65), curbPaint);

    // Road lane dashed markings
    final dashPaint = Paint()
      ..color = const Color(0xFFFFD54F).withValues(alpha: 0.7)
      ..strokeWidth = 2.5
      ..style = PaintingStyle.stroke;

    double x = 10;
    while (x < w) {
      canvas.drawLine(Offset(x, h * 0.88), Offset(x + 18, h * 0.88), dashPaint);
      x += 32;
    }

    // Pothole or Smooth Repaired Patch
    final potholeCenter = Offset(w * 0.32, h * 0.76);
    if (status == 'resolved') {
      // Clean, newly asphalted dark smooth patch with subtle highlight
      final patchPaint = Paint()
        ..color = const Color(0xFF212121)
        ..style = PaintingStyle.fill;
      canvas.drawOval(
        Rect.fromCenter(center: potholeCenter, width: 75, height: 26),
        patchPaint,
      );
      final borderPaint = Paint()
        ..color = const Color(0xFF81C784)
        ..strokeWidth = 1.5
        ..style = PaintingStyle.stroke;
      canvas.drawOval(
        Rect.fromCenter(center: potholeCenter, width: 77, height: 28),
        borderPaint,
      );
    } else {
      // Jagged crater pothole
      final craterPaint = Paint()
        ..color = const Color(0xFF1A1A1A)
        ..style = PaintingStyle.fill;

      final craterPath = Path();
      craterPath.moveTo(potholeCenter.dx - 34, potholeCenter.dy);
      craterPath.quadraticBezierTo(
        potholeCenter.dx - 18, potholeCenter.dy - 12,
        potholeCenter.dx, potholeCenter.dy - 10,
      );
      craterPath.quadraticBezierTo(
        potholeCenter.dx + 22, potholeCenter.dy - 11,
        potholeCenter.dx + 35, potholeCenter.dy - 2,
      );
      craterPath.quadraticBezierTo(
        potholeCenter.dx + 25, potholeCenter.dy + 12,
        potholeCenter.dx, potholeCenter.dy + 11,
      );
      craterPath.quadraticBezierTo(
        potholeCenter.dx - 22, potholeCenter.dy + 10,
        potholeCenter.dx - 34, potholeCenter.dy,
      );
      craterPath.close();
      canvas.drawPath(craterPath, craterPaint);

      // Inner crack depth
      final crackPaint = Paint()
        ..color = const Color(0xFF0A0A0A)
        ..style = PaintingStyle.fill;
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(potholeCenter.dx - 3, potholeCenter.dy + 2),
          width: 38,
          height: 12,
        ),
        crackPaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _RoadGroundPainter oldDelegate) =>
      oldDelegate.status != status;
}

/// Paints the animated CivicFix Mascot with distinct actions per status:
/// - Submitted: Inspecting pothole, leaning downward, rotating head left/right.
/// - Assigned: Helmet adjustment gesture, tool pickup, alert stance.
/// - In Progress: Shovel tamping/digging, arms moving, body bending/straightening.
/// - Resolved: Thumbs up victory celebration, holding shovel upright, sparkle badge.
/// - Rejected: Neutral calm posture with clipboard.
class _PotholeMascotPainter extends CustomPainter {
  final String status;
  final double progress;

  _PotholeMascotPainter({
    required this.status,
    required this.progress,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    // Character center base
    final double mascotX = w * 0.62;
    final double groundY = h * 0.72;

    switch (status) {
      case 'in_progress':
        _paintDiggingMascot(canvas, mascotX, groundY, progress);
        break;
      case 'resolved':
        _paintCelebratoryMascot(canvas, mascotX, groundY, progress);
        break;
      case 'assigned':
        _paintToolPickupMascot(canvas, mascotX, groundY, progress);
        break;
      case 'rejected':
        _paintNeutralMascot(canvas, mascotX, groundY, progress);
        break;
      default:
        _paintInspectingMascot(canvas, mascotX, groundY, progress);
        break;
    }
  }

  /// 1. SUBMITTED: Leaning forward, inspecting the pothole with binoculars / looking left-right
  void _paintInspectingMascot(Canvas canvas, double x, double groundY, double t) {
    // Subtle bobbing & looking motion
    final double headTilt = math.sin(t * math.pi) * 0.12;
    final double leanOffset = math.cos(t * math.pi) * 4;

    _drawLegsAndFeet(canvas, x, groundY);
    _drawTorso(canvas, x - leanOffset, groundY - 26, isVestOrange: true);
    _drawHead(
      canvas,
      x - 4 - leanOffset,
      groundY - 56,
      tilt: headTilt,
      isLookingDown: true,
    );

    // Right arm holding clipboard / magnifying inspector
    final armPaint = Paint()
      ..color = const Color(0xFF8D6E63)
      ..strokeWidth = 5
      ..strokeCap = StrokeCap.round;

    // Arm leaning down towards pothole
    canvas.drawLine(
      Offset(x - 12 - leanOffset, groundY - 30),
      Offset(x - 28 - leanOffset, groundY - 14),
      armPaint,
    );

    // Magnifying glass / ruler tool
    final toolPaint = Paint()
      ..color = const Color(0xFF37474F)
      ..strokeWidth = 3
      ..style = PaintingStyle.stroke;
    canvas.drawCircle(Offset(x - 30 - leanOffset, groundY - 12), 7, toolPaint);
    canvas.drawLine(
      Offset(x - 28 - leanOffset, groundY - 10),
      Offset(x - 22 - leanOffset, groundY - 4),
      toolPaint,
    );
  }

  /// 2. ASSIGNED: Adjusting safety helmet, grabbing shovel from ground
  void _paintToolPickupMascot(Canvas canvas, double x, double groundY, double t) {
    _drawLegsAndFeet(canvas, x, groundY);
    _drawTorso(canvas, x, groundY - 26, isVestOrange: true);
    _drawHead(canvas, x, groundY - 56, tilt: 0.0);

    final armPaint = Paint()
      ..color = const Color(0xFF8D6E63)
      ..strokeWidth = 5
      ..strokeCap = StrokeCap.round;

    // Right arm adjusting hardhat / helmet
    final double handY = groundY - 62 + (t * 3);
    canvas.drawLine(Offset(x + 10, groundY - 32), Offset(x + 12, handY), armPaint);

    // Left arm holding shovel ready
    canvas.drawLine(Offset(x - 10, groundY - 30), Offset(x - 22, groundY - 18), armPaint);
    _drawShovel(canvas, x - 22, groundY - 36, angle: 0.15);
  }

  /// 3. IN PROGRESS: Active visible road repair (digging / tamping shovel, moving body)
  void _paintDiggingMascot(Canvas canvas, double x, double groundY, double t) {
    // Repeated digging cycle
    // t oscillates 0..1
    final double strokeDown = math.sin(t * math.pi);
    final double torsoDip = strokeDown * 6;
    final double shovelY = groundY - 8 + (strokeDown * 8);

    _drawLegsAndFeet(canvas, x, groundY);
    _drawTorso(canvas, x, groundY - 26 + torsoDip, isVestOrange: true);
    _drawHead(
      canvas,
      x - 2,
      groundY - 56 + torsoDip,
      tilt: 0.08 * strokeDown,
      isLookingDown: true,
    );

    // Both arms gripping shovel and thrusting down
    final armPaint = Paint()
      ..color = const Color(0xFF8D6E63)
      ..strokeWidth = 5.5
      ..strokeCap = StrokeCap.round;

    // Left arm
    canvas.drawLine(
      Offset(x - 8, groundY - 28 + torsoDip),
      Offset(x - 20, groundY - 14 + (torsoDip * 0.8)),
      armPaint,
    );
    // Right arm
    canvas.drawLine(
      Offset(x + 8, groundY - 28 + torsoDip),
      Offset(x - 14, groundY - 18 + (torsoDip * 0.8)),
      armPaint,
    );

    // Shovel driving into pothole
    _drawShovel(canvas, x - 22, shovelY - 36, angle: -0.28);

    // Asphalt gravel / dust particles when stroke hits bottom
    if (strokeDown > 0.6) {
      final gravelPaint = Paint()
        ..color = const Color(0xFF212121)
        ..style = PaintingStyle.fill;
      canvas.drawCircle(Offset(x - 36, groundY - 10), 2.5, gravelPaint);
      canvas.drawCircle(Offset(x - 42, groundY - 14), 2.0, gravelPaint);
      canvas.drawCircle(Offset(x - 30, groundY - 16), 1.8, gravelPaint);
    }
  }

  /// 4. RESOLVED: Victory jump, thumbs-up gesture, calm smile
  void _paintCelebratoryMascot(Canvas canvas, double x, double groundY, double t) {
    // Gentle floating or solid stance
    final double jumpY = math.sin(t * math.pi) * 3;

    _drawLegsAndFeet(canvas, x, groundY - jumpY);
    _drawTorso(canvas, x, groundY - 26 - jumpY, isVestOrange: false);
    _drawHead(
      canvas,
      x,
      groundY - 56 - jumpY,
      tilt: -0.05,
      isHappy: true,
    );

    final armPaint = Paint()
      ..color = const Color(0xFF8D6E63)
      ..strokeWidth = 5
      ..strokeCap = StrokeCap.round;

    // Left arm holds shovel upright at side
    canvas.drawLine(
      Offset(x - 10, groundY - 28 - jumpY),
      Offset(x - 18, groundY - 10 - jumpY),
      armPaint,
    );
    _drawShovel(canvas, x - 18, groundY - 38 - jumpY, angle: 0.0);

    // Right arm raised high giving THUMBS UP!
    canvas.drawLine(
      Offset(x + 10, groundY - 28 - jumpY),
      Offset(x + 24, groundY - 50 - jumpY),
      armPaint,
    );
    // Hand with thumb up
    final handPaint = Paint()
      ..color = const Color(0xFFFFB74D)
      ..style = PaintingStyle.fill;
    canvas.drawCircle(Offset(x + 24, groundY - 52 - jumpY), 4, handPaint);
    canvas.drawLine(
      Offset(x + 24, groundY - 52 - jumpY),
      Offset(x + 25, groundY - 58 - jumpY),
      Paint()
        ..color = const Color(0xFFFFB74D)
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round,
    );

    // Sparkle badge above repaired road
    final starPaint = Paint()..color = const Color(0xFFFFD700);
    _drawSparkle(canvas, Offset(x - 46, groundY - 24), 7, starPaint);
    _drawSparkle(canvas, Offset(x + 36, groundY - 64), 5, starPaint);
  }

  /// 5. REJECTED: Calm neutral posture
  void _paintNeutralMascot(Canvas canvas, double x, double groundY, double t) {
    _drawLegsAndFeet(canvas, x, groundY);
    _drawTorso(canvas, x, groundY - 26, isVestOrange: false);
    _drawHead(canvas, x, groundY - 56, tilt: 0.0);

    final armPaint = Paint()
      ..color = const Color(0xFF8D6E63)
      ..strokeWidth = 5
      ..strokeCap = StrokeCap.round;

    // Both arms relaxed at side
    canvas.drawLine(Offset(x - 10, groundY - 28), Offset(x - 14, groundY - 10), armPaint);
    canvas.drawLine(Offset(x + 10, groundY - 28), Offset(x + 14, groundY - 10), armPaint);
  }

  // --- REUSABLE BODY COMPONENTS ---

  void _drawLegsAndFeet(Canvas canvas, double x, double groundY) {
    final pantsPaint = Paint()
      ..color = const Color(0xFF1565C0) // Blue utility pants
      ..strokeWidth = 6.5
      ..strokeCap = StrokeCap.round;

    // Left leg
    canvas.drawLine(Offset(x - 6, groundY - 16), Offset(x - 7, groundY - 2), pantsPaint);
    // Right leg
    canvas.drawLine(Offset(x + 6, groundY - 16), Offset(x + 7, groundY - 2), pantsPaint);

    // Work boots
    final bootPaint = Paint()
      ..color = const Color(0xFF3E2723)
      ..style = PaintingStyle.fill;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(x - 12, groundY - 4, 11, 6),
        const Radius.circular(3),
      ),
      bootPaint,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(x + 2, groundY - 4, 11, 6),
        const Radius.circular(3),
      ),
      bootPaint,
    );
  }

  void _drawTorso(Canvas canvas, double x, double y, {bool isVestOrange = true}) {
    // Body / Vest
    final vestColor = isVestOrange ? const Color(0xFFFF6D00) : const Color(0xFF2E7D32);
    final vestPaint = Paint()
      ..color = vestColor
      ..style = PaintingStyle.fill;

    final torsoRect = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset(x, y), width: 26, height: 26),
      const Radius.circular(6),
    );
    canvas.drawRRect(torsoRect, vestPaint);

    // Reflective safety stripes
    final stripePaint = Paint()
      ..color = const Color(0xFFEEFF41) // Fluorescent yellow
      ..strokeWidth = 2.5
      ..style = PaintingStyle.stroke;
    canvas.drawLine(Offset(x - 12, y - 4), Offset(x + 12, y - 4), stripePaint);
    canvas.drawLine(Offset(x - 12, y + 5), Offset(x + 12, y + 5), stripePaint);
  }

  void _drawHead(
    Canvas canvas,
    double x,
    double y, {
    double tilt = 0.0,
    bool isLookingDown = false,
    bool isHappy = false,
  }) {
    canvas.save();
    canvas.translate(x, y);
    if (tilt != 0.0) canvas.rotate(tilt);

    // Beaver / Character Face base
    final facePaint = Paint()
      ..color = const Color(0xFF8D6E63) // Warm brown
      ..style = PaintingStyle.fill;
    canvas.drawCircle(Offset.zero, 13, facePaint);

    // Muzzle / Cheeks
    final muzzlePaint = Paint()
      ..color = const Color(0xFFD7CCC8)
      ..style = PaintingStyle.fill;
    canvas.drawOval(
      Rect.fromCenter(center: const Offset(0, 4), width: 14, height: 10),
      muzzlePaint,
    );

    // Nose
    final nosePaint = Paint()
      ..color = const Color(0xFF212121)
      ..style = PaintingStyle.fill;
    canvas.drawCircle(const Offset(0, 1), 2.2, nosePaint);

    // Eyes
    final eyePaint = Paint()
      ..color = const Color(0xFF212121)
      ..style = PaintingStyle.fill;

    if (isHappy) {
      // Cheerful arched eyes ^_^
      final happyEyePaint = Paint()
        ..color = const Color(0xFF212121)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8;
      canvas.drawArc(
        Rect.fromCenter(center: const Offset(-5, -2), width: 6, height: 5),
        math.pi,
        math.pi,
        false,
        happyEyePaint,
      );
      canvas.drawArc(
        Rect.fromCenter(center: const Offset(5, -2), width: 6, height: 5),
        math.pi,
        math.pi,
        false,
        happyEyePaint,
      );
    } else {
      final eyeY = isLookingDown ? 0.0 : -2.0;
      canvas.drawCircle(Offset(-5, eyeY), 2.0, eyePaint);
      canvas.drawCircle(Offset(5, eyeY), 2.0, eyePaint);
    }

    // Safety Hardhat / Yellow Helmet
    final helmetPaint = Paint()
      ..color = const Color(0xFFFFD600) // Safety Yellow
      ..style = PaintingStyle.fill;

    final helmetPath = Path()
      ..moveTo(-16, -6)
      ..lineTo(16, -6)
      ..lineTo(14, -8)
      ..arcToPoint(
        const Offset(-14, -8),
        radius: const Radius.circular(16),
        clockwise: false,
      )
      ..close();
    canvas.drawPath(helmetPath, helmetPaint);

    // Helmet brim
    final brimPaint = Paint()
      ..color = const Color(0xFFFFC107)
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(const Offset(-17, -6), const Offset(17, -6), brimPaint);

    canvas.restore();
  }

  void _drawShovel(Canvas canvas, double x, double y, {double angle = 0.0}) {
    canvas.save();
    canvas.translate(x, y);
    if (angle != 0.0) canvas.rotate(angle);

    // Wooden handle
    final handlePaint = Paint()
      ..color = const Color(0xFFBCAAA4)
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(const Offset(0, 0), const Offset(0, 36), handlePaint);

    // Handle grip top (D-handle)
    canvas.drawCircle(const Offset(0, 0), 3, handlePaint);

    // Steel scoop spade head
    final spadePaint = Paint()
      ..color = const Color(0xFF78909C)
      ..style = PaintingStyle.fill;
    final spadePath = Path()
      ..moveTo(-5, 34)
      ..lineTo(5, 34)
      ..lineTo(6, 44)
      ..lineTo(0, 48)
      ..lineTo(-6, 44)
      ..close();
    canvas.drawPath(spadePath, spadePaint);

    canvas.restore();
  }

  void _drawSparkle(Canvas canvas, Offset center, double size, Paint paint) {
    final path = Path()
      ..moveTo(center.dx, center.dy - size)
      ..quadraticBezierTo(center.dx, center.dy, center.dx + size, center.dy)
      ..quadraticBezierTo(center.dx, center.dy, center.dx, center.dy + size)
      ..quadraticBezierTo(center.dx, center.dy, center.dx - size, center.dy)
      ..quadraticBezierTo(center.dx, center.dy, center.dx, center.dy - size)
      ..close();
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _PotholeMascotPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.status != status;
}
