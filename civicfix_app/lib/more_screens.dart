import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'api_service.dart';
import 'main.dart';
import 'report_flow.dart';
import 'screens/civic_repair_experience_screen.dart';
import 'core/services/permission_service.dart';
import 'core/services/notification_sound_service.dart';
import 'core/theme/theme_controller.dart';
import 'core/theme/app_colors.dart';
import 'core/theme/app_text_styles.dart';
import 'core/theme/app_shadows.dart';
import 'core/theme/app_icons.dart';
import 'core/theme/app_radius.dart';
import 'widgets/civic_button.dart';
import 'widgets/civic_card.dart';

const kPrimaryGreen = Color(0xFF1B7A3E);
const kBackground = Color(0xFFEFF7EE);
const kTextDark = Color(0xFF1B1B1B);
const kTextGrey = Color(0xFF5A5A5A);

// ============================================================
// NEARBY ISSUES SCREEN (Phase 6B: Real GPS, Distance & Filters)
// ============================================================
class NearbyIssuesScreen extends StatefulWidget {
  final Future<List<Complaint>> Function()? customLoader;
  final LocationResult? initialLocation;

  const NearbyIssuesScreen({
    super.key,
    this.customLoader,
    this.initialLocation,
  });

  @override
  State<NearbyIssuesScreen> createState() => _NearbyIssuesScreenState();
}

class _NearbyIssuesScreenState extends State<NearbyIssuesScreen> {
  late Future<List<Complaint>> _complaintsFuture;
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  String _selectedCategory = 'All';
  String _selectedStatus = 'All';

  LocationResult? _userLocation;
  bool _loadingLocation = true;
  String? _locationError;

  @override
  void initState() {
    super.initState();
    _userLocation = widget.initialLocation;
    _loadComplaints();
    if (widget.initialLocation != null) {
      _loadingLocation = false;
    } else {
      _loadLocation();
    }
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

  Future<void> _loadLocation() async {
    setState(() {
      _loadingLocation = true;
      _locationError = null;
    });
    try {
      final loc = await ApiService.getCurrentLocation();
      if (mounted) {
        setState(() {
          _userLocation = loc;
          _loadingLocation = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _loadingLocation = false;
          _locationError = ApiService.sanitizeErrorMessage(e, 'Could not determine your location.');
        });
      }
    }
  }

  double? _calculateDistanceKm(Complaint complaint) {
    if (_userLocation == null ||
        complaint.latitude == null ||
        complaint.longitude == null) {
      return null;
    }
    final meters = Geolocator.distanceBetween(
      _userLocation!.latitude,
      _userLocation!.longitude,
      complaint.latitude!,
      complaint.longitude!,
    );
    return meters / 1000.0;
  }

  IconData _getCategoryIcon(String category) {
    final cat = category.toLowerCase();
    if (cat.contains('pothole') || cat.contains('road')) {
      return Icons.warning_amber_rounded;
    } else if (cat.contains('garbage') || cat.contains('waste')) {
      return Icons.delete_outline_rounded;
    } else if (cat.contains('light') || cat.contains('street')) {
      return Icons.lightbulb_outline_rounded;
    } else if (cat.contains('water') || cat.contains('leak')) {
      return Icons.water_drop_outlined;
    } else if (cat.contains('traffic') || cat.contains('sign')) {
      return Icons.traffic_rounded;
    } else if (cat.contains('drain') || cat.contains('flood')) {
      return Icons.waves_rounded;
    }
    return Icons.report_problem_outlined;
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark ? AppDarkColors.background : kBackground;
    final surfaceColor = isDark ? AppDarkColors.surface : Colors.white;
    final titleColor = isDark ? AppDarkColors.textPrimary : kTextDark;
    final subColor = isDark ? AppDarkColors.textSecondary : kTextGrey;
    final borderColor = isDark ? AppDarkColors.border : AppColors.borderSubtle;
    final brandPrimary = isDark ? AppDarkColors.primary : kPrimaryGreen;

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        backgroundColor: bgColor,
        elevation: 0,
        title: Text(
          'Nearby Issues',
          style: TextStyle(
            color: titleColor,
            fontWeight: FontWeight.w700,
            fontSize: 18,
          ),
        ),
        iconTheme: IconThemeData(color: titleColor),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: Icon(Icons.refresh_rounded, color: titleColor),
            onPressed: () {
              _loadComplaints();
              _loadLocation();
            },
          ),
        ],
      ),
      body: RefreshIndicator(
        color: brandPrimary,
        backgroundColor: surfaceColor,
        onRefresh: () async {
          await Future.wait([_loadComplaints(), _loadLocation()]);
        },
        child: Column(
          children: [
            // Search and Filter Bar Header
            Container(
              color: bgColor,
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: Column(
                children: [
                  // Search Bar
                  Container(
                    decoration: BoxDecoration(
                      color: surfaceColor,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: borderColor),
                      boxShadow: isDark ? AppShadows.darkCard : AppShadows.subtle,
                    ),
                    child: TextField(
                      controller: _searchController,
                      style: TextStyle(color: titleColor, fontSize: 13.5),
                      decoration: InputDecoration(
                        hintText: 'Search nearby issues or locations...',
                        hintStyle: TextStyle(color: isDark ? AppDarkColors.textMuted : AppColors.textHint, fontSize: 13),
                        prefixIcon: Icon(Icons.search_rounded, color: isDark ? AppDarkColors.textMuted : AppColors.textMuted, size: 20),
                        suffixIcon: _searchQuery.isNotEmpty
                            ? IconButton(
                                icon: const Icon(Icons.clear_rounded, size: 18),
                                onPressed: () {
                                  _searchController.clear();
                                  setState(() => _searchQuery = '');
                                },
                              )
                            : null,
                        border: InputBorder.none,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      ),
                      onChanged: (val) => setState(() => _searchQuery = val.trim().toLowerCase()),
                    ),
                  ),
                  const SizedBox(height: 10),

                  // Category Filter Chips
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    physics: const BouncingScrollPhysics(),
                    child: Row(
                      children: [
                        'All',
                        'Pothole',
                        'Garbage Overflow',
                        'Water Leakage',
                        'Street Light',
                        'Traffic / Signage',
                      ].map((cat) {
                        final isSelected = _selectedCategory == cat;
                        return Padding(
                          padding: const EdgeInsets.only(right: 8.0),
                          child: FilterChip(
                            label: Text(cat),
                            selected: isSelected,
                            onSelected: (selected) {
                              setState(() => _selectedCategory = selected ? cat : 'All');
                            },
                            backgroundColor: surfaceColor,
                            selectedColor: isDark ? AppDarkColors.primaryLight : AppColors.primaryLight,
                            labelStyle: TextStyle(
                              fontSize: 11.5,
                              fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                              color: isSelected
                                  ? (isDark ? Colors.white : brandPrimary)
                                  : (isDark ? AppDarkColors.textSecondary : kTextDark),
                            ),
                            side: BorderSide(
                              color: isSelected
                                  ? brandPrimary
                                  : borderColor,
                              width: 1,
                            ),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                            showCheckmark: false,
                            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                  const SizedBox(height: 6),

                  // Status Filter Chips
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    physics: const BouncingScrollPhysics(),
                    child: Row(
                      children: [
                        'All',
                        'Active',
                        'In Progress',
                        'Resolved',
                      ].map((status) {
                        final isSelected = _selectedStatus == status;
                        return Padding(
                          padding: const EdgeInsets.only(right: 8.0),
                          child: ChoiceChip(
                            label: Text(status),
                            selected: isSelected,
                            onSelected: (selected) {
                              setState(() => _selectedStatus = selected ? status : 'All');
                            },
                            backgroundColor: surfaceColor,
                            selectedColor: isDark ? const Color(0x331687FF) : const Color(0xFFE8F0FE),
                            labelStyle: TextStyle(
                              fontSize: 11,
                              fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                              color: isSelected
                                  ? (isDark ? AppDarkColors.primary : const Color(0xFF1A73E8))
                                  : (isDark ? AppDarkColors.textMuted : AppColors.textSecondary),
                            ),
                            side: BorderSide(
                              color: isSelected
                                  ? (isDark ? AppDarkColors.primary : const Color(0xFF1A73E8))
                                  : borderColor,
                              width: 1,
                            ),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                            showCheckmark: false,
                            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 0),
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                ],
              ),
            ),

            // Location Notice Banner (if loading or unavailable)
            if (_loadingLocation)
              Container(
                margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: isDark ? AppDarkColors.surfaceSubdued : Colors.white,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: borderColor),
                ),
                child: Row(
                  children: [
                    SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2, color: brandPrimary),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      'Acquiring current GPS location...',
                      style: TextStyle(fontSize: 11.5, color: subColor),
                    ),
                  ],
                ),
              )
            else if (_locationError != null)
              Container(
                margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: isDark ? AppDarkColors.surfaceSubdued : Colors.white,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: borderColor),
                ),
                child: Row(
                  children: [
                    Icon(Icons.location_off_rounded, color: isDark ? AppDarkColors.warning : Colors.orange, size: 16),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Location unavailable • Showing city reports',
                        style: TextStyle(fontSize: 11.5, color: subColor),
                      ),
                    ),
                    InkWell(
                      onTap: _loadLocation,
                      child: Text(
                        'Retry',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: brandPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

            // List of Complaints
            Expanded(
              child: FutureBuilder<List<Complaint>>(
                future: _complaintsFuture,
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return Center(
                      child: CircularProgressIndicator(color: brandPrimary),
                    );
                  }

                  if (snapshot.hasError) {
                    return Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24.0),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.error_outline_rounded, size: 48, color: isDark ? AppDarkColors.error : Colors.red),
                            const SizedBox(height: 12),
                            Text(
                              'Could not load nearby issues',
                              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: titleColor),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              ApiService.sanitizeErrorMessage(
                                snapshot.error!,
                                'Could not load nearby issues. Please check your connection.',
                              ),
                              textAlign: TextAlign.center,
                              style: TextStyle(fontSize: 12, color: subColor),
                            ),
                            const SizedBox(height: 16),
                            CivicButton(
                              text: 'Try Again',
                              icon: Icons.refresh_rounded,
                              onPressed: _loadComplaints,
                            ),
                          ],
                        ),
                      ),
                    );
                  }

                  final allComplaints = snapshot.data ?? [];

                  // Filter complaints locally
                  final filtered = allComplaints.where((c) {
                    // Category filter
                    if (_selectedCategory != 'All') {
                      final cCat = c.category.toLowerCase();
                      final filterCat = _selectedCategory.toLowerCase();
                      if (!cCat.contains(filterCat) && !filterCat.contains(cCat)) {
                        return false;
                      }
                    }

                    // Status filter
                    if (_selectedStatus != 'All') {
                      if (_selectedStatus == 'Active') {
                        if (c.status == 'Resolved') return false;
                      } else if (_selectedStatus == 'In Progress') {
                        if (c.status != 'In Progress') return false;
                      } else if (_selectedStatus == 'Resolved') {
                        if (c.status != 'Resolved') return false;
                      }
                    }

                    // Search query
                    if (_searchQuery.isNotEmpty) {
                      final matchCat = c.category.toLowerCase().contains(_searchQuery);
                      final matchLoc = c.location.toLowerCase().contains(_searchQuery);
                      final matchId = c.id.toLowerCase().contains(_searchQuery);
                      if (!matchCat && !matchLoc && !matchId) return false;
                    }

                    return true;
                  }).toList();

                  // Sort by distance if GPS available
                  if (_userLocation != null) {
                    filtered.sort((a, b) {
                      final distA = _calculateDistanceKm(a) ?? double.infinity;
                      final distB = _calculateDistanceKm(b) ?? double.infinity;
                      return distA.compareTo(distB);
                    });
                  }

                  if (filtered.isEmpty) {
                    return Center(
                      child: Padding(
                        padding: const EdgeInsets.all(32.0),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              Icons.location_searching_rounded,
                              size: 54,
                              color: isDark ? AppDarkColors.textMuted : Colors.grey.shade400,
                            ),
                            const SizedBox(height: 14),
                            Text(
                              'No Nearby Issues Found',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                color: titleColor,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              _searchQuery.isNotEmpty || _selectedCategory != 'All' || _selectedStatus != 'All'
                                  ? 'Try adjusting your filters or search keywords.'
                                  : 'No complaints reported in your vicinity yet.',
                              textAlign: TextAlign.center,
                              style: TextStyle(fontSize: 12.5, color: subColor),
                            ),
                            if (_searchQuery.isNotEmpty || _selectedCategory != 'All' || _selectedStatus != 'All') ...[
                              const SizedBox(height: 16),
                              TextButton.icon(
                                icon: const Icon(Icons.clear_all_rounded, size: 18),
                                label: const Text('Reset Filters'),
                                onPressed: () {
                                  setState(() {
                                    _searchQuery = '';
                                    _searchController.clear();
                                    _selectedCategory = 'All';
                                    _selectedStatus = 'All';
                                  });
                                },
                              ),
                            ],
                          ],
                        ),
                      ),
                    );
                  }

                  return ListView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                    itemCount: filtered.length,
                    itemBuilder: (context, index) {
                      final c = filtered[index];
                      final distKm = _calculateDistanceKm(c);
                      final icon = _getCategoryIcon(c.category);

                      // Semantic colors
                      Color statusBg;
                      Color statusFg;
                      if (c.status == 'Resolved') {
                        statusBg = isDark ? AppDarkColors.successContainer : AppColors.successContainer;
                        statusFg = isDark ? AppDarkColors.textOnSuccess : AppColors.textOnSuccess;
                      } else if (c.status == 'In Progress') {
                        statusBg = isDark ? AppDarkColors.warningContainer : AppColors.warningContainer;
                        statusFg = isDark ? AppDarkColors.textOnWarning : AppColors.textOnWarning;
                      } else {
                        statusBg = isDark ? AppDarkColors.infoContainer : AppColors.infoContainer;
                        statusFg = isDark ? AppDarkColors.textOnInfo : AppColors.textOnInfo;
                      }

                      Color severityColor;
                      final sevLower = c.severity.toLowerCase();
                      if (sevLower.contains('high') || sevLower.contains('critical') || sevLower.contains('urgent')) {
                        severityColor = isDark ? AppDarkColors.error : AppColors.error;
                      } else if (sevLower.contains('medium')) {
                        severityColor = isDark ? AppDarkColors.warning : AppColors.warning;
                      } else {
                        severityColor = isDark ? AppDarkColors.primary : kPrimaryGreen;
                      }

                      return Container(
                        margin: const EdgeInsets.only(bottom: 12),
                        decoration: BoxDecoration(
                          color: surfaceColor,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: borderColor, width: 1),
                          boxShadow: isDark ? AppShadows.darkCard : AppShadows.subtle,
                        ),
                        child: Material(
                          color: Colors.transparent,
                          borderRadius: BorderRadius.circular(16),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(16),
                            onTap: () {
                              Navigator.of(context).push(
                                slideFadeRoute(TimelineScreen(complaintId: c.id)),
                              );
                            },
                            child: Padding(
                              padding: const EdgeInsets.all(14),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Container(
                                    width: 44,
                                    height: 44,
                                    decoration: BoxDecoration(
                                      color: isDark ? AppDarkColors.primaryTint : AppColors.primaryLight,
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    child: Icon(icon, color: brandPrimary, size: 22),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                          children: [
                                            Expanded(
                                              child: Text(
                                                c.category,
                                                style: TextStyle(
                                                  fontSize: 14,
                                                  fontWeight: FontWeight.w700,
                                                  color: titleColor,
                                                ),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ),
                                            const SizedBox(width: 6),
                                            Container(
                                              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                                              decoration: BoxDecoration(
                                                color: statusBg,
                                                borderRadius: BorderRadius.circular(6),
                                              ),
                                              child: Text(
                                                c.status,
                                                style: TextStyle(
                                                  fontSize: 10.5,
                                                  fontWeight: FontWeight.w700,
                                                  color: statusFg,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 4),
                                        Row(
                                          children: [
                                            if (distKm != null) ...[
                                              Container(
                                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                                decoration: BoxDecoration(
                                                  color: isDark ? const Color(0x281687FF) : const Color(0xFFE8F0FE),
                                                  borderRadius: BorderRadius.circular(6),
                                                ),
                                                child: Row(
                                                  mainAxisSize: MainAxisSize.min,
                                                  children: [
                                                    Icon(
                                                      Icons.near_me_rounded,
                                                      size: 11,
                                                      color: isDark ? AppDarkColors.primary : const Color(0xFF1A73E8),
                                                    ),
                                                    const SizedBox(width: 3),
                                                    Text(
                                                      '${distKm.toStringAsFixed(1)} km',
                                                      style: TextStyle(
                                                        fontSize: 10.5,
                                                        fontWeight: FontWeight.w700,
                                                        color: isDark ? AppDarkColors.primary : const Color(0xFF1A73E8),
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                              const SizedBox(width: 6),
                                            ],
                                            Expanded(
                                              child: Text(
                                                c.location,
                                                style: TextStyle(fontSize: 12, color: subColor),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 8),
                                        Row(
                                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                          children: [
                                            Text(
                                              'ID: ${c.id}',
                                              style: TextStyle(
                                                fontSize: 11,
                                                fontWeight: FontWeight.w500,
                                                color: isDark ? AppDarkColors.textMuted : AppColors.textMuted,
                                              ),
                                            ),
                                            Container(
                                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                              decoration: BoxDecoration(
                                                color: severityColor.withValues(alpha: isDark ? 0.22 : 0.12),
                                                borderRadius: BorderRadius.circular(6),
                                              ),
                                              child: Text(
                                                '${c.severity} Priority',
                                                style: TextStyle(
                                                  fontSize: 10,
                                                  fontWeight: FontWeight.w700,
                                                  color: severityColor,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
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
                    Material(
                      color: Colors.transparent,
                      borderRadius: BorderRadius.circular(8),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () {
                          Navigator.of(context).push(
                            slideFadeRoute(
                              CivicRepairExperienceScreen(
                                complaintId: complaint.id,
                                initialComplaint: complaint,
                              ),
                            ),
                          );
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                          child: Row(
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
                        ),
                      ),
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
              ApiService.sanitizeErrorMessage(
                errorMsg,
                'Please check your internet connection and try again.',
              ),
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
// CIVIC IMPACT & STATISTICS SCREEN (Phase 6C: Real Data & Metrics)
// ============================================================
class CivicImpactScreen extends StatefulWidget {
  final Future<Map<String, dynamic>> Function()? customStatsLoader;
  final Future<List<Complaint>> Function()? customComplaintsLoader;

  const CivicImpactScreen({
    super.key,
    this.customStatsLoader,
    this.customComplaintsLoader,
  });

  @override
  State<CivicImpactScreen> createState() => _CivicImpactScreenState();
}

class _CivicImpactScreenState extends State<CivicImpactScreen> {
  late Future<Map<String, dynamic>> _statsFuture;
  late Future<List<Complaint>> _complaintsFuture;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  void _loadData() {
    setState(() {
      _statsFuture = widget.customStatsLoader != null
          ? widget.customStatsLoader!()
          : ApiService.getStats();
      _complaintsFuture = widget.customComplaintsLoader != null
          ? widget.customComplaintsLoader!()
          : ApiService.getComplaints();
    });
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark ? AppDarkColors.background : kBackground;
    final surfaceColor = isDark ? AppDarkColors.surface : Colors.white;
    final titleColor = isDark ? AppDarkColors.textPrimary : kTextDark;
    final subColor = isDark ? AppDarkColors.textSecondary : kTextGrey;
    final borderColor = isDark ? AppDarkColors.border : AppColors.borderSubtle;
    final brandPrimary = isDark ? AppDarkColors.primary : kPrimaryGreen;

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        backgroundColor: bgColor,
        elevation: 0,
        title: Text(
          'Civic Impact & Statistics',
          style: TextStyle(
            color: titleColor,
            fontWeight: FontWeight.w700,
            fontSize: 18,
          ),
        ),
        iconTheme: IconThemeData(color: titleColor),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: Icon(Icons.refresh_rounded, color: titleColor),
            onPressed: _loadData,
          ),
        ],
      ),
      body: RefreshIndicator(
        color: brandPrimary,
        backgroundColor: surfaceColor,
        onRefresh: () async {
          _loadData();
          await Future.wait([_statsFuture, _complaintsFuture]);
        },
        child: FutureBuilder<List<dynamic>>(
          future: Future.wait([_statsFuture, _complaintsFuture]),
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return Center(
                child: CircularProgressIndicator(color: brandPrimary),
              );
            }

            if (snapshot.hasError) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(24.0),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.error_outline_rounded,
                        size: 48,
                        color: isDark ? AppDarkColors.error : Colors.red,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'Could not load civic statistics',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: titleColor,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        ApiService.sanitizeErrorMessage(
                          snapshot.error!,
                          'Could not load civic statistics. Please check your connection.',
                        ),
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 12, color: subColor),
                      ),
                      const SizedBox(height: 16),
                      CivicButton(
                        text: 'Try Again',
                        icon: Icons.refresh_rounded,
                        onPressed: _loadData,
                      ),
                    ],
                  ),
                ),
              );
            }

            final stats = (snapshot.data?[0] as Map<String, dynamic>?) ?? {};
            final complaints = (snapshot.data?[1] as List<Complaint>?) ?? [];

            // Calculate Community Stats
            final totalReports = stats['total'] ?? complaints.length;
            final resolvedCount = stats['resolved'] ??
                complaints.where((c) => c.status == 'Resolved').length;
            final inProgressCount = stats['in_progress'] ??
                complaints.where((c) => c.status == 'In Progress').length;
            final pendingCount = stats['pending'] ??
                complaints
                    .where((c) =>
                        c.status != 'Resolved' && c.status != 'In Progress')
                    .length;
            final activeCount = inProgressCount + pendingCount;
            final resolutionRate = totalReports > 0
                ? ((resolvedCount / totalReports) * 100).round()
                : 0;

            // Calculate Category Distribution
            final Map<String, int> categoryCounts = {};
            for (final c in complaints) {
              categoryCounts[c.category] =
                  (categoryCounts[c.category] ?? 0) + 1;
            }
            final sortedCategories = categoryCounts.entries.toList()
              ..sort((a, b) => b.value.compareTo(a.value));

            // User Info
            final user = ApiService.currentUser;
            final userName = user?.name ?? 'Citizen';

            return SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 40),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // 1. Community Resolution Gauge Card
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      gradient: isDark
                          ? const LinearGradient(
                              colors: [Color(0xFF102A4A), Color(0xFF09172A)],
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                            )
                          : const LinearGradient(
                              colors: [AppColors.primary, AppColors.primaryDark],
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                            ),
                      borderRadius: AppRadius.allXxl,
                      border: isDark
                          ? Border.all(color: const Color(0x331687FF), width: 1.0)
                          : null,
                      boxShadow: isDark
                          ? AppShadows.darkPrimaryGlow
                          : AppShadows.primaryGlow,
                    ),
                    child: Row(
                      children: [
                        // Circular Gauge
                        SizedBox(
                          width: 84,
                          height: 84,
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              SizedBox(
                                width: 84,
                                height: 84,
                                child: CircularProgressIndicator(
                                  value: totalReports > 0
                                      ? (resolvedCount / totalReports)
                                          .clamp(0.0, 1.0)
                                      : 0.0,
                                  strokeWidth: 8,
                                  backgroundColor:
                                      Colors.white.withValues(alpha: 0.20),
                                  valueColor: AlwaysStoppedAnimation<Color>(
                                    isDark
                                        ? const Color(0xFF60A5FA)
                                        : Colors.white,
                                  ),
                                ),
                              ),
                              Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    '$resolutionRate%',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 18,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  Text(
                                    'Resolved',
                                    style: TextStyle(
                                      color: Colors.white.withValues(alpha: 0.8),
                                      fontSize: 9,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 20),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Icon(
                                    Icons.insights_rounded,
                                    color: isDark
                                        ? const Color(0xFF60A5FA)
                                        : Colors.white,
                                    size: 18,
                                  ),
                                  const SizedBox(width: 6),
                                  const Text(
                                    'City Resolution Pace',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 15,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Text(
                                totalReports > 0
                                    ? '$resolvedCount of $totalReports reported issues resolved across municipal zones.'
                                    : 'No civic issues currently recorded in the system.',
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.85),
                                  fontSize: 12,
                                  height: 1.35,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),

                  // 2. Community Key Metrics
                  Text(
                    'Community Overview',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: titleColor,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: _kpiCard(
                          context,
                          title: 'Total Reports',
                          value: totalReports.toString(),
                          icon: Icons.assignment_rounded,
                          color: isDark ? AppDarkColors.primary : const Color(0xFF1A73E8),
                          isDark: isDark,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _kpiCard(
                          context,
                          title: 'Active Issues',
                          value: activeCount.toString(),
                          icon: Icons.error_outline_rounded,
                          color: isDark ? AppDarkColors.error : AppColors.error,
                          isDark: isDark,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: _kpiCard(
                          context,
                          title: 'In Progress',
                          value: inProgressCount.toString(),
                          icon: Icons.pending_actions_rounded,
                          color: isDark ? AppDarkColors.warning : const Color(0xFFE08E1D),
                          isDark: isDark,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _kpiCard(
                          context,
                          title: 'Resolved',
                          value: resolvedCount.toString(),
                          icon: Icons.check_circle_outline_rounded,
                          color: isDark ? AppDarkColors.success : kPrimaryGreen,
                          isDark: isDark,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 24),

                  // 3. Category Distribution & Proportions
                  Text(
                    'Category Breakdown',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: titleColor,
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (sortedCategories.isEmpty)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: surfaceColor,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: borderColor),
                      ),
                      child: Center(
                        child: Text(
                          'No category data available yet.',
                          style: TextStyle(fontSize: 13, color: subColor),
                        ),
                      ),
                    )
                  else
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: surfaceColor,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: borderColor),
                        boxShadow: isDark ? AppShadows.darkCard : AppShadows.subtle,
                      ),
                      child: Column(
                        children: sortedCategories.map((entry) {
                          final pct = complaints.isNotEmpty
                              ? (entry.value / complaints.length)
                              : 0.0;
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 14.0),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text(
                                      entry.key,
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                        color: titleColor,
                                      ),
                                    ),
                                    Text(
                                      '${entry.value} (${(pct * 100).round()}%)',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                        color: brandPrimary,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(6),
                                  child: LinearProgressIndicator(
                                    value: pct.clamp(0.0, 1.0),
                                    minHeight: 7,
                                    backgroundColor: isDark
                                        ? const Color(0xFF162536)
                                        : const Color(0xFFE8EEEC),
                                    valueColor: AlwaysStoppedAnimation<Color>(
                                      brandPrimary,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                  const SizedBox(height: 24),

                  // 4. Personal Activity Footprint
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: surfaceColor,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: borderColor),
                      boxShadow: isDark ? AppShadows.darkCard : AppShadows.subtle,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(Icons.person_pin_rounded,
                                color: brandPrimary, size: 22),
                            const SizedBox(width: 10),
                            Text(
                              '$userName\'s Civic Activity',
                              style: TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w700,
                                color: titleColor,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Text(
                          'You are actively helping keep your city safe and responsive by tracking live civic issues.',
                          style: TextStyle(
                            fontSize: 12,
                            color: subColor,
                            height: 1.35,
                          ),
                        ),
                        const SizedBox(height: 14),
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            icon: const Icon(Icons.list_alt_rounded, size: 18),
                            label: const Text('View My Submitted Complaints'),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: brandPrimary,
                              side: BorderSide(color: brandPrimary),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                              padding: const EdgeInsets.symmetric(vertical: 12),
                            ),
                            onPressed: () {
                              Navigator.of(context).push(
                                slideFadeRoute(const MyComplaintsScreen()),
                              );
                            },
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
    );
  }

  Widget _kpiCard(
    BuildContext context, {
    required String title,
    required String value,
    required IconData icon,
    required Color color,
    required bool isDark,
  }) {
    final surfaceColor = isDark ? AppDarkColors.surface : Colors.white;
    final borderColor = isDark ? AppDarkColors.border : AppColors.borderSubtle;
    final titleColor = isDark ? AppDarkColors.textSecondary : kTextGrey;
    final valueColor = isDark ? AppDarkColors.textPrimary : kTextDark;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: surfaceColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: borderColor),
        boxShadow: isDark ? AppShadows.darkCard : AppShadows.subtle,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: titleColor,
                ),
              ),
              Icon(icon, color: color, size: 18),
            ],
          ),
          const SizedBox(height: 8),
          TweenAnimationBuilder<double>(
            tween: Tween<double>(
              begin: 0,
              end: double.tryParse(value) ?? 0.0,
            ),
            duration: const Duration(milliseconds: 600),
            curve: Curves.easeOutCubic,
            builder: (context, val, _) {
              return Text(
                val.round().toString(),
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: valueColor,
                  letterSpacing: -0.5,
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

// ============================================================
// REWARDS SCREEN (Phase 6D: Honest Civic Recognition & CTA)
// ============================================================
class RewardsScreen extends StatelessWidget {
  const RewardsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark ? AppDarkColors.background : kBackground;
    final surfaceColor = isDark ? AppDarkColors.surface : Colors.white;
    final titleColor = isDark ? AppDarkColors.textPrimary : kTextDark;
    final subColor = isDark ? AppDarkColors.textSecondary : kTextGrey;
    final brandPrimary = isDark ? AppDarkColors.primary : kPrimaryGreen;

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        backgroundColor: bgColor,
        elevation: 0,
        title: Text(
          'Civic Rewards & Recognition',
          style: TextStyle(
            color: titleColor,
            fontWeight: FontWeight.w700,
            fontSize: 18,
          ),
        ),
        iconTheme: IconThemeData(color: titleColor),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 40),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 1. Top Banner Card (Honest Coming Soon state)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(22),
              decoration: BoxDecoration(
                gradient: isDark
                    ? const LinearGradient(
                        colors: [Color(0xFF102A4A), Color(0xFF09172A)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      )
                    : const LinearGradient(
                        colors: [AppColors.primary, AppColors.primaryDark],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                borderRadius: AppRadius.allXxl,
                border: isDark
                    ? Border.all(color: const Color(0x331687FF), width: 1.0)
                    : null,
                boxShadow: isDark
                    ? AppShadows.darkPrimaryGlow
                    : AppShadows.primaryGlow,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: isDark
                              ? const Color(0x331687FF)
                              : Colors.white.withValues(alpha: 0.20),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Text(
                          'Coming Soon',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.4,
                          ),
                        ),
                      ),
                      const Icon(
                        Icons.emoji_events_rounded,
                        color: Colors.white,
                        size: 28,
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  const Text(
                    'Civic Recognition Program',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Earn verified community badges and civic recognition for reporting real neighborhood issues and participating in municipal improvements.',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.85),
                      fontSize: 12.5,
                      height: 1.35,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),

            // 2. Upcoming Recognition Tiers
            Text(
              'Upcoming Milestone Badges',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: titleColor,
              ),
            ),
            const SizedBox(height: 12),
            _badgeTierCard(
              context,
              emoji: '🥉',
              title: 'Civic Contributor',
              description: 'Awarded for submitting your first verified civic issue report.',
              isDark: isDark,
            ),
            const SizedBox(height: 10),
            _badgeTierCard(
              context,
              emoji: '🥈',
              title: 'Neighborhood Guardian',
              description: 'Awarded for contributing 5+ verified reports in your local area.',
              isDark: isDark,
            ),
            const SizedBox(height: 10),
            _badgeTierCard(
              context,
              emoji: '🥇',
              title: 'Civic Champion',
              description: 'Awarded for community leadership and resolving critical safety hazards.',
              isDark: isDark,
            ),
            const SizedBox(height: 26),

            // 3. Engagement CTA Card (Report Issue)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: surfaceColor,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: isDark ? const Color(0x331687FF) : AppColors.primaryLight,
                  width: 1.2,
                ),
                boxShadow: isDark ? AppShadows.darkCard : AppShadows.subtle,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: isDark
                              ? AppDarkColors.primaryTint
                              : AppColors.primaryLight,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Icon(
                          Icons.campaign_rounded,
                          color: brandPrimary,
                          size: 22,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Make a Real Impact Today',
                              style: TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w700,
                                color: titleColor,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Help improve your city.',
                              style: TextStyle(
                                fontSize: 12,
                                color: subColor,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Every verified report directly alerts the municipal authority, enabling faster repairs for roads, waste management, and lighting.',
                    style: TextStyle(
                      fontSize: 12,
                      color: subColor,
                      height: 1.35,
                    ),
                  ),
                  const SizedBox(height: 16),
                  CivicButton(
                    text: 'Report an Issue Now',
                    icon: Icons.add_a_photo_rounded,
                    onPressed: () {
                      Navigator.of(context).push(
                        slideFadeRoute(
                          const ReportIssueScreen(),
                          settings: const RouteSettings(name: 'ReportIssue'),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _badgeTierCard(
    BuildContext context, {
    required String emoji,
    required String title,
    required String description,
    required bool isDark,
  }) {
    final surfaceColor = isDark ? AppDarkColors.surface : Colors.white;
    final borderColor = isDark ? AppDarkColors.border : AppColors.borderSubtle;
    final titleColor = isDark ? AppDarkColors.textPrimary : kTextDark;
    final subColor = isDark ? AppDarkColors.textSecondary : kTextGrey;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: surfaceColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: borderColor),
        boxShadow: isDark ? AppShadows.darkCard : AppShadows.subtle,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(emoji, style: const TextStyle(fontSize: 26)),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: titleColor,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  description,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: subColor,
                    height: 1.3,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ============================================================
// PROFILE SCREEN (Phase 7: Premium Account Center & Settings)
// ============================================================
class ProfileScreen extends StatefulWidget {
  final Future<List<Complaint>> Function()? customLoader;

  const ProfileScreen({super.key, this.customLoader});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> with WidgetsBindingObserver {
  List<Complaint>? _complaints;
  bool _isLoadingComplaints = true;
  CivicPermissionStatus _locationStatus = CivicPermissionStatus.denied;
  CivicPermissionStatus _notificationStatus = CivicPermissionStatus.denied;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadComplaints();
    _checkPermissions();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _checkPermissions();
    }
  }

  Future<void> _checkPermissions() async {
    final loc = await SmartPermissionManager.checkLocationStatus();
    final notif = await SmartPermissionManager.checkNotificationStatus();
    if (mounted) {
      setState(() {
        _locationStatus = loc;
        _notificationStatus = notif;
      });
    }
  }

  Future<void> _loadComplaints() async {
    try {
      final list = widget.customLoader != null
          ? await widget.customLoader!()
          : await ApiService.getComplaints();
      if (mounted) {
        setState(() {
          _complaints = list;
          _isLoadingComplaints = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _isLoadingComplaints = false;
        });
      }
    }
  }

  String _getInitials(String name) {
    final clean = name.trim();
    if (clean.isEmpty || clean.toLowerCase() == 'guest') return 'C';
    final parts = clean.split(RegExp(r'\s+'));
    if (parts.length >= 2) {
      final first = parts[0].isNotEmpty ? parts[0][0] : '';
      final second = parts[1].isNotEmpty ? parts[1][0] : '';
      return '$first$second'.toUpperCase();
    }
    return clean.isNotEmpty ? clean[0].toUpperCase() : 'C';
  }

  Future<void> _confirmLogout(BuildContext context) async {
    final user = ApiService.currentUser;
    if (user == null) {
      Navigator.of(context).pushAndRemoveUntil(
        slideFadeRoute(const LoginScreen()),
        (route) => false,
      );
      return;
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surfaceColor = isDark ? AppDarkColors.surface : Colors.white;
    final titleColor = isDark ? AppDarkColors.textPrimary : AppColors.textDark;
    final bodyColor = isDark ? AppDarkColors.textSecondary : AppColors.textSecondary;

    final shouldLogout = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: surfaceColor,
        shape: RoundedRectangleBorder(borderRadius: AppRadius.allXl),
        icon: Container(
          width: 52,
          height: 52,
          decoration: BoxDecoration(
            color: (isDark ? AppDarkColors.error : AppColors.error).withValues(alpha: 0.12),
            shape: BoxShape.circle,
          ),
          child: Icon(
            Icons.logout_rounded,
            color: isDark ? AppDarkColors.error : AppColors.error,
            size: 26,
          ),
        ),
        title: Text(
          'Log Out?',
          textAlign: TextAlign.center,
          style: AppTextStyles.headingMedium.copyWith(
            color: titleColor,
            fontWeight: FontWeight.w700,
          ),
        ),
        content: Text(
          'Are you sure you want to log out of your CivicFix account?',
          textAlign: TextAlign.center,
          style: AppTextStyles.bodyMedium.copyWith(
            color: bodyColor,
          ),
        ),
        actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        actions: [
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => Navigator.of(ctx).pop(false),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: isDark ? AppDarkColors.textPrimary : AppColors.textDark,
                    side: BorderSide(
                      color: isDark ? AppDarkColors.border : AppColors.border,
                    ),
                    shape: RoundedRectangleBorder(borderRadius: AppRadius.allMd),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                  child: const Text('Cancel'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: ElevatedButton(
                  onPressed: () => Navigator.of(ctx).pop(true),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: isDark ? AppDarkColors.error : AppColors.error,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(borderRadius: AppRadius.allMd),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                  child: const Text('Log Out'),
                ),
              ),
            ],
          ),
        ],
      ),
    );

    if (shouldLogout != true) return;
    if (!mounted) return;

    ApiService.logout();
    NotificationSoundService.resetStartupState();
    Navigator.of(this.context).pushAndRemoveUntil(
      slideFadeRoute(const LoginScreen()),
      (route) => false,
    );
  }

  void _showPermissionsCenter(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surfaceColor = isDark ? AppDarkColors.surface : Colors.white;
    final titleColor = isDark ? AppDarkColors.textPrimary : AppColors.textDark;
    final bodyColor = isDark ? AppDarkColors.textSecondary : AppColors.textSecondary;
    final brandPrimary = isDark ? AppDarkColors.primary : AppColors.primary;

    showModalBottomSheet(
      context: context,
      backgroundColor: surfaceColor,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: AppRadius.topSheet),
      builder: (ctx) => StatefulBuilder(
        builder: (modalCtx, setModalState) {
          final isLocGranted = _locationStatus == CivicPermissionStatus.granted;
          final isNotifGranted = _notificationStatus == CivicPermissionStatus.granted;

          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 20, 24, 28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: isDark ? AppDarkColors.borderStrong : AppColors.border,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: brandPrimary.withValues(alpha: 0.12),
                          borderRadius: AppRadius.allMd,
                        ),
                        child: Icon(Icons.security_rounded, color: brandPrimary, size: 24),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'App Permissions Center',
                              style: AppTextStyles.cardTitle.copyWith(
                                color: titleColor,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              'Live system permissions & access control',
                              style: AppTextStyles.caption.copyWith(color: bodyColor),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),

                  // Location Row
                  _buildPermissionTile(
                    title: 'Location Access',
                    subtitle: isLocGranted
                        ? 'Allowed for accurate civic issue geotagging'
                        : (_locationStatus == CivicPermissionStatus.serviceDisabled
                            ? 'GPS service is currently turned off'
                            : 'Needs access to pin civic issues'),
                    icon: Icons.location_on_outlined,
                    isGranted: isLocGranted,
                    actionText: isLocGranted ? 'Manage' : 'Allow',
                    onAction: () async {
                      if (_locationStatus == CivicPermissionStatus.serviceDisabled) {
                        await SmartPermissionManager.openLocationSettings();
                      } else if (_locationStatus == CivicPermissionStatus.permanentlyDenied || isLocGranted) {
                        await SmartPermissionManager.openAppSettings();
                      } else {
                        await SmartPermissionManager.requestLocationPermission();
                        await _checkPermissions();
                        setModalState(() {});
                      }
                    },
                    isDark: isDark,
                  ),
                  const SizedBox(height: 12),

                  // Notification Row
                  _buildPermissionTile(
                    title: 'Push Notifications',
                    subtitle: isNotifGranted
                        ? 'Allowed for real-time complaint status alerts'
                        : 'Needs access to notify you of issue resolution',
                    icon: Icons.notifications_active_outlined,
                    isGranted: isNotifGranted,
                    actionText: isNotifGranted ? 'Manage' : 'Allow',
                    onAction: () async {
                      if (isNotifGranted) {
                        await SmartPermissionManager.openAppSettings();
                      } else {
                        await SmartPermissionManager.requestNotificationPermission();
                        await _checkPermissions();
                        setModalState(() {});
                      }
                    },
                    isDark: isDark,
                  ),
                  const SizedBox(height: 12),

                  // Camera Row
                  _buildPermissionTile(
                    title: 'Camera Access',
                    subtitle: 'Requested when capturing live photos of civic issues',
                    icon: Icons.camera_alt_outlined,
                    isGranted: true,
                    actionText: 'Manage',
                    onAction: () => SmartPermissionManager.openAppSettings(),
                    isDark: isDark,
                  ),

                  const SizedBox(height: 24),
                  CivicButton(
                    text: 'Done',
                    size: CivicButtonSize.medium,
                    onPressed: () => Navigator.of(ctx).pop(),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildPermissionTile({
    required String title,
    required String subtitle,
    required IconData icon,
    required bool isGranted,
    required String actionText,
    required VoidCallback onAction,
    required bool isDark,
  }) {
    final titleColor = isDark ? AppDarkColors.textPrimary : AppColors.textDark;
    final bodyColor = isDark ? AppDarkColors.textSecondary : AppColors.textSecondary;
    final brandPrimary = isDark ? AppDarkColors.primary : AppColors.primary;
    final successColor = isDark ? AppDarkColors.success : AppColors.success;
    final warningColor = isDark ? AppDarkColors.warning : AppColors.warning;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isDark ? AppDarkColors.surfaceSubdued : AppColors.surfaceSubdued,
        borderRadius: AppRadius.allMd,
        border: Border.all(
          color: isDark ? AppDarkColors.border : AppColors.borderSubtle,
        ),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: (isGranted ? successColor : warningColor).withValues(alpha: 0.12),
              shape: BoxShape.circle,
            ),
            child: Icon(
              icon,
              size: 20,
              color: isGranted ? successColor : warningColor,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      title,
                      style: AppTextStyles.labelMedium.copyWith(
                        color: titleColor,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: (isGranted ? successColor : warningColor).withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        isGranted ? 'Allowed' : 'Needs Access',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: isGranted ? successColor : warningColor,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  subtitle,
                  style: AppTextStyles.caption.copyWith(color: bodyColor),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          TextButton(
            onPressed: onAction,
            style: TextButton.styleFrom(
              foregroundColor: brandPrimary,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: Text(
              actionText,
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }

  void _showNotificationSettings(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surfaceColor = isDark ? AppDarkColors.surface : Colors.white;
    final titleColor = isDark ? AppDarkColors.textPrimary : AppColors.textDark;
    final bodyColor = isDark ? AppDarkColors.textSecondary : AppColors.textSecondary;
    final brandPrimary = isDark ? AppDarkColors.primary : AppColors.primary;

    showModalBottomSheet(
      context: context,
      backgroundColor: surfaceColor,
      shape: const RoundedRectangleBorder(borderRadius: AppRadius.topSheet),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: isDark ? AppDarkColors.borderStrong : AppColors.border,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: brandPrimary.withValues(alpha: 0.12),
                      borderRadius: AppRadius.allMd,
                    ),
                    child: Icon(Icons.notifications_active_rounded, color: brandPrimary, size: 24),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Notification Settings',
                          style: AppTextStyles.cardTitle.copyWith(
                            color: titleColor,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          'Firebase Cloud Messaging (FCM)',
                          style: AppTextStyles.caption.copyWith(color: bodyColor),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: isDark ? AppDarkColors.surfaceSubdued : AppColors.surfaceSubdued,
                  borderRadius: AppRadius.allMd,
                  border: Border.all(
                    color: isDark ? AppDarkColors.border : AppColors.borderSubtle,
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.check_circle_rounded,
                      color: isDark ? AppDarkColors.success : AppColors.success,
                      size: 20,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Push notifications are active on this device for real-time complaint status updates.',
                        style: AppTextStyles.bodySmall.copyWith(color: titleColor),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: isDark ? AppDarkColors.surfaceElevated : const Color(0xFFF9FAFB),
                  borderRadius: AppRadius.allMd,
                  border: Border.all(
                    color: isDark ? AppDarkColors.borderSubtle : AppColors.borderSubtle,
                  ),
                ),
                child: Row(
                  children: [
                    Icon(Icons.volume_up_rounded, color: brandPrimary, size: 20),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Check Your Notification Sound',
                            style: AppTextStyles.labelMedium.copyWith(
                              color: titleColor,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'stay_interstellar.wav plays for pending unread alerts and incoming civic updates.',
                            style: AppTextStyles.caption.copyWith(color: bodyColor),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () {
                        SmartPermissionManager.openAppSettings();
                        Navigator.of(ctx).pop();
                      },
                      icon: const Icon(Icons.settings_rounded, size: 18),
                      label: const Text('App Settings'),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(borderRadius: AppRadius.allMd),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: CivicButton(
                      text: 'Done',
                      size: CivicButtonSize.medium,
                      onPressed: () => Navigator.of(ctx).pop(),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showLocationSettings(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surfaceColor = isDark ? AppDarkColors.surface : Colors.white;
    final titleColor = isDark ? AppDarkColors.textPrimary : AppColors.textDark;
    final bodyColor = isDark ? AppDarkColors.textSecondary : AppColors.textSecondary;
    final brandPrimary = isDark ? AppDarkColors.primary : AppColors.primary;
    final isGranted = _locationStatus == CivicPermissionStatus.granted;

    showModalBottomSheet(
      context: context,
      backgroundColor: surfaceColor,
      shape: const RoundedRectangleBorder(borderRadius: AppRadius.topSheet),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: isDark ? AppDarkColors.borderStrong : AppColors.border,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: brandPrimary.withValues(alpha: 0.12),
                      borderRadius: AppRadius.allMd,
                    ),
                    child: Icon(Icons.location_on_rounded, color: brandPrimary, size: 24),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Location & GPS Settings',
                          style: AppTextStyles.cardTitle.copyWith(
                            color: titleColor,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          'Hardware GPS & app permissions',
                          style: AppTextStyles.caption.copyWith(color: bodyColor),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: isDark ? AppDarkColors.surfaceSubdued : AppColors.surfaceSubdued,
                  borderRadius: AppRadius.allMd,
                  border: Border.all(
                    color: isDark ? AppDarkColors.border : AppColors.borderSubtle,
                  ),
                ),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Icon(
                          _locationStatus == CivicPermissionStatus.serviceDisabled
                              ? Icons.location_off_rounded
                              : Icons.check_circle_rounded,
                          color: _locationStatus == CivicPermissionStatus.serviceDisabled
                              ? (isDark ? AppDarkColors.error : AppColors.error)
                              : (isDark ? AppDarkColors.success : AppColors.success),
                          size: 18,
                        ),
                        const SizedBox(width: 10),
                        Text(
                          'GPS Hardware Service: ',
                          style: AppTextStyles.bodySmall.copyWith(
                            color: titleColor,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          _locationStatus == CivicPermissionStatus.serviceDisabled ? 'Disabled' : 'Active',
                          style: AppTextStyles.bodySmall.copyWith(
                            color: _locationStatus == CivicPermissionStatus.serviceDisabled
                                ? (isDark ? AppDarkColors.error : AppColors.error)
                                : (isDark ? AppDarkColors.textOnSuccess : AppColors.success),
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Icon(
                          isGranted ? Icons.check_circle_rounded : Icons.info_outline_rounded,
                          color: isGranted
                              ? (isDark ? AppDarkColors.success : AppColors.success)
                              : (isDark ? AppDarkColors.warning : AppColors.warning),
                          size: 18,
                        ),
                        const SizedBox(width: 10),
                        Text(
                          'App Permission: ',
                          style: AppTextStyles.bodySmall.copyWith(
                            color: titleColor,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Expanded(
                          child: Text(
                            isGranted
                                ? 'Granted'
                                : (_locationStatus == CivicPermissionStatus.permanentlyDenied
                                    ? 'Permanently Denied'
                                    : 'Not Granted'),
                            style: AppTextStyles.bodySmall.copyWith(
                              color: isGranted
                                  ? (isDark ? AppDarkColors.textOnSuccess : AppColors.success)
                                  : (isDark ? AppDarkColors.warning : AppColors.warning),
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'GPS is only requested during civic issue reporting to snap exact coordinates.',
                style: AppTextStyles.caption.copyWith(color: bodyColor),
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () {
                        SmartPermissionManager.openAppSettings();
                        Navigator.of(ctx).pop();
                      },
                      icon: const Icon(Icons.settings_rounded, size: 18),
                      label: const Text('App Settings'),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(borderRadius: AppRadius.allMd),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: CivicButton(
                      text: 'Done',
                      size: CivicButtonSize.medium,
                      onPressed: () => Navigator.of(ctx).pop(),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showAboutDialog(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surfaceColor = isDark ? AppDarkColors.surface : Colors.white;
    final titleColor = isDark ? AppDarkColors.textPrimary : AppColors.textDark;
    final brandPrimary = isDark ? AppDarkColors.primary : AppColors.primary;

    showModalBottomSheet(
      context: context,
      backgroundColor: surfaceColor,
      shape: const RoundedRectangleBorder(borderRadius: AppRadius.topSheet),
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: isDark ? AppDarkColors.borderStrong : AppColors.border,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: isDark
                            ? const [AppDarkColors.primary, AppDarkColors.primaryDark]
                            : const [AppColors.primary, AppColors.primaryDark],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: AppRadius.allLg,
                    ),
                    child: const Icon(Icons.location_city_rounded, color: Colors.white, size: 28),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'CivicFix AI',
                          style: AppTextStyles.headingMedium.copyWith(
                            color: titleColor,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          'Version 1.0.0+1',
                          style: AppTextStyles.caption.copyWith(
                            color: brandPrimary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Text(
                'AI-assisted civic issue reporting & urban infrastructure intelligence.',
                style: AppTextStyles.bodyMedium.copyWith(
                  color: titleColor,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: isDark ? AppDarkColors.surfaceSubdued : AppColors.surfaceSubdued,
                  borderRadius: AppRadius.allMd,
                  border: Border.all(
                    color: isDark ? AppDarkColors.border : AppColors.borderSubtle,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Core AI & Platform Stack',
                      style: AppTextStyles.labelMedium.copyWith(
                        color: titleColor,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    _techPill('YOLOv8', 'Real-time On-Device & Edge Detection', isDark),
                    const SizedBox(height: 6),
                    _techPill('CivicFix AI Vision', 'Local YOLOv8n Multi-Category Validation', isDark),
                    const SizedBox(height: 6),
                    _techPill('OSRM & OSM', 'Road Snapping & Map Intelligence', isDark),
                    const SizedBox(height: 6),
                    _techPill('Firebase FCM', 'Real-Time Dispatch Notifications', isDark),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              CivicButton(
                text: 'Close',
                size: CivicButtonSize.medium,
                onPressed: () => Navigator.of(ctx).pop(),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _techPill(String title, String desc, bool isDark) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('• ', style: TextStyle(fontWeight: FontWeight.w700)),
        Expanded(
          child: RichText(
            text: TextSpan(
              style: TextStyle(
                fontSize: 12,
                color: isDark ? AppDarkColors.textSecondary : AppColors.textSecondary,
              ),
              children: [
                TextSpan(
                  text: '$title: ',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: isDark ? AppDarkColors.textPrimary : AppColors.textDark,
                  ),
                ),
                TextSpan(text: desc),
              ],
            ),
          ),
        ),
      ],
    );
  }

  void _showEditProfileInfo(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surfaceColor = isDark ? AppDarkColors.surface : Colors.white;
    final titleColor = isDark ? AppDarkColors.textPrimary : AppColors.textDark;
    final bodyColor = isDark ? AppDarkColors.textSecondary : AppColors.textSecondary;

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: surfaceColor,
        shape: RoundedRectangleBorder(borderRadius: AppRadius.allXl),
        icon: Icon(
          Icons.badge_outlined,
          color: isDark ? AppDarkColors.primary : AppColors.primary,
          size: 32,
        ),
        title: Text(
          'Citizen Profile',
          textAlign: TextAlign.center,
          style: AppTextStyles.headingMedium.copyWith(color: titleColor),
        ),
        content: Text(
          'Your profile is securely linked to your registered email address and authenticated via OTP. In-app profile editing will be available in an upcoming release.',
          textAlign: TextAlign.center,
          style: AppTextStyles.bodyMedium.copyWith(color: bodyColor),
        ),
        actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        actions: [
          CivicButton(
            text: 'Got It',
            size: CivicButtonSize.medium,
            onPressed: () => Navigator.of(ctx).pop(),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final user = ApiService.currentUser;
    final displayName = user?.name ?? 'Guest';
    final displayEmail = user?.email ?? 'Not logged in';

    final bgColor = isDark ? AppDarkColors.background : kBackground;
    final titleColor = isDark ? AppDarkColors.textPrimary : kTextDark;
    final bodyColor = isDark ? AppDarkColors.textSecondary : kTextGrey;
    final brandPrimary = isDark ? AppDarkColors.primary : kPrimaryGreen;

    // Calculate real activity counts from user's loaded complaints
    final totalReports = _complaints?.length ?? 0;
    final activeReports = _complaints?.where((c) => c.status != 'Resolved').length ?? 0;
    final resolvedReports = _complaints?.where((c) => c.status == 'Resolved').length ?? 0;

    return Scaffold(
      backgroundColor: bgColor,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 40),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // ==========================================
              // 7A.1 PROFILE HEADER (Hero Card)
              // ==========================================
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  gradient: isDark
                      ? const LinearGradient(
                          colors: [Color(0xFF0F2238), Color(0xFF081524)],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        )
                      : const LinearGradient(
                          colors: [Color(0xFFFFFFFF), Color(0xFFF4FAF3)],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                  borderRadius: AppRadius.allXxl,
                  border: Border.all(
                    color: isDark ? AppDarkColors.borderStrong : AppColors.border,
                    width: 1.2,
                  ),
                  boxShadow: isDark ? AppShadows.darkCard : AppShadows.card,
                ),
                child: Column(
                  children: [
                    // Avatar & Verification Status
                    Stack(
                      alignment: Alignment.bottomRight,
                      children: [
                        Container(
                          width: 82,
                          height: 82,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: LinearGradient(
                              colors: isDark
                                  ? const [AppDarkColors.primary, AppDarkColors.primaryDark]
                                  : const [AppColors.primary, AppColors.primaryDark],
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                            ),
                            boxShadow: isDark
                                ? AppShadows.darkFabGlow
                                : [
                                    BoxShadow(
                                      color: AppColors.primary.withValues(alpha: 0.35),
                                      blurRadius: 12,
                                      offset: const Offset(0, 4),
                                    ),
                                  ],
                          ),
                          child: Center(
                            child: Text(
                              _getInitials(displayName),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 30,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.5,
                              ),
                            ),
                          ),
                        ),
                        if (user != null)
                          Container(
                            padding: const EdgeInsets.all(4),
                            decoration: BoxDecoration(
                              color: isDark ? AppDarkColors.surface : Colors.white,
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              Icons.verified_rounded,
                              color: isDark ? AppDarkColors.primary : AppColors.primary,
                              size: 20,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Text(
                      user != null ? 'Welcome back, $displayName' : displayName,
                      textAlign: TextAlign.center,
                      style: AppTextStyles.headingMedium.copyWith(
                        color: titleColor,
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      displayEmail,
                      textAlign: TextAlign.center,
                      style: AppTextStyles.bodySmall.copyWith(
                        color: bodyColor,
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(height: 12),
                    // Status Pill Badge
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                      decoration: BoxDecoration(
                        color: user != null
                            ? (isDark ? AppDarkColors.successContainer : AppColors.successContainer)
                            : (isDark ? AppDarkColors.surfaceElevated : AppColors.surfaceSubdued),
                        borderRadius: AppRadius.allFull,
                        border: Border.all(
                          color: user != null
                              ? (isDark ? AppDarkColors.success.withValues(alpha: 0.3) : AppColors.success.withValues(alpha: 0.3))
                              : (isDark ? AppDarkColors.borderSubtle : AppColors.borderSubtle),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            user != null ? Icons.verified_user_rounded : Icons.person_outline_rounded,
                            size: 13,
                            color: user != null
                                ? (isDark ? AppDarkColors.textOnSuccess : AppColors.textOnSuccess)
                                : bodyColor,
                          ),
                          const SizedBox(width: 5),
                          Text(
                            user != null ? 'Verified Citizen' : 'Guest Account',
                            style: AppTextStyles.status.copyWith(
                              fontSize: 11.5,
                              color: user != null
                                  ? (isDark ? AppDarkColors.textOnSuccess : AppColors.textOnSuccess)
                                  : bodyColor,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),

              // ==========================================
              // 7B.1 & 7B.2 THEME MODE TOGGLE
              // ==========================================
              _themeToggleTile(context, isDark),
              const SizedBox(height: 14),

              // ==========================================
              // 7A.3 CIVIC ACTIVITY (Compact Personal Activity Metrics)
              // ==========================================
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Civic Activity',
                    style: AppTextStyles.sectionHeading.copyWith(
                      color: titleColor,
                      fontSize: 16.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (_isLoadingComplaints)
                    SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                        strokeWidth: 1.8,
                        valueColor: AlwaysStoppedAnimation<Color>(brandPrimary),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: _metricStatCard(
                      label: 'Reports',
                      value: _isLoadingComplaints ? '-' : '$totalReports',
                      icon: Icons.assignment_outlined,
                      accentColor: brandPrimary,
                      isDark: isDark,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _metricStatCard(
                      label: 'Active',
                      value: _isLoadingComplaints ? '-' : '$activeReports',
                      icon: Icons.hourglass_top_rounded,
                      accentColor: isDark ? AppDarkColors.warning : AppColors.warning,
                      isDark: isDark,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _metricStatCard(
                      label: 'Resolved',
                      value: _isLoadingComplaints ? '-' : '$resolvedReports',
                      icon: Icons.task_alt_rounded,
                      accentColor: isDark ? AppDarkColors.success : AppColors.success,
                      isDark: isDark,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),

              // ==========================================
              // 7A.4 QUICK ACTIONS
              // ==========================================
              Text(
                'Quick Actions',
                style: AppTextStyles.sectionHeading.copyWith(
                  color: titleColor,
                  fontSize: 16.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: _quickActionTile(
                      icon: Icons.list_alt_rounded,
                      label: 'My Complaints',
                      isDark: isDark,
                      onTap: () => Navigator.of(context).push(
                        slideFadeRoute(const MyComplaintsScreen()),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _quickActionTile(
                      icon: Icons.notifications_outlined,
                      label: 'Notifications',
                      isDark: isDark,
                      onTap: () => Navigator.of(context).push(
                        slideFadeRoute(const NotificationsScreen()),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: _quickActionTile(
                      icon: Icons.add_circle_outline_rounded,
                      label: 'Report Issue',
                      isDark: isDark,
                      onTap: () => Navigator.of(context).push(
                        slideFadeRoute(const ReportIssueScreen()),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _quickActionTile(
                      icon: Icons.insights_rounded,
                      label: 'Civic Impact',
                      isDark: isDark,
                      onTap: () => Navigator.of(context).push(
                        slideFadeRoute(const CivicImpactScreen()),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 22),

              // ==========================================
              // 7A.2 ACCOUNT CARD
              // ==========================================
              Text(
                'Account Details',
                style: AppTextStyles.sectionHeading.copyWith(
                  color: titleColor,
                  fontSize: 16.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 10),
              CivicCard(
                variant: CivicCardVariant.bordered,
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    _accountInfoRow(
                      icon: Icons.person_outline_rounded,
                      label: 'Citizen Name',
                      value: displayName,
                      isDark: isDark,
                    ),
                    const Divider(height: 20),
                    _accountInfoRow(
                      icon: Icons.alternate_email_rounded,
                      label: 'Registered Email',
                      value: displayEmail,
                      isDark: isDark,
                    ),
                    const Divider(height: 20),
                    _accountInfoRow(
                      icon: Icons.shield_outlined,
                      label: 'Account Status',
                      value: user != null ? 'Active & Verified' : 'Guest Session',
                      isDark: isDark,
                      badgeColor: user != null
                          ? (isDark ? AppDarkColors.success : AppColors.success)
                          : (isDark ? AppDarkColors.textMuted : AppColors.textMuted),
                    ),
                    const Divider(height: 20),
                    _accountInfoRow(
                      icon: Icons.lock_clock_outlined,
                      label: 'Authentication',
                      value: user != null ? 'Email OTP Secured' : 'Unauthenticated',
                      isDark: isDark,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 22),

              // ==========================================
              // 7B. SETTINGS CENTER & NAVIGATION TILES
              // ==========================================
              Text(
                'Settings & Navigation',
                style: AppTextStyles.sectionHeading.copyWith(
                  color: titleColor,
                  fontSize: 16.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 10),

              _profileTile(
                context,
                Icons.list_alt_outlined,
                'My Complaints',
                isDark: isDark,
                onTap: () => Navigator.of(context).push(
                  slideFadeRoute(const MyComplaintsScreen()),
                ),
              ),

              _profileTile(
                context,
                Icons.insights_rounded,
                'Civic Impact & Statistics',
                isDark: isDark,
                onTap: () => Navigator.of(context).push(
                  slideFadeRoute(const CivicImpactScreen()),
                ),
              ),

              _profileTile(
                context,
                Icons.emoji_events_outlined,
                'Rewards & Recognition',
                isDark: isDark,
                onTap: () => Navigator.of(context).push(
                  slideFadeRoute(const RewardsScreen()),
                ),
              ),

              _profileTile(
                context,
                Icons.security_rounded,
                'App Permissions',
                isDark: isDark,
                onTap: () => _showPermissionsCenter(context),
              ),

              _profileTile(
                context,
                Icons.notifications_active_outlined,
                'Notification Settings',
                isDark: isDark,
                onTap: () => _showNotificationSettings(context),
              ),

              _profileTile(
                context,
                Icons.location_on_outlined,
                'Location & GPS Settings',
                isDark: isDark,
                onTap: () => _showLocationSettings(context),
              ),

              _profileTile(
                context,
                Icons.info_outline_rounded,
                'About CivicFix AI',
                isDark: isDark,
                onTap: () => _showAboutDialog(context),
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
              const SizedBox(height: 14),

              // ==========================================
              // 7C. ACCOUNT & DATA ACTIONS
              // ==========================================
              Text(
                'Account Actions',
                style: AppTextStyles.sectionHeading.copyWith(
                  color: titleColor,
                  fontSize: 16.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 10),

              // 7C.1 Edit Profile
              _profileTile(
                context,
                Icons.edit_outlined,
                'Edit Profile',
                isDark: isDark,
                onTap: () => _showEditProfileInfo(context),
              ),

              // 7C.2 Logout with Premium Confirmation
              _profileTile(
                context,
                Icons.logout_rounded,
                user == null ? 'Continue to Login' : 'Log Out',
                isDestructive: true,
                isDark: isDark,
                onTap: () => _confirmLogout(context),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _accountInfoRow({
    required IconData icon,
    required String label,
    required String value,
    required bool isDark,
    Color? badgeColor,
  }) {
    final titleCol = isDark ? AppDarkColors.textPrimary : kTextDark;
    final subCol = isDark ? AppDarkColors.textSecondary : kTextGrey;
    final iconCol = isDark ? AppDarkColors.primary : kPrimaryGreen;

    return Row(
      children: [
        Icon(icon, color: iconCol, size: 20),
        const SizedBox(width: 12),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: AppTextStyles.caption.copyWith(color: subCol, fontSize: 11.5),
            ),
            const SizedBox(height: 1),
            Text(
              value,
              style: AppTextStyles.bodyMedium.copyWith(
                color: badgeColor ?? titleCol,
                fontWeight: FontWeight.w600,
                fontSize: 13.5,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _metricStatCard({
    required String label,
    required String value,
    required IconData icon,
    required Color accentColor,
    required bool isDark,
  }) {
    final cardBg = isDark ? AppDarkColors.surface : Colors.white;
    final cardBorder = isDark ? AppDarkColors.border : AppColors.borderSubtle;
    final titleCol = isDark ? AppDarkColors.textPrimary : kTextDark;
    final subCol = isDark ? AppDarkColors.textSecondary : kTextGrey;

    return Container(
      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 10),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: AppRadius.allLg,
        border: Border.all(color: cardBorder, width: 1.0),
        boxShadow: isDark ? AppShadows.darkCard : AppShadows.subtle,
      ),
      child: Column(
        children: [
          Icon(icon, color: accentColor, size: 22),
          const SizedBox(height: 6),
          Text(
            value,
            style: AppTextStyles.headingMedium.copyWith(
              color: titleCol,
              fontSize: 20,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: AppTextStyles.caption.copyWith(
              color: subCol,
              fontSize: 11.5,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }

  Widget _quickActionTile({
    required IconData icon,
    required String label,
    required bool isDark,
    required VoidCallback onTap,
  }) {
    final tileBg = isDark ? AppDarkColors.surface : Colors.white;
    final tileBorder = isDark ? AppDarkColors.border : AppColors.borderSubtle;
    final titleCol = isDark ? AppDarkColors.textPrimary : kTextDark;
    final iconCol = isDark ? AppDarkColors.primary : kPrimaryGreen;

    return InkWell(
      borderRadius: AppRadius.allLg,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: tileBg,
          borderRadius: AppRadius.allLg,
          border: Border.all(color: tileBorder, width: 1.0),
          boxShadow: isDark ? AppShadows.darkCard : AppShadows.subtle,
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(7),
              decoration: BoxDecoration(
                color: iconCol.withValues(alpha: 0.12),
                borderRadius: AppRadius.allMd,
              ),
              child: Icon(icon, color: iconCol, size: 18),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                label,
                style: AppTextStyles.labelMedium.copyWith(
                  color: titleCol,
                  fontWeight: FontWeight.w600,
                  fontSize: 12.5,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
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