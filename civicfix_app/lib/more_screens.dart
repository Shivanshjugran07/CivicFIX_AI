import 'package:flutter/material.dart';
import 'api_service.dart';
import 'main.dart';
import 'report_flow.dart';
import 'core/theme/theme_controller.dart';
import 'core/theme/app_colors.dart';
import 'core/theme/app_text_styles.dart';
import 'core/theme/app_shadows.dart';
import 'core/theme/app_icons.dart';
import 'widgets/civic_button.dart';

const kPrimaryGreen = Color(0xFF1B7A3E);
const kBackground = Color(0xFFEFF7EE);
const kTextDark = Color(0xFF1B1B1B);
const kTextGrey = Color(0xFF5A5A5A);

// ============================================================
// NEARBY ISSUES SCREEN
// ============================================================
class NearbyIssuesScreen extends StatelessWidget {
  const NearbyIssuesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final issues = [
      {'title': 'Pothole', 'loc': 'MG Road, 0.4 km away', 'severity': 'High', 'color': isDark ? AppDarkColors.error : Colors.red},
      {'title': 'Garbage Overflow', 'loc': 'Park Street, 0.8 km away', 'severity': 'Medium', 'color': isDark ? AppDarkColors.warning : const Color(0xFFE08E1D)},
      {'title': 'Broken Street Light', 'loc': 'Sector 12, 1.2 km away', 'severity': 'Low', 'color': isDark ? AppDarkColors.primary : kPrimaryGreen},
      {'title': 'Water Leakage', 'loc': 'Sector 21, 1.5 km away', 'severity': 'High', 'color': isDark ? AppDarkColors.error : Colors.red},
    ];

    final bgColor = isDark ? AppDarkColors.background : kBackground;
    final cardColor = isDark ? AppDarkColors.surface : Colors.white;
    final titleColor = isDark ? AppDarkColors.textPrimary : kTextDark;
    final subColor = isDark ? AppDarkColors.textSecondary : kTextGrey;
    final iconBgColor = isDark ? AppDarkColors.primaryTint : kBackground;
    final iconFgColor = isDark ? AppDarkColors.primary : kPrimaryGreen;

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        backgroundColor: bgColor,
        elevation: 0,
        title: Text(
          'Nearby Issues',
          style: TextStyle(color: titleColor, fontWeight: FontWeight.w700, fontSize: 18),
        ),
        iconTheme: IconThemeData(color: titleColor),
      ),
      body: ListView.builder(
        padding: const EdgeInsets.all(20),
        itemCount: issues.length,
        itemBuilder: (context, index) {
          final issue = issues[index];
          return Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: cardColor,
              borderRadius: BorderRadius.circular(14),
              border: isDark ? Border.all(color: AppDarkColors.border, width: 1) : null,
              boxShadow: isDark
                  ? AppShadows.darkCard
                  : [
                      BoxShadow(color: Colors.black.withOpacity(0.04), blurRadius: 8, offset: const Offset(0, 2)),
                    ],
            ),
            child: Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(color: iconBgColor, borderRadius: BorderRadius.circular(10)),
                  child: Icon(Icons.location_on_rounded, color: iconFgColor, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(issue['title'] as String,
                          style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: titleColor)),
                      const SizedBox(height: 2),
                      Text(issue['loc'] as String, style: TextStyle(fontSize: 12, color: subColor)),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: (issue['color'] as Color).withOpacity(isDark ? 0.22 : 0.12),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    issue['severity'] as String,
                    style: TextStyle(fontSize: 11, color: issue['color'] as Color, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

// ============================================================
// MY COMPLAINTS SCREEN (connected to backend)
// ============================================================
class MyComplaintsScreen extends StatefulWidget {
  final Future<List<Complaint>> Function()? customLoader;
  final bool isTab;

  const MyComplaintsScreen({
    super.key,
    this.customLoader,
    this.isTab = false,
  });

  @override
  State<MyComplaintsScreen> createState() => _MyComplaintsScreenState();
}

class _MyComplaintsScreenState extends State<MyComplaintsScreen> {
  late Future<List<Complaint>> _complaintsFuture;
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  String _selectedFilter = 'All'; // 'All', 'Active', 'In Progress', 'Resolved'

  @override
  void initState() {
    super.initState();
    _loadComplaints();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadComplaints() async {
    setState(() {
      _complaintsFuture = widget.customLoader != null
          ? widget.customLoader!()
          : ApiService.getComplaints();
    });
  }

  IconData _getCategoryIcon(String category) {
    final cat = category.toLowerCase();
    if (cat.contains('pothole') || cat.contains('road')) {
      return AppIcons.pothole;
    } else if (cat.contains('garbage') || cat.contains('waste') || cat.contains('trash')) {
      return AppIcons.garbage;
    } else if (cat.contains('light') || cat.contains('street') || cat.contains('lamp')) {
      return AppIcons.streetLight;
    } else if (cat.contains('waterlogging') || cat.contains('drain') || cat.contains('flood')) {
      return AppIcons.waterlogging;
    } else if (cat.contains('water') || cat.contains('leak') || cat.contains('pipe')) {
      return AppIcons.waterLeakage;
    } else if (cat.contains('traffic') || cat.contains('signal')) {
      return AppIcons.trafficLight;
    }
    return AppIcons.otherIssue;
  }

  Color _getCategoryColor(String category, bool isDark) {
    final cat = category.toLowerCase();
    if (cat.contains('pothole') || cat.contains('road')) {
      return isDark ? AppDarkColors.primary : AppColors.primary;
    } else if (cat.contains('garbage') || cat.contains('waste')) {
      return isDark ? AppDarkColors.warning : AppColors.warning;
    } else if (cat.contains('light') || cat.contains('street')) {
      return isDark ? const Color(0xFFFBBF24) : const Color(0xFFE08E1D);
    } else if (cat.contains('water') || cat.contains('leak')) {
      return isDark ? const Color(0xFF38BDF8) : const Color(0xFF0284C7);
    } else if (cat.contains('waterlogging') || cat.contains('drain')) {
      return isDark ? const Color(0xFF818CF8) : const Color(0xFF4F46E5);
    }
    return isDark ? AppDarkColors.primary : AppColors.primary;
  }

  Color _statusBgColor(String status, bool isDark) {
    final s = status.toLowerCase();
    if (s == 'resolved') {
      return isDark ? AppDarkColors.successContainer : AppColors.successContainer;
    } else if (s == 'in progress') {
      return isDark ? AppDarkColors.warningContainer : AppColors.warningContainer;
    } else {
      return isDark ? AppDarkColors.infoContainer : AppColors.infoContainer;
    }
  }

  Color _statusFgColor(String status, bool isDark) {
    final s = status.toLowerCase();
    if (s == 'resolved') {
      return isDark ? AppDarkColors.textOnSuccess : AppColors.textOnSuccess;
    } else if (s == 'in progress') {
      return isDark ? AppDarkColors.textOnWarning : AppColors.textOnWarning;
    } else {
      return isDark ? AppDarkColors.textOnInfo : AppColors.textOnInfo;
    }
  }

  IconData _statusIcon(String status) {
    final s = status.toLowerCase();
    if (s == 'resolved') {
      return Icons.task_alt_rounded;
    } else if (s == 'in progress') {
      return Icons.autorenew_rounded;
    } else {
      return Icons.hourglass_top_rounded;
    }
  }

  String _formatTimeAgo(String? isoString) {
    if (isoString == null || isoString.isEmpty) return 'Recently reported';
    final dt = DateTime.tryParse(isoString);
    if (dt == null) return 'Recently reported';
    final diff = DateTime.now().toUtc().difference(dt.toUtc());
    if (diff.inMinutes < 1) return 'Just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    if (diff.inDays < 7) return '${diff.inDays}d ago';
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    final hour = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
    final minute = dt.minute.toString().padLeft(2, '0');
    final ampm = dt.hour >= 12 ? 'PM' : 'AM';
    return '${dt.day} ${months[dt.month - 1]}, $hour:$minute $ampm';
  }

  List<Complaint> _filterComplaints(List<Complaint> all) {
    return all.where((c) {
      // 1. Status Filter
      final s = c.status.toLowerCase();
      if (_selectedFilter == 'Active') {
        final isActive = s == 'submitted' || s == 'pending' || (s != 'resolved' && s != 'in progress');
        if (!isActive) return false;
      } else if (_selectedFilter == 'In Progress') {
        if (s != 'in progress') return false;
      } else if (_selectedFilter == 'Resolved') {
        if (s != 'resolved') return false;
      }

      // 2. Search Query Filter
      if (_searchQuery.isNotEmpty) {
        final q = _searchQuery.toLowerCase();
        final idMatch = c.id.toLowerCase().contains(q);
        final catMatch = c.category.toLowerCase().contains(q);
        final locMatch = c.location.toLowerCase().contains(q);
        final sevMatch = c.severity.toLowerCase().contains(q);
        final statMatch = c.status.toLowerCase().contains(q);
        final deptMatch = c.assignedDepartmentName?.toLowerCase().contains(q) ?? false;
        final offMatch = c.assignedOfficerName?.toLowerCase().contains(q) ?? false;
        if (!idMatch && !catMatch && !locMatch && !sevMatch && !statMatch && !deptMatch && !offMatch) {
          return false;
        }
      }

      return true;
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark ? AppDarkColors.background : AppColors.background;
    final surfaceColor = isDark ? AppDarkColors.surface : AppColors.surface;
    final titleColor = isDark ? AppDarkColors.textPrimary : AppColors.textPrimary;
    final subColor = isDark ? AppDarkColors.textSecondary : AppColors.textSecondary;
    final brandPrimary = isDark ? AppDarkColors.primary : AppColors.primary;
    final borderColor = isDark ? AppDarkColors.border : AppColors.borderSubtle;
    final canPop = Navigator.of(context).canPop();

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        backgroundColor: bgColor,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        leading: canPop
            ? IconButton(
                icon: Icon(AppIcons.back, color: titleColor),
                tooltip: 'Back',
                onPressed: () => Navigator.of(context).maybePop(),
              )
            : null,
        title: Text(
          'My Complaints',
          style: AppTextStyles.headingMedium.copyWith(
            color: titleColor,
            fontWeight: FontWeight.w700,
          ),
        ),
        actions: [
          IconButton(
            icon: Icon(AppIcons.refresh, color: subColor, size: 20),
            tooltip: 'Refresh',
            onPressed: _loadComplaints,
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: FutureBuilder<List<Complaint>>(
        future: _complaintsFuture,
        builder: (context, snapshot) {
          // 1. LOADING STATE
          if (snapshot.connectionState == ConnectionState.waiting) {
            return _buildLoadingSkeleton(isDark);
          }

          // 2. ERROR STATE
          if (snapshot.hasError) {
            return _buildErrorState(isDark, snapshot.error.toString());
          }

          final allComplaints = snapshot.data ?? [];

          // 3. ZERO COMPLAINTS AT ALL (EMPTY STATE)
          if (allComplaints.isEmpty) {
            return _buildEmptyState(isDark);
          }

          // Compute Counts for Summary & Filters
          final totalCount = allComplaints.length;
          final inProgressCount = allComplaints.where((c) => c.status.toLowerCase() == 'in progress').length;
          final resolvedCount = allComplaints.where((c) => c.status.toLowerCase() == 'resolved').length;
          final activeCount = allComplaints.where((c) {
            final s = c.status.toLowerCase();
            return s == 'submitted' || s == 'pending' || (s != 'resolved' && s != 'in progress');
          }).length;

          final displayedComplaints = _filterComplaints(allComplaints);

          return RefreshIndicator(
            color: brandPrimary,
            backgroundColor: surfaceColor,
            onRefresh: _loadComplaints,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 40),
              children: [
                // Subtitle
                Text(
                  "Track the issues you've reported.",
                  style: AppTextStyles.bodyMedium.copyWith(color: subColor),
                ),
                const SizedBox(height: 16),

                // 4. SUMMARY SECTION (METRIC TILES)
                _buildSummarySection(
                  isDark: isDark,
                  total: totalCount,
                  active: activeCount,
                  inProgress: inProgressCount,
                  resolved: resolvedCount,
                ),
                const SizedBox(height: 16),

                // 5. SEARCH BAR
                _buildSearchBar(isDark, borderColor, surfaceColor, titleColor, subColor),
                const SizedBox(height: 14),

                // 6. FILTER CHIPS
                _buildFilterChips(
                  isDark: isDark,
                  total: totalCount,
                  active: activeCount,
                  inProgress: inProgressCount,
                  resolved: resolvedCount,
                  brandPrimary: brandPrimary,
                  surfaceColor: surfaceColor,
                  borderColor: borderColor,
                  subColor: subColor,
                ),
                const SizedBox(height: 16),

                // 7. COMPLAINT LIST OR EMPTY SEARCH RESULTS
                if (displayedComplaints.isEmpty)
                  _buildNoSearchResults(isDark)
                else
                  ...List.generate(displayedComplaints.length, (index) {
                    final complaint = displayedComplaints[index];
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 14),
                      child: _buildComplaintCard(
                        context: context,
                        complaint: complaint,
                        isDark: isDark,
                        index: index,
                      ),
                    );
                  }),
              ],
            ),
          );
        },
      ),
    );
  }

  // ============================================================
  // SUMMARY METRICS ROW
  // ============================================================
  Widget _buildSummarySection({
    required bool isDark,
    required int total,
    required int active,
    required int inProgress,
    required int resolved,
  }) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final spacing = 8.0;
        final itemWidth = (constraints.maxWidth - (spacing * 3)) / 4;

        return Row(
          children: [
            _buildMetricTile(
              label: 'Total',
              count: total,
              filterKey: 'All',
              color: isDark ? AppDarkColors.primary : AppColors.primary,
              width: itemWidth,
              isDark: isDark,
            ),
            SizedBox(width: spacing),
            _buildMetricTile(
              label: 'Active',
              count: active,
              filterKey: 'Active',
              color: isDark ? AppDarkColors.info : AppColors.info,
              width: itemWidth,
              isDark: isDark,
            ),
            SizedBox(width: spacing),
            _buildMetricTile(
              label: 'In Progress',
              count: inProgress,
              filterKey: 'In Progress',
              color: isDark ? AppDarkColors.warning : AppColors.warning,
              width: itemWidth,
              isDark: isDark,
            ),
            SizedBox(width: spacing),
            _buildMetricTile(
              label: 'Resolved',
              count: resolved,
              filterKey: 'Resolved',
              color: isDark ? AppDarkColors.success : AppColors.success,
              width: itemWidth,
              isDark: isDark,
            ),
          ],
        );
      },
    );
  }

  Widget _buildMetricTile({
    required String label,
    required int count,
    required String filterKey,
    required Color color,
    required double width,
    required bool isDark,
  }) {
    final isSelected = _selectedFilter == filterKey;
    final surfaceColor = isDark ? AppDarkColors.surface : AppColors.surface;
    final borderColor = isDark ? AppDarkColors.border : AppColors.borderSubtle;
    final titleColor = isDark ? AppDarkColors.textPrimary : AppColors.textPrimary;
    final subColor = isDark ? AppDarkColors.textSecondary : AppColors.textSecondary;

    return SizedBox(
      width: width,
      child: Material(
        color: surfaceColor,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          onTap: () {
            setState(() {
              _selectedFilter = filterKey;
            });
          },
          borderRadius: BorderRadius.circular(16),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: isSelected ? color : borderColor,
                width: isSelected ? 1.8 : 1.0,
              ),
              boxShadow: isDark
                  ? (isSelected ? AppShadows.darkCard : AppShadows.none)
                  : (isSelected ? AppShadows.subtle : AppShadows.none),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '$count',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: isSelected ? color : titleColor,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  label,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                    color: isSelected ? color : subColor,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ============================================================
  // SEARCH BAR
  // ============================================================
  Widget _buildSearchBar(
    bool isDark,
    Color borderColor,
    Color surfaceColor,
    Color titleColor,
    Color subColor,
  ) {
    return Container(
      decoration: BoxDecoration(
        color: surfaceColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: borderColor),
        boxShadow: isDark ? AppShadows.none : AppShadows.subtle,
      ),
      child: TextField(
        controller: _searchController,
        onChanged: (val) {
          setState(() {
            _searchQuery = val.trim();
          });
        },
        style: TextStyle(fontSize: 14, color: titleColor),
        decoration: InputDecoration(
          hintText: 'Search by ID, category, or location...',
          hintStyle: TextStyle(fontSize: 13, color: subColor.withValues(alpha: 0.7)),
          prefixIcon: Icon(AppIcons.search, color: subColor, size: 20),
          suffixIcon: _searchQuery.isNotEmpty
              ? IconButton(
                  icon: Icon(Icons.close_rounded, color: subColor, size: 18),
                  onPressed: () {
                    setState(() {
                      _searchController.clear();
                      _searchQuery = '';
                    });
                  },
                )
              : null,
          border: InputBorder.none,
          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        ),
      ),
    );
  }

  // ============================================================
  // FILTER CHIPS BAR
  // ============================================================
  Widget _buildFilterChips({
    required bool isDark,
    required int total,
    required int active,
    required int inProgress,
    required int resolved,
    required Color brandPrimary,
    required Color surfaceColor,
    required Color borderColor,
    required Color subColor,
  }) {
    final filters = [
      {'key': 'All', 'label': 'All', 'count': total},
      {'key': 'Active', 'label': 'Active', 'count': active},
      {'key': 'In Progress', 'label': 'In Progress', 'count': inProgress},
      {'key': 'Resolved', 'label': 'Resolved', 'count': resolved},
    ];

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: filters.map((f) {
          final isSelected = _selectedFilter == f['key'];
          final count = f['count'] as int;
          return Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ChoiceChip(
              showCheckmark: false,
              label: Text('${f['label']} ($count)'),
              selected: isSelected,
              onSelected: (selected) {
                if (selected) {
                  setState(() {
                    _selectedFilter = f['key'] as String;
                  });
                }
              },
              labelStyle: TextStyle(
                fontSize: 12,
                fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                color: isSelected
                    ? Colors.white
                    : (isDark ? AppDarkColors.textSecondary : AppColors.textSecondary),
              ),
              backgroundColor: surfaceColor,
              selectedColor: brandPrimary,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: BorderSide(
                  color: isSelected ? brandPrimary : borderColor,
                  width: 1,
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  // ============================================================
  // PREMIUM COMPLAINT CARD
  // ============================================================
  Widget _buildComplaintCard({
    required BuildContext context,
    required Complaint complaint,
    required bool isDark,
    required int index,
  }) {
    final surfaceColor = isDark ? AppDarkColors.surface : AppColors.surface;
    final titleColor = isDark ? AppDarkColors.textPrimary : AppColors.textPrimary;
    final subColor = isDark ? AppDarkColors.textSecondary : AppColors.textSecondary;
    final borderColor = isDark ? AppDarkColors.border : AppColors.borderSubtle;
    final brandPrimary = isDark ? AppDarkColors.primary : AppColors.primary;

    final catIcon = _getCategoryIcon(complaint.category);
    final catColor = _getCategoryColor(complaint.category, isDark);
    final sBg = _statusBgColor(complaint.status, isDark);
    final sFg = _statusFgColor(complaint.status, isDark);
    final sIcon = _statusIcon(complaint.status);
    final timeStr = _formatTimeAgo(complaint.createdAt);

    final disableAnimations = MediaQuery.of(context).disableAnimations;

    final cardContent = Container(
      decoration: BoxDecoration(
        color: surfaceColor,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: borderColor, width: 1.1),
        boxShadow: isDark ? AppShadows.darkCard : AppShadows.subtle,
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: () {
            Navigator.of(context).push(
              slideFadeRoute(TimelineScreen(complaintId: complaint.id)),
            );
          },
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Top Row: Category Icon + Category Name / ID + Status Badge
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Category Icon Box
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: catColor.withValues(alpha: isDark ? 0.20 : 0.12),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(catIcon, color: catColor, size: 22),
                    ),
                    const SizedBox(width: 12),

                    // Category Name & ID
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            complaint.category,
                            style: AppTextStyles.cardTitle.copyWith(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w700,
                              color: titleColor,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '#${complaint.id}',
                            style: AppTextStyles.caption.copyWith(
                              fontSize: 11.5,
                              color: subColor,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),

                    // Status Badge
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: sBg,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: sFg.withValues(alpha: 0.25),
                          width: 1,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(sIcon, size: 13, color: sFg),
                          const SizedBox(width: 4),
                          Text(
                            complaint.status,
                            style: TextStyle(
                              fontSize: 11,
                              color: sFg,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                // Location Row
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(AppIcons.locationOutline, size: 16, color: subColor),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        complaint.location,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          color: titleColor.withValues(alpha: 0.88),
                          height: 1.3,
                        ),
                      ),
                    ),
                  ],
                ),

                // Assigned Info (if available)
                if (complaint.assignedDepartmentName != null || complaint.assignedOfficerName != null) ...[
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: isDark ? AppDarkColors.surfaceElevated : AppColors.surfaceSubdued,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: borderColor, width: 0.8),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.badge_outlined, size: 13, color: subColor),
                        const SizedBox(width: 5),
                        Flexible(
                          child: Text(
                            complaint.assignedDepartmentName != null
                                ? 'Dept: ${complaint.assignedDepartmentName}'
                                : 'Officer: ${complaint.assignedOfficerName}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 11, color: subColor, fontWeight: FontWeight.w500),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],

                const SizedBox(height: 12),
                Divider(height: 1, color: borderColor),
                const SizedBox(height: 10),

                // Bottom Meta Row: Date/Time + Severity Badge + "Track" Indicator
                Row(
                  children: [
                    Icon(Icons.access_time_rounded, size: 14, color: subColor),
                    const SizedBox(width: 4),
                    Text(
                      timeStr,
                      style: AppTextStyles.caption.copyWith(fontSize: 11.5, color: subColor),
                    ),

                    if (complaint.severity.isNotEmpty && complaint.severity != 'Not analyzed') ...[
                      const SizedBox(width: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: isDark ? AppDarkColors.surfaceElevated : AppColors.surfaceSubdued,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          complaint.severity,
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                            color: subColor,
                          ),
                        ),
                      ),
                    ],

                    const Spacer(),

                    // Action prompt
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Track',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: brandPrimary,
                          ),
                        ),
                        const SizedBox(width: 2),
                        Icon(Icons.arrow_forward_ios_rounded, size: 11, color: brandPrimary),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );

    if (disableAnimations) {
      return cardContent;
    }

    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0.0, end: 1.0),
      duration: Duration(milliseconds: 250 + (index * 40).clamp(0, 400)),
      curve: Curves.easeOutCubic,
      builder: (context, value, child) {
        return Opacity(
          opacity: value,
          child: Transform.translate(
            offset: Offset(0, (1 - value) * 12),
            child: child,
          ),
        );
      },
      child: cardContent,
    );
  }

  // ============================================================
  // EMPTY STATES
  // ============================================================
  Widget _buildEmptyState(bool isDark) {
    final titleColor = isDark ? AppDarkColors.textPrimary : AppColors.textPrimary;
    final subColor = isDark ? AppDarkColors.textSecondary : AppColors.textSecondary;
    final brandPrimary = isDark ? AppDarkColors.primary : AppColors.primary;

    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 80,
              height: 80,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: brandPrimary.withValues(alpha: isDark ? 0.20 : 0.12),
              ),
              child: Icon(
                Icons.assignment_turned_in_outlined,
                size: 40,
                color: brandPrimary,
              ),
            ),
            const SizedBox(height: 20),
            Text(
              'No complaints yet',
              textAlign: TextAlign.center,
              style: AppTextStyles.headingMedium.copyWith(
                fontWeight: FontWeight.w700,
                color: titleColor,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Report an issue and help improve your city.',
              textAlign: TextAlign.center,
              style: AppTextStyles.bodyMedium.copyWith(color: subColor),
            ),
            const SizedBox(height: 24),
            CivicButton(
              text: 'Report an Issue',
              icon: Icons.add_circle_outline_rounded,
              fullWidth: false,
              size: CivicButtonSize.medium,
              onPressed: () {
                Navigator.of(context).push(
                  slideFadeRoute(const ReportIssueScreen()),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildNoSearchResults(bool isDark) {
    final titleColor = isDark ? AppDarkColors.textPrimary : AppColors.textPrimary;
    final subColor = isDark ? AppDarkColors.textSecondary : AppColors.textSecondary;
    final surfaceColor = isDark ? AppDarkColors.surface : AppColors.surface;
    final borderColor = isDark ? AppDarkColors.border : AppColors.borderSubtle;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 20),
      decoration: BoxDecoration(
        color: surfaceColor,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: borderColor),
        boxShadow: isDark ? AppShadows.none : AppShadows.subtle,
      ),
      child: Column(
        children: [
          Icon(Icons.search_off_rounded, size: 44, color: subColor),
          const SizedBox(height: 12),
          Text(
            'No matching complaints',
            style: AppTextStyles.cardTitle.copyWith(color: titleColor, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          Text(
            'Try adjusting your search query or status filter.',
            textAlign: TextAlign.center,
            style: AppTextStyles.caption.copyWith(color: subColor),
          ),
          const SizedBox(height: 16),
          OutlinedButton(
            onPressed: () {
              setState(() {
                _searchController.clear();
                _searchQuery = '';
                _selectedFilter = 'All';
              });
            },
            style: OutlinedButton.styleFrom(
              side: BorderSide(color: borderColor),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            child: Text('Reset Filters', style: TextStyle(color: titleColor)),
          ),
        ],
      ),
    );
  }

  // ============================================================
  // LOADING SKELETON STATE
  // ============================================================
  Widget _buildLoadingSkeleton(bool isDark) {
    final surfaceColor = isDark ? AppDarkColors.surface : AppColors.surface;
    final borderColor = isDark ? AppDarkColors.border : AppColors.borderSubtle;
    final brandPrimary = isDark ? AppDarkColors.primary : AppColors.primary;

    return ListView(
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.all(20),
      children: [
        // Spinner indicator
        Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: CircularProgressIndicator(color: brandPrimary),
          ),
        ),
        const SizedBox(height: 12),
        // Skeleton Cards
        ...List.generate(3, (index) {
          return Container(
            margin: const EdgeInsets.only(bottom: 14),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: surfaceColor,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: borderColor),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: isDark ? const Color(0xFF162536) : Colors.grey.shade200,
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            width: 120,
                            height: 16,
                            color: isDark ? const Color(0xFF162536) : Colors.grey.shade200,
                          ),
                          const SizedBox(height: 6),
                          Container(
                            width: 80,
                            height: 12,
                            color: isDark ? const Color(0xFF162536) : Colors.grey.shade200,
                          ),
                        ],
                      ),
                    ),
                    Container(
                      width: 60,
                      height: 24,
                      decoration: BoxDecoration(
                        color: isDark ? const Color(0xFF162536) : Colors.grey.shade200,
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Container(
                  width: double.infinity,
                  height: 14,
                  color: isDark ? const Color(0xFF162536) : Colors.grey.shade200,
                ),
              ],
            ),
          );
        }),
      ],
    );
  }

  // ============================================================
  // ERROR STATE
  // ============================================================
  Widget _buildErrorState(bool isDark, String errorMsg) {
    final titleColor = isDark ? AppDarkColors.textPrimary : AppColors.textPrimary;
    final subColor = isDark ? AppDarkColors.textSecondary : AppColors.textSecondary;
    final errorColor = isDark ? AppDarkColors.error : AppColors.error;

    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: errorColor.withValues(alpha: isDark ? 0.22 : 0.12),
              ),
              child: Icon(Icons.error_outline_rounded, size: 38, color: errorColor),
            ),
            const SizedBox(height: 18),
            Text(
              "Couldn't load your complaints.",
              textAlign: TextAlign.center,
              style: AppTextStyles.headingMedium.copyWith(
                fontWeight: FontWeight.w700,
                color: titleColor,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Please check your connection and try again.\n($errorMsg)',
              textAlign: TextAlign.center,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.caption.copyWith(color: subColor),
            ),
            const SizedBox(height: 22),
            CivicButton(
              text: 'Try Again',
              icon: Icons.refresh_rounded,
              fullWidth: false,
              size: CivicButtonSize.medium,
              onPressed: _loadComplaints,
            ),
          ],
        ),
      ),
    );
  }
}

// ============================================================
// REWARDS SCREEN
// ============================================================
class RewardsScreen extends StatelessWidget {
  const RewardsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark ? AppDarkColors.background : kBackground;
    final titleColor = isDark ? AppDarkColors.textPrimary : kTextDark;
    final cardBannerColor = isDark ? const Color(0xFF102A4A) : kPrimaryGreen;

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        backgroundColor: bgColor,
        elevation: 0,
        title: Text(
          'Rewards & Reputation',
          style: TextStyle(color: titleColor, fontWeight: FontWeight.w700, fontSize: 18),
        ),
        iconTheme: IconThemeData(color: titleColor),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: cardBannerColor,
                borderRadius: BorderRadius.circular(20),
                border: isDark ? Border.all(color: AppDarkColors.border, width: 1) : null,
                boxShadow: isDark ? AppShadows.darkPrimaryGlow : null,
              ),
              child: Column(
                children: [
                  const Icon(Icons.emoji_events_rounded, color: Colors.white, size: 44),
                  const SizedBox(height: 10),
                  const Text('Civic Guardian', style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 4),
                  const Text('Reputation Score: 92/100', style: TextStyle(color: Colors.white70, fontSize: 13)),
                  const SizedBox(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      _statColumn('34', 'Valid'),
                      _statColumn('0', 'False'),
                      _statColumn('120', 'Points'),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
            Text('Badges', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: titleColor)),
            const SizedBox(height: 12),
            Row(
              children: [
                _badge(context, '🥉', 'Civic Helper', true, isDark),
                const SizedBox(width: 12),
                _badge(context, '🥈', 'Civic Guardian', true, isDark),
                const SizedBox(width: 12),
                _badge(context, '🥇', 'Civic Champion', false, isDark),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _statColumn(String value, String label) {
    return Column(
      children: [
        Text(value, style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800)),
        Text(label, style: const TextStyle(color: Colors.white70, fontSize: 11)),
      ],
    );
  }

  Widget _badge(BuildContext context, String emoji, String label, bool earned, bool isDark) {
    final borderCol = earned
        ? (isDark ? AppDarkColors.primary : kPrimaryGreen)
        : (isDark ? const Color(0xFF1E334D) : Colors.grey.shade300);
    final cardCol = isDark ? AppDarkColors.surface : Colors.white;
    final textCol = earned
        ? (isDark ? AppDarkColors.textPrimary : kTextDark)
        : (isDark ? AppDarkColors.textMuted : Colors.grey);

    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 16),
        decoration: BoxDecoration(
          color: cardCol,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: borderCol, width: 1.4),
          boxShadow: isDark ? AppShadows.darkCard : null,
        ),
        child: Column(
          children: [
            Opacity(
              opacity: earned ? 1.0 : 0.3,
              child: Text(emoji, style: const TextStyle(fontSize: 28)),
            ),
            const SizedBox(height: 6),
            Text(
              label,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                color: textCol,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ============================================================
// PROFILE SCREEN (REAL — shows logged-in user, Theme Mode toggle, real Log Out)
// ============================================================
class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key});

  void _logout(BuildContext context) {
    ApiService.logout();
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
      (route) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final user = ApiService.currentUser;
    final displayName = user?.name ?? 'Guest';
    final displayEmail = user?.email ?? 'Not logged in';

    final bgColor = isDark ? AppDarkColors.background : kBackground;
    final avatarBgColor = isDark ? AppDarkColors.primary : kPrimaryGreen;
    final nameColor = isDark ? AppDarkColors.textPrimary : kTextDark;
    final emailColor = isDark ? AppDarkColors.textSecondary : kTextGrey;

    return Scaffold(
      backgroundColor: bgColor,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 10),
              Center(
                child: Column(
                  children: [
                    Container(
                      width: 84,
                      height: 84,
                      decoration: BoxDecoration(
                        color: avatarBgColor,
                        shape: BoxShape.circle,
                        boxShadow: isDark ? AppShadows.darkFabGlow : null,
                      ),
                      child: const Icon(Icons.person, color: Colors.white, size: 44),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      displayName,
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: nameColor),
                    ),
                    Text(
                      displayEmail,
                      style: TextStyle(fontSize: 12, color: emailColor),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 30),

              // THEME MODE TOGGLE
              _themeToggleTile(context, isDark),

              // NAVIGATION TILES (Identical destinations & callbacks)
              _profileTile(
                context,
                Icons.list_alt_outlined,
                'My Complaints',
                isDark: isDark,
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const MyComplaintsScreen()),
                ),
              ),
              _profileTile(
                context,
                Icons.emoji_events_outlined,
                'Rewards & Badges',
                isDark: isDark,
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const RewardsScreen()),
                ),
              ),
              _profileTile(
                context,
                Icons.notifications_outlined,
                'Notification Settings',
                isDark: isDark,
              ),
              _profileTile(
                context,
                Icons.privacy_tip_outlined,
                'Privacy & Security',
                isDark: isDark,
              ),
              _profileTile(
                context,
                Icons.help_outline_rounded,
                'Help & Support',
                isDark: isDark,
              ),
              _profileTile(
                context,
                Icons.logout_rounded,
                user == null ? 'Continue to Login' : 'Log Out',
                isDestructive: true,
                isDark: isDark,
                onTap: () => _logout(context),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _themeToggleTile(BuildContext context, bool isDark) {
    final tileBg = isDark ? AppDarkColors.surface : Colors.white;
    final tileBorder = isDark ? AppDarkColors.border : Colors.transparent;
    final titleCol = isDark ? AppDarkColors.textPrimary : kTextDark;
    final subCol = isDark ? AppDarkColors.textSecondary : kTextGrey;
    final iconCol = isDark ? AppDarkColors.primary : kPrimaryGreen;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: tileBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: tileBorder, width: 1.0),
        boxShadow: isDark
            ? AppShadows.darkCard
            : [
                BoxShadow(color: Colors.black.withOpacity(0.04), blurRadius: 8, offset: const Offset(0, 2)),
              ],
      ),
      child: Row(
        children: [
          Icon(
            isDark ? Icons.dark_mode_rounded : Icons.light_mode_rounded,
            color: iconCol,
            size: 22,
          ),
          const SizedBox(width: 14),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Theme Mode',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: titleCol),
              ),
              Text(
                isDark ? 'Dark (Night City)' : 'Light (Nature)',
                style: TextStyle(fontSize: 11.5, color: subCol),
              ),
            ],
          ),
          const Spacer(),
          Switch.adaptive(
            value: isDark,
            activeColor: AppDarkColors.primary,
            activeTrackColor: AppDarkColors.primaryLight,
            inactiveThumbColor: kPrimaryGreen,
            inactiveTrackColor: const Color(0xFFC7EAC5),
            onChanged: (bool val) {
              CivicThemeController.setThemeMode(val ? ThemeMode.dark : ThemeMode.light);
            },
          ),
        ],
      ),
    );
  }

  Widget _profileTile(
    BuildContext context,
    IconData icon,
    String label, {
    bool isDestructive = false,
    bool isDark = false,
    VoidCallback? onTap,
  }) {
    final tileBg = isDark ? AppDarkColors.surface : Colors.white;
    final tileBorder = isDark ? AppDarkColors.border : Colors.transparent;
    final textCol = isDestructive
        ? (isDark ? AppDarkColors.error : Colors.red)
        : (isDark ? AppDarkColors.textPrimary : kTextDark);
    final iconCol = isDestructive
        ? (isDark ? AppDarkColors.error : Colors.red)
        : (isDark ? AppDarkColors.primary : kPrimaryGreen);
    final chevronCol = isDark ? AppDarkColors.textMuted : kTextGrey;

    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        decoration: BoxDecoration(
          color: tileBg,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: tileBorder, width: 1.0),
          boxShadow: isDark
              ? AppShadows.darkCard
              : [
                  BoxShadow(color: Colors.black.withOpacity(0.04), blurRadius: 8, offset: const Offset(0, 2)),
                ],
        ),
        child: Row(
          children: [
            Icon(icon, color: iconCol, size: 22),
            const SizedBox(width: 14),
            Text(
              label,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w500,
                color: textCol,
              ),
            ),
            const Spacer(),
            Icon(Icons.chevron_right_rounded, color: chevronCol),
          ],
        ),
      ),
    );
  }
}