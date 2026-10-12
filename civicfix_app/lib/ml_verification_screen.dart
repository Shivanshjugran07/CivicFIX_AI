import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import 'api_service.dart';
import 'core/theme/app_colors.dart';
import 'core/theme/app_shadows.dart';

// Palette constants consistent with CivicFix theme
const Color _kPrimaryGreen = Color(0xFF1B7A3E);
const Color _kBackground = Color(0xFFF7FBF6);
const Color _kTextDark = Color(0xFF182216);
const Color _kTextGrey = Color(0xFF5E6D5B);

class MlVerificationScreen extends StatefulWidget {
  final String complaintId;
  final String? category;
  final String? location;
  final String? description;
  final XFile? imageFile;
  final Uint8List? imageBytes;
  final String? imageUrl;
  final double? confidence;
  final String? detectedCategory;
  final String? aiDecision;
  final String? aiReason;
  final DateTime? submittedAt;

  const MlVerificationScreen({
    super.key,
    required this.complaintId,
    this.category,
    this.location,
    this.description,
    this.imageFile,
    this.imageBytes,
    this.imageUrl,
    this.confidence,
    this.detectedCategory,
    this.aiDecision,
    this.aiReason,
    this.submittedAt,
  });

  @override
  State<MlVerificationScreen> createState() => _MlVerificationScreenState();
}

class _MlVerificationScreenState extends State<MlVerificationScreen> {
  // Human ground-truth targets — STRICT RULE: NO PRESELECTION!
  String? _selectedSeverity;
  String? _selectedPriority;
  bool? _selectedHumanReviewRequired;

  final TextEditingController _notesController = TextEditingController();

  bool _saving = false;
  String? _errorMessage;
  bool _isSuccess = false;
  bool _isAlreadyLabeled = false;

  // Resolved / fetched details
  String? _displayCategory;
  String? _displayLocation;
  String? _displayDescription;
  String? _detectedCategory;
  double? _confidence;
  String? _aiDecision;
  String? _aiReason;
  Uint8List? _loadedImageBytes;

  @override
  void initState() {
    super.initState();
    _displayCategory = widget.category;
    _displayLocation = widget.location;
    _displayDescription = widget.description;
    _detectedCategory = widget.detectedCategory ?? widget.category;
    final initialCategory =
        (widget.detectedCategory ?? widget.category)?.trim().toLowerCase();
    _confidence = initialCategory == 'other civic issue'
        ? null
        : widget.confidence;
    _aiDecision = widget.aiDecision ?? 'VALIDATED';
    _aiReason = widget.aiReason ?? 'Authoritative visual verification completed';

    if (widget.imageBytes != null) {
      _loadedImageBytes = widget.imageBytes;
    } else if (widget.imageFile != null) {
      widget.imageFile!.readAsBytes().then((bytes) {
        if (mounted) setState(() => _loadedImageBytes = bytes);
      }).catchError((_) {});
    }

    _fetchReviewDetails();
  }

  @override
  void dispose() {
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _fetchReviewDetails() async {
    // Only attempt remote fetch if user is logged in
    if (!ApiService.isLoggedIn) return;
    try {
      final info = await ApiService.getComplaintReviewInfo(widget.complaintId);
      if (!mounted) return;

      setState(() {
        if (info['category'] != null && _displayCategory == null) {
          _displayCategory = info['category'];
        }
        if (info['location'] != null && _displayLocation == null) {
          _displayLocation = info['location'];
        }
        if (info['citizen_description'] != null && _displayDescription == null) {
          _displayDescription = info['citizen_description'];
        }
        final ai = info['ai_analysis'] as Map<String, dynamic>?;
        if (ai != null) {
          _detectedCategory = ai['detected_category'] ?? _detectedCategory;
          if ((ai['detected_category'] as String?)?.trim().toLowerCase() ==
              'other civic issue') {
            _confidence = null;
          } else {
            _confidence = (ai['ai_confidence'] as num?)?.toDouble() ??
                _confidence;
          }
          _aiDecision = ai['ai_decision'] ?? _aiDecision;
          _aiReason = ai['ai_reason'] ?? _aiReason;
        }
        final label = info['existing_label'] as Map<String, dynamic>?;
        if (label != null && label['is_labeled'] == true) {
          _isAlreadyLabeled = true;
          _selectedSeverity = label['final_severity'];
          _selectedPriority = label['final_priority'];
          _selectedHumanReviewRequired = label['human_review_required'];
          if (label['notes'] != null) {
            _notesController.text = label['notes'];
          }
        }
      });
    } catch (e) {
      debugPrint('[MlVerificationScreen][_fetchReviewDetails] $e');
    }
  }

  Future<void> _saveMlLabel() async {
    if (_saving || _isAlreadyLabeled) return;

    // Strict validation: every target must be explicitly chosen by the human
    if (_selectedSeverity == null ||
        _selectedPriority == null ||
        _selectedHumanReviewRequired == null) {
      setState(() {
        _errorMessage = 'Please select Final Severity, Final Priority, and Human Review Required.';
      });
      return;
    }

    // Role check: citizen accounts cannot save ML training labels
    final user = ApiService.currentUser;
    if (user != null && !user.isReviewerOrAdmin) {
      setState(() {
        _errorMessage = 'Access denied: Citizen accounts cannot modify training ground-truth data. Please sign in with an authorized reviewer or municipal admin account.';
      });
      return;
    }

    setState(() {
      _saving = true;
      _errorMessage = null;
    });

    try {
      await ApiService.saveMobileMlLabel(
        complaintId: widget.complaintId,
        finalSeverity: _selectedSeverity!,
        finalPriority: _selectedPriority!,
        humanReviewRequired: _selectedHumanReviewRequired!,
        notes: _notesController.text.trim().isEmpty ? null : _notesController.text.trim(),
      );

      // Trigger short subtle haptic feedback
      try {
        await HapticFeedback.lightImpact();
      } catch (_) {}

      if (!mounted) return;
      setState(() {
        _saving = false;
        _isSuccess = true;
        _isAlreadyLabeled = true;
      });
    } catch (e) {
      if (!mounted) return;
      String msg = e.toString().replaceFirst('Exception: ', '');
      setState(() {
        _saving = false;
        _errorMessage = msg;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark ? AppDarkColors.background : _kBackground;
    final cardColor = isDark ? AppDarkColors.surface : Colors.white;
    final borderColor = isDark ? AppDarkColors.border : const Color(0xFFDCE2DA);
    final titleColor = isDark ? AppDarkColors.textPrimary : _kTextDark;
    final subColor = isDark ? AppDarkColors.textSecondary : _kTextGrey;
    final brandPrimary = isDark ? AppDarkColors.primary : _kPrimaryGreen;

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        backgroundColor: bgColor,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back_ios_new_rounded, color: titleColor, size: 20),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(
          'ML Verification',
          style: TextStyle(
            color: titleColor,
            fontWeight: FontWeight.w700,
            fontSize: 18,
            letterSpacing: -0.2,
          ),
        ),
        centerTitle: true,
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 30),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header Badge & Intro
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: brandPrimary.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.model_training_rounded, color: brandPrimary, size: 16),
                        const SizedBox(width: 6),
                        Text(
                          'Ground-Truth Collection',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: brandPrimary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                'Human ML Verification',
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: titleColor,
                  letterSpacing: -0.4,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Verify algorithmic visual detection and record human ground-truth labels for dataset training readiness.',
                style: TextStyle(fontSize: 13.5, color: subColor, height: 1.35),
              ),
              const SizedBox(height: 18),

              // Success Banner
              if (_isSuccess) ...[
                _buildSuccessBanner(isDark, brandPrimary),
                const SizedBox(height: 18),
              ],

              // Already Labeled Notice
              if (_isAlreadyLabeled && !_isSuccess) ...[
                _buildAlreadyLabeledBanner(isDark),
                const SizedBox(height: 18),
              ],

              // Error Banner
              if (_errorMessage != null) ...[
                _buildErrorBanner(_errorMessage!, isDark),
                const SizedBox(height: 18),
              ],

              // SECTION 1: COMPLAINT INFORMATION
              _buildSectionHeader('COMPLAINT INFORMATION', Icons.receipt_long_rounded, brandPrimary),
              const SizedBox(height: 10),
              _buildComplaintInfoCard(cardColor, borderColor, titleColor, subColor, isDark),
              const SizedBox(height: 22),

              // SECTION 2: AI ANALYSIS
              _buildSectionHeader('AI ANALYSIS', Icons.auto_awesome_rounded, brandPrimary),
              const SizedBox(height: 10),
              _buildAiAnalysisCard(cardColor, borderColor, titleColor, subColor, brandPrimary, isDark),
              const SizedBox(height: 22),

              // SECTION 3: HUMAN ML LABEL
              _buildSectionHeader('HUMAN ML LABEL', Icons.verified_user_rounded, brandPrimary),
              const SizedBox(height: 6),
              Text(
                'Human ground truth required. Do not guess; choose authoritative municipal labels.',
                style: TextStyle(fontSize: 12.5, color: subColor),
              ),
              const SizedBox(height: 14),
              _buildHumanLabelCard(cardColor, borderColor, titleColor, subColor, brandPrimary, isDark),
              const SizedBox(height: 24),

              // Save Button
              _buildSaveButton(brandPrimary),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSectionHeader(String title, IconData icon, Color color) {
    return Row(
      children: [
        Icon(icon, size: 18, color: color),
        const SizedBox(width: 8),
        Text(
          title,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w800,
            color: color,
            letterSpacing: 0.5,
          ),
        ),
      ],
    );
  }

  Widget _buildComplaintInfoCard(
    Color cardColor,
    Color borderColor,
    Color titleColor,
    Color subColor,
    bool isDark,
  ) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: borderColor, width: 1.2),
        boxShadow: isDark ? AppShadows.darkCard : AppShadows.card,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Complaint ID & Time
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Complaint ID',
                style: TextStyle(fontSize: 12, color: subColor, fontWeight: FontWeight.w500),
              ),
              Text(
                widget.submittedAt != null
                    ? '${widget.submittedAt!.hour.toString().padLeft(2, '0')}:${widget.submittedAt!.minute.toString().padLeft(2, '0')}'
                    : 'Recent',
                style: TextStyle(fontSize: 11.5, color: subColor),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            widget.complaintId,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: titleColor,
              fontFamily: 'monospace',
              letterSpacing: 0.5,
            ),
          ),
          const SizedBox(height: 14),

          // Image preview if available
          if (_loadedImageBytes != null) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: SizedBox(
                height: 180,
                width: double.infinity,
                child: Image.memory(
                  _loadedImageBytes!,
                  fit: BoxFit.cover,
                ),
              ),
            ),
            const SizedBox(height: 14),
          ] else if (widget.imageFile != null && !kIsWeb) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: SizedBox(
                height: 180,
                width: double.infinity,
                child: Image.file(
                  File(widget.imageFile!.path),
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => _buildImagePlaceholder(isDark),
                ),
              ),
            ),
            const SizedBox(height: 14),
          ] else ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: SizedBox(
                height: 180,
                width: double.infinity,
                child: Image.network(
                  (widget.imageUrl != null && widget.imageUrl!.isNotEmpty)
                      ? (widget.imageUrl!.startsWith('http')
                          ? widget.imageUrl!
                          : (widget.imageUrl!.startsWith('/') ? '$baseUrl${widget.imageUrl}' : '$baseUrl/${widget.imageUrl}'))
                      : '$baseUrl/complaints/${widget.complaintId}/image',
                  fit: BoxFit.contain,
                  errorBuilder: (_, _, _) => _buildImagePlaceholder(isDark),
                ),
              ),
            ),
            const SizedBox(height: 14),
          ],

          _infoRow('Category', _displayCategory ?? 'Pothole / Road Damage', titleColor, subColor),
          const SizedBox(height: 8),
          _infoRow('Location', _displayLocation ?? 'Civic Road, Sector 4', titleColor, subColor),
          if (_displayDescription != null && _displayDescription!.isNotEmpty) ...[
            const SizedBox(height: 8),
            _infoRow('Description', _displayDescription!, titleColor, subColor),
          ],
        ],
      ),
    );
  }

  Widget _buildImagePlaceholder(bool isDark) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : const Color(0xFFFFFBEB),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFFDE68A),
        ),
      ),
      child: Row(
        children: [
          Icon(
            Icons.image_not_supported_outlined,
            size: 24,
            color: isDark ? Colors.amber.shade300 : const Color(0xFFD97706),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Original citizen image unavailable',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: isDark ? Colors.white : const Color(0xFF92400E),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Evidence Integrity: Unrelated images are not displayed.',
                  style: TextStyle(
                    fontSize: 10.5,
                    color: isDark ? Colors.grey.shade400 : const Color(0xFF78350F),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAiAnalysisCard(
    Color cardColor,
    Color borderColor,
    Color titleColor,
    Color subColor,
    Color brandPrimary,
    bool isDark,
  ) {
    final confidence = _confidence;
    final confStr = confidence != null &&
            confidence.isFinite &&
            confidence >= 0.0 &&
            confidence <= 1.0
        ? '${(confidence * 100).toStringAsFixed(1)}%'
        : 'Unavailable';
    final decisionStr = _aiDecision ?? 'VALIDATED';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: borderColor, width: 1.2),
        boxShadow: isDark ? AppShadows.darkCard : AppShadows.card,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Candidate1 YOLOv8n',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: brandPrimary,
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: brandPrimary.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  decisionStr,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: brandPrimary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _infoRow('Detected Category', _detectedCategory ?? 'Pothole / Road Damage', titleColor, subColor),
          const SizedBox(height: 8),
          _infoRow('Candidate1 YOLO Confidence', confStr, titleColor, subColor),
          const SizedBox(height: 8),
          _infoRow('AI Reason', _aiReason ?? 'Authoritative visual match verified', titleColor, subColor),
        ],
      ),
    );
  }

  Widget _buildHumanLabelCard(
    Color cardColor,
    Color borderColor,
    Color titleColor,
    Color subColor,
    Color brandPrimary,
    bool isDark,
  ) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: borderColor, width: 1.2),
        boxShadow: isDark ? AppShadows.darkCard : AppShadows.card,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Target 1: FINAL SEVERITY
          Text(
            'FINAL SEVERITY',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: titleColor,
              letterSpacing: 0.4,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              _buildTargetChip('Low', _selectedSeverity == 'Low', (val) {
                if (!_isAlreadyLabeled) setState(() => _selectedSeverity = val);
              }, const Color(0xFF10B981)),
              const SizedBox(width: 8),
              _buildTargetChip('Medium', _selectedSeverity == 'Medium', (val) {
                if (!_isAlreadyLabeled) setState(() => _selectedSeverity = val);
              }, const Color(0xFFF59E0B)),
              const SizedBox(width: 8),
              _buildTargetChip('High', _selectedSeverity == 'High', (val) {
                if (!_isAlreadyLabeled) setState(() => _selectedSeverity = val);
              }, const Color(0xFFEF4444)),
            ],
          ),
          const SizedBox(height: 18),

          // Target 2: FINAL PRIORITY
          Text(
            'FINAL PRIORITY',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: titleColor,
              letterSpacing: 0.4,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              _buildTargetChip('Low', _selectedPriority == 'Low', (val) {
                if (!_isAlreadyLabeled) setState(() => _selectedPriority = val);
              }, const Color(0xFF10B981)),
              const SizedBox(width: 8),
              _buildTargetChip('Medium', _selectedPriority == 'Medium', (val) {
                if (!_isAlreadyLabeled) setState(() => _selectedPriority = val);
              }, const Color(0xFFF59E0B)),
              const SizedBox(width: 8),
              _buildTargetChip('High', _selectedPriority == 'High', (val) {
                if (!_isAlreadyLabeled) setState(() => _selectedPriority = val);
              }, const Color(0xFFEF4444)),
            ],
          ),
          const SizedBox(height: 18),

          // Target 3: HUMAN REVIEW REQUIRED
          Text(
            'HUMAN REVIEW REQUIRED',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: titleColor,
              letterSpacing: 0.4,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              _buildBooleanChip('Yes', _selectedHumanReviewRequired == true, () {
                if (!_isAlreadyLabeled) setState(() => _selectedHumanReviewRequired = true);
              }, const Color(0xFFF59E0B)),
              const SizedBox(width: 8),
              _buildBooleanChip('No', _selectedHumanReviewRequired == false, () {
                if (!_isAlreadyLabeled) setState(() => _selectedHumanReviewRequired = false);
              }, const Color(0xFF10B981)),
            ],
          ),
          const SizedBox(height: 18),

          // REVIEWER NOTES
          Text(
            'REVIEWER NOTES',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: titleColor,
              letterSpacing: 0.4,
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _notesController,
            enabled: !_isAlreadyLabeled,
            maxLines: 3,
            decoration: InputDecoration(
              hintText: 'Optional notes, observations, or rationale...',
              hintStyle: TextStyle(fontSize: 13, color: subColor.withValues(alpha: 0.7)),
              filled: true,
              fillColor: isDark ? const Color(0xFF162536) : const Color(0xFFF7FBF6),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: borderColor),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: borderColor),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: brandPrimary, width: 1.5),
              ),
              contentPadding: const EdgeInsets.all(12),
            ),
            style: TextStyle(fontSize: 13.5, color: titleColor),
          ),
        ],
      ),
    );
  }

  Widget _buildTargetChip(String label, bool isSelected, Function(String) onSelect, Color activeColor) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Expanded(
      child: GestureDetector(
        onTap: () => onSelect(label),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(
            color: isSelected
                ? activeColor.withValues(alpha: isDark ? 0.25 : 0.15)
                : (isDark ? const Color(0xFF162536) : const Color(0xFFF2F5F2)),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: isSelected ? activeColor : (isDark ? AppDarkColors.border : const Color(0xFFDCE2DA)),
              width: isSelected ? 2.0 : 1.0,
            ),
          ),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
              color: isSelected ? activeColor : (isDark ? AppDarkColors.textPrimary : _kTextDark),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBooleanChip(String label, bool isSelected, VoidCallback onSelect, Color activeColor) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Expanded(
      child: GestureDetector(
        onTap: onSelect,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(
            color: isSelected
                ? activeColor.withValues(alpha: isDark ? 0.25 : 0.15)
                : (isDark ? const Color(0xFF162536) : const Color(0xFFF2F5F2)),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: isSelected ? activeColor : (isDark ? AppDarkColors.border : const Color(0xFFDCE2DA)),
              width: isSelected ? 2.0 : 1.0,
            ),
          ),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
              color: isSelected ? activeColor : (isDark ? AppDarkColors.textPrimary : _kTextDark),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSaveButton(Color brandPrimary) {
    final bool canSave = !_saving && !_isAlreadyLabeled;

    return SizedBox(
      width: double.infinity,
      height: 52,
      child: ElevatedButton(
        onPressed: canSave ? _saveMlLabel : null,
        style: ElevatedButton.styleFrom(
          backgroundColor: brandPrimary,
          foregroundColor: Colors.white,
          disabledBackgroundColor: Colors.grey.shade400,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
        child: _saving
            ? const SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2.5),
              )
            : Text(
                _isAlreadyLabeled ? 'ML Label Recorded' : 'Save ML Label',
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.2,
                ),
              ),
      ),
    );
  }

  Widget _buildSuccessBanner(bool isDark, Color brandPrimary) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF10B981).withValues(alpha: isDark ? 0.20 : 0.12),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFF10B981), width: 1.5),
      ),
      child: Row(
        children: [
          const Icon(Icons.check_circle_rounded, color: Color(0xFF10B981), size: 26),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'ML Label Recorded',
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF10B981),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Verified human ground-truth label recorded successfully into dataset pipeline.',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: isDark ? AppDarkColors.textPrimary : _kTextDark,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAlreadyLabeledBanner(bool isDark) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.blue.withValues(alpha: isDark ? 0.20 : 0.10),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.blue.shade400, width: 1.2),
      ),
      child: Row(
        children: [
          Icon(Icons.verified_rounded, color: Colors.blue.shade600, size: 24),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Already Verified',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: Colors.blue.shade700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'This complaint already has a recorded human ground-truth verification label.',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: isDark ? AppDarkColors.textPrimary : _kTextDark,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildErrorBanner(String error, bool isDark) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.red.withValues(alpha: isDark ? 0.20 : 0.10),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.red.shade400, width: 1.2),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.error_outline_rounded, color: Colors.red, size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              error,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: isDark ? Colors.red.shade200 : Colors.red.shade900,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _infoRow(String label, String value, Color titleColor, Color subColor) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 120,
          child: Text(
            label,
            style: TextStyle(fontSize: 12.5, color: subColor, fontWeight: FontWeight.w500),
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: TextStyle(fontSize: 13, color: titleColor, fontWeight: FontWeight.w600),
          ),
        ),
      ],
    );
  }
}
