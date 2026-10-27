import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../api_service.dart';
import '../core/theme/app_colors.dart';
import '../core/theme/app_text_styles.dart';
import '../core/theme/app_shadows.dart';
import '../main.dart' show slideFadeRoute;
import '../ml_verification_screen.dart';
import '../widgets/cinematic_civic_scene.dart';

/// Full-screen, cinematic 3D game-style repair experience for CivicFix AI.
/// Displays realistic category-specific 3D civic workers, authentic tools,
/// environments, progressive repair animations, and formal complaint tracking telemetry.
class CivicRepairExperienceScreen extends StatefulWidget {
  final String complaintId;
  final Complaint? initialComplaint;
  final Future<Complaint> Function(String)? customLoader;
  final String? issueDescription;

  const CivicRepairExperienceScreen({
    super.key,
    required this.complaintId,
    this.initialComplaint,
    this.customLoader,
    this.issueDescription,
  });

  @override
  State<CivicRepairExperienceScreen> createState() => _CivicRepairExperienceScreenState();
}

class _CivicRepairExperienceScreenState extends State<CivicRepairExperienceScreen> {
  late Future<Complaint> _complaintFuture;

  static const _stepOrder = [
    'Submitted',
    'AI Verified',
    'Department Assigned',
    'Officer Accepted',
    'In Progress',
    'Resolved',
  ];

  static const _stepDescriptions = [
    'Report received and registered in CivicFix.',
    'Category & road proximity verified by AI.',
    'Routed to designated municipal department.',
    'Field officer assigned and acknowledged.',
    'On-site resolution and maintenance underway.',
    'Issue verified and resolved by civic authorities.',
  ];

  @override
  void initState() {
    super.initState();
    _loadComplaint();
  }

  void _loadComplaint() {
    setState(() {
      if (widget.initialComplaint != null) {
        _complaintFuture = Future.value(widget.initialComplaint);
      } else if (widget.customLoader != null) {
        _complaintFuture = widget.customLoader!(widget.complaintId);
      } else {
        _complaintFuture = ApiService.getComplaintById(widget.complaintId);
      }
    });
  }

  int _doneStepCount(Complaint c) {
    int done = 2;
    if (c.assignedDepartmentName != null && c.assignedDepartmentName!.isNotEmpty) done = 3;
    if (c.assignedOfficerName != null && c.assignedOfficerName!.isNotEmpty) done = 4;
    final s = c.status.toLowerCase();
    if (s == 'in progress') done = 5;
    if (s == 'resolved' || s == 'completed' || s == 'closed') done = 6;
    return done;
  }

  String _formatDate(String? iso) {
    if (iso == null || iso.isEmpty) return '—';
    final dt = DateTime.tryParse(iso);
    if (dt == null) return '—';
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
    ];
    final hour = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
    final minute = dt.minute.toString().padLeft(2, '0');
    final ampm = dt.hour >= 12 ? 'PM' : 'AM';
    return '$hour:$minute $ampm, ${dt.day} ${months[dt.month - 1]}';
  }

  void _copyComplaintId(String id) {
    Clipboard.setData(ClipboardData(text: id));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Complaint ID copied: $id'),
        duration: const Duration(seconds: 2),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark ? AppDarkColors.background : AppColors.background;
    final surfaceColor = isDark ? AppDarkColors.surface : AppColors.surface;
    final titleColor = isDark ? AppDarkColors.textPrimary : AppColors.textPrimary;
    final subColor = isDark ? AppDarkColors.textSecondary : AppColors.textSecondary;
    final borderColor = isDark ? AppDarkColors.border : AppColors.borderSubtle;
    final brandPrimary = isDark ? AppDarkColors.primary : AppColors.primary;

    return Scaffold(
      backgroundColor: bgColor,
      body: FutureBuilder<Complaint>(
        future: _complaintFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return _buildLoadingState(isDark);
          }

          if (snapshot.hasError || !snapshot.hasData) {
            return _buildErrorState(
              isDark: isDark,
              error: snapshot.error?.toString() ?? 'Complaint not found',
            );
          }

          final complaint = snapshot.data!;
          final catIndex = CivicWorkerProfile.resolveCategoryIndex(complaint.category);
          final profile = CivicWorkerProfile.getProfile(catIndex);
          final doneCount = _doneStepCount(complaint);
          final submittedTime = _formatDate(complaint.createdAt);

          return CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              // 1. Cinematic 3D Scene Sliver App Bar
              SliverAppBar(
                expandedHeight: 420.0,
                pinned: true,
                stretch: true,
                backgroundColor: const Color(0xFF0F172A),
                leading: Container(
                  margin: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.60),
                    shape: BoxShape.circle,
                  ),
                  child: IconButton(
                    icon: const Icon(Icons.arrow_back_rounded, color: Colors.white, size: 20),
                    tooltip: 'Back to My Complaints',
                    onPressed: () => Navigator.of(context).maybePop(),
                  ),
                ),
                actions: [
                  Container(
                    margin: const EdgeInsets.only(top: 8, bottom: 8),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.60),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: IconButton(
                      icon: const Icon(Icons.copy_rounded, color: Colors.white, size: 18),
                      tooltip: 'Copy ID',
                      onPressed: () => _copyComplaintId(complaint.id),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    margin: const EdgeInsets.only(top: 8, bottom: 8),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.60),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: IconButton(
                      icon: const Icon(Icons.fact_check_outlined, color: Colors.white, size: 18),
                      tooltip: 'ML Verification',
                      onPressed: () {
                        Navigator.of(context).push(
                          slideFadeRoute(MlVerificationScreen(complaintId: complaint.id)),
                        );
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    margin: const EdgeInsets.only(top: 8, bottom: 8, right: 14),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.60),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: IconButton(
                      icon: const Icon(Icons.refresh_rounded, color: Colors.white, size: 20),
                      tooltip: 'Refresh',
                      onPressed: _loadComplaint,
                    ),
                  ),
                ],
                flexibleSpace: FlexibleSpaceBar(
                  collapseMode: CollapseMode.parallax,
                  background: CinematicCivicScene(
                    category: complaint.category,
                    status: complaint.status,
                    assignedOfficerName: complaint.assignedOfficerName,
                    departmentName: complaint.assignedDepartmentName,
                    issueDescription: widget.issueDescription ?? (complaint.location.isNotEmpty ? complaint.location : null),
                    height: 420,
                  ),
                ),
              ),

              // 2. Formal Complaint Tracking Information Section
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(18, 16, 18, 36),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Header Card: Category, ID, Severity, Status
                      _buildHeaderCard(
                        complaint: complaint,
                        profile: profile,
                        isDark: isDark,
                        surfaceColor: surfaceColor,
                        borderColor: borderColor,
                        titleColor: titleColor,
                        subColor: subColor,
                      ),
                      const SizedBox(height: 14),

                      // Assigned Officer & Department Card (with Phase 8 consistency)
                      _buildAssignedOfficerCard(
                        complaint: complaint,
                        profile: profile,
                        isDark: isDark,
                        surfaceColor: surfaceColor,
                        borderColor: borderColor,
                        titleColor: titleColor,
                        subColor: subColor,
                      ),
                      const SizedBox(height: 14),

                      // Lifecycle Progress Stepper
                      _buildLifecycleTimeline(
                        complaint: complaint,
                        doneCount: doneCount,
                        submittedTime: submittedTime,
                        isDark: isDark,
                        surfaceColor: surfaceColor,
                        borderColor: borderColor,
                        titleColor: titleColor,
                        subColor: subColor,
                        brandPrimary: brandPrimary,
                      ),
                      const SizedBox(height: 14),

                      // Location & AI Telemetry Card
                      _buildLocationAndAiCard(
                        complaint: complaint,
                        isDark: isDark,
                        surfaceColor: surfaceColor,
                        borderColor: borderColor,
                        titleColor: titleColor,
                        subColor: subColor,
                        brandPrimary: brandPrimary,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildHeaderCard({
    required Complaint complaint,
    required CivicWorkerProfile profile,
    required bool isDark,
    required Color surfaceColor,
    required Color borderColor,
    required Color titleColor,
    required Color subColor,
  }) {
    final statusBg = _statusBgColor(complaint.status, isDark);
    final statusFg = _statusFgColor(complaint.status, isDark);

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: surfaceColor,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: borderColor, width: 1.1),
        boxShadow: isDark ? AppShadows.darkCard : AppShadows.subtle,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: profile.themeColor.withValues(alpha: isDark ? 0.25 : 0.12),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: profile.themeColor.withValues(alpha: 0.3), width: 1),
                ),
                child: Icon(Icons.construction_rounded, color: profile.themeColor, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      complaint.category,
                      style: AppTextStyles.cardTitle.copyWith(
                        fontSize: 16.5,
                        fontWeight: FontWeight.w700,
                        color: titleColor,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Complaint ID: #${complaint.id}',
                      style: AppTextStyles.caption.copyWith(
                        fontSize: 12,
                        color: subColor,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: statusBg,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: statusFg.withValues(alpha: 0.3), width: 1),
                ),
                child: Text(
                  complaint.status.toUpperCase(),
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: statusFg,
                    letterSpacing: 0.4,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Divider(height: 1, color: borderColor),
          const SizedBox(height: 12),
          Row(
            children: [
              Icon(Icons.shield_outlined, size: 14, color: subColor),
              const SizedBox(width: 5),
              Text(
                'Uniform: ${profile.uniformColorName}',
                style: TextStyle(fontSize: 11.5, color: subColor, fontWeight: FontWeight.w600),
              ),
              const Spacer(),
              if (complaint.severity.isNotEmpty && complaint.severity != 'Not analyzed') ...[
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
                  decoration: BoxDecoration(
                    color: isDark ? AppDarkColors.surfaceElevated : AppColors.surfaceSubdued,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: borderColor, width: 0.8),
                  ),
                  child: Text(
                    'Severity: ${complaint.severity}',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: subColor),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildAssignedOfficerCard({
    required Complaint complaint,
    required CivicWorkerProfile profile,
    required bool isDark,
    required Color surfaceColor,
    required Color borderColor,
    required Color titleColor,
    required Color subColor,
  }) {
    final status = complaint.status.toLowerCase().trim();
    final bool isResolved = status == 'resolved' || status == 'completed';
    final bool isRejected = status == 'rejected' || status == 'dismissed';
    final bool hasOfficer = complaint.assignedOfficerName != null && complaint.assignedOfficerName!.isNotEmpty;
    final bool hasDept = complaint.assignedDepartmentName != null && complaint.assignedDepartmentName!.isNotEmpty;

    String headline;
    String detail;
    IconData icon;
    Color iconColor;

    if (isResolved) {
      icon = Icons.task_alt_rounded;
      iconColor = const Color(0xFF16A34A);
      headline = 'Field Resolution Verified';
      detail = hasDept
          ? 'Handled by ${complaint.assignedDepartmentName}. All restoration targets verified.'
          : 'Handled by Municipal Works Department. All restoration targets verified.';
    } else if (isRejected) {
      icon = Icons.cancel_outlined;
      iconColor = const Color(0xFFD97706);
      headline = 'Complaint Reviewed & Closed';
      detail = 'Evaluated by Municipal Review Board. No field dispatch required.';
    } else if (hasOfficer) {
      icon = Icons.badge_outlined;
      iconColor = profile.themeColor;
      headline = 'Assigned Officer: ${complaint.assignedOfficerName}';
      detail = hasDept
          ? 'Department: ${complaint.assignedDepartmentName} • Direct municipal contact active.'
          : 'Officer active and overseeing on-site progress.';
    } else if (hasDept) {
      icon = Icons.domain_rounded;
      iconColor = profile.themeColor;
      headline = 'Department: ${complaint.assignedDepartmentName}';
      detail = 'Dispatched to municipal work queue. Field crew assignment pending.';
    } else {
      icon = Icons.hourglass_top_rounded;
      iconColor = const Color(0xFF0284C7);
      headline = 'Awaiting Municipal Assignment';
      detail = 'Your report has been analyzed by AI and queued for municipal routing.';
    }

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: surfaceColor,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: borderColor, width: 1.1),
        boxShadow: isDark ? AppShadows.darkCard : AppShadows.subtle,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: iconColor.withValues(alpha: 0.14),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: iconColor, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  headline,
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: titleColor,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  detail,
                  style: TextStyle(
                    fontSize: 12,
                    color: subColor,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLifecycleTimeline({
    required Complaint complaint,
    required int doneCount,
    required String submittedTime,
    required bool isDark,
    required Color surfaceColor,
    required Color borderColor,
    required Color titleColor,
    required Color subColor,
    required Color brandPrimary,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: surfaceColor,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: borderColor, width: 1.1),
        boxShadow: isDark ? AppShadows.darkCard : AppShadows.subtle,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Resolution Progress',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: titleColor,
                ),
              ),
              Text(
                '$doneCount of ${_stepOrder.length} Stages',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: brandPrimary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: doneCount / _stepOrder.length,
              minHeight: 6,
              backgroundColor: isDark ? const Color(0xFF1E293B) : const Color(0xFFE2E8F0),
              valueColor: AlwaysStoppedAnimation<Color>(brandPrimary),
            ),
          ),
          const SizedBox(height: 16),
          ...List.generate(_stepOrder.length, (index) {
            final isDone = index < doneCount;
            final isCurrent = index == doneCount - 1 && doneCount < 6;
            final isLast = index == _stepOrder.length - 1;

            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Column(
                  children: [
                    Container(
                      width: 22,
                      height: 22,
                      decoration: BoxDecoration(
                        color: isDone
                            ? (isCurrent ? brandPrimary : const Color(0xFF16A34A))
                            : Colors.transparent,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: isDone ? Colors.transparent : borderColor,
                          width: 1.5,
                        ),
                      ),
                      child: isDone
                          ? const Icon(Icons.check, size: 13, color: Colors.white)
                          : null,
                    ),
                    if (!isLast)
                      Container(
                        width: 2,
                        height: 34,
                        color: isDone ? const Color(0xFF16A34A).withValues(alpha: 0.5) : borderColor,
                      ),
                  ],
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _stepOrder[index],
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: isDone ? FontWeight.w700 : FontWeight.w500,
                            color: isDone ? titleColor : subColor,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _stepDescriptions[index],
                          style: TextStyle(
                            fontSize: 11,
                            color: subColor.withValues(alpha: 0.85),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            );
          }),
        ],
      ),
    );
  }

  Widget _buildLocationAndAiCard({
    required Complaint complaint,
    required bool isDark,
    required Color surfaceColor,
    required Color borderColor,
    required Color titleColor,
    required Color subColor,
    required Color brandPrimary,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: surfaceColor,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: borderColor, width: 1.1),
        boxShadow: isDark ? AppShadows.darkCard : AppShadows.subtle,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.location_on_outlined, color: brandPrimary, size: 18),
              const SizedBox(width: 8),
              Text(
                'Reported Location',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: titleColor),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            complaint.location.isNotEmpty ? complaint.location : 'Location unavailable',
            style: TextStyle(fontSize: 12.5, color: titleColor.withValues(alpha: 0.9), height: 1.3),
          ),
          if (complaint.latitude != null && complaint.longitude != null) ...[
            const SizedBox(height: 4),
            Text(
              'Coordinates: ${complaint.latitude!.toStringAsFixed(5)}, ${complaint.longitude!.toStringAsFixed(5)}',
              style: TextStyle(fontSize: 11, color: subColor, fontFamily: 'monospace'),
            ),
          ],
          const SizedBox(height: 14),
          Divider(height: 1, color: borderColor),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                side: BorderSide(color: brandPrimary.withValues(alpha: 0.6)),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                padding: const EdgeInsets.symmetric(vertical: 11),
              ),
              icon: Icon(Icons.analytics_outlined, size: 18, color: brandPrimary),
              label: Text(
                'Inspect AI & Human Verification Telemetry',
                style: TextStyle(color: brandPrimary, fontSize: 12.5, fontWeight: FontWeight.w700),
              ),
              onPressed: () {
                Navigator.of(context).push(
                  slideFadeRoute(MlVerificationScreen(complaintId: complaint.id)),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLoadingState(bool isDark) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: const [
          CircularProgressIndicator(strokeWidth: 2.5),
          SizedBox(height: 16),
          Text(
            'Initializing 3D Repair Experience…',
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }

  Widget _buildErrorState({required bool isDark, required String error}) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline_rounded, size: 48, color: Colors.redAccent),
            const SizedBox(height: 14),
            Text(
              'Failed to load complaint scene',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            Text(
              error,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12, color: Colors.grey),
            ),
            const SizedBox(height: 18),
            ElevatedButton(
              onPressed: _loadComplaint,
              child: const Text('Retry'),
            ),
          ],
        ),
      ),
    );
  }

  Color _statusBgColor(String status, bool isDark) {
    final s = status.toLowerCase();
    if (s == 'resolved' || s == 'completed') {
      return isDark ? AppDarkColors.successContainer : AppColors.successContainer;
    } else if (s == 'in progress') {
      return isDark ? AppDarkColors.warningContainer : AppColors.warningContainer;
    } else {
      return isDark ? AppDarkColors.infoContainer : AppColors.infoContainer;
    }
  }

  Color _statusFgColor(String status, bool isDark) {
    final s = status.toLowerCase();
    if (s == 'resolved' || s == 'completed') {
      return isDark ? AppDarkColors.textOnSuccess : AppColors.textOnSuccess;
    } else if (s == 'in progress') {
      return isDark ? AppDarkColors.textOnWarning : AppColors.textOnWarning;
    } else {
      return isDark ? AppDarkColors.textOnInfo : AppColors.textOnInfo;
    }
  }
}
