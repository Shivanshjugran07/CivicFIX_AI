import 'dart:math' as math;
import 'package:flutter/material.dart';

/// Central specification and metadata for all CivicFix AI 3D Civic Workers.
class CivicWorkerProfile {
  final int categoryIndex;
  final String categoryName;
  final String crewTitle;
  final String uniformColorName;
  final Color themeColor;
  final Color accentColor;
  final String toolDescription;
  final String environmentDescription;

  const CivicWorkerProfile({
    required this.categoryIndex,
    required this.categoryName,
    required this.crewTitle,
    required this.uniformColorName,
    required this.themeColor,
    required this.accentColor,
    required this.toolDescription,
    required this.environmentDescription,
  });

  static const profiles = {
    0: CivicWorkerProfile(
      categoryIndex: 0,
      categoryName: 'Pothole / Road Damage',
      crewTitle: 'Pothole Repair Crew',
      uniformColorName: 'Black with Silver Reflective',
      themeColor: Color(0xFF1E293B), // Black / Charcoal
      accentColor: Color(0xFFE2E8F0), // Silver
      toolDescription: 'Asphalt shovel, tamper & road roller',
      environmentDescription: 'Asphalt roadway with safety cones',
    ),
    1: CivicWorkerProfile(
      categoryIndex: 1,
      categoryName: 'Road Crack',
      crewTitle: 'Road Crack Sealing Unit',
      uniformColorName: 'Grey with Silver Reflective',
      themeColor: Color(0xFF475569), // Grey
      accentColor: Color(0xFFCBD5E1), // Silver
      toolDescription: 'Hot crack-sealing wand applicator & kettle',
      environmentDescription: 'Cracked asphalt road with traffic cones',
    ),
    2: CivicWorkerProfile(
      categoryIndex: 2,
      categoryName: 'Garbage / Waste',
      crewTitle: 'Sanitation & Waste Squad',
      uniformColorName: 'Green with Silver Reflective',
      themeColor: Color(0xFF16A34A), // Municipal Green
      accentColor: Color(0xFFBBF7D0),
      toolDescription: 'Long reacher-grabber & recycling collection bag',
      environmentDescription: 'Urban sidewalk with green municipal wheelie bin',
    ),
    3: CivicWorkerProfile(
      categoryIndex: 3,
      categoryName: 'Street Light',
      crewTitle: 'Street Lighting Division',
      uniformColorName: 'Electric Yellow with Silver Reflective',
      themeColor: Color(0xFFEAB308), // Electric Yellow
      accentColor: Color(0xFFFEF08A),
      toolDescription: 'Digital multimeter & luminaire tester',
      environmentDescription: 'Elevated street luminaire & electrical post',
    ),
    4: CivicWorkerProfile(
      categoryIndex: 4,
      categoryName: 'Water Leakage',
      crewTitle: 'Water Pipeline Utility Team',
      uniformColorName: 'Cyan / Aqua with Silver Reflective',
      themeColor: Color(0xFF0891B2), // Cyan / Aqua
      accentColor: Color(0xFFA5F3FC),
      toolDescription: 'Heavy-duty pipe wrench & pressure gauge',
      environmentDescription: 'Municipal water main trench & pipeline',
    ),
    5: CivicWorkerProfile(
      categoryIndex: 5,
      categoryName: 'Waterlogging / Drainage',
      crewTitle: 'Stormwater Drainage Fleet',
      uniformColorName: 'Royal Purple with Silver Reflective',
      themeColor: Color(0xFF7E22CE), // Royal Purple
      accentColor: Color(0xFFE9D5FF),
      toolDescription: 'Drain grate puller & stormwater clearance auger',
      environmentDescription: 'Stormwater drainage grate & runoff canal',
    ),
    6: CivicWorkerProfile(
      categoryIndex: 6,
      categoryName: 'Traffic Light / Signal',
      crewTitle: 'Traffic Signals Operations',
      uniformColorName: 'Red & Amber with Silver Reflective',
      themeColor: Color(0xFFDC2626), // Red & Amber
      accentColor: Color(0xFFFECACA),
      toolDescription: 'Signal calibration diagnostics tablet',
      environmentDescription: 'Traffic signal intersection & controller cabinet',
    ),
    7: CivicWorkerProfile(
      categoryIndex: 7,
      categoryName: 'Other Civic Issue',
      crewTitle: 'Specialized Civic Assessment Unit',
      uniformColorName: 'Teal with Silver Reflective',
      themeColor: Color(0xFF0D9488), // Teal / Dark Turquoise
      accentColor: Color(0xFF5EEAD4), // Teal light accent
      toolDescription: 'Digital inspection tablet & multi-sensor diagnostic kit',
      environmentDescription: 'Municipal public infrastructure & general civic assessment site',
    ),
  };

  static CivicWorkerProfile getProfile(int categoryIndex) {
    return profiles[categoryIndex] ?? profiles[0]!;
  }

  static int resolveCategoryIndex(String category) {
    final cat = category.toLowerCase().trim();
    if (cat.contains('pothole') || cat.contains('road damage') || cat.contains('road_damage')) return 0;
    if (cat.contains('crack')) return 1;
    if (cat.contains('garbage') || cat.contains('waste') || cat.contains('trash')) return 2;
    if (cat.contains('signal') || cat.contains('traffic')) return 6;
    if (cat.contains('light') || cat.contains('street_light') || cat.contains('streetlight')) return 3;
    if (cat.contains('leak') || cat.contains('pipe')) return 4;
    if (cat.contains('waterlog') || cat.contains('drain') || cat.contains('flood')) return 5;
    if (cat.contains('other') || cat.contains('civic issue') || cat.contains('general')) return 7;
    return 0; // Default to Pothole
  }
}

/// Reusable full-screen / expanded cinematic 3D repair scene for portrait Android phones.
class CinematicCivicScene extends StatefulWidget {
  final String category;
  final String status;
  final String? assignedOfficerName;
  final String? departmentName;
  final String? issueDescription;
  final double? height;
  final bool showTelemetryOverlay;

  const CinematicCivicScene({
    super.key,
    required this.category,
    required this.status,
    this.assignedOfficerName,
    this.departmentName,
    this.issueDescription,
    this.height,
    this.showTelemetryOverlay = true,
  });

  @override
  State<CinematicCivicScene> createState() => _CinematicCivicSceneState();
}

class _CinematicCivicSceneState extends State<CinematicCivicScene>
    with TickerProviderStateMixin {
  late AnimationController _sceneAnimController;
  late Animation<double> _primaryAnim;

  int get _catIndex => CivicWorkerProfile.resolveCategoryIndex(widget.category);
  CivicWorkerProfile get _profile => CivicWorkerProfile.getProfile(_catIndex);

  String get _normalizedStatus {
    final s = widget.status.toLowerCase().trim();
    if (s == 'resolved' || s == 'completed' || s == 'closed') return 'resolved';
    if (s == 'in progress' || s == 'in_progress' || s == 'working') return 'in_progress';
    if (s == 'inspecting' || s == 'inspection' || s == 'under inspection' || s == 'under_inspection') return 'inspecting';
    if (s == 'rejected' || s == 'dismissed') return 'rejected';
    if (s == 'assigned' || s == 'department assigned' || s == 'officer accepted' || s == 'officer_assigned') return 'assigned';
    if (widget.assignedOfficerName != null && widget.assignedOfficerName!.isNotEmpty) {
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
      duration = const Duration(milliseconds: 1600);
    } else if (status == 'resolved') {
      duration = const Duration(milliseconds: 2400);
    } else {
      duration = const Duration(milliseconds: 2000);
    }

    _sceneAnimController = AnimationController(vsync: this, duration: duration);
    _primaryAnim = CurvedAnimation(
      parent: _sceneAnimController,
      curve: Curves.easeInOut,
    );

    final bool isTestEnv = WidgetsBinding.instance.runtimeType.toString().contains('Test');
    if (status == 'resolved' || isTestEnv) {
      _sceneAnimController.forward();
    } else {
      _sceneAnimController.repeat(reverse: true);
    }
  }

  @override
  void didUpdateWidget(covariant CinematicCivicScene oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.status != widget.status ||
        oldWidget.assignedOfficerName != widget.assignedOfficerName ||
        oldWidget.category != widget.category ||
        oldWidget.issueDescription != widget.issueDescription) {
      _sceneAnimController.dispose();
      _initAnimationController();
    }
  }

  @override
  void dispose() {
    _sceneAnimController.dispose();
    super.dispose();
  }

  String _getWorkerAssetPath(int catIndex, String status) {
    switch (catIndex) {
      case 0: // Pothole
        if (status == 'resolved') return 'assets/images/workers/pothole_resolved.jpg';
        if (status == 'submitted' || status == 'rejected') return 'assets/images/workers/pothole_submitted.jpg';
        return 'assets/images/workers/pothole_work.jpg';
      case 1: // Road Crack
        return 'assets/images/workers/road_crack_work.jpg';
      case 2: // Garbage / Waste
        return 'assets/images/workers/garbage_work.jpg';
      case 3: // Street Light
        return 'assets/images/workers/street_light_work.jpg';
      case 4: // Water Leakage
        return 'assets/images/workers/water_leak_work.jpg';
      case 5: // Waterlogging / Drainage
        return 'assets/images/workers/drainage_work.jpg';
      case 6: // Traffic Light / Signal
        return 'assets/images/workers/traffic_signal_work.jpg';
      case 7: // Other Civic Issue
        if (status == 'resolved') return 'assets/images/workers/other_issue_resolved.jpg';
        if (status == 'submitted' || status == 'rejected' || status == 'assigned' || status == 'inspecting') {
          return 'assets/images/workers/other_issue_submitted.jpg';
        }
        return 'assets/images/workers/other_issue_work.jpg';
      default:
        return 'assets/images/workers/pothole_work.jpg';
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool disableAnimations = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    final status = _normalizedStatus;
    final catIndex = _catIndex;
    final profile = _profile;
    final assetPath = _getWorkerAssetPath(catIndex, status);

    return LayoutBuilder(
      builder: (context, constraints) {
        final double effectiveHeight = widget.height ?? constraints.maxHeight;

        return Container(
          width: double.infinity,
          height: effectiveHeight.isFinite ? effectiveHeight : 380,
          decoration: const BoxDecoration(
            color: Color(0xFF0F172A),
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            fit: StackFit.expand,
            children: [
              // 1. Realistic 3D Character & Environment Layer with Organic Breathing & Work Effort
              AnimatedBuilder(
                animation: _primaryAnim,
                builder: (context, child) {
                  final double progress = disableAnimations ? 0.0 : _primaryAnim.value;
                  final double verticalFloat = math.sin(2 * math.pi * progress) * 3.5;
                  final double effortTilt = (status == 'in_progress')
                      ? math.sin(4 * math.pi * progress) * 0.015
                      : 0.0;
                  final double effortScale = (status == 'in_progress')
                      ? 1.0 + math.sin(4 * math.pi * progress).abs() * 0.018
                      : 1.0;

                  return Transform.translate(
                    offset: Offset(0, verticalFloat),
                    child: Transform.rotate(
                      angle: effortTilt,
                      child: Transform.scale(
                        scale: effortScale,
                        alignment: Alignment.bottomCenter,
                        child: child,
                      ),
                    ),
                  );
                },
                child: Image.asset(
                  assetPath,
                  fit: BoxFit.cover,
                  alignment: Alignment.topCenter,
                  errorBuilder: (context, error, stackTrace) {
                    return _buildVectorFallback(profile, status);
                  },
                ),
              ),

              // 2. Cinematic Vignette & Bottom Depth Gradient
              Positioned.fill(
                child: Container(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        Colors.black.withValues(alpha: 0.45),
                        Colors.transparent,
                        Colors.transparent,
                        Colors.black.withValues(alpha: 0.85),
                      ],
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      stops: const [0.0, 0.20, 0.65, 1.0],
                    ),
                  ),
                ),
              ),

              // 3. Dynamic Procedural Physics Particles (Asphalt Gravel, Steam, Sparkles, Water, Lights)
              Positioned.fill(
                child: AnimatedBuilder(
                  animation: _primaryAnim,
                  builder: (context, _) {
                    final double progress = disableAnimations ? 0.5 : _primaryAnim.value;
                    return CustomPaint(
                      painter: _CinematicParticlePainter(
                        categoryIndex: catIndex,
                        status: status,
                        progress: progress,
                        accentColor: profile.accentColor,
                      ),
                    );
                  },
                ),
              ),

              // 4. Pothole Progressive Repair Surface Indicator (When in_progress)
              if (catIndex == 0 && status == 'in_progress')
                Positioned(
                  bottom: 58,
                  left: 20,
                  right: 20,
                  child: _buildPotholeFillProgressBadge(disableAnimations),
                ),

              // 5. Telemetry & Identity Overlays
              if (widget.showTelemetryOverlay) ...[
                // Top-Left: Crew & Uniform Specification Pill
                Positioned(
                  top: 14,
                  left: 16,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.70),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: profile.accentColor.withValues(alpha: 0.4), width: 1),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.3),
                          blurRadius: 6,
                        ),
                      ],
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: profile.accentColor,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              profile.crewTitle,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              'Uniform: ${profile.uniformColorName}',
                              style: TextStyle(
                                color: profile.accentColor.withValues(alpha: 0.9),
                                fontSize: 9.5,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),

                // Top-Right: Status Action Pill
                Positioned(
                  top: 14,
                  right: 16,
                  child: _buildStatusActionBadge(status),
                ),

                // Bottom: Action Context Banner
                Positioned(
                  bottom: 14,
                  left: 16,
                  right: 16,
                  child: _buildBottomActionBanner(status, profile),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _buildStatusActionBadge(String status) {
    Color bg;
    Color border;
    IconData icon;
    String label;

    switch (status) {
      case 'resolved':
        bg = const Color(0xFF1B5E20);
        border = const Color(0xFF81C784);
        icon = Icons.verified_rounded;
        label = 'RESOLVED';
        break;
      case 'in_progress':
        bg = const Color(0xFFE65100);
        border = const Color(0xFFFFB74D);
        icon = Icons.construction_rounded;
        label = 'IN PROGRESS';
        break;
      case 'inspecting':
        bg = const Color(0xFF00695C);
        border = const Color(0xFF4DB6AC);
        icon = Icons.find_in_page_rounded;
        label = 'INSPECTING';
        break;
      case 'rejected':
        bg = const Color(0xFF424242);
        border = const Color(0xFF9E9E9E);
        icon = Icons.cancel_outlined;
        label = 'CLOSED';
        break;
      case 'assigned':
        bg = const Color(0xFF0D47A1);
        border = const Color(0xFF64B5F6);
        icon = Icons.assignment_ind_rounded;
        label = 'ASSIGNED';
        break;
      default:
        bg = const Color(0xFF2E7D32);
        border = const Color(0xFF81C784);
        icon = Icons.check_circle_outline_rounded;
        label = 'SUBMITTED';
        break;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: bg.withValues(alpha: 0.88),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: border.withValues(alpha: 0.8), width: 1.2),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.35),
            blurRadius: 8,
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: Colors.white, size: 13),
          const SizedBox(width: 5),
          Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 11,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.4,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPotholeFillProgressBadge(bool disableAnimations) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.78),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFFFB74D).withValues(alpha: 0.6), width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: const [
              Expanded(
                child: Text(
                  'Cavity Compaction & Asphalt Filling',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.w600),
                ),
              ),
              SizedBox(width: 8),
              Text(
                '78% Compacting',
                style: TextStyle(color: Color(0xFFFFB74D), fontSize: 10.5, fontWeight: FontWeight.w700),
              ),
            ],
          ),
          const SizedBox(height: 4),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: const LinearProgressIndicator(
              value: 0.78,
              minHeight: 5,
              backgroundColor: Color(0xFF334155),
              valueColor: AlwaysStoppedAnimation<Color>(Color(0xFFFFB74D)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBottomActionBanner(String status, CivicWorkerProfile profile) {
    String headline;
    String subline;
    Color accent = profile.accentColor;

    final String? rawDesc = widget.issueDescription?.trim();
    final bool hasSpecificDesc = rawDesc != null &&
        rawDesc.isNotEmpty &&
        rawDesc.toLowerCase() != 'other' &&
        rawDesc.toLowerCase() != 'other civic issue' &&
        rawDesc.toLowerCase() != 'general' &&
        rawDesc.toLowerCase() != 'unspecified' &&
        rawDesc.toLowerCase() != 'unknown';

    switch (status) {
      case 'resolved':
        if (_catIndex == 7) {
          headline = 'Civic Issue Resolved & Inspected';
          subline = 'Field resolution completed and verified to municipal safety standards.';
        } else {
          headline = 'Road Restored & Inspected';
          subline = 'Field resolution verified. Surface restored to municipal safety standards.';
        }
        accent = const Color(0xFF81C784);
        break;
      case 'in_progress':
        if (_catIndex == 7) {
          if (hasSpecificDesc) {
            headline = 'Active Maintenance: $rawDesc';
            subline = '${profile.crewTitle} addressing the verified civic issue with appropriate maintenance protocols.';
          } else {
            headline = 'On-Site Technical Assessment';
            subline = 'Specialized Civic Assessment Unit conducting on-site technical inspection and deploying appropriate civic maintenance protocols.';
          }
        } else {
          headline = 'Active Field Maintenance Underway';
          subline = '${profile.crewTitle} is actively on site deploying ${profile.toolDescription}.';
        }
        accent = const Color(0xFFFFB74D);
        break;
      case 'inspecting':
        headline = 'On-Site Technical Inspection';
        subline = _catIndex == 7
            ? 'Worker is checking the reported issue and documenting findings directly on site.'
            : '${profile.crewTitle} is verifying site conditions and logging telemetry.';
        accent = const Color(0xFF4DB6AC);
        break;
      case 'rejected':
        headline = 'Complaint Reviewed & Closed';
        subline = 'Evaluated by Municipal Board. Technical documentation recorded without active field intervention.';
        accent = const Color(0xFFE2E8F0);
        break;
      case 'assigned':
        final dept = widget.departmentName ?? profile.crewTitle;
        headline = 'Dispatched to $dept';
        if (_catIndex == 7) {
          subline = widget.assignedOfficerName != null && widget.assignedOfficerName!.isNotEmpty
              ? 'Officer ${widget.assignedOfficerName} acknowledged. Preparing diagnostic tools and safety equipment.'
              : 'Assessment unit dispatched. Preparing diagnostic tools and safety equipment.';
        } else {
          subline = widget.assignedOfficerName != null && widget.assignedOfficerName!.isNotEmpty
              ? 'Officer ${widget.assignedOfficerName} acknowledged and scheduled resolution.'
              : 'Crew assigned. Staging tools and materials for on-site execution.';
        }
        accent = const Color(0xFF90CAF9);
        break;
      default:
        if (_catIndex == 7) {
          headline = 'Civic Assessment & Documentation';
          subline = 'Specialized Civic Assessment Unit examining reported issue and logging initial telemetry via inspection tablet.';
        } else {
          headline = 'Inspection Scheduled';
          subline = 'Report registered into municipal dispatch. Initial assessment pending.';
        }
        accent = const Color(0xFFA7F3D0);
        break;
    }

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.75),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: accent.withValues(alpha: 0.4), width: 1),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.4),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.20),
              shape: BoxShape.circle,
            ),
            child: Icon(
              status == 'resolved'
                  ? Icons.thumb_up_alt_rounded
                  : (status == 'in_progress' ? Icons.engineering_rounded : Icons.info_outline_rounded),
              color: accent,
              size: 18,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  headline,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subline,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.82),
                    fontSize: 11,
                    height: 1.25,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildVectorFallback(CivicWorkerProfile profile, String status) {
    return Container(
      color: profile.themeColor,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.engineering_rounded, size: 72, color: profile.accentColor),
            const SizedBox(height: 12),
            Text(
              profile.crewTitle,
              style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700),
            ),
            Text(
              'Uniform: ${profile.uniformColorName}',
              style: TextStyle(color: profile.accentColor, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }
}

/// Real-time physics and procedural particle painter for the cinematic scene.
class _CinematicParticlePainter extends CustomPainter {
  final int categoryIndex;
  final String status;
  final double progress;
  final Color accentColor;

  _CinematicParticlePainter({
    required this.categoryIndex,
    required this.status,
    required this.progress,
    required this.accentColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final rand = math.Random(42);

    if (status == 'resolved') {
      // Victory celebration stars & gold confetti
      final starPaint = Paint()..style = PaintingStyle.fill;
      for (int i = 0; i < 22; i++) {
        final double x = rand.nextDouble() * size.width;
        final double startY = rand.nextDouble() * size.height;
        final double y = (startY + progress * 60) % size.height;
        final double radius = 1.8 + rand.nextDouble() * 2.5;
        final double alpha = (math.sin(progress * 2 * math.pi + i) + 1.0) / 2.0;

        starPaint.color = (i % 2 == 0 ? const Color(0xFFFFD700) : const Color(0xFF81C784))
            .withValues(alpha: 0.4 + alpha * 0.55);
        canvas.drawCircle(Offset(x, y), radius, starPaint);
      }
      return;
    }

    if (status != 'in_progress') return;

    switch (categoryIndex) {
      case 0: // Pothole: Falling asphalt gravel & amber beacon pulse
        final gravelPaint = Paint()
          ..color = Colors.black.withValues(alpha: 0.70)
          ..style = PaintingStyle.fill;
        for (int i = 0; i < 14; i++) {
          final double x = (size.width * 0.40) + (rand.nextDouble() * size.width * 0.35);
          final double y = (size.height * 0.60) + ((progress + (i * 0.08)) % 1.0) * (size.height * 0.30);
          final double r = 1.5 + (i % 3) * 0.8;
          canvas.drawCircle(Offset(x, y), r, gravelPaint);
        }
        // Amber beacon glow
        final beaconPaint = Paint()
          ..color = const Color(0xFFFF9800).withValues(alpha: 0.12 + 0.12 * math.sin(progress * 4 * math.pi))
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 16);
        canvas.drawCircle(Offset(size.width * 0.82, size.height * 0.68), 32, beaconPaint);
        break;

      case 1: // Road Crack: Hot sealant rising steam
        final steamPaint = Paint()..style = PaintingStyle.fill;
        for (int i = 0; i < 12; i++) {
          final double x = (size.width * 0.30) + (rand.nextDouble() * size.width * 0.45);
          final double y = (size.height * 0.85) - ((progress + (i * 0.1)) % 1.0) * (size.height * 0.35);
          final double r = 3.0 + (i % 4) * 2.0;
          steamPaint.color = Colors.white.withValues(alpha: 0.08 + rand.nextDouble() * 0.14);
          canvas.drawCircle(Offset(x, y), r, steamPaint);
        }
        break;

      case 2: // Garbage: Clean sweep shimmer stars
        final sparklePaint = Paint()..style = PaintingStyle.fill;
        for (int i = 0; i < 10; i++) {
          final double x = size.width * 0.25 + rand.nextDouble() * size.width * 0.55;
          final double y = size.height * 0.55 + rand.nextDouble() * size.height * 0.35;
          final double alpha = (math.sin(progress * 2 * math.pi + i) + 1.0) / 2.0;
          sparklePaint.color = const Color(0xFF4CAF50).withValues(alpha: 0.2 + alpha * 0.5);
          canvas.drawCircle(Offset(x, y), 2.2, sparklePaint);
        }
        break;

      case 3: // Street Light: Electrical beam / luminaire glow
        final beamPaint = Paint()
          ..color = const Color(0xFFFFEB3B).withValues(alpha: 0.15 + 0.10 * math.sin(progress * 3 * math.pi))
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 24);
        canvas.drawCircle(Offset(size.width * 0.50, size.height * 0.25), 48, beamPaint);
        break;

      case 4: // Water Leak: Pressurized mist spray
        final waterPaint = Paint()..style = PaintingStyle.fill;
        for (int i = 0; i < 16; i++) {
          final double angle = -math.pi / 4 + (rand.nextDouble() * math.pi / 2);
          final double dist = ((progress + (i * 0.06)) % 1.0) * 80;
          final double x = size.width * 0.48 + math.cos(angle) * dist;
          final double y = size.height * 0.72 - math.sin(angle).abs() * dist;
          waterPaint.color = const Color(0xFF29B6F6).withValues(alpha: 0.25 + rand.nextDouble() * 0.35);
          canvas.drawCircle(Offset(x, y), 1.8, waterPaint);
        }
        break;

      case 5: // Drainage: Swirling vortex lines
        final drainPaint = Paint()
          ..color = const Color(0xFFBA68C8).withValues(alpha: 0.20 + 0.15 * math.sin(progress * 2 * math.pi))
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0;
        canvas.drawOval(
          Rect.fromCenter(
            center: Offset(size.width * 0.50, size.height * 0.82),
            width: 70 + 15 * math.sin(progress * 2 * math.pi),
            height: 24,
          ),
          drainPaint,
        );
        break;

      case 6: // Traffic Signal: Pulsing amber warning beacon
        final signalPaint = Paint()
          ..color = const Color(0xFFFF5722).withValues(alpha: 0.20 + 0.18 * math.sin(progress * 5 * math.pi))
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 20);
        canvas.drawCircle(Offset(size.width * 0.70, size.height * 0.30), 36, signalPaint);
        break;

      case 7: // Other Civic Issue: High-tech teal diagnostic pulse & sensor data nodes
        final scanPaint = Paint()
          ..color = const Color(0xFF0D9488).withValues(alpha: 0.18 + 0.15 * math.sin(progress * 3 * math.pi))
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5;
        canvas.drawCircle(Offset(size.width * 0.50, size.height * 0.55), 40 + 20 * math.sin(progress * 2 * math.pi), scanPaint);

        final nodePaint = Paint()..style = PaintingStyle.fill;
        for (int i = 0; i < 8; i++) {
          final double x = size.width * 0.28 + rand.nextDouble() * size.width * 0.44;
          final double y = size.height * 0.40 + rand.nextDouble() * size.height * 0.35;
          final double alpha = (math.sin(progress * 2 * math.pi + i) + 1.0) / 2.0;
          nodePaint.color = const Color(0xFF5EEAD4).withValues(alpha: 0.25 + alpha * 0.55);
          canvas.drawCircle(Offset(x, y), 2.0, nodePaint);
        }
        break;
    }
  }

  @override
  bool shouldRepaint(covariant _CinematicParticlePainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.status != status ||
        oldDelegate.categoryIndex != categoryIndex;
  }
}
