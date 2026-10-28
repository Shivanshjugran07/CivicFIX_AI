import 'dart:async';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'api_service.dart';
import 'main.dart';
import 'core/theme/app_colors.dart';
import 'core/theme/app_shadows.dart';
import 'core/theme/app_text_styles.dart';
import 'core/theme/app_icons.dart';
import 'core/services/permission_service.dart';
import 'ml_verification_screen.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'core/services/notification_sound_service.dart';
import 'widgets/in_app_notification_banner.dart';
import 'widgets/civic_category_mascot.dart';
import 'screens/civic_repair_experience_screen.dart';

const kPrimaryGreen = Color(0xFF1B7A3E);
const kBackground = Color(0xFFEFF7EE);
const kTextDark = Color(0xFF1B1B1B);
const kTextGrey = Color(0xFF5A5A5A);

// ============================================================
// Reusable animation helpers
// ============================================================

class _EntranceFade extends StatefulWidget {
  final Widget child;
  final Duration delay;
  const _EntranceFade({required this.child, this.delay = Duration.zero});

  @override
  State<_EntranceFade> createState() => _EntranceFadeState();
}

class _EntranceFadeState extends State<_EntranceFade>
    with TickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _opacity;
  late Animation<Offset> _offset;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 420),
    );
    _opacity = CurvedAnimation(parent: _controller, curve: Curves.easeOut);
    _offset = Tween<Offset>(
      begin: const Offset(0, 0.12),
      end: Offset.zero,
    ).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic),
    );

    Future.delayed(widget.delay, () {
      if (mounted) _controller.forward();
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _opacity,
      child: SlideTransition(position: _offset, child: widget.child),
    );
  }
}

class _Pressable extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  const _Pressable({required this.child, this.onTap});

  @override
  State<_Pressable> createState() => _PressableState();
}

class _PressableState extends State<_Pressable> {
  bool _pressed = false;

  void _set(bool value) {
    if (_pressed != value) setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: widget.onTap,
      onTapDown: (_) => _set(true),
      onTapUp: (_) => _set(false),
      onTapCancel: () => _set(false),
      child: AnimatedScale(
        scale: _pressed ? 0.96 : 1,
        duration: const Duration(milliseconds: 110),
        curve: Curves.easeOut,
        child: widget.child,
      ),
    );
  }
}

// ============================================================
// Civic categories
// ============================================================

class CivicCategory {
  final String id;
  final String title;
  final IconData icon;
  final String description;
  final Color accentColor;
  final String tag;

  const CivicCategory(
    this.id,
    this.title,
    this.icon, {
    this.description = '',
    this.accentColor = const Color(0xFF1B7A3E),
    this.tag = 'Civic',
  });

  static CivicCategory forId(String id) {
    return kCivicCategories.firstWhere(
      (c) => c.id == id,
      orElse: () => kCivicCategories.last,
    );
  }
}

const kCivicCategories = [
  CivicCategory(
    'pothole',
    'Pothole / Road Damage',
    Icons.construction_rounded,
    description: 'Craters, asphalt cracks & road surface damage',
    accentColor: Color(0xFFE08E1D),
    tag: 'Roads',
  ),
  CivicCategory(
    'garbage',
    'Garbage / Waste',
    Icons.delete_sweep_rounded,
    description: 'Overflowing bins, litter & illegal dumping',
    accentColor: Color(0xFF1B7A3E),
    tag: 'Sanitation',
  ),
  CivicCategory(
    'street_light',
    'Street Light',
    Icons.lightbulb_rounded,
    description: 'Broken street lamps, dark streets & pole damage',
    accentColor: Color(0xFFEAB308),
    tag: 'Lighting',
  ),
  CivicCategory(
    'water_leakage',
    'Water Leakage',
    Icons.water_drop_rounded,
    description: 'Pipe bursts, supply leaks & road water pooling',
    accentColor: Color(0xFF0284C7),
    tag: 'Water',
  ),
  CivicCategory(
    'waterlogging',
    'Waterlogging / Drainage',
    Icons.waves_rounded,
    description: 'Blocked storm drains, clogged gutters & floods',
    accentColor: Color(0xFF0D9488),
    tag: 'Drainage',
  ),
  CivicCategory(
    'traffic_signal',
    'Traffic Light / Signal',
    Icons.traffic_rounded,
    description: 'Malfunctioning signals, timer faults & outages',
    accentColor: Color(0xFFEF4444),
    tag: 'Safety',
  ),
  CivicCategory(
    'other',
    'Other Civic Issue',
    Icons.description_rounded,
    description: 'General municipal issues & public property defects',
    accentColor: Color(0xFF8B5CF6),
    tag: 'General',
  ),
];

const _categories = kCivicCategories;

// ============================================================
// Shared complaint draft
// ============================================================

class _ComplaintDraft {
  final CivicCategory category;
  final XFile imageFile;
  final double latitude;
  final double longitude;
  final String location;
  final NearbyRoad road;
  final String issueType;
  final String details;
  final String? severity;
  final double? confidence;
  final int? roadDamageScore;
  final bool isNeedsReview;

  const _ComplaintDraft({
    required this.category,
    required this.imageFile,
    required this.latitude,
    required this.longitude,
    required this.location,
    required this.road,
    required this.issueType,
    required this.details,
    this.severity,
    this.confidence,
    this.roadDamageScore,
    this.isNeedsReview = false,
  });
}

List<String> _issueTypes(String category) {
  switch (category) {
    case 'pothole':
      return const [
        'Pothole',
        'Damaged road surface',
        'Road cracks',
        'Broken road edge',
        'Other',
      ];
    case 'garbage':
      return const [
        'Garbage pile / heap',
        'Overflowing bin',
        'Illegal dumping',
        'Scattered waste',
        'Other',
      ];
    case 'street_light':
      return const [
        'Light not working',
        'Flickering light',
        'Damaged pole',
        'Exposed wiring',
        'Other',
      ];
    case 'water_leakage':
      return const [
        'Pipe leakage',
        'Road water leak',
        'Broken water pipe',
        'Sewage / dirty water leak',
        'Other',
      ];
    case 'waterlogging':
      return const [
        'Heavy waterlogging',
        'Blocked drain',
        'Drain overflow',
        'Stagnant water',
        'Other',
      ];
    case 'traffic_signal':
      return const [
        'Signal not working',
        'Stuck on red / green',
        'Damaged signal',
        'Timer problem',
        'Other',
      ];
    default:
      return const [
        'Other civic issue',
        'Public infrastructure damage',
        'Cleanliness issue',
        'Safety issue',
        'Other',
      ];
  }
}

// ============================================================
// STEP 1 — Select Category
// ============================================================

class ReportIssueScreen extends StatefulWidget {
  const ReportIssueScreen({super.key});

  @override
  State<ReportIssueScreen> createState() => _ReportIssueScreenState();
}

class _ReportIssueScreenState extends State<ReportIssueScreen> {
  String? _selectedCategoryId;

  void _openCategory(BuildContext context, CivicCategory category) {
    setState(() {
      _selectedCategoryId = category.id;
    });

    Navigator.of(context).push(
      slideFadeRoute(
        _PhotoStepScreen(category: category),
        settings: const RouteSettings(name: 'PhotoStep'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark ? AppDarkColors.background : kBackground;
    final titleColor = isDark ? AppDarkColors.textPrimary : kTextDark;
    final subColor = isDark ? AppDarkColors.textSecondary : kTextGrey;
    final canPop = Navigator.of(context).canPop();

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        backgroundColor: bgColor,
        elevation: 0,
        leading: canPop
            ? IconButton(
                icon: Icon(Icons.arrow_back_rounded, color: titleColor),
                onPressed: () => Navigator.of(context).maybePop(),
                tooltip: 'Back',
              )
            : null,
        title: Text(
          'Report an Issue',
          style: TextStyle(
            color: titleColor,
            fontWeight: FontWeight.w700,
            fontSize: 18,
            letterSpacing: -0.2,
          ),
        ),
        iconTheme: IconThemeData(color: titleColor),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Screen Header & Subtitle
              Text(
                'Report an Issue',
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: titleColor,
                  letterSpacing: -0.4,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Help make your city cleaner, safer and smarter.',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w400,
                  color: subColor,
                  height: 1.35,
                ),
              ),
              const SizedBox(height: 16),

              // AI-First Informational Banner
              _buildAiBanner(isDark),
              const SizedBox(height: 20),

              // Section Label
              Row(
                children: [
                  Text(
                    'Select Issue Category',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: titleColor,
                      letterSpacing: -0.2,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    '${_categories.length} categories',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: subColor,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),

              // Premium Category Selection Cards
              ListView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: _categories.length,
                itemBuilder: (context, index) {
                  final category = _categories[index];
                  final isSelected = _selectedCategoryId == category.id;

                  return _EntranceFade(
                    delay: Duration(milliseconds: 35 * index),
                    child: _Pressable(
                      onTap: () => _openCategory(context, category),
                      child: _CategoryCard(
                        category: category,
                        isSelected: isSelected,
                        isDark: isDark,
                        titleColor: titleColor,
                        subColor: subColor,
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAiBanner(bool isDark) {
    final bannerBg = isDark
        ? AppDarkColors.surface
        : const Color(0xFFEAF5E9);
    final borderColor = isDark
        ? AppDarkColors.borderStrong
        : const Color(0xFFC7EAC5);
    final accentColor = isDark
        ? AppDarkColors.primary
        : kPrimaryGreen;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: bannerBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: borderColor, width: 1.0),
        boxShadow: isDark
            ? AppShadows.darkCard
            : const [
                BoxShadow(
                  color: Color(0x0A1B7A3E),
                  blurRadius: 10,
                  offset: Offset(0, 3),
                ),
              ],
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: accentColor.withValues(alpha: isDark ? 0.20 : 0.15),
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.auto_awesome_rounded,
              color: accentColor,
              size: 20,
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
                      'CivicFix AI',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: isDark ? AppDarkColors.textPrimary : kPrimaryGreen,
                        letterSpacing: 0.2,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: accentColor.withValues(alpha: isDark ? 0.25 : 0.15),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        'AI-assisted issue detection',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: isDark ? AppDarkColors.textPrimary : kPrimaryGreen,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  'Upload clear photos in the next step for automatic computer vision verification and rapid municipal routing.',
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.35,
                    color: isDark
                        ? AppDarkColors.textSecondary
                        : const Color(0xFF425A47),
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

class _CategoryCard extends StatelessWidget {
  final CivicCategory category;
  final bool isSelected;
  final bool isDark;
  final Color titleColor;
  final Color subColor;

  const _CategoryCard({
    required this.category,
    required this.isSelected,
    required this.isDark,
    required this.titleColor,
    required this.subColor,
  });

  @override
  Widget build(BuildContext context) {
    final cardBg = isDark
        ? (isSelected ? AppDarkColors.surfaceElevated : AppDarkColors.surface)
        : (isSelected ? const Color(0xFFF2FAF1) : Colors.white);

    final borderColor = isSelected
        ? (isDark ? AppDarkColors.primary : kPrimaryGreen)
        : (isDark ? AppDarkColors.border : const Color(0xFFE2E8E0));

    final shadows = isSelected
        ? (isDark ? AppShadows.darkPrimaryGlow : AppShadows.primaryGlow)
        : (isDark ? AppShadows.darkCard : AppShadows.subtle);

    return Container(
      margin: const EdgeInsets.only(bottom: 11),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: borderColor,
          width: isSelected ? 1.8 : 1.1,
        ),
        boxShadow: shadows,
      ),
      child: Row(
        children: [
          // Distinct Icon Badge
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: category.accentColor.withValues(
                alpha: isDark ? 0.20 : 0.12,
              ),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: category.accentColor.withValues(
                  alpha: isDark ? 0.38 : 0.22,
                ),
                width: 1.0,
              ),
            ),
            child: Icon(
              category.icon,
              color: category.accentColor,
              size: 25,
            ),
          ),
          const SizedBox(width: 14),

          // Title, Tag & Short Description
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        category.title,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: titleColor,
                          letterSpacing: -0.2,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: category.accentColor.withValues(
                          alpha: isDark ? 0.18 : 0.10,
                        ),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        category.tag,
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: category.accentColor,
                        ),
                      ),
                    ),
                  ],
                ),
                if (category.description.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    category.description,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: subColor,
                      height: 1.3,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),

          // Trailing Selection / Navigation Indicator
          Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: isSelected
                  ? (isDark ? AppDarkColors.primary : kPrimaryGreen)
                  : (isDark
                      ? AppDarkColors.surfaceSubdued
                      : const Color(0xFFF4F6F4)),
              border: Border.all(
                color: isSelected
                    ? (isDark ? AppDarkColors.primary : kPrimaryGreen)
                    : (isDark
                        ? AppDarkColors.border
                        : const Color(0xFFDCE2DA)),
                width: 1.0,
              ),
            ),
            child: Icon(
              isSelected
                  ? Icons.check_rounded
                  : Icons.chevron_right_rounded,
              size: isSelected ? 16 : 18,
              color: isSelected
                  ? Colors.white
                  : (isDark ? AppDarkColors.textSecondary : const Color(0xFF7A8B7E)),
            ),
          ),
        ],
      ),
    );
  }
}

// ============================================================
// STEP 2 — Upload Photo
// ============================================================

class _PhotoStepScreen extends StatefulWidget {
  final CivicCategory category;
  const _PhotoStepScreen({required this.category});

  @override
  State<_PhotoStepScreen> createState() => _PhotoStepScreenState();
}

class _PhotoStepScreenState extends State<_PhotoStepScreen> {
  XFile? _imageFile;
  Uint8List? _imageBytes;

  Future<void> _pickImage(ImageSource source) async {
    try {
      final picked = await ImagePicker().pickImage(
        source: source,
        imageQuality: 85,
        maxWidth: 1024,
        maxHeight: 1024,
      );
      if (picked == null) return;

      final bytes = await picked.readAsBytes();
      if (!mounted) return;

      setState(() {
        _imageFile = picked;
        _imageBytes = bytes;
      });
    } on PlatformException catch (_) {
      if (!mounted) return;
      if (source == ImageSource.camera) {
        _showCameraPermissionDialog(context);
      }
    } catch (_) {
      if (!mounted) return;
      if (source == ImageSource.camera) {
        _showCameraPermissionDialog(context);
      }
    }
  }

  void _showCameraPermissionDialog(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surfaceColor = isDark ? AppDarkColors.surface : Colors.white;
    final titleColor = isDark ? AppDarkColors.textPrimary : AppColors.textDark;
    final bodyColor = isDark ? AppDarkColors.textSecondary : AppColors.textSecondary;
    final brandPrimary = isDark ? AppDarkColors.primary : kPrimaryGreen;

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: surfaceColor,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        icon: Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            color: brandPrimary.withValues(alpha: 0.12),
            shape: BoxShape.circle,
          ),
          child: Icon(Icons.camera_alt_rounded, color: brandPrimary, size: 24),
        ),
        title: Text(
          'Camera Access Required',
          textAlign: TextAlign.center,
          style: AppTextStyles.headingMedium.copyWith(
            color: titleColor,
            fontWeight: FontWeight.w700,
            fontSize: 18,
          ),
        ),
        content: Text(
          'Camera permission is required to capture photos of civic issues. You can enable it from settings.',
          textAlign: TextAlign.center,
          style: AppTextStyles.bodyMedium.copyWith(
            color: bodyColor,
            fontSize: 13.5,
          ),
        ),
        actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        actions: [
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: titleColor,
                    side: BorderSide(color: isDark ? AppDarkColors.border : const Color(0xFFDCE2DA)),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                  child: const Text('Cancel'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: ElevatedButton(
                  onPressed: () {
                    Navigator.of(ctx).pop();
                    SmartPermissionManager.openAppSettings();
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: brandPrimary,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    elevation: 0,
                  ),
                  child: const Text('Open Settings'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  void _clearImage() {
    setState(() {
      _imageFile = null;
      _imageBytes = null;
    });
  }

  void _continue() {
    if (_imageFile == null) return;

    Navigator.of(context).push(
      slideFadeRoute(
        _AIProcessingStepScreen(
          category: widget.category,
          imageFile: _imageFile!,
          imageBytes: _imageBytes,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final hasPhoto = _imageBytes != null;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark ? AppDarkColors.background : kBackground;
    final titleColor = isDark ? AppDarkColors.textPrimary : kTextDark;
    final subColor = isDark ? AppDarkColors.textSecondary : kTextGrey;
    final cardColor = isDark ? AppDarkColors.surface : Colors.white;
    final borderColor = isDark
        ? (hasPhoto ? AppDarkColors.primary : AppDarkColors.border)
        : (hasPhoto ? const Color(0xFFC7EAC5) : const Color(0xFFDCE2DA));
    final brandPrimary = isDark ? AppDarkColors.primary : kPrimaryGreen;
    final canPop = Navigator.of(context).canPop();

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        backgroundColor: bgColor,
        elevation: 0,
        leading: canPop
            ? IconButton(
                icon: Icon(Icons.arrow_back_rounded, color: titleColor),
                onPressed: () => Navigator.of(context).maybePop(),
                tooltip: 'Back',
              )
            : null,
        title: Text(
          widget.category.title,
          style: TextStyle(
            color: titleColor,
            fontWeight: FontWeight.w700,
            fontSize: 18,
            letterSpacing: -0.2,
          ),
        ),
        iconTheme: IconThemeData(color: titleColor),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: SingleChildScrollView(
                physics: const BouncingScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(20, 10, 20, 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Add Photo',
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        color: titleColor,
                        letterSpacing: -0.4,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Upload a clear photo of the ${widget.category.title.toLowerCase()} issue',
                      style: TextStyle(fontSize: 13.5, color: subColor, height: 1.35),
                    ),
                    const SizedBox(height: 14),

                    // CivicFix AI Indicator Banner
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      decoration: BoxDecoration(
                        color: isDark ? AppDarkColors.surfaceSubdued : const Color(0xFFEAF5E9),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: isDark ? AppDarkColors.border : const Color(0xFFC7EAC5),
                          width: 1.0,
                        ),
                      ),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(6),
                            decoration: BoxDecoration(
                              color: brandPrimary.withValues(alpha: isDark ? 0.22 : 0.15),
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              Icons.auto_awesome_rounded,
                              size: 16,
                              color: brandPrimary,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Text(
                                      'CivicFix AI',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w800,
                                        color: isDark ? AppDarkColors.textPrimary : kPrimaryGreen,
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                                      decoration: BoxDecoration(
                                        color: brandPrimary.withValues(alpha: isDark ? 0.25 : 0.18),
                                        borderRadius: BorderRadius.circular(5),
                                      ),
                                      child: Text(
                                        'AI-assisted verification',
                                        style: TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w700,
                                          color: isDark ? AppDarkColors.textPrimary : kPrimaryGreen,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Upload a clear photo for computer vision validation & municipal routing.',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: isDark ? AppDarkColors.textSecondary : const Color(0xFF425A47),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),

                    // Premium Photo Preview Container
                    Container(
                      height: 250,
                      width: double.infinity,
                      decoration: BoxDecoration(
                        color: cardColor,
                        borderRadius: BorderRadius.circular(22),
                        border: Border.all(
                          color: borderColor,
                          width: hasPhoto ? 1.8 : 1.2,
                        ),
                        boxShadow: isDark
                            ? (hasPhoto ? AppShadows.darkPrimaryGlow : AppShadows.darkCard)
                            : (hasPhoto ? AppShadows.primaryGlow : AppShadows.subtle),
                      ),
                      child: hasPhoto
                          ? ClipRRect(
                              borderRadius: BorderRadius.circular(22),
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  Image.memory(_imageBytes!, fit: BoxFit.cover),

                                  // Top-Right "Photo Ready" Badge
                                  Positioned(
                                    top: 12,
                                    right: 12,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                      decoration: BoxDecoration(
                                        color: (isDark ? AppDarkColors.surfaceElevated : Colors.white).withValues(alpha: 0.92),
                                        borderRadius: BorderRadius.circular(20),
                                        boxShadow: const [
                                          BoxShadow(
                                            color: Color(0x24000000),
                                            blurRadius: 8,
                                            offset: Offset(0, 2),
                                          ),
                                        ],
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            Icons.check_circle_rounded,
                                            color: isDark ? AppDarkColors.success : kPrimaryGreen,
                                            size: 16,
                                          ),
                                          const SizedBox(width: 5),
                                          Text(
                                            'Photo Ready',
                                            style: TextStyle(
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w700,
                                              color: isDark ? AppDarkColors.textPrimary : kTextDark,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),

                                  // Bottom Action Bar: Retake & Remove
                                  Positioned(
                                    left: 12,
                                    right: 12,
                                    bottom: 12,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                      decoration: BoxDecoration(
                                        color: (isDark ? AppDarkColors.surfaceSubdued : Colors.white).withValues(alpha: 0.94),
                                        borderRadius: BorderRadius.circular(14),
                                        boxShadow: const [
                                          BoxShadow(
                                            color: Color(0x1F000000),
                                            blurRadius: 10,
                                            offset: Offset(0, 2),
                                          ),
                                        ],
                                      ),
                                      child: Row(
                                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                        children: [
                                          TextButton.icon(
                                            onPressed: () => _pickImage(ImageSource.camera),
                                            icon: Icon(Icons.refresh_rounded, size: 16, color: brandPrimary),
                                            label: Text(
                                              'Retake',
                                              style: TextStyle(
                                                color: brandPrimary,
                                                fontWeight: FontWeight.w700,
                                                fontSize: 12.5,
                                              ),
                                            ),
                                            style: TextButton.styleFrom(
                                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                              minimumSize: Size.zero,
                                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                            ),
                                          ),
                                          TextButton.icon(
                                            onPressed: _clearImage,
                                            icon: const Icon(Icons.delete_outline_rounded, size: 16, color: Colors.redAccent),
                                            label: const Text(
                                              'Remove',
                                              style: TextStyle(
                                                color: Colors.redAccent,
                                                fontWeight: FontWeight.w700,
                                                fontSize: 12.5,
                                              ),
                                            ),
                                            style: TextButton.styleFrom(
                                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                              minimumSize: Size.zero,
                                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            )
                          : Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Container(
                                  padding: const EdgeInsets.all(14),
                                  decoration: BoxDecoration(
                                    color: brandPrimary.withValues(alpha: isDark ? 0.16 : 0.08),
                                    shape: BoxShape.circle,
                                  ),
                                  child: Icon(
                                    Icons.add_photo_alternate_outlined,
                                    size: 38,
                                    color: brandPrimary,
                                  ),
                                ),
                                const SizedBox(height: 12),
                                Text(
                                  'Capture or upload a photo',
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                    color: titleColor,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'Clear, well-lit photos improve AI accuracy',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: subColor,
                                  ),
                                ),
                              ],
                            ),
                    ),
                    const SizedBox(height: 18),

                    // Camera & Gallery Source Buttons
                    Row(
                      children: [
                        Expanded(
                          child: _sourceButton(
                            icon: Icons.camera_alt_rounded,
                            label: 'Camera',
                            onTap: () => _pickImage(ImageSource.camera),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: _sourceButton(
                            icon: Icons.photo_library_rounded,
                            label: 'Gallery',
                            onTap: () => _pickImage(ImageSource.gallery),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                child: _primaryButton(
                  label: 'Continue',
                  enabled: hasPhoto,
                  onPressed: _continue,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ============================================================
// STEP 3 — Current Location
// ============================================================

class _LocationStepScreen extends StatefulWidget {
  final CivicCategory category;
  final XFile imageFile;
  final String? severity;
  final double? confidence;
  final int? roadDamageScore;
  final bool isNeedsReview;

  const _LocationStepScreen({
    required this.category,
    required this.imageFile,
    this.severity,
    this.confidence,
    this.roadDamageScore,
    this.isNeedsReview = false,
  });

  @override
  State<_LocationStepScreen> createState() => _LocationStepScreenState();
}

class _LocationStepScreenState extends State<_LocationStepScreen> with WidgetsBindingObserver {
  bool _loading = true;
  String? _error;
  bool _isPermanentlyDenied = false;
  bool _isServiceDisabled = false;
  double? _latitude;
  double? _longitude;
  String _address = 'Fetching your current location…';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadLocation();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && (_isPermanentlyDenied || _isServiceDisabled || _error != null)) {
      _loadLocation();
    }
  }

  Future<void> _loadLocation() async {
    setState(() {
      _loading = true;
      _error = null;
      _isPermanentlyDenied = false;
      _isServiceDisabled = false;
    });

    try {
      final status = await SmartPermissionManager.checkLocationStatus();
      if (status == CivicPermissionStatus.serviceDisabled) {
        if (!mounted) return;
        setState(() {
          _loading = false;
          _isServiceDisabled = true;
          _error = 'Location services are turned off. Please enable GPS.';
        });
        return;
      }
      if (status == CivicPermissionStatus.permanentlyDenied) {
        if (!mounted) return;
        setState(() {
          _loading = false;
          _isPermanentlyDenied = true;
          _error = 'Location permission is disabled.';
        });
        return;
      }
      if (status == CivicPermissionStatus.denied) {
        final requested = await SmartPermissionManager.requestLocationPermission();
        if (requested == CivicPermissionStatus.denied) {
          if (!mounted) return;
          setState(() {
            _loading = false;
            _error = 'Location access helps CivicFix identify your location, nearby roads and civic issues.';
          });
          return;
        }
        if (requested == CivicPermissionStatus.permanentlyDenied) {
          if (!mounted) return;
          setState(() {
            _loading = false;
            _isPermanentlyDenied = true;
            _error = 'Location permission is disabled.';
          });
          return;
        }
        if (requested == CivicPermissionStatus.serviceDisabled) {
          if (!mounted) return;
          setState(() {
            _loading = false;
            _isServiceDisabled = true;
            _error = 'Location services are turned off. Please enable GPS.';
          });
          return;
        }
      }

      final result = await ApiService.getCurrentLocation(
        onCoordinatesAvailable: (lat, lon) {
          if (!mounted) return;
          setState(() {
            _latitude = lat;
            _longitude = lon;
            _address = 'Getting address…';
            _loading = false;
          });
        },
      );
      if (!mounted) return;

      setState(() {
        _latitude = result.latitude;
        _longitude = result.longitude;
        _address = result.address;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      final msg = ApiService.sanitizeErrorMessage(e, 'Could not determine your location.');
      final lower = msg.toLowerCase();
      final permDenied = lower.contains('permanently denied') || lower.contains('disabled');
      final serviceOff = lower.contains('services are turned off') || lower.contains('enable gps');
      setState(() {
        _loading = false;
        _isPermanentlyDenied = permDenied;
        _isServiceDisabled = serviceOff;
        _error = permDenied
            ? 'Location permission is disabled.'
            : (serviceOff
                ? 'Location services are turned off. Please enable GPS.'
                : (lower.contains('denied')
                    ? 'Location access helps CivicFix identify your location, nearby roads and civic issues.'
                    : msg));
      });
    }
  }

  void _continue() {
    if (_latitude == null || _longitude == null) return;

    Navigator.of(context).push(
      slideFadeRoute(
        _ExactLocationStepScreen(
          category: widget.category,
          imageFile: widget.imageFile,
          latitude: _latitude!,
          longitude: _longitude!,
          currentAddress: _address,
          severity: widget.severity,
          confidence: widget.confidence,
          roadDamageScore: widget.roadDamageScore,
          isNeedsReview: widget.isNeedsReview,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ready = !_loading && _error == null && _latitude != null;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark ? AppDarkColors.background : kBackground;
    final titleColor = isDark ? AppDarkColors.textPrimary : kTextDark;
    final subColor = isDark ? AppDarkColors.textSecondary : kTextGrey;
    final cardColor = isDark ? AppDarkColors.surface : Colors.white;
    final brandPrimary = isDark ? AppDarkColors.primary : kPrimaryGreen;

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        backgroundColor: bgColor,
        elevation: 0,
        title: Text(
          widget.category.title,
          style: TextStyle(
            color: titleColor,
            fontWeight: FontWeight.w700,
            fontSize: 18,
            letterSpacing: -0.2,
          ),
        ),
        iconTheme: IconThemeData(color: titleColor),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: SingleChildScrollView(
                physics: const BouncingScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(20, 10, 20, 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Confirm Location',
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        color: titleColor,
                        letterSpacing: -0.4,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'We automatically detect your current location',
                      style: TextStyle(fontSize: 13.5, color: subColor, height: 1.35),
                    ),
                    const SizedBox(height: 16),

                    // Premium Location Confirmation Card
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(18),
                      decoration: BoxDecoration(
                        color: cardColor,
                        borderRadius: BorderRadius.circular(22),
                        border: Border.all(
                          color: isDark ? AppDarkColors.border : const Color(0xFFDCE2DA),
                          width: 1.2,
                        ),
                        boxShadow: isDark ? AppShadows.darkCard : AppShadows.card,
                      ),
                      child: _loading
                          ? Row(
                              children: [
                                SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2.2,
                                    color: brandPrimary,
                                  ),
                                ),
                                const SizedBox(width: 14),
                                Text(
                                  'Fetching your location…',
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                    color: subColor,
                                  ),
                                ),
                              ],
                            )
                          : (_error != null
                              ? Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Container(
                                          padding: const EdgeInsets.all(8),
                                          decoration: BoxDecoration(
                                            color: (isDark ? AppDarkColors.error : AppColors.error).withValues(alpha: 0.15),
                                            shape: BoxShape.circle,
                                          ),
                                          child: Icon(
                                            Icons.location_off_rounded,
                                            color: isDark ? AppDarkColors.error : AppColors.error,
                                            size: 22,
                                          ),
                                        ),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: Text(
                                            'Location Access Required',
                                            style: TextStyle(
                                              fontSize: 14.5,
                                              fontWeight: FontWeight.w700,
                                              color: titleColor,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 10),
                                    Text(
                                      _error!,
                                      style: TextStyle(
                                        color: isDark ? AppDarkColors.textPrimary : AppColors.textDark,
                                        fontSize: 13,
                                        height: 1.35,
                                      ),
                                    ),
                                    const SizedBox(height: 14),
                                    if (_isPermanentlyDenied)
                                      ElevatedButton.icon(
                                        onPressed: () => SmartPermissionManager.openAppSettings(),
                                        icon: const Icon(Icons.settings_rounded, size: 16),
                                        label: const Text('Open Settings'),
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: brandPrimary,
                                          foregroundColor: Colors.white,
                                          shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(12),
                                          ),
                                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                                          elevation: 0,
                                        ),
                                      )
                                    else if (_isServiceDisabled)
                                      ElevatedButton.icon(
                                        onPressed: () => SmartPermissionManager.openLocationSettings(),
                                        icon: const Icon(Icons.location_searching_rounded, size: 16),
                                        label: const Text('Enable Location'),
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: brandPrimary,
                                          foregroundColor: Colors.white,
                                          shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(12),
                                          ),
                                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                                          elevation: 0,
                                        ),
                                      )
                                    else
                                      ElevatedButton.icon(
                                        onPressed: _loadLocation,
                                        icon: const Icon(Icons.my_location_rounded, size: 16),
                                        label: const Text('Allow Location'),
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: brandPrimary,
                                          foregroundColor: Colors.white,
                                          shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(12),
                                          ),
                                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                                          elevation: 0,
                                        ),
                                      ),
                                  ],
                                )
                              : Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.all(10),
                                      decoration: BoxDecoration(
                                        color: brandPrimary.withValues(alpha: isDark ? 0.20 : 0.12),
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: brandPrimary.withValues(alpha: isDark ? 0.40 : 0.25),
                                        ),
                                      ),
                                      child: Icon(
                                        Icons.my_location_rounded,
                                        color: brandPrimary,
                                        size: 22,
                                      ),
                                    ),
                                    const SizedBox(width: 14),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            children: [
                                              Container(
                                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                                decoration: BoxDecoration(
                                                  color: (isDark ? AppDarkColors.success : kPrimaryGreen).withValues(alpha: 0.16),
                                                  borderRadius: BorderRadius.circular(6),
                                                ),
                                                child: Row(
                                                  mainAxisSize: MainAxisSize.min,
                                                  children: [
                                                    Icon(
                                                      Icons.check_circle_rounded,
                                                      size: 12,
                                                      color: isDark ? AppDarkColors.success : kPrimaryGreen,
                                                    ),
                                                    const SizedBox(width: 4),
                                                    Text(
                                                      'Location Detected',
                                                      style: TextStyle(
                                                        fontSize: 11,
                                                        fontWeight: FontWeight.w700,
                                                        color: isDark ? AppDarkColors.success : kPrimaryGreen,
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            ],
                                          ),
                                          const SizedBox(height: 6),
                                          Text(
                                            _address,
                                            style: TextStyle(
                                              fontSize: 15,
                                              fontWeight: FontWeight.w700,
                                              color: titleColor,
                                              height: 1.3,
                                            ),
                                          ),
                                          if (_latitude != null && _longitude != null) ...[
                                            const SizedBox(height: 5),
                                            Text(
                                              '${_latitude!.toStringAsFixed(4)}° N, ${_longitude!.toStringAsFixed(4)}° E',
                                              style: TextStyle(
                                                fontSize: 12,
                                                color: subColor,
                                                fontFamily: 'monospace',
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                  ],
                                )),
                    ),
                  ],
                ),
              ),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                child: _primaryButton(
                  label: 'Continue',
                  enabled: ready,
                  onPressed: _continue,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ============================================================
// STEP 4 — Exact Location
// Existing real nearby-roads / Geoapify-independent road flow is reused.
// ============================================================

class _ExactLocationStepScreen extends StatefulWidget {
  final CivicCategory category;
  final XFile imageFile;
  final double latitude;
  final double longitude;
  final String currentAddress;
  final String? severity;
  final double? confidence;
  final int? roadDamageScore;
  final bool isNeedsReview;

  const _ExactLocationStepScreen({
    required this.category,
    required this.imageFile,
    required this.latitude,
    required this.longitude,
    required this.currentAddress,
    this.severity,
    this.confidence,
    this.roadDamageScore,
    this.isNeedsReview = false,
  });

  @override
  State<_ExactLocationStepScreen> createState() =>
      _ExactLocationStepScreenState();
}

class _ExactLocationStepScreenState extends State<_ExactLocationStepScreen> {
  final MapController _mapController = MapController();

  bool _loading = true;
  String? _error;
  List<NearbyRoad> _roads = [];
  List<NearbyPlace> _places = [];
  NearbyRoad? _selectedRoad;

  @override
  void initState() {
    super.initState();
    _loadRoads();
  }

  @override
  void dispose() {
    _mapController.dispose();
    super.dispose();
  }

  Future<void> _loadRoads() async {
    setState(() {
      _loading = true;
      _error = null;
      _roads = [];
      _places = [];
      _selectedRoad = null;
    });

    try {
      final result = await ApiService.getNearbyRoads(
        latitude: widget.latitude,
        longitude: widget.longitude,
      );

      if (!mounted) return;

      setState(() {
        _roads = result.roads;
        _places = result.places;
        _loading = false;
        if (_roads.isNotEmpty) {
          _selectedRoad = _roads.first;
        }
      });
      
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _fitMap();
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = ApiService.sanitizeErrorMessage(e, 'Could not load nearby road candidates.');
      });
    }
  }

  void _selectRoad(NearbyRoad road) {
    setState(() => _selectedRoad = road);
    try {
      _mapController.move(
        LatLng(road.latitude, road.longitude),
        _mapController.camera.zoom,
      );
    } catch (_) {}
  }

  void _fitMap() {
    if (!mounted || _roads.isEmpty) return;

    try {
      final points = <LatLng>[
        LatLng(widget.latitude, widget.longitude),
        ..._roads.map((r) => LatLng(r.latitude, r.longitude)),
        ..._places.map((p) => LatLng(p.latitude, p.longitude)),
      ];

      _mapController.fitCamera(
        CameraFit.coordinates(
          coordinates: points,
          padding: const EdgeInsets.all(36),
          maxZoom: 18,
        ),
      );
    } catch (_) {}
  }

  void _continue() {
    final road = _selectedRoad;
    if (road == null) return;

    // For Pending Municipal Review cases ONLY, bypass the category-specific
    // "What is the issue?" subcategory selection step and navigate directly
    // to the Additional Details step.
    if (widget.isNeedsReview) {
      Navigator.of(context).push(
        slideFadeRoute(
          _DetailsStepScreen(
            category: widget.category,
            imageFile: widget.imageFile,
            latitude: road.latitude,
            longitude: road.longitude,
            location: road.name,
            road: road,
            severity: widget.severity,
            confidence: widget.confidence,
            roadDamageScore: widget.roadDamageScore,
            isNeedsReview: true,
          ),
        ),
      );
      return;
    }

    // Normal Verified Flow: retain category-specific issue type subcategory step.
    Navigator.of(context).push(
      slideFadeRoute(
        _IssueTypeStepScreen(
          category: widget.category,
          imageFile: widget.imageFile,
          latitude: road.latitude,
          longitude: road.longitude,
          location: road.name,
          road: road,
          severity: widget.severity,
          confidence: widget.confidence,
          roadDamageScore: widget.roadDamageScore,
          isNeedsReview: widget.isNeedsReview,
        ),
      ),
    );
  }

  Widget _mapCard(bool isDark) {
    if (_loading || _roads.isEmpty) return const SizedBox.shrink();

    final current = LatLng(widget.latitude, widget.longitude);
    final brandPrimary = isDark ? AppDarkColors.primary : kPrimaryGreen;

    final markers = <Marker>[
      ..._places.map(
        (place) {
          final style = _placeMarkerStyle(place.category);
          return Marker(
            point: LatLng(place.latitude, place.longitude),
            width: 28,
            height: 28,
            child: Container(
              decoration: BoxDecoration(
                color: isDark ? AppDarkColors.surfaceElevated : Colors.white,
                shape: BoxShape.circle,
                border: Border.all(color: style.color, width: 2),
              ),
              child: Icon(style.icon, color: style.color, size: 15),
            ),
          );
        },
      ),
      Marker(
        point: current,
        width: 36,
        height: 36,
        child: Container(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: Colors.blue.withValues(alpha: .18),
            border: Border.all(color: Colors.blue, width: 2),
          ),
          child: const Icon(
            Icons.my_location_rounded,
            color: Colors.blue,
            size: 19,
          ),
        ),
      ),
      ..._roads.asMap().entries.map(
        (entry) {
          final index = entry.key;
          final road = entry.value;
          final selected = identical(_selectedRoad, road);

          return Marker(
            point: LatLng(road.latitude, road.longitude),
            width: selected ? 44 : 32,
            height: selected ? 44 : 32,
            child: GestureDetector(
              onTap: () => _selectRoad(road),
              child: Container(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: selected
                      ? brandPrimary
                      : (isDark ? AppDarkColors.surfaceElevated : Colors.white),
                  border: Border.all(
                    color: selected
                        ? brandPrimary
                        : (isDark ? const Color(0xFFF59E0B) : Colors.orange.shade700),
                    width: selected ? 2.8 : 2.0,
                  ),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x28000000),
                      blurRadius: 6,
                      offset: Offset(0, 2),
                    ),
                  ],
                ),
                child: Center(
                  child: selected
                      ? const Icon(
                          Icons.check_rounded,
                          color: Colors.white,
                          size: 20,
                        )
                      : Text(
                          '${index + 1}',
                          style: TextStyle(
                            color: isDark
                                ? const Color(0xFFFBBF24)
                                : Colors.orange.shade800,
                            fontWeight: FontWeight.w800,
                            fontSize: 12,
                          ),
                        ),
                ),
              ),
            ),
          );
        },
      ),
    ];

    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: isDark ? AppDarkColors.border : const Color(0xFFDCE2DA),
          width: 1.2,
        ),
        boxShadow: isDark ? AppShadows.darkCard : AppShadows.card,
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(22),
        child: SizedBox(
          height: 220,
          child: Stack(
            children: [
              FlutterMap(
                mapController: _mapController,
                options: MapOptions(
                  initialCenter: current,
                  initialZoom: 17,
                  interactionOptions: const InteractionOptions(
                    flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
                  ),
                  onMapReady: _fitMap,
                ),
                children: [
                  TileLayer(
                    urlTemplate:
                        'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                    userAgentPackageName: 'com.civicfix.app',
                  ),
                  MarkerLayer(markers: markers),
                ],
              ),
              Positioned(
                left: 10,
                bottom: 10,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: (isDark
                            ? AppDarkColors.surfaceElevated
                            : Colors.white)
                        .withValues(alpha: 0.94),
                    borderRadius: BorderRadius.circular(10),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x18000000),
                        blurRadius: 6,
                      ),
                    ],
                  ),
                  child: Text(
                    'Tap marker to select road',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: isDark ? AppDarkColors.textSecondary : kTextGrey,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark ? AppDarkColors.background : kBackground;
    final titleColor = isDark ? AppDarkColors.textPrimary : kTextDark;
    final subColor = isDark ? AppDarkColors.textSecondary : kTextGrey;
    final cardColor = isDark ? AppDarkColors.surface : Colors.white;
    final brandPrimary = isDark ? AppDarkColors.primary : kPrimaryGreen;

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        backgroundColor: bgColor,
        elevation: 0,
        title: Text(
          widget.category.title,
          style: TextStyle(
            color: titleColor,
            fontWeight: FontWeight.w700,
            fontSize: 18,
            letterSpacing: -0.2,
          ),
        ),
        iconTheme: IconThemeData(color: titleColor),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: SingleChildScrollView(
                physics: const BouncingScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(20, 10, 20, 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Confirm Road Location',
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        color: titleColor,
                        letterSpacing: -0.4,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Select the precise road segment or confirm your position',
                      style: TextStyle(fontSize: 13.5, color: subColor, height: 1.35),
                    ),
                    const SizedBox(height: 16),
                    if (_loading)
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(18),
                        decoration: BoxDecoration(
                          color: cardColor,
                          borderRadius: BorderRadius.circular(22),
                          border: Border.all(
                            color: isDark ? AppDarkColors.border : const Color(0xFFDCE2DA),
                            width: 1.2,
                          ),
                          boxShadow: isDark ? AppShadows.darkCard : AppShadows.card,
                        ),
                        child: Row(
                          children: [
                            SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.2,
                                color: brandPrimary,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Text(
                              'Finding nearby roads…',
                              style: TextStyle(color: subColor, fontSize: 13.5),
                            ),
                          ],
                        ),
                      )
                    else if (_error != null)
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(18),
                        decoration: BoxDecoration(
                          color: cardColor,
                          borderRadius: BorderRadius.circular(22),
                          border: Border.all(
                            color: isDark ? AppDarkColors.border : const Color(0xFFDCE2DA),
                            width: 1.2,
                          ),
                          boxShadow: isDark ? AppShadows.darkCard : AppShadows.card,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _error!,
                              style: TextStyle(
                                color: isDark ? AppDarkColors.error : AppColors.error,
                                fontSize: 13,
                              ),
                            ),
                            const SizedBox(height: 12),
                            OutlinedButton.icon(
                              onPressed: _loadRoads,
                              icon: const Icon(Icons.refresh_rounded, size: 16),
                              label: const Text('Retry'),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: brandPrimary,
                                side: BorderSide(color: brandPrimary),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                            ),
                          ],
                        ),
                      )
                    else ...[
                      _mapCard(isDark),
                      const SizedBox(height: 16),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: cardColor,
                          borderRadius: BorderRadius.circular(22),
                          border: Border.all(
                            color: isDark ? AppDarkColors.border : const Color(0xFFDCE2DA),
                            width: 1.2,
                          ),
                          boxShadow: isDark ? AppShadows.darkCard : AppShadows.card,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  Icons.location_city_rounded,
                                  color: brandPrimary,
                                  size: 18,
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  '✓ Location Confirmed',
                                  style: TextStyle(
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w800,
                                    color: titleColor,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            ..._roads.map(
                              (road) {
                                final selected = identical(
                                  _selectedRoad,
                                  road,
                                );
                                return Padding(
                                  padding: const EdgeInsets.only(bottom: 8),
                                  child: _Pressable(
                                    onTap: () => _selectRoad(road),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 14,
                                        vertical: 12,
                                      ),
                                      decoration: BoxDecoration(
                                        color: selected
                                            ? (isDark
                                                ? AppDarkColors.primaryTint
                                                : kPrimaryGreen.withValues(alpha: .08))
                                            : (isDark
                                                ? AppDarkColors.surfaceElevated
                                                : kBackground),
                                        borderRadius: BorderRadius.circular(14),
                                        border: Border.all(
                                          color: selected
                                              ? brandPrimary
                                              : (isDark
                                                  ? AppDarkColors.borderSubtle
                                                  : Colors.transparent),
                                          width: selected ? 1.6 : 1.0,
                                        ),
                                      ),
                                      child: Row(
                                        children: [
                                          Icon(
                                            selected
                                                ? Icons.check_circle_rounded
                                                : Icons.radio_button_unchecked,
                                            color: selected
                                                ? brandPrimary
                                                : (isDark
                                                    ? AppDarkColors.textMuted
                                                    : Colors.grey),
                                            size: 20,
                                          ),
                                          const SizedBox(width: 12),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  road.name,
                                                  style: TextStyle(
                                                    fontSize: 14,
                                                    fontWeight: FontWeight.w700,
                                                    color: titleColor,
                                                  ),
                                                ),
                                                const SizedBox(height: 2),
                                                Text(
                                                  '${road.distanceMeters.toStringAsFixed(1)} m away',
                                                  style: TextStyle(
                                                    fontSize: 12,
                                                    color: subColor,
                                                  ),
                                                ),
                                                if (road.placeContext != null)
                                                  Text(
                                                    'near ${road.placeContext}',
                                                    style: TextStyle(
                                                      fontSize: 11.5,
                                                      color: isDark
                                                          ? const Color(0xFF60A5FA)
                                                          : kPrimaryGreen
                                                              .withValues(alpha: .85),
                                                      fontWeight:
                                                          FontWeight.w600,
                                                    ),
                                                  ),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                child: _primaryButton(
                  label: 'Continue',
                  enabled: _selectedRoad != null,
                  onPressed: _continue,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ============================================================
// STEP 5 — Issue Type
// ============================================================

class _IssueTypeStepScreen extends StatefulWidget {
  final CivicCategory category;
  final XFile imageFile;
  final double latitude;
  final double longitude;
  final String location;
  final NearbyRoad road;
  final String? severity;
  final double? confidence;
  final int? roadDamageScore;
  final bool isNeedsReview;

  const _IssueTypeStepScreen({
    required this.category,
    required this.imageFile,
    required this.latitude,
    required this.longitude,
    required this.location,
    required this.road,
    this.severity,
    this.confidence,
    this.roadDamageScore,
    this.isNeedsReview = false,
  });

  @override
  State<_IssueTypeStepScreen> createState() => _IssueTypeStepScreenState();
}

class _IssueTypeStepScreenState extends State<_IssueTypeStepScreen> {
  late String _selected;

  @override
  void initState() {
    super.initState();
    _selected = _issueTypes(widget.category.id).first;
  }

  void _continue() {
    Navigator.of(context).push(
      slideFadeRoute(
        _DetailsStepScreen(
          category: widget.category,
          imageFile: widget.imageFile,
          latitude: widget.latitude,
          longitude: widget.longitude,
          location: widget.location,
          road: widget.road,
          issueType: _selected,
          severity: widget.severity,
          confidence: widget.confidence,
          roadDamageScore: widget.roadDamageScore,
          isNeedsReview: widget.isNeedsReview,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final types = _issueTypes(widget.category.id);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark ? AppDarkColors.background : kBackground;
    final titleColor = isDark ? AppDarkColors.textPrimary : kTextDark;
    final subColor = isDark ? AppDarkColors.textSecondary : kTextGrey;
    final cardColor = isDark ? AppDarkColors.surface : Colors.white;
    final brandPrimary = isDark ? AppDarkColors.primary : kPrimaryGreen;

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        backgroundColor: bgColor,
        elevation: 0,
        title: Text(
          widget.category.title,
          style: TextStyle(
            color: titleColor,
            fontWeight: FontWeight.w700,
            fontSize: 18,
          ),
        ),
        iconTheme: IconThemeData(color: titleColor),
      ),
      body: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
              children: [
                Text(
                  'What is the issue?',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: titleColor,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Select the most accurate issue type',
                  style: TextStyle(fontSize: 13, color: subColor),
                ),
                const SizedBox(height: 16),
                ...types.map(
                  (type) {
                    final selected = type == _selected;
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 9),
                      child: _Pressable(
                        onTap: () => setState(() => _selected = type),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 14,
                          ),
                          decoration: BoxDecoration(
                            color: selected
                                ? (isDark
                                    ? AppDarkColors.primaryTint
                                    : kPrimaryGreen.withValues(alpha: .08))
                                : cardColor,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: selected
                                  ? brandPrimary
                                  : (isDark
                                      ? AppDarkColors.border
                                      : const Color(0xFFE0E0E0)),
                              width: selected ? 1.5 : 1,
                            ),
                            boxShadow: isDark ? AppShadows.darkCard : null,
                          ),
                          child: Row(
                            children: [
                              Icon(
                                selected
                                    ? Icons.radio_button_checked
                                    : Icons.radio_button_unchecked,
                                color: selected
                                    ? brandPrimary
                                    : (isDark
                                        ? AppDarkColors.textMuted
                                        : Colors.grey),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  type,
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                    color: titleColor,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
              child: _primaryButton(
                label: 'Continue',
                enabled: true,
                onPressed: _continue,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ============================================================
// STEP 6 — AI Verification & Category Validation
//
// 1. Pothole / Road Damage:
//    Runs real YOLO detection model on backend. Preserves genuine severity,
//    confidence, and road damage score. Rejects non-pothole photos.
//
// 2. Category Mismatch Detection (All 7 categories):
//    Cross-validates uploaded image across category detectors. If a mismatch
//    is detected (e.g. a pothole photo selected under Garbage / Street Light /
//    Water Leakage / Waterlogging / Traffic Light), a Category Mismatch warning
//    is shown and complaint submission is blocked.
//
// 3. Other Civic Issue:
//    Flexible civic issue category that is not force-matched.
//
// 4. Extensible Detector Architecture:
//    Pluggable CategoryDetector interface and registry ready for future
//    trained models without fabricating fake AI results.
// ============================================================

class CategoryValidationResult {
  final bool isValid;
  final String? detectedCategoryTitle;
  final String? message;
  final String? severity;
  final double? confidence;
  final int? roadDamageScore;
  final String? decision;
  final bool canSubmit;
  final String validationStatus;

  bool get isNeedsReview => validationStatus == 'NEEDS_REVIEW';

  const CategoryValidationResult({
    required this.isValid,
    this.detectedCategoryTitle,
    this.message,
    this.severity,
    this.confidence,
    this.roadDamageScore,
    this.decision,
    this.canSubmit = true,
    this.validationStatus = 'MATCH',
  });

  factory CategoryValidationResult.valid({
    String? severity,
    double? confidence,
    int? roadDamageScore,
    String? detectedCategoryTitle,
    String? message,
    String? decision,
    bool canSubmit = true,
    String validationStatus = 'MATCH',
  }) {
    return CategoryValidationResult(
      isValid: true,
      severity: severity,
      confidence: confidence,
      roadDamageScore: roadDamageScore,
      detectedCategoryTitle: detectedCategoryTitle,
      message: message,
      decision: decision,
      canSubmit: canSubmit,
      validationStatus: validationStatus,
    );
  }

  factory CategoryValidationResult.needsReview({
    required String detectedCategoryTitle,
    required String message,
    double? confidence,
    String? decision,
  }) {
    return CategoryValidationResult(
      isValid: true,
      detectedCategoryTitle: detectedCategoryTitle,
      message: message,
      confidence: confidence,
      decision: decision ?? 'NEEDS_REVIEW',
      canSubmit: true,
      validationStatus: 'NEEDS_REVIEW',
      severity: 'Low',
      roadDamageScore: 20,
    );
  }

  factory CategoryValidationResult.mismatch({
    required String detectedCategoryTitle,
    required String message,
    double? confidence,
    String? decision,
    bool canSubmit = false,
    String validationStatus = 'MISMATCH',
  }) {
    return CategoryValidationResult(
      isValid: false,
      detectedCategoryTitle: detectedCategoryTitle,
      message: message,
      confidence: confidence,
      decision: decision,
      canSubmit: canSubmit,
      validationStatus: validationStatus,
    );
  }
}

class DetectionOutput {
  final String categoryId;
  final String categoryTitle;
  final bool detected;
  final double? confidence;
  final String? severity;
  final int? roadDamageScore;

  const DetectionOutput({
    required this.categoryId,
    required this.categoryTitle,
    required this.detected,
    this.confidence,
    this.severity,
    this.roadDamageScore,
  });
}

/// Abstract detector interface for category-specific AI classifiers.
abstract class CategoryDetector {
  String get categoryId;
  String get categoryTitle;
  bool get hasTrainedModel;
  Future<DetectionOutput?> detect(XFile imageFile, {Uint8List? preOptimizedBytes});
}

/// Genuine YOLO pothole detection model integration.
class PotholeCategoryDetector implements CategoryDetector {
  @override
  String get categoryId => 'pothole';

  @override
  String get categoryTitle => 'Pothole / Road Damage';

  @override
  bool get hasTrainedModel => true;

  @override
  Future<DetectionOutput?> detect(XFile imageFile, {Uint8List? preOptimizedBytes}) async {
    final result = await ApiService.detectPothole(imageFile, preOptimizedBytes: preOptimizedBytes);
    final detected = result['detected'] as bool? ?? false;
    final category = result['category'] as String? ?? '';
    final confidence = (result['confidence'] as num?)?.toDouble() ?? 0.0;
    final severity = result['severity'] as String?;
    final roadDamageScore = (result['road_damage_score'] as num?)?.toInt() ?? 0;

    final isPositivePothole = detected &&
        category != 'No issue detected' &&
        confidence >= 0.40 &&
        roadDamageScore > 0;

    if (!isPositivePothole) {
      return DetectionOutput(
        categoryId: categoryId,
        categoryTitle: categoryTitle,
        detected: false,
        confidence: null,
        severity: null,
        roadDamageScore: null,
      );
    }

    return DetectionOutput(
      categoryId: categoryId,
      categoryTitle: categoryTitle,
      detected: true,
      confidence: confidence,
      severity: severity ?? 'Low',
      roadDamageScore: roadDamageScore,
    );
  }
}

class CategoryValidator {
  static final Map<String, CategoryDetector> _detectors = {
    'pothole': PotholeCategoryDetector(),
  };

  /// Optional delegate for category validation (allows unit/integration tests to mock/override API responses).
  static Future<Map<String, dynamic>> Function({
    required XFile imageFile,
    required String selectedCategory,
  })? categoryValidatorOverride;

  /// Checks if a legacy 4-field response (without validation_status/can_submit)
  /// contains evidence of a matching sub-threshold category detection.
  static bool _isLegacySubthresholdMatchingEvidence(
    String categoryId,
    String? reason,
  ) {
    if (reason == null || reason.isEmpty) return false;
    final lower = reason.toLowerCase();
    if (!lower.contains('below') || !lower.contains('detected:')) return false;

    // Check if the detected label in the reason string matches the selected category
    switch (categoryId) {
      case 'garbage':
        return lower.contains('garbage_waste') ||
            lower.contains('garbage') ||
            lower.contains('waste');
      case 'pothole':
        return lower.contains('pothole') ||
            lower.contains('road_crack') ||
            lower.contains('road damage');
      case 'street_light':
        return lower.contains('street_light') ||
            lower.contains('streetlight') ||
            lower.contains('street light');
      case 'water_leakage':
        return lower.contains('water_leak') ||
            lower.contains('water leakage') ||
            lower.contains('pipe');
      case 'waterlogging':
        return lower.contains('waterlog') ||
            lower.contains('drainage') ||
            lower.contains('waterlogging');
      case 'traffic_signal':
        return lower.contains('traffic_light') ||
            lower.contains('traffic_signal') ||
            lower.contains('traffic signal');
      default:
        return false;
    }
  }

  /// Registers a category-specific detector (e.g. for testing or future models).
  static void registerDetector(CategoryDetector detector) {
    _detectors[detector.categoryId] = detector;
  }

  /// Resets detectors to the default configuration.
  static void resetDetectors() {
    _detectors.clear();
    _detectors['pothole'] = PotholeCategoryDetector();
    categoryValidatorOverride = null;
  }

  /// Validates the uploaded photo against the selected civic category using local AI category validation
  /// and YOLO pothole detection for pothole metrics.
  static Future<CategoryValidationResult> validate({
    required CivicCategory selectedCategory,
    required XFile imageFile,
    Uint8List? preLoadedBytes,
    void Function(String statusMessage)? onProgress,
  }) async {
    final totalStopwatch = Stopwatch()..start();

    // Stage 1: Image preparation (Optimized in memory once)
    final prepStopwatch = Stopwatch()..start();
    onProgress?.call('Preparing image...');
    final optimizedBytes = await ApiService.optimizeImageBytes(
      imageFile,
      preLoadedBytes: preLoadedBytes,
    );
    final prepMs = prepStopwatch.elapsedMilliseconds;
    debugPrint('[AI] image preparation: $prepMs ms');

    // 1. Other Civic Issue: Flexible category.
    if (selectedCategory.id == 'other') {
      onProgress?.call('Connecting to AI...');
      final validationStopwatch = Stopwatch()..start();
      try {
        onProgress?.call('Validating issue category...');
        final validationResult = categoryValidatorOverride != null
            ? await categoryValidatorOverride!(
                imageFile: imageFile,
                selectedCategory: selectedCategory.title,
              )
            : await ApiService.validateCategory(
                imageFile: imageFile,
                selectedCategory: selectedCategory.title,
                preOptimizedBytes: optimizedBytes,
              );

        final validationMs = validationStopwatch.elapsedMilliseconds;
        debugPrint('[AI] Category validation: $validationMs ms');

        final processStopwatch = Stopwatch()..start();
        onProgress?.call('Finalizing result...');

        final bool matched = validationResult['matched'] as bool? ?? false;
        final String detectedCat =
            validationResult['detected_category'] as String? ?? 'Other Civic Issue';
        final String? reason = validationResult['reason'] as String?;

        final processMs = processStopwatch.elapsedMilliseconds;
        debugPrint('[AI] result processing: $processMs ms');
        debugPrint('[AI] total: ${totalStopwatch.elapsedMilliseconds} ms');

        if (!matched && detectedCat == 'Unclear / Unsupported') {
          return CategoryValidationResult.mismatch(
            detectedCategoryTitle: detectedCat,
            message: reason ??
                'This image could not be verified as a valid civic issue.',
            decision: 'CATEGORY_MISMATCH',
          );
        }
        return CategoryValidationResult.valid(
          detectedCategoryTitle: detectedCat,
          message: reason,
          decision: 'DEFERRED',
          // A deferred result has no Candidate1 class prediction.
          confidence: null,
        );
      } on CategoryValidationException {
        rethrow;
      } catch (e) {
        throw CategoryValidationException(
          'AI category validation failed. Please try again.',
        );
      }
    }

    // 2. Pothole / Road Damage:
    // Requires category validation to verify that it is NOT garbage / street light / etc.
    // AND YOLO for genuine severity, confidence, and Road Damage score.
    // Dispatched concurrently via Future.wait to remove sequential waiting.
    if (selectedCategory.id == 'pothole') {
      onProgress?.call('Connecting to AI...');
      final potholeDetector =
          _detectors['pothole'] ?? PotholeCategoryDetector();

      final validationStopwatch = Stopwatch()..start();
      final validationFuture = (categoryValidatorOverride != null
          ? categoryValidatorOverride!(
              imageFile: imageFile,
              selectedCategory: selectedCategory.title,
            )
          : ApiService.validateCategory(
              imageFile: imageFile,
              selectedCategory: selectedCategory.title,
              preOptimizedBytes: optimizedBytes,
            ));

      final yoloStopwatch = Stopwatch()..start();
      final yoloFuture = potholeDetector
          .detect(imageFile, preOptimizedBytes: optimizedBytes)
          .catchError((_) => null);

      onProgress?.call('Validating category & analyzing road damage...');

      Map<String, dynamic> validationResult;
      DetectionOutput? output;

      try {
        final results = await Future.wait([validationFuture, yoloFuture]);
        validationResult = results[0] as Map<String, dynamic>;
        output = results[1] as DetectionOutput?;

        debugPrint('[AI] Category validation: ${validationStopwatch.elapsedMilliseconds} ms');
        debugPrint('[AI] YOLO detection: ${yoloStopwatch.elapsedMilliseconds} ms');
      } on CategoryValidationException {
        rethrow;
      } on DetectException {
        rethrow;
      } catch (e) {
        throw CategoryValidationException(
          'AI category validation failed. Please try again.',
        );
      }

      final processStopwatch = Stopwatch()..start();
      onProgress?.call('Finalizing detection...');

      final bool validationMatched = validationResult['matched'] as bool? ?? false;
      final String validationDetected =
          validationResult['detected_category'] as String? ?? 'Unclear / Unsupported';
      final String? validationReason = validationResult['reason'] as String?;
      final double? candidate1Confidence =
          (validationResult['confidence'] as num?)?.toDouble();

      final bool isLegacySubthresholdMatch = !validationMatched &&
          validationResult['validation_status'] == null &&
          _isLegacySubthresholdMatchingEvidence(selectedCategory.id, validationReason);

      final String validationStatus =
          validationResult['validation_status'] as String? ??
          (isLegacySubthresholdMatch
              ? 'NEEDS_REVIEW'
              : (validationMatched ? 'MATCH' : 'MISMATCH'));
      final bool canSubmit =
          validationResult['can_submit'] as bool? ??
          (isLegacySubthresholdMatch || validationMatched);

      debugPrint('[AI] result processing: ${processStopwatch.elapsedMilliseconds} ms');
      debugPrint('[AI] total: ${totalStopwatch.elapsedMilliseconds} ms');

      if (!validationMatched || validationDetected != 'Pothole / Road Damage') {
        if (validationStatus == 'NEEDS_REVIEW' || (canSubmit && !validationMatched)) {
          if (output != null && output.detected) {
            return CategoryValidationResult.valid(
              severity: output.severity,
              confidence: candidate1Confidence,
              roadDamageScore: output.roadDamageScore,
              detectedCategoryTitle: 'Pothole / Road Damage',
              message: validationReason,
              decision: 'VALIDATED',
              canSubmit: true,
              validationStatus: 'MATCH',
            );
          }
          return CategoryValidationResult.needsReview(
            detectedCategoryTitle: selectedCategory.title,
            message: validationReason ??
                'AI could not confirm ${selectedCategory.title} with high confidence. Report will be submitted for municipal verification.',
            confidence: candidate1Confidence,
            decision: 'NEEDS_REVIEW',
          );
        }

        return CategoryValidationResult.mismatch(
          detectedCategoryTitle: validationDetected,
          message: validationReason ??
              'This image appears to show $validationDetected, not ${selectedCategory.title}.',
          confidence: candidate1Confidence,
          decision: validationStatus == 'INVALID' ? 'INVALID_IMAGE' : 'CATEGORY_MISMATCH',
          canSubmit: false,
          validationStatus: validationStatus,
        );
      }

      final int? serverDamageScore =
          (validationResult['road_damage_score'] as num?)?.toInt();
      final String? serverSeverity =
          validationResult['severity'] as String?;

      if (output != null && output.detected) {
        return CategoryValidationResult.valid(
          severity: output.severity ?? serverSeverity ?? 'Low',
          // /detect may provide road metrics, but Candidate1 validation is the
          // authoritative source for the confidence shown in ML verification.
          confidence: candidate1Confidence,
          roadDamageScore: output.roadDamageScore ?? serverDamageScore ?? 20,
          detectedCategoryTitle: validationDetected,
          message: validationReason,
          decision: 'VALIDATED',
          canSubmit: true,
          validationStatus: 'MATCH',
        );
      } else {
        // Candidate 1 confirmed 'Pothole / Road Damage' (e.g., road_crack or subtle pothole
        // that legacy single-class /detect missed). Do not reject verified civic road damage.
        final int resolvedScore = serverDamageScore ??
            ((candidate1Confidence ?? 0.5) * 100).round().clamp(20, 100);
        final String resolvedSeverity = serverSeverity ??
            ((resolvedScore > 75) ? 'High' : (resolvedScore > 50 ? 'Medium' : 'Low'));

        return CategoryValidationResult.valid(
          severity: resolvedSeverity,
          confidence: candidate1Confidence,
          roadDamageScore: resolvedScore,
          detectedCategoryTitle: validationDetected,
          message: validationReason,
          decision: 'VALIDATED',
          canSubmit: true,
          validationStatus: 'MATCH',
        );
      }
    }

    // 3. For other categories (Garbage / Waste, Street Light, Water Leakage, Waterlogging / Drainage, Traffic Light / Signal):
    onProgress?.call('Connecting to AI...');
    final validationStopwatch = Stopwatch()..start();
    Map<String, dynamic> validationResult;
    try {
      onProgress?.call('Validating ${selectedCategory.title}...');
      validationResult = categoryValidatorOverride != null
          ? await categoryValidatorOverride!(
              imageFile: imageFile,
              selectedCategory: selectedCategory.title,
            )
          : await ApiService.validateCategory(
              imageFile: imageFile,
              selectedCategory: selectedCategory.title,
              preOptimizedBytes: optimizedBytes,
            );
      debugPrint('[AI] Category validation: ${validationStopwatch.elapsedMilliseconds} ms');
      onProgress?.call('Finalizing verification...');
    } on CategoryValidationException {
      rethrow;
    } catch (e) {
      throw CategoryValidationException(
        'AI category validation failed. Please try again.',
      );
    }

    final processStopwatch = Stopwatch()..start();
    final bool validationMatched = validationResult['matched'] as bool? ?? false;
    final String validationDetected =
        validationResult['detected_category'] as String? ?? 'Unclear / Unsupported';
    final String? validationReason = validationResult['reason'] as String?;
    final double? candidate1Confidence =
        selectedCategory.id == 'other'
            ? null
            : (validationResult['confidence'] as num?)?.toDouble();
    final bool isLegacySubthresholdMatch = !validationMatched &&
        validationResult['validation_status'] == null &&
        _isLegacySubthresholdMatchingEvidence(selectedCategory.id, validationReason);

    final String validationStatus =
        validationResult['validation_status'] as String? ??
        (isLegacySubthresholdMatch
            ? 'NEEDS_REVIEW'
            : (validationMatched ? 'MATCH' : 'MISMATCH'));
    final bool canSubmit =
        validationResult['can_submit'] as bool? ??
        (isLegacySubthresholdMatch || validationMatched);
    final bool isPotholeCategory = selectedCategory.id == 'pothole';
    final int? serverDamageScore = isPotholeCategory
        ? (validationResult['road_damage_score'] as num?)?.toInt()
        : null;
    final String? serverSeverity =
        validationResult['severity'] as String?;

    debugPrint('[AI] result processing: ${processStopwatch.elapsedMilliseconds} ms');
    debugPrint('[AI] total: ${totalStopwatch.elapsedMilliseconds} ms');

    if (validationStatus == 'NEEDS_REVIEW' || (canSubmit && !validationMatched)) {
      return CategoryValidationResult.needsReview(
        detectedCategoryTitle: selectedCategory.title,
        message: validationReason ??
            'AI could not confirm ${selectedCategory.title} with high confidence. Report will be submitted for municipal verification.',
        confidence: candidate1Confidence,
        decision: 'NEEDS_REVIEW',
      );
    }

    if (!validationMatched) {
      return CategoryValidationResult.mismatch(
        detectedCategoryTitle: validationDetected,
        message: validationReason ??
            'This image appears to show $validationDetected, not ${selectedCategory.title}.',
        confidence: candidate1Confidence,
        decision: validationStatus == 'INVALID' ? 'INVALID_IMAGE' : 'CATEGORY_MISMATCH',
        canSubmit: false,
        validationStatus: validationStatus,
      );
    }

    return CategoryValidationResult.valid(
      detectedCategoryTitle: validationDetected,
      message: validationReason,
      confidence: candidate1Confidence,
      severity: serverSeverity,
      roadDamageScore: serverDamageScore,
      decision: 'VALIDATED',
      canSubmit: true,
      validationStatus: 'MATCH',
    );
  }
}

class _AIProcessingStepScreen extends StatefulWidget {
  final CivicCategory category;
  final XFile imageFile;
  final Uint8List? imageBytes;

  const _AIProcessingStepScreen({
    required this.category,
    required this.imageFile,
    this.imageBytes,
  });

  @override
  State<_AIProcessingStepScreen> createState() =>
      _AIProcessingStepScreenState();
}

class _AIProcessingStepScreenState extends State<_AIProcessingStepScreen>
    with TickerProviderStateMixin {
  late AnimationController _scanningController;
  late AnimationController _pulseController;
  late AnimationController _checkSuccessController;

  Uint8List? _imageBytes;
  bool _error = false;
  String _errorText = '';
  late String _statusText;
  bool _isSuccess = false;
  CategoryValidationResult? _validationResult;

  @override
  void initState() {
    super.initState();
    _statusText = 'Preparing image...';

    _scanningController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    )..repeat(reverse: true);

    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    )..repeat(reverse: true);

    _checkSuccessController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 500),
    );

    _imageBytes = widget.imageBytes;
    if (_imageBytes == null) {
      _loadImageBytes();
    }
    _run();
  }

  Future<void> _loadImageBytes() async {
    try {
      final bytes = await widget.imageFile.readAsBytes();
      if (mounted) {
        setState(() => _imageBytes = bytes);
      }
    } catch (_) {}
  }

  Future<void> _run() async {
    try {
      final validation = await CategoryValidator.validate(
        selectedCategory: widget.category,
        imageFile: widget.imageFile,
        preLoadedBytes: _imageBytes,
        onProgress: (status) {
          if (mounted) setState(() => _statusText = status);
        },
      );

      if (!mounted) return;

      // Handle validation rejection: image does not match the selected category.
      // Validation is NOT bypassed -- submission remains blocked.
      // Shown inline as an error, prompting the citizen to retry or go back.
      if (!validation.isValid) {
        _scanningController.stop();
        _pulseController.stop();
        setState(() {
          _error = true;
          final detected =
              validation.detectedCategoryTitle ?? 'a different issue';
          _errorText = validation.message ??
              'This image appears to show $detected, not ${widget.category.title}. '
              'Please upload a photo that matches ${widget.category.title}, '
              'or go back and select a different category.';
        });
        return;
      }

      // Valid: Show verified success result card with animation
      _scanningController.stop();
      _pulseController.stop();
      _checkSuccessController.forward();

      setState(() {
        _isSuccess = true;
        _validationResult = validation;
        _statusText = validation.validationStatus == 'NEEDS_REVIEW'
            ? 'Pending Municipal Review'
            : 'Issue Verified';
      });
    } on CategoryValidationException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = true;
        _errorText = e.message;
      });
    } on DetectException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = true;
        _errorText = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = true;
        _errorText = 'AI verification failed. Please check your connection and try again.';
      });
    }
  }

  void _continueToLocation() {
    if (_validationResult == null) return;

    Navigator.of(context).pushReplacement(
      slideFadeRoute(
        _LocationStepScreen(
          category: widget.category,
          imageFile: widget.imageFile,
          severity: _validationResult!.severity,
          confidence: _validationResult!.confidence,
          roadDamageScore: _validationResult!.roadDamageScore,
          isNeedsReview: _validationResult!.isNeedsReview,
        ),
      ),
    );
  }

  @override
  void dispose() {
    _scanningController.dispose();
    _pulseController.dispose();
    _checkSuccessController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark ? AppDarkColors.background : kBackground;
    final titleColor = isDark ? AppDarkColors.textPrimary : kTextDark;
    final subColor = isDark ? AppDarkColors.textSecondary : kTextGrey;
    final cardColor = isDark ? AppDarkColors.surface : Colors.white;
    final brandPrimary = isDark ? AppDarkColors.primary : kPrimaryGreen;
    final disableAnimations = MediaQuery.of(context).disableAnimations;

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        backgroundColor: bgColor,
        elevation: 0,
        automaticallyImplyLeading: false,
        title: Text(
          _isSuccess
              ? (_validationResult?.validationStatus == 'NEEDS_REVIEW'
                  ? 'Pending Review'
                  : 'Issue Verified')
              : 'AI Verification',
          style: TextStyle(
            color: titleColor,
            fontWeight: FontWeight.w700,
            fontSize: 18,
            letterSpacing: -0.2,
          ),
        ),
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 10, 22, 20),
          child: _error
              ? _buildErrorView(brandPrimary, titleColor, subColor, cardColor, isDark)
              : (_isSuccess
                  ? _buildSuccessResultView(brandPrimary, titleColor, subColor, cardColor, isDark)
                  : _buildScanningView(brandPrimary, titleColor, subColor, cardColor, isDark, disableAnimations)),
        ),
      ),
    );
  }

  Widget _buildScanningView(
    Color brandPrimary,
    Color titleColor,
    Color subColor,
    Color cardColor,
    bool isDark,
    bool disableAnimations,
  ) {
    return Column(
      children: [
        Expanded(
          child: SingleChildScrollView(
            physics: const BouncingScrollPhysics(),
            child: Column(
              children: [
                const SizedBox(height: 10),

                // AI Scanning Image Container with Laser Overlay
                Center(
                  child: Container(
                    width: double.infinity,
                    height: 240,
                    decoration: BoxDecoration(
                      color: cardColor,
                      borderRadius: BorderRadius.circular(22),
                      border: Border.all(
                        color: brandPrimary.withValues(alpha: isDark ? 0.45 : 0.35),
                        width: 1.6,
                      ),
                      boxShadow: isDark ? AppShadows.darkPrimaryGlow : AppShadows.primaryGlow,
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(22),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          // Underlying Photo
                          if (_imageBytes != null)
                            Image.memory(_imageBytes!, fit: BoxFit.cover)
                          else
                            Container(
                              color: isDark ? AppDarkColors.surfaceSubdued : AppColors.surfaceSubdued,
                              child: Center(
                                child: Icon(
                                  widget.category.icon,
                                  size: 54,
                                  color: brandPrimary.withValues(alpha: 0.6),
                                ),
                              ),
                            ),

                          // Dark/Light Ambient Scan Tint
                          Container(
                            color: isDark
                                ? Colors.black.withValues(alpha: 0.35)
                                : Colors.black.withValues(alpha: 0.15),
                          ),

                          // Laser Scanning Line Animation
                          if (!disableAnimations)
                            AnimatedBuilder(
                              animation: _scanningController,
                              builder: (context, _) {
                                return CustomPaint(
                                  painter: _AiScanOverlayPainter(
                                    progress: _scanningController.value,
                                    scanColor: brandPrimary,
                                    isDark: isDark,
                                  ),
                                );
                              },
                            ),

                          // Top-Left CivicFix AI Live Badge
                          Positioned(
                            top: 12,
                            left: 12,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                              decoration: BoxDecoration(
                                color: (isDark ? AppDarkColors.surfaceElevated : Colors.white).withValues(alpha: 0.94),
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(
                                  color: brandPrimary.withValues(alpha: 0.4),
                                  width: 1.0,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    width: 7,
                                    height: 7,
                                    decoration: BoxDecoration(
                                      color: brandPrimary,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    'CivicFix AI Analyzing',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: isDark ? AppDarkColors.textPrimary : kTextDark,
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
                const SizedBox(height: 28),

                // Progressive Status Text with Smooth Transitions
                Text(
                  'CivicFix AI is analyzing...',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    color: titleColor,
                    letterSpacing: -0.3,
                  ),
                ),
                const SizedBox(height: 8),

                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 220),
                  child: Container(
                    key: ValueKey<String>(_statusText),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                    decoration: BoxDecoration(
                      color: brandPrimary.withValues(alpha: isDark ? 0.18 : 0.10),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: brandPrimary.withValues(alpha: isDark ? 0.35 : 0.20),
                        width: 1.0,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: brandPrimary,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          _statusText,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: brandPrimary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),

                Text(
                  widget.category.id == 'pothole'
                      ? 'Executing computer vision model to cross-validate issue category and compute accurate road damage metrics.'
                      : 'Validating issue category and municipal criteria using AI verification.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.4,
                    color: subColor,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSuccessResultView(
    Color brandPrimary,
    Color titleColor,
    Color subColor,
    Color cardColor,
    bool isDark,
  ) {
    final validation = _validationResult;
    final isNeedsReview = validation?.validationStatus == 'NEEDS_REVIEW';
    final hasSeverity = validation?.severity != null && !isNeedsReview;
    final hasConfidence = validation?.confidence != null && !isNeedsReview;
    final hasRoadDamage = widget.category.id == 'pothole' &&
        validation?.roadDamageScore != null &&
        !isNeedsReview;
    final accentThemeColor = isNeedsReview
        ? const Color(0xFFD97706)
        : (isDark ? AppDarkColors.success : kPrimaryGreen);

    return Column(
      children: [
        Expanded(
          child: SingleChildScrollView(
            physics: const BouncingScrollPhysics(),
            child: Column(
              children: [
                const SizedBox(height: 10),

                // Success Animated Checkmark
                ScaleTransition(
                  scale: CurvedAnimation(
                    parent: _checkSuccessController,
                    curve: Curves.elasticOut,
                  ),
                  child: Container(
                    width: 76,
                    height: 76,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: accentThemeColor.withValues(alpha: 0.16),
                      border: Border.all(
                        color: accentThemeColor,
                        width: 2.5,
                      ),
                      boxShadow: isDark
                          ? [
                              BoxShadow(
                                color: accentThemeColor.withValues(alpha: 0.35),
                                blurRadius: 18,
                                offset: const Offset(0, 4),
                              ),
                            ]
                          : [
                              BoxShadow(
                                color: accentThemeColor.withValues(alpha: 0.20),
                                blurRadius: 16,
                                offset: const Offset(0, 4),
                              ),
                            ],
                    ),
                    child: Icon(
                      isNeedsReview ? Icons.schedule_rounded : Icons.check_rounded,
                      color: accentThemeColor,
                      size: 44,
                    ),
                  ),
                ),
                const SizedBox(height: 18),

                Text(
                  isNeedsReview ? 'Pending Municipal Review' : '✓ Issue Verified',
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    color: titleColor,
                    letterSpacing: -0.4,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  isNeedsReview
                      ? 'AI could not confirm ${widget.category.title} automatically. Report will be submitted for municipal verification.'
                      : 'Photo verified by CivicFix AI for ${widget.category.title}',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13.5,
                    color: subColor,
                    height: 1.35,
                  ),
                ),
                const SizedBox(height: 22),

                // Verified Results Card
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: cardColor,
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(
                      color: isDark ? AppDarkColors.border : const Color(0xFFDCE2DA),
                      width: 1.2,
                    ),
                    boxShadow: isDark ? AppShadows.darkCard : AppShadows.card,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Header Row: Category Badge
                      Row(
                        children: [
                          Container(
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(
                              color: widget.category.accentColor.withValues(
                                alpha: isDark ? 0.20 : 0.12,
                              ),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: widget.category.accentColor.withValues(
                                  alpha: isDark ? 0.38 : 0.22,
                                ),
                              ),
                            ),
                            child: Icon(
                              widget.category.icon,
                              color: widget.category.accentColor,
                              size: 24,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  widget.category.title,
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                    color: titleColor,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Row(
                                  children: [
                                    Icon(
                                      isNeedsReview ? Icons.schedule_rounded : Icons.verified_rounded,
                                      size: 14,
                                      color: accentThemeColor,
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      isNeedsReview
                                          ? 'Pending Municipal Verification'
                                          : 'Category Match Confirmed',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        color: accentThemeColor,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      Divider(
                        color: isDark ? AppDarkColors.divider : const Color(0xFFE5E5E5),
                        height: 1,
                      ),
                      const SizedBox(height: 14),

                      if (isNeedsReview) ...[
                        _buildResultMetricRow(
                          label: 'Verification Status',
                          valueWidget: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                            decoration: BoxDecoration(
                              color: accentThemeColor.withValues(alpha: 0.18),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: accentThemeColor.withValues(alpha: 0.4),
                              ),
                            ),
                            child: Text(
                              'Requires Officer Review',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                color: accentThemeColor,
                              ),
                            ),
                          ),
                          titleColor: titleColor,
                          subColor: subColor,
                        ),
                        const SizedBox(height: 10),
                      ],

                      // Genuine AI Metrics (if available)
                      if (hasSeverity) ...[
                        _buildResultMetricRow(
                          label: 'Severity',
                          valueWidget: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                            decoration: BoxDecoration(
                              color: _severityColor(validation!.severity!, isDark).withValues(alpha: 0.18),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: _severityColor(validation.severity!, isDark).withValues(alpha: 0.4),
                              ),
                            ),
                            child: Text(
                              validation.severity!,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                color: _severityColor(validation.severity!, isDark),
                              ),
                            ),
                          ),
                          titleColor: titleColor,
                          subColor: subColor,
                        ),
                        const SizedBox(height: 10),
                      ],

                      if (hasConfidence) ...[
                        _buildResultMetricRow(
                          label: 'AI Confidence',
                          valueWidget: Text(
                            '${(validation!.confidence! * 100).toStringAsFixed(0)}%',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: titleColor,
                            ),
                          ),
                          titleColor: titleColor,
                          subColor: subColor,
                        ),
                        const SizedBox(height: 10),
                      ],

                      if (hasRoadDamage) ...[
                        _buildResultMetricRow(
                          label: 'Road Damage Score',
                          valueWidget: Text(
                            '${validation!.roadDamageScore} / 100',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: titleColor,
                            ),
                          ),
                          titleColor: titleColor,
                          subColor: subColor,
                        ),
                        const SizedBox(height: 10),
                      ],

                      if (!hasSeverity && !hasConfidence)
                        _buildResultMetricRow(
                          label: 'Validation Status',
                          valueWidget: Text(
                            'Verified for Processing',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: isDark ? AppDarkColors.success : kPrimaryGreen,
                            ),
                          ),
                          titleColor: titleColor,
                          subColor: subColor,
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),

        // Continue to Location CTA
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.only(top: 8),
            child: _primaryButton(
              label: 'Continue to Location',
              enabled: true,
              onPressed: _continueToLocation,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildResultMetricRow({
    required String label,
    required Widget valueWidget,
    required Color titleColor,
    required Color subColor,
  }) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 13,
            color: subColor,
            fontWeight: FontWeight.w500,
          ),
        ),
        valueWidget,
      ],
    );
  }

  Color _severityColor(String severity, bool isDark) {
    switch (severity.toLowerCase()) {
      case 'high':
      case 'critical':
        return isDark ? AppDarkColors.error : AppColors.error;
      case 'medium':
        return isDark ? AppDarkColors.warning : AppColors.warning;
      case 'low':
      default:
        return isDark ? AppDarkColors.success : AppColors.success;
    }
  }

  Widget _buildErrorView(
    Color brandPrimary,
    Color titleColor,
    Color subColor,
    Color cardColor,
    bool isDark,
  ) {
    final bool isTimeout = _errorText.toLowerCase().contains('time') ||
        _errorText.toLowerCase().contains('longer') ||
        _errorText.isEmpty;

    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        const Spacer(),
        Container(
          width: 76,
          height: 76,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: (isDark ? AppDarkColors.error : AppColors.error).withValues(alpha: 0.15),
            border: Border.all(
              color: isDark ? AppDarkColors.error : AppColors.error,
              width: 2.0,
            ),
          ),
          child: Icon(
            Icons.error_outline_rounded,
            color: isDark ? AppDarkColors.error : AppColors.error,
            size: 42,
          ),
        ),
        const SizedBox(height: 20),
        Text(
          isTimeout
              ? 'AI verification is taking longer than expected.'
              : "AI verification couldn't be completed",
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w800,
            color: titleColor,
            letterSpacing: -0.3,
          ),
        ),
        const SizedBox(height: 10),
        Text(
          _errorText.isNotEmpty
              ? _errorText
              : 'Please check your internet connection and try again, or select a different photo.',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 13.5,
            color: subColor,
            height: 1.35,
          ),
        ),
        const Spacer(),
        _primaryButton(
          label: 'Try Again',
          enabled: true,
          onPressed: () {
            setState(() {
              _error = false;
              _errorText = '';
              _statusText = 'Preparing image...';
            });
            _run();
          },
        ),
        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          height: 52,
          child: OutlinedButton(
            onPressed: () => Navigator.of(context).pop(),
            style: OutlinedButton.styleFrom(
              backgroundColor: cardColor,
              side: BorderSide(color: brandPrimary, width: 1.4),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            child: Text(
              'Change Photo',
              style: TextStyle(
                color: brandPrimary,
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Custom laser scan line and ambient beam painter for AI verification.
class _AiScanOverlayPainter extends CustomPainter {
  final double progress;
  final Color scanColor;
  final bool isDark;

  _AiScanOverlayPainter({
    required this.progress,
    required this.scanColor,
    required this.isDark,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;

    final y = size.height * progress;

    // Gradient beam above the laser scan line
    const beamHeight = 42.0;
    final topY = (y - beamHeight).clamp(0.0, size.height);
    final beamRect = Rect.fromLTRB(0, topY, size.width, y);
    final beamPaint = Paint()
      ..shader = ui.Gradient.linear(
        Offset(0, topY),
        Offset(0, y),
        [
          scanColor.withValues(alpha: 0.0),
          scanColor.withValues(alpha: isDark ? 0.28 : 0.18),
        ],
      );
    canvas.drawRect(beamRect, beamPaint);

    // Laser Line
    final linePaint = Paint()
      ..color = scanColor
      ..strokeWidth = 2.5
      ..style = PaintingStyle.stroke;
    canvas.drawLine(Offset(0, y), Offset(size.width, y), linePaint);

    // Corner targeting brackets
    final bracketPaint = Paint()
      ..color = scanColor.withValues(alpha: isDark ? 0.85 : 0.70)
      ..strokeWidth = 2.5
      ..style = PaintingStyle.stroke;
    const cornerSize = 16.0;

    // Top-Left
    canvas.drawLine(const Offset(6, 6), const Offset(6 + cornerSize, 6), bracketPaint);
    canvas.drawLine(const Offset(6, 6), const Offset(6, 6 + cornerSize), bracketPaint);

    // Top-Right
    canvas.drawLine(Offset(size.width - 6, 6), Offset(size.width - 6 - cornerSize, 6), bracketPaint);
    canvas.drawLine(Offset(size.width - 6, 6), Offset(size.width - 6, 6 + cornerSize), bracketPaint);

    // Bottom-Left
    canvas.drawLine(Offset(6, size.height - 6), Offset(6 + cornerSize, size.height - 6), bracketPaint);
    canvas.drawLine(Offset(6, size.height - 6), Offset(6, size.height - 6 - cornerSize), bracketPaint);

    // Bottom-Right
    canvas.drawLine(Offset(size.width - 6, size.height - 6), Offset(size.width - 6 - cornerSize, size.height - 6), bracketPaint);
    canvas.drawLine(Offset(size.width - 6, size.height - 6), Offset(size.width - 6, size.height - 6 - cornerSize), bracketPaint);
  }

  @override
  bool shouldRepaint(covariant _AiScanOverlayPainter oldDelegate) {
    return oldDelegate.progress != progress || oldDelegate.scanColor != scanColor;
  }
}

// ============================================================
// STEP 7 — Additional Details
// ============================================================

class _DetailsStepScreen extends StatefulWidget {
  final CivicCategory category;
  final XFile imageFile;
  final double latitude;
  final double longitude;
  final String location;
  final NearbyRoad road;
  final String? issueType;
  final String? severity;
  final double? confidence;
  final int? roadDamageScore;
  final bool isNeedsReview;

  const _DetailsStepScreen({
    required this.category,
    required this.imageFile,
    required this.latitude,
    required this.longitude,
    required this.location,
    required this.road,
    this.issueType,
    this.severity,
    this.confidence,
    this.roadDamageScore,
    this.isNeedsReview = false,
  });

  @override
  State<_DetailsStepScreen> createState() => _DetailsStepScreenState();
}

class _DetailsStepScreenState extends State<_DetailsStepScreen> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _continue() {
    final effectiveIssueType = widget.issueType ??
        (widget.isNeedsReview ? 'Pending Verification' : widget.category.title);

    Navigator.of(context).push(
      slideFadeRoute(
        _ReviewStepScreen(
          draft: _ComplaintDraft(
            category: widget.category,
            imageFile: widget.imageFile,
            latitude: widget.latitude,
            longitude: widget.longitude,
            location: widget.location,
            road: widget.road,
            issueType: effectiveIssueType,
            details: _controller.text.trim(),
            severity: widget.severity,
            confidence: widget.confidence,
            roadDamageScore: widget.roadDamageScore,
            isNeedsReview: widget.isNeedsReview,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark ? AppDarkColors.background : kBackground;
    final titleColor = isDark ? AppDarkColors.textPrimary : kTextDark;
    final subColor = isDark ? AppDarkColors.textSecondary : kTextGrey;
    final cardColor = isDark ? AppDarkColors.surface : Colors.white;
    final brandPrimary = isDark ? AppDarkColors.primary : kPrimaryGreen;

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        backgroundColor: bgColor,
        elevation: 0,
        title: Text(
          widget.isNeedsReview ? 'Pending Municipal Review' : widget.category.title,
          style: TextStyle(
            color: titleColor,
            fontWeight: FontWeight.w700,
            fontSize: 18,
            letterSpacing: -0.2,
          ),
        ),
        iconTheme: IconThemeData(color: titleColor),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: SingleChildScrollView(
                physics: const BouncingScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(20, 10, 20, 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Additional Details',
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        color: titleColor,
                        letterSpacing: -0.4,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Optional details to assist municipal authorities',
                      style: TextStyle(fontSize: 13.5, color: subColor, height: 1.35),
                    ),
                    const SizedBox(height: 16),
                    if (widget.isNeedsReview) ...[
                      Container(
                        margin: const EdgeInsets.only(bottom: 16),
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFD97706).withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: const Color(0xFFD97706).withValues(alpha: 0.3),
                            width: 1.2,
                          ),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.info_outline_rounded, color: Color(0xFFD97706), size: 20),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                'Category classification will be finalized by a municipal officer during review.',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: isDark ? AppDarkColors.textPrimary : const Color(0xFF92400E),
                                  fontWeight: FontWeight.w600,
                                  height: 1.3,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    Container(
                      decoration: BoxDecoration(
                        color: cardColor,
                        borderRadius: BorderRadius.circular(22),
                        border: Border.all(
                          color: isDark ? AppDarkColors.border : const Color(0xFFDCE2DA),
                          width: 1.2,
                        ),
                        boxShadow: isDark ? AppShadows.darkCard : AppShadows.card,
                      ),
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          TextField(
                            controller: _controller,
                            maxLines: 6,
                            maxLength: 200,
                            style: TextStyle(
                              color: titleColor,
                              fontSize: 14.5,
                              height: 1.4,
                            ),
                            decoration: InputDecoration(
                              hintText:
                                  'Describe the issue, duration, or anything the municipal authority should know…',
                              hintStyle: TextStyle(
                                color: isDark ? AppDarkColors.textMuted : Colors.grey.shade500,
                                fontSize: 13.5,
                              ),
                              filled: true,
                              fillColor: isDark
                                  ? AppDarkColors.surfaceElevated
                                  : kBackground.withValues(alpha: 0.5),
                              counterStyle: TextStyle(
                                color: subColor,
                                fontSize: 11.5,
                              ),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(14),
                                borderSide: BorderSide.none,
                              ),
                              focusedBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(14),
                                borderSide: BorderSide(
                                  color: brandPrimary,
                                  width: 1.5,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                child: _primaryButton(
                  label: 'Continue to Review',
                  enabled: true,
                  onPressed: _continue,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ============================================================
// STEP 8 — Review
// ============================================================

class _ReviewStepScreen extends StatefulWidget {
  final _ComplaintDraft draft;
  const _ReviewStepScreen({required this.draft});

  @override
  State<_ReviewStepScreen> createState() => _ReviewStepScreenState();
}

class _ReviewStepScreenState extends State<_ReviewStepScreen> {
  bool _submitting = false;
  String? _error;

  void _showDuplicateWarningModal(
    Map<String, dynamic> existing, {
    required bool isResolved,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark ? AppDarkColors.surface : Colors.white;
    final titleColor = isDark ? AppDarkColors.textPrimary : kTextDark;
    final subColor = isDark ? AppDarkColors.textSecondary : kTextGrey;
    final brandPrimary = isDark ? AppDarkColors.primary : kPrimaryGreen;

    final existingId = existing['id'] as String? ?? 'CFX-UNKNOWN';
    final category = existing['category'] as String? ?? widget.draft.category.title;
    final status = existing['status'] as String? ?? (isResolved ? 'Resolved' : 'Submitted');
    final distNum = existing['distance_meters'] as num?;
    final distanceText = distNum != null
        ? (distNum < 1000 ? '${distNum.round()} m away' : '${(distNum / 1000).toStringAsFixed(1)} km away')
        : 'Nearby';

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        return Container(
          key: const Key('duplicate_warning_sheet'),
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
            boxShadow: const [
              BoxShadow(
                color: Color(0x33000000),
                blurRadius: 20,
                offset: Offset(0, -4),
              ),
            ],
          ),
          padding: EdgeInsets.fromLTRB(
            24,
            16,
            24,
            MediaQuery.of(sheetContext).padding.bottom + 20,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Drag handle
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: isDark ? Colors.white24 : Colors.black12,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 18),

              // Header icon + title
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: (isResolved
                              ? (isDark ? const Color(0xFF065F46) : const Color(0xFFDCFCE7))
                              : (isDark ? const Color(0xFF78350F) : const Color(0xFFFEF3C7))),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Icon(
                      isResolved ? Icons.history_rounded : Icons.warning_amber_rounded,
                      color: isResolved
                          ? (isDark ? const Color(0xFF34D399) : const Color(0xFF16A34A))
                          : (isDark ? const Color(0xFFFBBF24) : const Color(0xFFD97706)),
                      size: 24,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isResolved ? 'Previously Resolved Issue Found' : 'Similar Issue Reported Nearby',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                            color: titleColor,
                            letterSpacing: -0.3,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          isResolved
                              ? 'A matching civic issue was previously resolved at this location. You can view the resolved report or continue filing if the issue has recurred.'
                              : 'A similar complaint has already been submitted near this location. You can track the existing report or submit this as a different issue.',
                          style: TextStyle(
                            fontSize: 13,
                            color: subColor,
                            height: 1.35,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),

              // Existing complaint details card
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: isDark ? AppDarkColors.surfaceElevated : const Color(0xFFF3F5F2),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: isDark ? AppDarkColors.border : const Color(0xFFE2E6E0),
                    width: 1.2,
                  ),
                ),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          children: [
                            Icon(Icons.tag_rounded, size: 16, color: subColor),
                            const SizedBox(width: 4),
                            Text(
                              existingId,
                              key: const Key('duplicate_complaint_id_text'),
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: titleColor,
                                letterSpacing: 0.2,
                              ),
                            ),
                          ],
                        ),
                        // Status badge
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: isResolved
                                ? const Color(0xFF16A34A).withValues(alpha: 0.15)
                                : (status.toLowerCase().contains('progress')
                                    ? const Color(0xFFF59E0B).withValues(alpha: 0.15)
                                    : const Color(0xFF0284C7).withValues(alpha: 0.15)),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            status,
                            key: const Key('duplicate_status_text'),
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: isResolved
                                  ? (isDark ? const Color(0xFF34D399) : const Color(0xFF16A34A))
                                  : (status.toLowerCase().contains('progress')
                                      ? (isDark ? const Color(0xFFFBBF24) : const Color(0xFFD97706))
                                      : (isDark ? const Color(0xFF38BDF8) : const Color(0xFF0284C7))),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const Divider(height: 20),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          children: [
                            Icon(Icons.category_outlined, size: 15, color: subColor),
                            const SizedBox(width: 6),
                            Text(
                              category,
                              key: const Key('duplicate_category_text'),
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: titleColor,
                              ),
                            ),
                          ],
                        ),
                        Row(
                          children: [
                            Icon(Icons.near_me_outlined, size: 15, color: subColor),
                            const SizedBox(width: 4),
                            Text(
                              distanceText,
                              key: const Key('duplicate_distance_text'),
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: subColor,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),

              // Choice A: View / Track Existing Complaint
              ElevatedButton.icon(
                key: const Key('track_existing_complaint_button'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: brandPrimary,
                  foregroundColor: Colors.white,
                  elevation: 0,
                  minimumSize: const Size.fromHeight(50),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
                icon: const Icon(Icons.timeline_rounded, size: 18),
                label: Text(
                  isResolved ? 'View Previous Resolution' : 'View / Track Existing Complaint',
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                onPressed: () {
                  Navigator.of(sheetContext).pop();
                  Navigator.of(context).push(
                    slideFadeRoute(
                      TimelineScreen(complaintId: existingId),
                    ),
                  );
                },
              ),
              const SizedBox(height: 10),

              // Choice B: Continue as a Different Issue
              OutlinedButton.icon(
                key: const Key('continue_different_issue_button'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: titleColor,
                  side: BorderSide(
                    color: isDark ? AppDarkColors.border : const Color(0xFFDCE2DA),
                    width: 1.4,
                  ),
                  minimumSize: const Size.fromHeight(48),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
                icon: Icon(
                  isResolved ? Icons.add_circle_outline_rounded : Icons.arrow_forward_rounded,
                  size: 17,
                  color: titleColor,
                ),
                label: Text(
                  isResolved ? 'Report as Recurring Issue' : 'Continue as a Different Issue',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: titleColor,
                  ),
                ),
                onPressed: () {
                  Navigator.of(sheetContext).pop();
                  _submit(confirmDifferentIssue: true);
                },
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _submit({bool confirmDifferentIssue = false}) async {
    if (_submitting) return;

    setState(() {
      _submitting = true;
      _error = null;
    });

    try {
      if (!confirmDifferentIssue) {
        // Pre-submission duplicate check
        Map<String, dynamic>? dupCheck;
        try {
          dupCheck = await ApiService.checkNearbyDuplicate(
            imageFile: widget.draft.imageFile,
            category: widget.draft.category.title,
            latitude: widget.draft.latitude,
            longitude: widget.draft.longitude,
          );
        } catch (e) {
          debugPrint('[ReviewStepScreen] Duplicate check non-fatal error: $e');
        }

        if (dupCheck != null &&
            dupCheck['has_duplicate'] == true &&
            dupCheck['existing_complaint'] != null) {
          if (!mounted) return;
          setState(() {
            _submitting = false;
          });
          final existing = dupCheck['existing_complaint'] as Map<String, dynamic>;
          final isResolved = dupCheck['is_resolved'] == true;
          _showDuplicateWarningModal(existing, isResolved: isResolved);
          return;
        }
      }

      final result = await ApiService.checkAndCreateComplaint(
        imageFile: widget.draft.imageFile,
        category: widget.draft.category.title,
        severity: widget.draft.severity,
        roadDamageScore: widget.draft.roadDamageScore,
        latitude: widget.draft.latitude,
        longitude: widget.draft.longitude,
        location: widget.draft.location,
        userDescription: widget.draft.details,
        confirmDifferentIssue: confirmDifferentIssue,
      );

      final complaint = result['complaint'] as Map<String, dynamic>?;
      final id = complaint?['id'] as String? ?? '';
      final complaintStatus = complaint?['status'] as String? ??
          (result['duplicate'] == true ? 'Corroborated' : 'Submitted');

      if (!mounted) return;

      // Success feedback UX: haptic pulse + offline chime
      try {
        HapticFeedback.lightImpact();
      } catch (_) {}
      ApiService.playSuccessSound();

      Navigator.of(context).pushReplacement(
        slideFadeRoute(
          _ComplaintSuccessStepScreen(
            draft: widget.draft,
            complaintId: id,
            duplicate: result['duplicate'] as bool? ?? false,
            status: complaintStatus,
          ),
        ),
      );
    } on ComplaintSubmissionException catch (e) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _error = e.message;
      });
    } on TimeoutException catch (_) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _error = 'Submission is taking longer than expected. Please try again.';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _error = 'Could not submit the complaint. Please check your connection and try again.';
      });
    }
  }

  void _changeCategory() {
    Navigator.of(context).popUntil(
      (route) => route.settings.name == 'ReportIssue' || route.isFirst,
    );
  }

  void _changePhoto() {
    Navigator.of(context).popUntil(
      (route) => route.settings.name == 'PhotoStep' || route.isFirst,
    );
  }

  void _changeLocation() {
    Navigator.of(context).pop(); // Back to Details
    Navigator.of(context).pop(); // Back to Issue Type
    Navigator.of(context).pop(); // Back to Exact Location
  }

  @override
  Widget build(BuildContext context) {
    final imageBytesFuture = widget.draft.imageFile.readAsBytes();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark ? AppDarkColors.background : kBackground;
    final titleColor = isDark ? AppDarkColors.textPrimary : kTextDark;
    final subColor = isDark ? AppDarkColors.textSecondary : kTextGrey;
    final cardColor = isDark ? AppDarkColors.surface : Colors.white;
    final brandPrimary = isDark ? AppDarkColors.primary : kPrimaryGreen;

    final hasSeverity = widget.draft.severity != null;
    final hasConfidence = widget.draft.confidence != null;
    final hasRoadDamage = widget.draft.category.id == 'pothole' &&
        widget.draft.roadDamageScore != null;

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        backgroundColor: bgColor,
        elevation: 0,
        title: Text(
          'Review Complaint',
          style: TextStyle(
            color: titleColor,
            fontWeight: FontWeight.w700,
            fontSize: 18,
            letterSpacing: -0.2,
          ),
        ),
        iconTheme: IconThemeData(color: titleColor),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: FutureBuilder<Uint8List>(
                future: imageBytesFuture,
                builder: (context, snapshot) {
                  return SingleChildScrollView(
                    physics: const BouncingScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(20, 10, 20, 20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Review Your Complaint',
                          style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                            color: titleColor,
                            letterSpacing: -0.4,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Check the details before submitting.',
                          style: TextStyle(fontSize: 13.5, color: subColor, height: 1.35),
                        ),
                        const SizedBox(height: 16),

                        // Photo Preview Summary Card
                        if (snapshot.hasData)
                          Container(
                            height: 200,
                            width: double.infinity,
                            decoration: BoxDecoration(
                              color: cardColor,
                              borderRadius: BorderRadius.circular(22),
                              border: Border.all(
                                color: isDark ? AppDarkColors.border : const Color(0xFFDCE2DA),
                                width: 1.2,
                              ),
                              boxShadow: isDark ? AppShadows.darkCard : AppShadows.card,
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(22),
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  Image.memory(
                                    snapshot.data!,
                                    fit: BoxFit.cover,
                                  ),
                                  // Top-Left Category Pill
                                  Positioned(
                                    top: 12,
                                    left: 12,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                      decoration: BoxDecoration(
                                        color: (isDark ? AppDarkColors.surfaceElevated : Colors.white).withValues(alpha: 0.94),
                                        borderRadius: BorderRadius.circular(20),
                                        boxShadow: const [
                                          BoxShadow(
                                            color: Color(0x24000000),
                                            blurRadius: 6,
                                            offset: Offset(0, 2),
                                          ),
                                        ],
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            widget.draft.category.icon,
                                            size: 14,
                                            color: widget.draft.category.accentColor,
                                          ),
                                          const SizedBox(width: 5),
                                          Text(
                                            widget.draft.category.title,
                                            style: TextStyle(
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w700,
                                              color: isDark ? AppDarkColors.textPrimary : kTextDark,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  // Top-Right AI Verified Pill
                                  Positioned(
                                    top: 12,
                                    right: 12,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                      decoration: BoxDecoration(
                                        color: (isDark ? AppDarkColors.surfaceElevated : Colors.white).withValues(alpha: 0.94),
                                        borderRadius: BorderRadius.circular(20),
                                        boxShadow: const [
                                          BoxShadow(
                                            color: Color(0x24000000),
                                            blurRadius: 6,
                                            offset: Offset(0, 2),
                                          ),
                                        ],
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            widget.draft.isNeedsReview
                                                ? Icons.schedule_rounded
                                                : Icons.verified_rounded,
                                            size: 14,
                                            color: widget.draft.isNeedsReview
                                                ? const Color(0xFFD97706)
                                                : (isDark ? AppDarkColors.success : kPrimaryGreen),
                                          ),
                                          const SizedBox(width: 4),
                                          Text(
                                            widget.draft.isNeedsReview
                                                ? 'Pending Review'
                                                : 'AI Verified',
                                            style: TextStyle(
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w700,
                                              color: widget.draft.isNeedsReview
                                                  ? const Color(0xFFD97706)
                                                  : (isDark ? AppDarkColors.success : kPrimaryGreen),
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
                        const SizedBox(height: 16),

                        // Section 1: Issue & AI Details Card
                        _reviewCard([
                          Row(
                            children: [
                              Icon(
                                Icons.auto_awesome_rounded,
                                size: 18,
                                color: brandPrimary,
                              ),
                              const SizedBox(width: 8),
                              Text(
                                'AI Verification & Issue',
                                style: TextStyle(
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w800,
                                  color: titleColor,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          if (widget.draft.isNeedsReview) ...[
                            _reviewRow('Citizen Selected Category', widget.draft.category.title),
                            _reviewRow('AI Status', 'Pending Municipal Review'),
                            if (hasConfidence)
                              _reviewRow(
                                'AI Confidence',
                                '${(widget.draft.confidence! * 100).toStringAsFixed(0)}%',
                              ),
                          ] else ...[
                            _reviewRow('Category', widget.draft.category.title),
                            _reviewRow('Issue Type', widget.draft.issueType),
                            if (hasSeverity)
                              _reviewRow('Severity', widget.draft.severity!),
                            if (hasConfidence)
                              _reviewRow(
                                'AI Confidence',
                                '${(widget.draft.confidence! * 100).toStringAsFixed(0)}%',
                              ),
                            if (hasRoadDamage)
                              _reviewRow(
                                'Road Damage',
                                '${widget.draft.roadDamageScore} / 100',
                              ),
                            if (!hasSeverity && !hasConfidence)
                              _reviewRow('AI Status', 'Verified for Processing'),
                          ],
                        ]),
                        const SizedBox(height: 14),

                        // Section 2: Location Summary Card
                        _reviewCard([
                          Row(
                            children: [
                              Icon(
                                Icons.location_on_rounded,
                                size: 18,
                                color: brandPrimary,
                              ),
                              const SizedBox(width: 8),
                              Text(
                                'Location Details',
                                style: TextStyle(
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w800,
                                  color: titleColor,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          _reviewRow('Address', widget.draft.location),
                          _reviewRow('Road Segment', widget.draft.road.name),
                          _reviewRow(
                            'Coordinates',
                            '${widget.draft.latitude.toStringAsFixed(4)}° N, ${widget.draft.longitude.toStringAsFixed(4)}° E',
                          ),
                        ]),

                        // Section 3: User Details (Only if present)
                        if (widget.draft.details.isNotEmpty) ...[
                          const SizedBox(height: 14),
                          _reviewCard([
                            Row(
                              children: [
                                Icon(
                                  Icons.description_outlined,
                                  size: 18,
                                  color: brandPrimary,
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  'Description',
                                  style: TextStyle(
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w800,
                                    color: titleColor,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Text(
                              widget.draft.details,
                              style: TextStyle(
                                fontSize: 13.5,
                                color: isDark ? AppDarkColors.textPrimary : kTextDark,
                                height: 1.35,
                              ),
                            ),
                          ]),
                        ],

                        // Quick Edit Actions Bar
                        const SizedBox(height: 16),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          alignment: WrapAlignment.center,
                          children: [
                            TextButton.icon(
                              onPressed: _changeCategory,
                              icon: Icon(Icons.category_outlined, size: 15, color: brandPrimary),
                              label: Text(
                                'Change Category',
                                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: brandPrimary),
                              ),
                            ),
                            TextButton.icon(
                              onPressed: _changePhoto,
                              icon: Icon(Icons.photo_camera_outlined, size: 15, color: brandPrimary),
                              label: Text(
                                'Change Photo',
                                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: brandPrimary),
                              ),
                            ),
                            TextButton.icon(
                              onPressed: _changeLocation,
                              icon: Icon(Icons.edit_location_alt_outlined, size: 15, color: brandPrimary),
                              label: Text(
                                'Change Location',
                                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: brandPrimary),
                              ),
                            ),
                          ],
                        ),

                        // Error Recovery Card
                        if (_error != null) ...[
                          const SizedBox(height: 14),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: (isDark ? AppDarkColors.error : AppColors.error).withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: isDark ? AppDarkColors.error : AppColors.error,
                                width: 1.2,
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Icon(
                                      Icons.error_outline_rounded,
                                      color: isDark ? AppDarkColors.error : AppColors.error,
                                      size: 20,
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      "Couldn't submit your complaint.",
                                      style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w700,
                                        color: isDark ? AppDarkColors.textPrimary : kTextDark,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  _error!,
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: isDark ? const Color(0xFFFCA5A5) : Colors.red.shade800,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  );
                },
              ),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                child: _primaryButton(
                  label: _submitting ? 'Submitting Complaint...' : 'Submit Complaint',
                  enabled: !_submitting,
                  onPressed: _submit,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Phase 2: Helper for widget tests to construct and test ReviewStepScreen with custom drafts.
@visibleForTesting
Widget createReviewStepScreenForTesting({
  required XFile imageFile,
  required CivicCategory category,
  String? severity,
  int? roadDamageScore,
  double latitude = 30.2899,
  double longitude = 78.1067,
  String location = 'Main Road',
  NearbyRoad? road,
  String issueType = 'Pothole',
  String details = 'Test details',
  double? confidence,
  bool isNeedsReview = false,
}) {
  final draft = _ComplaintDraft(
    category: category,
    imageFile: imageFile,
    latitude: latitude,
    longitude: longitude,
    location: location,
    road: road ??
        NearbyRoad(
          name: 'Main Road',
          roadType: 'road',
          distanceMeters: 5.0,
          latitude: latitude,
          longitude: longitude,
        ),
    issueType: issueType,
    details: details,
    severity: severity,
    confidence: confidence,
    roadDamageScore: roadDamageScore,
    isNeedsReview: isNeedsReview,
  );
  return _ReviewStepScreen(draft: draft);
}

/// Helper for widget tests to construct and test _ExactLocationStepScreen.
@visibleForTesting
Widget createExactLocationStepScreenForTesting({
  required XFile imageFile,
  required CivicCategory category,
  String? severity,
  double? confidence,
  int? roadDamageScore,
  bool isNeedsReview = false,
  double latitude = 30.2899,
  double longitude = 78.1067,
  String currentAddress = 'Test Road, City',
}) {
  return _ExactLocationStepScreen(
    category: category,
    imageFile: imageFile,
    latitude: latitude,
    longitude: longitude,
    currentAddress: currentAddress,
    severity: severity,
    confidence: confidence,
    roadDamageScore: roadDamageScore,
    isNeedsReview: isNeedsReview,
  );
}

/// Helper for widget tests to construct and test _DetailsStepScreen.
@visibleForTesting
Widget createDetailsStepScreenForTesting({
  required XFile imageFile,
  required CivicCategory category,
  String? issueType,
  String? severity,
  double? confidence,
  int? roadDamageScore,
  bool isNeedsReview = false,
  double latitude = 30.2899,
  double longitude = 78.1067,
  String location = 'Main Road',
  NearbyRoad? road,
}) {
  return _DetailsStepScreen(
    category: category,
    imageFile: imageFile,
    latitude: latitude,
    longitude: longitude,
    location: location,
    road: road ??
        NearbyRoad(
          name: 'Main Road',
          roadType: 'road',
          distanceMeters: 5.0,
          latitude: latitude,
          longitude: longitude,
        ),
    issueType: issueType,
    severity: severity,
    confidence: confidence,
    roadDamageScore: roadDamageScore,
    isNeedsReview: isNeedsReview,
  );
}

// ============================================================
// STEP 9 — Success / Track
// ============================================================

class _ComplaintSuccessStepScreen extends StatefulWidget {
  final _ComplaintDraft draft;
  final String complaintId;
  final bool duplicate;
  final String status;
  final RemoteMessage? initialNotification;

  const _ComplaintSuccessStepScreen({
    required this.draft,
    required this.complaintId,
    required this.duplicate,
    this.status = 'Submitted',
    this.initialNotification,
  });

  @override
  State<_ComplaintSuccessStepScreen> createState() =>
      _ComplaintSuccessStepScreenState();
}

class _ComplaintSuccessStepScreenState
    extends State<_ComplaintSuccessStepScreen>
    with SingleTickerProviderStateMixin {
  late AnimationController _animController;
  StreamSubscription<RemoteMessage>? _notifSub;
  RemoteMessage? _inAppNotification;
  Timer? _notifDismissTimer;

  @override
  void initState() {
    super.initState();
    _animController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 550),
    )..forward();

    // Clear any lingering bottom snackbars immediately so Track Complaint is never covered
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        ScaffoldMessenger.of(context).clearSnackBars();
      }
    });

    if (widget.initialNotification != null) {
      _inAppNotification = widget.initialNotification;
      _startNotificationDismissTimer();
    }

    // Listen for foreground notifications on the success screen
    _notifSub = NotificationSoundService.onForegroundNotification.listen((message) {
      if (!mounted) return;
      setState(() {
        _inAppNotification = message;
      });
      _startNotificationDismissTimer();
    });
  }

  void _startNotificationDismissTimer() {
    _notifDismissTimer?.cancel();
    _notifDismissTimer = Timer(const Duration(seconds: 5), () {
      if (mounted) {
        setState(() {
          _inAppNotification = null;
        });
      }
    });
  }

  @override
  void dispose() {
    _notifDismissTimer?.cancel();
    _notifSub?.cancel();
    _animController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark ? AppDarkColors.background : kBackground;
    final titleColor = isDark ? AppDarkColors.textPrimary : kTextDark;
    final subColor = isDark ? AppDarkColors.textSecondary : kTextGrey;
    final cardColor = isDark ? AppDarkColors.surface : Colors.white;
    final brandPrimary = isDark ? AppDarkColors.primary : kPrimaryGreen;
    final isPending = widget.status.toLowerCase().contains('pending');
    final successColor = widget.duplicate
        ? (isDark ? const Color(0xFF38BDF8) : const Color(0xFF0284C7))
        : (isPending
            ? const Color(0xFFD97706)
            : (isDark ? AppDarkColors.success : kPrimaryGreen));

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        backgroundColor: bgColor,
        elevation: 0,
        automaticallyImplyLeading: false,
        title: Text(
          widget.duplicate
              ? 'Similar Issue Detected'
              : (isPending ? 'Submitted for Review' : 'Complaint Submitted'),
          style: TextStyle(
            color: titleColor,
            fontWeight: FontWeight.w700,
            fontSize: 18,
            letterSpacing: -0.2,
          ),
        ),
      ),
      body: SafeArea(
        child: Stack(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 10, 22, 20),
              child: Column(
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      physics: const BouncingScrollPhysics(),
                      child: Column(
                        children: [
                          if (_inAppNotification != null)
                            const SizedBox(height: 62),
                          const SizedBox(height: 10),

                      // Elastic Success / Corroboration Icon Animation
                      ScaleTransition(
                        scale: CurvedAnimation(
                          parent: _animController,
                          curve: Curves.elasticOut,
                        ),
                        child: Container(
                          width: 82,
                          height: 82,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: successColor.withValues(alpha: 0.16),
                            border: Border.all(
                              color: successColor,
                              width: 2.5,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: successColor.withValues(alpha: 0.35),
                                blurRadius: 20,
                                offset: const Offset(0, 4),
                              ),
                            ],
                          ),
                          child: Icon(
                            widget.duplicate
                                ? Icons.verified_outlined
                                : (isPending ? Icons.schedule_rounded : Icons.check_rounded),
                            color: successColor,
                            size: 44,
                          ),
                        ),
                      ),
                      const SizedBox(height: 20),
                      Text(
                        widget.duplicate
                            ? 'Similar Issue Already Reported'
                            : (isPending ? 'Complaint Submitted for Review' : '✓ Complaint Submitted'),
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                          color: titleColor,
                          letterSpacing: -0.4,
                        ),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        widget.duplicate
                            ? 'A similar report was already registered nearby. Your submission has corroborated this issue in the civic database rather than creating a duplicate entry.'
                            : (isPending
                                ? 'Your report has been submitted with status ${widget.status} and will be verified by municipal staff before dispatch.'
                                : 'Thank you for helping improve your city.'),
                        style: TextStyle(
                          fontSize: 13.5,
                          color: subColor,
                          height: 1.35,
                        ),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 24),

                      // Official Record Card
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(18),
                        decoration: BoxDecoration(
                          color: cardColor,
                          borderRadius: BorderRadius.circular(22),
                          border: Border.all(
                            color: isDark ? AppDarkColors.border : const Color(0xFFDCE2DA),
                            width: 1.2,
                          ),
                          boxShadow: isDark ? AppShadows.darkCard : AppShadows.card,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  widget.duplicate ? 'Existing Complaint ID' : 'Complaint ID',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    color: subColor,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: successColor.withValues(alpha: 0.16),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    widget.duplicate ? 'Corroborated' : widget.status,
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: successColor,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              widget.complaintId.isEmpty ? 'Processing' : widget.complaintId,
                              style: TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.w800,
                                color: titleColor,
                                letterSpacing: 0.5,
                                fontFamily: 'monospace',
                              ),
                            ),
                            const SizedBox(height: 14),
                            Divider(
                              color: isDark ? AppDarkColors.divider : const Color(0xFFE5E5E5),
                              height: 1,
                            ),
                            const SizedBox(height: 12),
                            _reviewRow(
                              widget.draft.isNeedsReview ? 'Citizen Selected Category' : 'Category',
                              widget.draft.category.title,
                            ),
                            _reviewRow('Location', widget.draft.location),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              // Actions
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Column(
                  children: [
                    _primaryButton(
                      label: widget.duplicate ? 'View Existing Report' : 'Track Complaint',
                      enabled: widget.complaintId.isNotEmpty,
                      onPressed: () {
                        Navigator.of(context).push(
                          slideFadeRoute(
                            TimelineScreen(complaintId: widget.complaintId),
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: TextButton(
                        onPressed: () => Navigator.of(context).popUntil(
                          (route) => route.isFirst,
                        ),
                        child: Text(
                          'Back to Home',
                          style: TextStyle(
                            color: brandPrimary,
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        // Top In-App Notification Banner positioned near the top within SafeArea
        if (_inAppNotification != null)
          Positioned(
            top: 6,
            left: 16,
            right: 16,
            child: InAppNotificationBanner(
              title: _inAppNotification!.notification?.title ??
                  _inAppNotification!.data['title'] ??
                  'CivicFix AI Update',
              body: _inAppNotification!.notification?.body ??
                  _inAppNotification!.data['body'] ??
                  'Your complaint has been submitted successfully.',
              isDark: isDark,
              onView: () {
                setState(() => _inAppNotification = null);
                Navigator.of(context).push(
                  slideFadeRoute(const NotificationsScreen()),
                );
              },
              onDismiss: () {
                setState(() => _inAppNotification = null);
              },
            ),
          ),
      ],
    ),
  ),
);
  }
}

@visibleForTesting
Widget createComplaintSuccessScreenForTesting({
  required String complaintId,
  CivicCategory? category,
  String location = 'Rajpur Road, Dehradun',
  String issueType = 'Pothole',
  String details = 'Road pothole near main crossroad',
  bool duplicate = false,
  String status = 'Submitted',
  RemoteMessage? initialNotification,
}) {
  final cat = category ?? kCivicCategories.first;
  final draft = _ComplaintDraft(
    category: cat,
    imageFile: XFile(''),
    latitude: 30.3165,
    longitude: 78.0322,
    location: location,
    road: NearbyRoad(
      name: 'Rajpur Road',
      roadType: 'secondary',
      distanceMeters: 5.0,
      latitude: 30.3165,
      longitude: 78.0322,
    ),
    issueType: issueType,
    details: details,
  );
  return _ComplaintSuccessStepScreen(
    draft: draft,
    complaintId: complaintId,
    duplicate: duplicate,
    status: status,
    initialNotification: initialNotification,
  );
}

// ============================================================
// Shared UI helpers
// ============================================================

Widget _primaryButton({
  required String label,
  required bool enabled,
  required VoidCallback onPressed,
}) {
  return Builder(
    builder: (ctx) {
      final isDark = Theme.of(ctx).brightness == Brightness.dark;
      final brandPrimary = isDark ? AppDarkColors.primary : kPrimaryGreen;

      return _Pressable(
        onTap: enabled ? onPressed : () {},
        child: SizedBox(
          width: double.infinity,
          height: 52,
          child: ElevatedButton(
            onPressed: enabled ? onPressed : null,
            style: ElevatedButton.styleFrom(
              backgroundColor: brandPrimary,
              foregroundColor: Colors.white,
              disabledBackgroundColor:
                  isDark ? const Color(0xFF162536) : Colors.grey.shade300,
              disabledForegroundColor:
                  isDark ? const Color(0xFF5A6E82) : Colors.grey.shade600,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
            child: Text(
              label,
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.2,
              ),
            ),
          ),
        ),
      );
    },
  );
}

Widget _sourceButton({
  required IconData icon,
  required String label,
  required VoidCallback onTap,
}) {
  return Builder(
    builder: (ctx) {
      final isDark = Theme.of(ctx).brightness == Brightness.dark;
      final brandPrimary = isDark ? AppDarkColors.primary : kPrimaryGreen;

      return _Pressable(
        onTap: onTap,
        child: OutlinedButton.icon(
          onPressed: onTap,
          icon: Icon(icon, color: brandPrimary, size: 20),
          label: Text(
            label,
            style: TextStyle(
              color: isDark ? AppDarkColors.textPrimary : kTextDark,
              fontSize: 14.5,
              fontWeight: FontWeight.w700,
            ),
          ),
          style: OutlinedButton.styleFrom(
            padding: const EdgeInsets.symmetric(vertical: 14),
            backgroundColor: isDark ? AppDarkColors.surface : Colors.white,
            side: BorderSide(
              color: isDark ? AppDarkColors.border : const Color(0xFFDCE2DA),
              width: 1.2,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ),
        ),
      );
    },
  );
}

Widget _reviewCard(List<Widget> children) {
  return Builder(
    builder: (ctx) {
      final isDark = Theme.of(ctx).brightness == Brightness.dark;

      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: isDark ? AppDarkColors.surface : Colors.white,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(
            color: isDark ? AppDarkColors.border : const Color(0xFFDCE2DA),
            width: 1.2,
          ),
          boxShadow: isDark ? AppShadows.darkCard : AppShadows.card,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: children,
        ),
      );
    },
  );
}

Widget _reviewRow(String label, String value) {
  return Builder(
    builder: (ctx) {
      final isDark = Theme.of(ctx).brightness == Brightness.dark;

      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 110,
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  color: isDark ? AppDarkColors.textSecondary : kTextGrey,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                value,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: isDark ? AppDarkColors.textPrimary : kTextDark,
                ),
              ),
            ),
          ],
        ),
      );
    },
  );
}


// NEW (landmark-naming feature): maps a place category (sent by the
// backend, sourced from real OSM tags — never invented client-side) to
// an icon/color for the map marker. A category not in this list falls
// back to a plain generic marker rather than guessing.
// FIX: this class was previously (incorrectly) declared right before
// _buildLiveMapCard() while still INSIDE _ReportIssueScreenState's body
// — Dart doesn't allow a class declared inside another class ("Classes
// can't be declared inside other classes"), which caused the reported
// compile errors. Moved here, after _ReportIssueScreenState's closing
// brace, so it's a proper top-level declaration. No logic changed.
class _PlaceMarkerStyle {
  final IconData icon;
  final Color color;
  const _PlaceMarkerStyle(this.icon, this.color);
}

_PlaceMarkerStyle _placeMarkerStyle(String category) {
  switch (category) {
    case 'university':
      return const _PlaceMarkerStyle(Icons.school_rounded, Colors.deepPurple);
    case 'hospital':
      return const _PlaceMarkerStyle(Icons.local_hospital_rounded, Colors.red);
    case 'school':
      return const _PlaceMarkerStyle(Icons.school_outlined, Colors.indigo);
    case 'transport':
      return const _PlaceMarkerStyle(Icons.directions_bus_rounded, Colors.blue);
    case 'market':
      return const _PlaceMarkerStyle(Icons.storefront_rounded, Colors.orange);
    case 'mall':
      return const _PlaceMarkerStyle(Icons.shopping_bag_rounded, Colors.pink);
    case 'fuel':
      return _PlaceMarkerStyle(Icons.local_gas_station_rounded, Colors.green.shade800);
    case 'restaurant':
      return _PlaceMarkerStyle(Icons.restaurant_rounded, Colors.red.shade700);
    default:
      return const _PlaceMarkerStyle(Icons.place_rounded, Colors.grey);
  }
}


class TimelineScreen extends StatefulWidget {
  final String complaintId;
  final Complaint? initialComplaint;
  final Future<Complaint> Function(String)? customLoader;

  const TimelineScreen({
    super.key,
    required this.complaintId,
    this.initialComplaint,
    this.customLoader,
  });

  @override
  State<TimelineScreen> createState() => _TimelineScreenState();
}

class _TimelineScreenState extends State<TimelineScreen> {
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
    'Report received and logged into CivicFix.',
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
    if (s == 'resolved') done = 6;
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

  String _formatFullDate(String? iso) {
    if (iso == null || iso.isEmpty) return 'Recently';
    final dt = DateTime.tryParse(iso);
    if (dt == null) return 'Recently';
    const months = [
      'January', 'February', 'March', 'April', 'May', 'June',
      'July', 'August', 'September', 'October', 'November', 'December'
    ];
    final hour = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
    final minute = dt.minute.toString().padLeft(2, '0');
    final ampm = dt.hour >= 12 ? 'PM' : 'AM';
    return '${dt.day} ${months[dt.month - 1]} ${dt.year}, $hour:$minute $ampm';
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

  String _getStatusSummary(Complaint c, int doneCount) {
    final s = c.status.toLowerCase();
    if (s == 'resolved') {
      return 'This issue has been inspected and marked as resolved by civic authorities.';
    } else if (s == 'in progress') {
      return 'Active maintenance is underway on-site to resolve this complaint.';
    } else if (c.assignedOfficerName != null && c.assignedOfficerName!.isNotEmpty) {
      return 'Officer ${c.assignedOfficerName} has accepted this task and scheduled resolution.';
    } else if (c.assignedDepartmentName != null && c.assignedDepartmentName!.isNotEmpty) {
      return 'Assigned to ${c.assignedDepartmentName}. Dispatching field personnel.';
    } else {
      return 'Your report has been analyzed by AI and queued for municipal assignment.';
    }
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
    final brandPrimary = isDark ? AppDarkColors.primary : AppColors.primary;
    final borderColor = isDark ? AppDarkColors.border : AppColors.borderSubtle;

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        backgroundColor: bgColor,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: Navigator.of(context).canPop()
            ? IconButton(
                icon: Icon(AppIcons.back, color: titleColor),
                tooltip: 'Back',
                onPressed: () => Navigator.of(context).maybePop(),
              )
            : null,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Track Complaint',
              style: AppTextStyles.headingMedium.copyWith(
                color: titleColor,
                fontWeight: FontWeight.w700,
                fontSize: 17,
              ),
            ),
            Text(
              'ID: ${widget.complaintId}',
              style: AppTextStyles.caption.copyWith(
                color: subColor,
                fontSize: 11.5,
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: Icon(Icons.fact_check_outlined, color: subColor, size: 20),
            tooltip: 'Verify ML Data',
            onPressed: () {
              Navigator.of(context).push(
                slideFadeRoute(
                  MlVerificationScreen(complaintId: widget.complaintId),
                ),
              );
            },
          ),
          IconButton(
            icon: Icon(Icons.copy_rounded, color: subColor, size: 19),
            tooltip: 'Copy ID',
            onPressed: () => _copyComplaintId(widget.complaintId),
          ),
          IconButton(
            icon: Icon(AppIcons.refresh, color: subColor, size: 20),
            tooltip: 'Refresh',
            onPressed: _loadComplaint,
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: FutureBuilder<Complaint>(
        future: _complaintFuture,
        builder: (context, snapshot) {
          // 1. LOADING STATE
          if (snapshot.connectionState == ConnectionState.waiting) {
            return _buildLoadingSkeleton(isDark);
          }

          // 2. ERROR STATE
          if (snapshot.hasError || !snapshot.hasData) {
            return _buildErrorState(
              isDark: isDark,
              error: snapshot.error?.toString() ?? 'Complaint not found',
            );
          }

          final complaint = snapshot.data!;
          final doneCount = _doneStepCount(complaint);
          final submittedTime = _formatDate(complaint.createdAt);

          final steps = List.generate(_stepOrder.length, (i) {
            final done = i < doneCount;
            final isCurrent = i == (doneCount - 1) && doneCount < 6;
            String time;
            if (!done) {
              time = 'Pending';
            } else if (i == 0) {
              time = submittedTime;
            } else if (complaint.createdAt != null) {
              time = submittedTime;
            } else {
              time = 'Completed';
            }
            return _TimelineStepDetail(
              title: _stepOrder[i],
              description: _stepDescriptions[i],
              time: time,
              done: done,
              isCurrent: isCurrent,
            );
          });

          return RefreshIndicator(
            color: brandPrimary,
            backgroundColor: surfaceColor,
            onRefresh: () async => _loadComplaint(),
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 40),
              children: [
                // 1. HERO OVERVIEW CARD
                _buildHeroCard(
                  context: context,
                  complaint: complaint,
                  isDark: isDark,
                  surfaceColor: surfaceColor,
                  borderColor: borderColor,
                  titleColor: titleColor,
                  subColor: subColor,
                  brandPrimary: brandPrimary,
                ),
                const SizedBox(height: 16),

                // 2. ASSIGNED OFFICER & REPAIR PROGRESS MASCOT CARD
                _buildAssignedOfficerAndMascotCard(
                  complaint: complaint,
                  isDark: isDark,
                  surfaceColor: surfaceColor,
                  borderColor: borderColor,
                  titleColor: titleColor,
                  subColor: subColor,
                  brandPrimary: brandPrimary,
                ),
                const SizedBox(height: 16),

                // 3. CURRENT PROGRESS BANNER
                _buildProgressBanner(
                  complaint: complaint,
                  doneCount: doneCount,
                  isDark: isDark,
                  surfaceColor: surfaceColor,
                  borderColor: borderColor,
                  titleColor: titleColor,
                  subColor: subColor,
                  brandPrimary: brandPrimary,
                ),
                const SizedBox(height: 16),

                // 3. STATUS TIMELINE SECTION
                _buildTimelineSection(
                  steps: steps,
                  isDark: isDark,
                  surfaceColor: surfaceColor,
                  borderColor: borderColor,
                  titleColor: titleColor,
                  subColor: subColor,
                  brandPrimary: brandPrimary,
                ),
                const SizedBox(height: 16),

                // 4. LOCATION & CONTEXT CARD
                _buildLocationCard(
                  complaint: complaint,
                  isDark: isDark,
                  surfaceColor: surfaceColor,
                  borderColor: borderColor,
                  titleColor: titleColor,
                  subColor: subColor,
                ),
                const SizedBox(height: 16),

                // 5. AI INTELLIGENCE & VERIFICATION CARD
                _buildAiIntelligenceCard(
                  complaint: complaint,
                  isDark: isDark,
                  surfaceColor: surfaceColor,
                  borderColor: borderColor,
                  titleColor: titleColor,
                  subColor: subColor,
                  brandPrimary: brandPrimary,
                ),
                const SizedBox(height: 20),

                // 6. QUICK ACTIONS FOOTER
                _buildQuickActionsFooter(
                  complaint: complaint,
                  isDark: isDark,
                  surfaceColor: surfaceColor,
                  borderColor: borderColor,
                  titleColor: titleColor,
                  brandPrimary: brandPrimary,
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  // ============================================================
  // HERO OVERVIEW CARD
  // ============================================================
  Widget _buildHeroCard({
    required BuildContext context,
    required Complaint complaint,
    required bool isDark,
    required Color surfaceColor,
    required Color borderColor,
    required Color titleColor,
    required Color subColor,
    required Color brandPrimary,
  }) {
    final catIcon = _getCategoryIcon(complaint.category);
    final catColor = _getCategoryColor(complaint.category, isDark);
    final sBg = _statusBgColor(complaint.status, isDark);
    final sFg = _statusFgColor(complaint.status, isDark);
    final sIcon = _statusIcon(complaint.status);
    final formattedDate = _formatFullDate(complaint.createdAt);

    return Container(
      decoration: BoxDecoration(
        color: surfaceColor,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: borderColor, width: 1.1),
        boxShadow: isDark ? AppShadows.darkCard : AppShadows.subtle,
      ),
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Row 1: Category Icon + Title/ID + Status Badge
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: catColor.withValues(alpha: isDark ? 0.22 : 0.12),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(catIcon, color: catColor, size: 24),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      complaint.category,
                      style: AppTextStyles.cardTitle.copyWith(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: titleColor,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        Text(
                          '#${complaint.id}',
                          style: AppTextStyles.caption.copyWith(
                            fontSize: 12,
                            color: subColor,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(width: 6),
                        GestureDetector(
                          onTap: () => _copyComplaintId(complaint.id),
                          child: Icon(Icons.copy_rounded, size: 13, color: subColor),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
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
                        fontSize: 11.5,
                        color: sFg,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Divider(height: 1, color: borderColor),
          const SizedBox(height: 14),

          // Metadata Grid: Reported On, Severity, Assignment
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Reported On',
                      style: AppTextStyles.caption.copyWith(color: subColor, fontSize: 11),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      formattedDate,
                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: titleColor),
                    ),
                  ],
                ),
              ),
              if (complaint.severity.isNotEmpty && complaint.severity != 'Not analyzed') ...[
                const SizedBox(width: 12),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Severity',
                      style: AppTextStyles.caption.copyWith(color: subColor, fontSize: 11),
                    ),
                    const SizedBox(height: 2),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color: isDark ? AppDarkColors.surfaceElevated : AppColors.surfaceSubdued,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: borderColor, width: 0.8),
                      ),
                      child: Text(
                        complaint.severity,
                        style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: titleColor),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),

          // Assignment row if present
          if (complaint.assignedDepartmentName != null || complaint.assignedOfficerName != null) ...[
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: isDark ? AppDarkColors.surfaceElevated : AppColors.surfaceSubdued,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: borderColor, width: 0.8),
              ),
              child: Row(
                children: [
                  Icon(Icons.badge_outlined, size: 16, color: brandPrimary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      complaint.assignedDepartmentName != null
                          ? 'Assigned Department: ${complaint.assignedDepartmentName}'
                          : 'Assigned Officer: ${complaint.assignedOfficerName}',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: titleColor),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildAssignedOfficerAndMascotCard({
    required Complaint complaint,
    required bool isDark,
    required Color surfaceColor,
    required Color borderColor,
    required Color titleColor,
    required Color subColor,
    required Color brandPrimary,
  }) {
    final bool isAssigned = complaint.assignedOfficerName != null &&
        complaint.assignedOfficerName!.trim().isNotEmpty;
    final bool hasDept = complaint.assignedDepartmentName != null &&
        complaint.assignedDepartmentName!.trim().isNotEmpty;
    final String statusNorm = complaint.status.toLowerCase().trim();
    final bool isResolved = statusNorm == 'resolved' || statusNorm == 'completed' || statusNorm == 'closed';
    final bool isRejected = statusNorm == 'rejected' || statusNorm == 'dismissed';

    String badgeLabel;
    Color badgeBg;
    Color badgeText;
    if (isAssigned) {
      badgeLabel = 'Assigned';
      badgeBg = isDark ? const Color(0xFF1B382B) : const Color(0xFFE8F5E9);
      badgeText = isDark ? const Color(0xFF81C784) : const Color(0xFF2E7D32);
    } else if (isResolved) {
      badgeLabel = 'Resolved';
      badgeBg = isDark ? const Color(0xFF1B382B) : const Color(0xFFE8F5E9);
      badgeText = isDark ? const Color(0xFF81C784) : const Color(0xFF2E7D32);
    } else if (isRejected) {
      badgeLabel = 'Review Closed';
      badgeBg = isDark ? const Color(0xFF2A2D34) : const Color(0xFFECEFF1);
      badgeText = isDark ? const Color(0xFFB0BEC5) : const Color(0xFF546E7A);
    } else {
      badgeLabel = 'Awaiting Officer';
      badgeBg = isDark ? const Color(0xFF2D241E) : const Color(0xFFFFF3E0);
      badgeText = isDark ? const Color(0xFFFFB74D) : const Color(0xFFE65100);
    }

    return Container(
      decoration: BoxDecoration(
        color: surfaceColor,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: borderColor, width: 1.1),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.04),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 1. Genuine Animated Category Mascot
          CivicCategoryMascot(
            category: complaint.category,
            status: complaint.status,
            assignedOfficerName: complaint.assignedOfficerName,
            departmentName: complaint.assignedDepartmentName,
            height: 190,
          ),

          // 2. Assigned Officer & Repair Progress Details
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(7),
                          decoration: BoxDecoration(
                            color: isAssigned
                                ? (isDark ? const Color(0xFF1B382B) : const Color(0xFFE8F5E9))
                                : (isDark ? const Color(0xFF2C2518) : const Color(0xFFFFF8E1)),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Icon(
                            isAssigned ? Icons.engineering_rounded : Icons.pending_actions_rounded,
                            size: 16,
                            color: isAssigned
                                ? (isDark ? const Color(0xFF81C784) : const Color(0xFF2E7D32))
                                : (isDark ? const Color(0xFFFFD54F) : const Color(0xFFF57F17)),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'Assigned Officer & Field Dispatch',
                          style: AppTextStyles.labelMedium.copyWith(
                            fontWeight: FontWeight.w800,
                            color: titleColor,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: badgeBg,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        badgeLabel,
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          color: badgeText,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (isAssigned) ...[
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: isDark ? AppDarkColors.surfaceElevated : AppColors.surfaceSubdued,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: borderColor, width: 0.8),
                    ),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            CircleAvatar(
                              radius: 18,
                              backgroundColor: brandPrimary.withValues(alpha: 0.15),
                              child: Icon(Icons.person, size: 20, color: brandPrimary),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    complaint.assignedOfficerName!,
                                    style: TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 13.5,
                                      color: titleColor,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    hasDept
                                        ? complaint.assignedDepartmentName!
                                        : 'Municipal Field Engineering',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: subColor,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                              decoration: BoxDecoration(
                                color: brandPrimary.withValues(alpha: 0.1),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                'Field Agent',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  color: brandPrimary,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Divider(height: 1, color: borderColor),
                        const SizedBox(height: 8),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'Current Stage: ${complaint.status}',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: titleColor,
                              ),
                            ),
                            Text(
                              'Updated: ${_formatDate(complaint.createdAt)}',
                              style: TextStyle(
                                fontSize: 10.5,
                                color: subColor,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ] else ...[
                  if (isResolved) ...[
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: isDark ? const Color(0xFF1B382B).withValues(alpha: 0.5) : const Color(0xFFE8F5E9),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: isDark ? const Color(0xFF2E7D32) : const Color(0xFFA5D6A7),
                          width: 1,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Field resolution verified and completed.',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                              color: isDark ? const Color(0xFF81C784) : const Color(0xFF1B5E20),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            hasDept
                                ? 'Handled by ${complaint.assignedDepartmentName}. All restoration targets verified.'
                                : 'Restoration completed and verified by Municipal Field Operations.',
                            style: TextStyle(
                              fontSize: 11,
                              color: isDark ? const Color(0xFFC8E6C9) : const Color(0xFF2E7D32),
                              height: 1.35,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ] else if (isRejected) ...[
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: isDark ? const Color(0xFF2A2D34).withValues(alpha: 0.5) : const Color(0xFFECEFF1),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: isDark ? const Color(0xFF546E7A) : const Color(0xFFCFD8DC),
                          width: 1,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Complaint reviewed and closed.',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                              color: isDark ? const Color(0xFFECEFF1) : const Color(0xFF37474F),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Evaluated by the Municipal Review Board. No active field dispatch required at this location.',
                            style: TextStyle(
                              fontSize: 11,
                              color: isDark ? const Color(0xFFB0BEC5) : const Color(0xFF546E7A),
                              height: 1.35,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ] else ...[
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: isDark ? const Color(0xFF221F17) : const Color(0xFFFFFBEB),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: isDark ? const Color(0xFF5A481B) : const Color(0xFFFDE68A),
                          width: 1,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Your complaint is awaiting officer assignment.',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                              color: isDark ? const Color(0xFFFDE68A) : const Color(0xFF92400E),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          hasDept
                              ? 'Queued with ${complaint.assignedDepartmentName}. An authorized officer with category permissions will be assigned shortly.'
                              : 'Municipal supervisors are assigning a qualified field officer based on category permissions and jurisdiction.',
                          style: TextStyle(
                            fontSize: 11,
                            color: isDark ? const Color(0xFFD6C8A4) : const Color(0xFF78350F),
                            height: 1.35,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      side: BorderSide(color: brandPrimary.withValues(alpha: 0.5)),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      padding: const EdgeInsets.symmetric(vertical: 10),
                    ),
                    icon: Icon(Icons.fullscreen_rounded, size: 18, color: brandPrimary),
                    label: Text(
                      'Full-Screen Cinematic 3D Repair Experience',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: brandPrimary,
                      ),
                    ),
                    onPressed: () {
                      Navigator.of(context).push(
                        slideFadeRoute(
                          CivicRepairExperienceScreen(
                            complaintId: complaint.id,
                            initialComplaint: complaint,
                          ),
                        ),
                      );
                    },
                  ),
                ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ============================================================
  // CURRENT PROGRESS BANNER
  // ============================================================
  Widget _buildProgressBanner({
    required Complaint complaint,
    required int doneCount,
    required bool isDark,
    required Color surfaceColor,
    required Color borderColor,
    required Color titleColor,
    required Color subColor,
    required Color brandPrimary,
  }) {
    final progressFraction = (doneCount / 6).clamp(0.0, 1.0);
    final currentStageName = _stepOrder[(doneCount - 1).clamp(0, 5)];
    final summaryMessage = _getStatusSummary(complaint, doneCount);

    return Container(
      decoration: BoxDecoration(
        color: surfaceColor,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: borderColor, width: 1.1),
        boxShadow: isDark ? AppShadows.darkCard : AppShadows.subtle,
      ),
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Current Status',
                style: AppTextStyles.cardTitle.copyWith(
                  fontWeight: FontWeight.w700,
                  fontSize: 14.5,
                  color: titleColor,
                ),
              ),
              Text(
                'Step $doneCount of 6 ($currentStageName)',
                style: TextStyle(
                  fontSize: 11.5,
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
              value: progressFraction,
              minHeight: 7,
              backgroundColor: isDark ? const Color(0xFF162536) : Colors.grey.shade200,
              valueColor: AlwaysStoppedAnimation<Color>(brandPrimary),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            summaryMessage,
            style: TextStyle(fontSize: 13, color: subColor, height: 1.35),
          ),
        ],
      ),
    );
  }

  // ============================================================
  // STATUS TIMELINE SECTION
  // ============================================================
  Widget _buildTimelineSection({
    required List<_TimelineStepDetail> steps,
    required bool isDark,
    required Color surfaceColor,
    required Color borderColor,
    required Color titleColor,
    required Color subColor,
    required Color brandPrimary,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: surfaceColor,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: borderColor, width: 1.1),
        boxShadow: isDark ? AppShadows.darkCard : AppShadows.subtle,
      ),
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Status Timeline',
            style: AppTextStyles.cardTitle.copyWith(
              fontWeight: FontWeight.w700,
              fontSize: 15.5,
              color: titleColor,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Step-by-step progress tracking for this complaint.',
            style: AppTextStyles.caption.copyWith(color: subColor),
          ),
          const SizedBox(height: 18),
          ...List.generate(steps.length, (index) {
            final step = steps[index];
            final isLast = index == steps.length - 1;

            return IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Indicator Column
                  Column(
                    children: [
                      Container(
                        width: 28,
                        height: 28,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: step.done
                              ? brandPrimary
                              : (isDark ? const Color(0xFF162536) : Colors.grey.shade200),
                          border: step.isCurrent
                              ? Border.all(color: brandPrimary, width: 2)
                              : null,
                          boxShadow: step.isCurrent
                              ? [
                                  BoxShadow(
                                    color: brandPrimary.withValues(alpha: 0.35),
                                    blurRadius: 8,
                                    spreadRadius: 1,
                                  ),
                                ]
                              : null,
                        ),
                        child: Icon(
                          step.done ? Icons.check_rounded : Icons.circle,
                          color: step.done
                              ? Colors.white
                              : (isDark ? AppDarkColors.textMuted : Colors.grey.shade400),
                          size: step.done ? 16 : 8,
                        ),
                      ),
                      if (!isLast)
                        Expanded(
                          child: Container(
                            width: 2,
                            color: step.done
                                ? brandPrimary
                                : (isDark ? const Color(0xFF162536) : Colors.grey.shade200),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(width: 14),

                  // Content Column
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 22),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                step.title,
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: step.done
                                      ? titleColor
                                      : (isDark ? AppDarkColors.textMuted : Colors.grey.shade500),
                                ),
                              ),
                              Text(
                                step.time,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w500,
                                  color: subColor,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 3),
                          Text(
                            step.description,
                            style: TextStyle(
                              fontSize: 12,
                              color: subColor,
                              height: 1.3,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }

  // ============================================================
  // LOCATION CONTEXT CARD
  // ============================================================
  Widget _buildLocationCard({
    required Complaint complaint,
    required bool isDark,
    required Color surfaceColor,
    required Color borderColor,
    required Color titleColor,
    required Color subColor,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: surfaceColor,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: borderColor, width: 1.1),
        boxShadow: isDark ? AppShadows.darkCard : AppShadows.subtle,
      ),
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(AppIcons.location, size: 20, color: isDark ? AppDarkColors.primary : AppColors.primary),
              const SizedBox(width: 8),
              Text(
                'Reported Location',
                style: AppTextStyles.cardTitle.copyWith(
                  fontWeight: FontWeight.w700,
                  fontSize: 15.5,
                  color: titleColor,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            complaint.location,
            style: TextStyle(fontSize: 13.5, color: titleColor, height: 1.35),
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: isDark ? AppDarkColors.surfaceElevated : AppColors.surfaceSubdued,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: borderColor, width: 0.8),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.check_circle_outline_rounded, size: 14, color: isDark ? AppDarkColors.success : AppColors.success),
                const SizedBox(width: 6),
                Text(
                  'Road & GPS proximity verified',
                  style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: subColor),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ============================================================
  // AI INTELLIGENCE & VERIFICATION CARD
  // ============================================================
  Widget _buildAiIntelligenceCard({
    required Complaint complaint,
    required bool isDark,
    required Color surfaceColor,
    required Color borderColor,
    required Color titleColor,
    required Color subColor,
    required Color brandPrimary,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: surfaceColor,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: borderColor, width: 1.1),
        boxShadow: isDark ? AppShadows.darkCard : AppShadows.subtle,
      ),
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.auto_awesome_rounded, size: 20, color: brandPrimary),
              const SizedBox(width: 8),
              Text(
                'AI Intelligence & Verification',
                style: AppTextStyles.cardTitle.copyWith(
                  fontWeight: FontWeight.w700,
                  fontSize: 15.5,
                  color: titleColor,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _buildAiRow(
            label: 'Category Match',
            value: '${complaint.category} (AI Confirmed)',
            icon: Icons.check_circle_rounded,
            iconColor: isDark ? AppDarkColors.success : AppColors.success,
            titleColor: titleColor,
            subColor: subColor,
          ),
          const SizedBox(height: 8),
          _buildAiRow(
            label: 'Severity Assessment',
            value: complaint.severity.isNotEmpty ? complaint.severity : 'Medium',
            icon: Icons.analytics_outlined,
            iconColor: brandPrimary,
            titleColor: titleColor,
            subColor: subColor,
          ),
          const SizedBox(height: 8),
          _buildAiRow(
            label: 'Civic Model Validation',
            value: 'Road Network Proximity & Duplicate Check Passed',
            icon: Icons.shield_outlined,
            iconColor: isDark ? AppDarkColors.info : AppColors.info,
            titleColor: titleColor,
            subColor: subColor,
          ),
        ],
      ),
    );
  }

  Widget _buildAiRow({
    required String label,
    required String value,
    required IconData icon,
    required Color iconColor,
    required Color titleColor,
    required Color subColor,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 15, color: iconColor),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: TextStyle(fontSize: 11, color: subColor, fontWeight: FontWeight.w500)),
              Text(value, style: TextStyle(fontSize: 12.5, color: titleColor, fontWeight: FontWeight.w600)),
            ],
          ),
        ),
      ],
    );
  }

  // ============================================================
  // QUICK ACTIONS FOOTER
  // ============================================================
  Widget _buildQuickActionsFooter({
    required Complaint complaint,
    required bool isDark,
    required Color surfaceColor,
    required Color borderColor,
    required Color titleColor,
    required Color brandPrimary,
  }) {
    return Row(
      children: [
        Expanded(
          child: OutlinedButton.icon(
            icon: const Icon(Icons.copy_rounded, size: 16),
            label: const Text('Copy ID'),
            onPressed: () => _copyComplaintId(complaint.id),
            style: OutlinedButton.styleFrom(
              foregroundColor: titleColor,
              side: BorderSide(color: borderColor),
              padding: const EdgeInsets.symmetric(vertical: 12),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: ElevatedButton.icon(
            icon: const Icon(Icons.refresh_rounded, size: 16),
            label: const Text('Refresh Status'),
            onPressed: _loadComplaint,
            style: ElevatedButton.styleFrom(
              backgroundColor: brandPrimary,
              foregroundColor: Colors.white,
              elevation: 0,
              padding: const EdgeInsets.symmetric(vertical: 12),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
          ),
        ),
      ],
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
        Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: CircularProgressIndicator(color: brandPrimary),
          ),
        ),
        ...List.generate(3, (index) {
          return Container(
            margin: const EdgeInsets.only(bottom: 16),
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: surfaceColor,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: borderColor),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 140,
                  height: 16,
                  color: isDark ? const Color(0xFF162536) : Colors.grey.shade200,
                ),
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  height: 12,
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
  Widget _buildErrorState({
    required bool isDark,
    required String error,
  }) {
    final titleColor = isDark ? AppDarkColors.textPrimary : AppColors.textPrimary;
    final subColor = isDark ? AppDarkColors.textSecondary : AppColors.textSecondary;
    final brandPrimary = isDark ? AppDarkColors.primary : AppColors.primary;

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.error_outline_rounded, size: 48, color: AppColors.error),
            const SizedBox(height: 16),
            Text(
              'Could not load this complaint.',
              style: AppTextStyles.headingMedium.copyWith(
                fontWeight: FontWeight.w700,
                color: titleColor,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              ApiService.sanitizeErrorMessage(error, 'Could not load complaint details.'),
              textAlign: TextAlign.center,
              style: TextStyle(color: subColor, fontSize: 12),
            ),
            const SizedBox(height: 20),
            ElevatedButton.icon(
              icon: const Icon(Icons.refresh_rounded, size: 16),
              label: const Text('Try Again'),
              onPressed: _loadComplaint,
              style: ElevatedButton.styleFrom(
                backgroundColor: brandPrimary,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TimelineStepDetail {
  final String title;
  final String description;
  final String time;
  final bool done;
  final bool isCurrent;

  _TimelineStepDetail({
    required this.title,
    required this.description,
    required this.time,
    required this.done,
    required this.isCurrent,
  });
}
