import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import 'api_service.dart';
import 'core/theme/app_colors.dart';
import 'core/theme/app_shadows.dart';
import 'officer_annotation_screen.dart';

// Palette constants consistent with CivicFix theme
const Color _kPrimaryGreen = Color(0xFF1B7A3E);
const Color _kBackground = Color(0xFFF7FBF6);
const Color _kTextDark = Color(0xFF182216);
const Color _kTextGrey = Color(0xFF5E6D5B);

// Canonical classes map
const Map<int, String> _kCanonicalClassNames = {
  0: 'pothole',
  1: 'road_crack',
  2: 'garbage_waste',
  3: 'street_light',
  4: 'water_leak',
  5: 'waterlog',
  6: 'traffic_light',
};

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
  final bool initialShowQueue;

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
    this.initialShowQueue = false,
  });

  @override
  State<MlVerificationScreen> createState() => _MlVerificationScreenState();
}

class _MlVerificationScreenState extends State<MlVerificationScreen> {
  // Active Complaint ID (supports switching when browsing pending queue)
  late String _activeComplaintId;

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
  double _imgNaturalWidth = 1280.0;
  double _imgNaturalHeight = 720.0;

  // Improvement 4: Annotation Verification State
  List<Map<String, dynamic>> _humanAnnotations = [];
  List<Map<String, dynamic>> _predictedBoxes = [];
  String _annotationStatus = 'NO ANNOTATIONS';
  Map<String, dynamic>? _datasetEligibility;
  Map<String, dynamic>? _verificationAudit;
  List<dynamic>? _annotationHistory;
  bool _loadingAnnotations = false;
  bool _verifyingAnnotations = false;
  String? _verificationActionMessage;
  String? _verificationActionError;
  String _boxFilter = 'ALL'; // ALL, AI, HUMAN, NONE
  String? _selectedBoxKey;

  // Pending queue inspection
  bool _showPendingQueue = false;
  List<Map<String, dynamic>> _pendingQueue = [];
  bool _loadingQueue = false;
  String? _queueError;

  @override
  void initState() {
    super.initState();
    _activeComplaintId = widget.complaintId;
    _showPendingQueue = widget.initialShowQueue;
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
      _decodeImageSize(_loadedImageBytes!);
    } else if (widget.imageFile != null) {
      widget.imageFile!.readAsBytes().then((bytes) {
        if (mounted) {
          setState(() => _loadedImageBytes = bytes);
          _decodeImageSize(bytes);
        }
      }).catchError((_) {});
    }

    _fetchReviewDetails();
    _fetchAnnotations();
    if (_showPendingQueue) {
      _fetchPendingQueue();
    }
  }

  void _decodeImageSize(Uint8List bytes) {
    decodeImageFromList(bytes).then((img) {
      if (mounted) {
        setState(() {
          _imgNaturalWidth = img.width > 0 ? img.width.toDouble() : 1280.0;
          _imgNaturalHeight = img.height > 0 ? img.height.toDouble() : 720.0;
        });
      }
    }).catchError((_) {});
  }

  @override
  void dispose() {
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _fetchReviewDetails() async {
    if (!ApiService.isLoggedIn) return;
    try {
      final info = await ApiService.getComplaintReviewInfo(_activeComplaintId);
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

  Future<void> _fetchAnnotations() async {
    if (!ApiService.isLoggedIn) return;
    setState(() => _loadingAnnotations = true);
    try {
      final res = await ApiService.getComplaintAnnotations(_activeComplaintId);
      if (!mounted) return;

      final rawBoxes = res['human_annotations'] as List<dynamic>? ?? [];
      final rawPreds = res['predicted_boxes'] as List<dynamic>? ?? [];

      setState(() {
        _humanAnnotations = rawBoxes
            .whereType<Map<String, dynamic>>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        _predictedBoxes = rawPreds
            .whereType<Map<String, dynamic>>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        _annotationStatus = res['status'] ??
            (_humanAnnotations.isEmpty ? 'NO ANNOTATIONS' : 'SAVED');
        _datasetEligibility = res['dataset_eligibility'] as Map<String, dynamic>?;
        _verificationAudit = res['verification'] as Map<String, dynamic>?;
        _annotationHistory = res['annotation_history'] as List<dynamic>?;
        _loadingAnnotations = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loadingAnnotations = false);
      debugPrint('[MlVerificationScreen][_fetchAnnotations] $e');
    }
  }

  Future<void> _fetchPendingQueue() async {
    setState(() {
      _loadingQueue = true;
      _queueError = null;
    });
    try {
      final res = await ApiService.getPendingVerificationAnnotations();
      if (!mounted) return;
      setState(() {
        _pendingQueue = res;
        _loadingQueue = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingQueue = false;
        _queueError = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Future<void> _saveMlLabel() async {
    if (_saving || _isAlreadyLabeled) return;

    if (_selectedSeverity == null ||
        _selectedPriority == null ||
        _selectedHumanReviewRequired == null) {
      setState(() {
        _errorMessage = 'Please select Final Severity, Final Priority, and Human Review Required.';
      });
      return;
    }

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
        complaintId: _activeComplaintId,
        finalSeverity: _selectedSeverity!,
        finalPriority: _selectedPriority!,
        humanReviewRequired: _selectedHumanReviewRequired!,
        notes: _notesController.text.trim().isEmpty ? null : _notesController.text.trim(),
      );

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

  Future<void> _promptRejectDialog() async {
    final user = ApiService.currentUser;
    if (user != null && !user.isReviewerOrAdmin) {
      setState(() {
        _verificationActionError = 'Access denied: Citizen accounts cannot reject annotations. Authorized reviewer privileges required.';
      });
      return;
    }

    final textController = TextEditingController();
    final formKey = GlobalKey<FormState>();

    final reason = await showDialog<String>(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          title: Row(
            children: const [
              Icon(Icons.cancel_outlined, color: Color(0xFFDC2626), size: 22),
              SizedBox(width: 8),
              Text('Reject Annotations', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
            ],
          ),
          content: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'A rejection reason is strictly required. This reason is recorded in audit metadata and rejects dataset export eligibility.',
                  style: TextStyle(fontSize: 12.5, color: _kTextGrey, height: 1.3),
                ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: textController,
                  maxLines: 3,
                  autofocus: true,
                  decoration: InputDecoration(
                    labelText: 'Rejection Reason *',
                    hintText: 'e.g. Inaccurate bounding box boundaries or misclassified category',
                    hintStyle: const TextStyle(fontSize: 12),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  validator: (val) {
                    if (val == null || val.trim().isEmpty) {
                      return 'Please provide a non-empty rejection reason.';
                    }
                    if (val.trim().length < 4) {
                      return 'Please provide a descriptive reason (at least 4 characters).';
                    }
                    return null;
                  },
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(null),
              child: const Text('Cancel', style: TextStyle(color: _kTextGrey)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFDC2626),
                foregroundColor: Colors.white,
              ),
              onPressed: () {
                if (formKey.currentState?.validate() ?? false) {
                  Navigator.of(ctx).pop(textController.text.trim());
                }
              },
              child: const Text('Confirm Rejection'),
            ),
          ],
        );
      },
    );

    if (reason != null && reason.isNotEmpty) {
      await _executeVerificationAction('REJECT', rejectionReason: reason);
    }
  }

  Future<void> _confirmApprove() async {
    final user = ApiService.currentUser;
    if (user != null && !user.isReviewerOrAdmin) {
      setState(() {
        _verificationActionError = 'Access denied: Citizen accounts cannot approve annotations. Authorized reviewer privileges required.';
      });
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: const [
            Icon(Icons.check_circle_outline_rounded, color: _kPrimaryGreen, size: 22),
            SizedBox(width: 8),
            Text('Approve Annotations', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
          ],
        ),
        content: const Text(
          'Approve these human annotations as authoritative ground truth? The backend will run 7-point dataset quality checks to evaluate training export eligibility.',
          style: TextStyle(fontSize: 13, height: 1.35),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel', style: TextStyle(color: _kTextGrey)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: _kPrimaryGreen,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Approve & Verify'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      await _executeVerificationAction('APPROVE');
    }
  }

  Future<void> _executeVerificationAction(String action, {String? rejectionReason}) async {
    setState(() {
      _verifyingAnnotations = true;
      _verificationActionMessage = null;
      _verificationActionError = null;
    });

    try {
      final res = await ApiService.verifyComplaintAnnotations(
        complaintId: _activeComplaintId,
        action: action,
        rejectionReason: rejectionReason,
      );

      await _fetchAnnotations();
      if (_showPendingQueue) {
        await _fetchPendingQueue();
      }

      try {
        await HapticFeedback.mediumImpact();
      } catch (_) {}

      if (!mounted) return;
      setState(() {
        _verifyingAnnotations = false;
        _verificationActionMessage = res['message'] ?? 'Annotation verification successfully recorded.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _verifyingAnnotations = false;
        _verificationActionError = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  void _switchToComplaint(String complaintId) {
    setState(() {
      _activeComplaintId = complaintId;
      _showPendingQueue = false;
      _humanAnnotations = [];
      _predictedBoxes = [];
      _annotationStatus = 'NO ANNOTATIONS';
      _datasetEligibility = null;
      _verificationAudit = null;
      _verificationActionMessage = null;
      _verificationActionError = null;
      _selectedSeverity = null;
      _selectedPriority = null;
      _selectedHumanReviewRequired = null;
      _isAlreadyLabeled = false;
      _isSuccess = false;
      _errorMessage = null;
    });
    _fetchReviewDetails();
    _fetchAnnotations();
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
          _showPendingQueue ? 'Pending Verification Queue' : 'ML Verification',
          style: TextStyle(
            color: titleColor,
            fontWeight: FontWeight.w700,
            fontSize: 18,
            letterSpacing: -0.2,
          ),
        ),
        centerTitle: true,
        actions: [
          IconButton(
            tooltip: _showPendingQueue ? 'View Current Complaint' : 'Pending Verification Queue',
            icon: Icon(
              _showPendingQueue ? Icons.assignment_rounded : Icons.fact_check_outlined,
              color: brandPrimary,
            ),
            onPressed: () {
              setState(() => _showPendingQueue = !_showPendingQueue);
              if (_showPendingQueue) {
                _fetchPendingQueue();
              }
            },
          ),
          IconButton(
            tooltip: 'Refresh',
            icon: Icon(Icons.refresh_rounded, color: titleColor, size: 20),
            onPressed: () {
              if (_showPendingQueue) {
                _fetchPendingQueue();
              } else {
                _fetchReviewDetails();
                _fetchAnnotations();
              }
            },
          ),
        ],
      ),
      body: SafeArea(
        child: _showPendingQueue
            ? _buildPendingQueueView(cardColor, borderColor, titleColor, subColor, brandPrimary, isDark)
            : SingleChildScrollView(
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

                    // Success Banner (ML Label save)
                    if (_isSuccess) ...[
                      _buildSuccessBanner(isDark, brandPrimary),
                      const SizedBox(height: 18),
                    ],

                    // Verification Action Feedback Message
                    if (_verificationActionMessage != null) ...[
                      _buildVerificationActionBanner(_verificationActionMessage!, isDark),
                      const SizedBox(height: 18),
                    ],

                    // Already Labeled Notice
                    if (_isAlreadyLabeled && !_isSuccess) ...[
                      _buildAlreadyLabeledBanner(isDark),
                      const SizedBox(height: 18),
                    ],

                    // Error Banner (ML Label or General)
                    if (_errorMessage != null) ...[
                      _buildErrorBanner(_errorMessage!, isDark),
                      const SizedBox(height: 18),
                    ],

                    // Verification Action Error
                    if (_verificationActionError != null) ...[
                      _buildErrorBanner(_verificationActionError!, isDark),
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
                    _buildSectionHeader('HUMAN ML LABEL', Icons.fact_check_rounded, brandPrimary),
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
                    const SizedBox(height: 28),

                    // SECTION 4: HUMAN ANNOTATION VERIFICATION STUDIO (Improvement 4)
                    _buildSectionHeader('HUMAN ANNOTATION VERIFICATION', Icons.verified_user_rounded, brandPrimary),
                    const SizedBox(height: 10),
                    _buildAnnotationVerificationCard(cardColor, borderColor, titleColor, subColor, brandPrimary, isDark),
                  ],
                ),
              ),
      ),
    );
  }

  // ============================================================================
  // PENDING VERIFICATION QUEUE VIEW
  // ============================================================================
  Widget _buildPendingQueueView(
    Color cardColor,
    Color borderColor,
    Color titleColor,
    Color subColor,
    Color brandPrimary,
    bool isDark,
  ) {
    if (_loadingQueue) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(color: brandPrimary),
            const SizedBox(height: 12),
            Text('Loading pending verification queue...', style: TextStyle(color: subColor, fontSize: 13)),
          ],
        ),
      );
    }

    if (_queueError != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline_rounded, color: Colors.red, size: 40),
              const SizedBox(height: 12),
              Text(_queueError!, style: TextStyle(color: titleColor, fontSize: 14), textAlign: TextAlign.center),
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: _fetchPendingQueue,
                style: ElevatedButton.styleFrom(backgroundColor: brandPrimary),
                child: const Text('Retry Queue', style: TextStyle(color: Colors.white)),
              ),
            ],
          ),
        ),
      );
    }

    if (_pendingQueue.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.check_circle_outline_rounded, size: 48, color: brandPrimary.withValues(alpha: 0.6)),
              const SizedBox(height: 12),
              Text(
                'No Annotations Awaiting Verification',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: titleColor),
              ),
              const SizedBox(height: 6),
              Text(
                'All saved human annotations have been verified or no pending records exist in the queue.',
                style: TextStyle(fontSize: 13, color: subColor),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              OutlinedButton.icon(
                icon: const Icon(Icons.arrow_back_rounded, size: 16),
                label: const Text('Back to Complaint'),
                onPressed: () => setState(() => _showPendingQueue = false),
              ),
            ],
          ),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: _pendingQueue.length,
      separatorBuilder: (_, _) => const SizedBox(height: 12),
      itemBuilder: (context, index) {
        final item = _pendingQueue[index];
        final cId = item['complaint_id'] ?? '—';
        final category = item['category'] ?? 'Civic Issue';
        final count = item['annotation_count'] ?? 0;
        final annotator = item['annotated_by'] ?? 'Officer';
        final status = item['annotation_status'] ?? 'PENDING_VERIFICATION';

        return InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => _switchToComplaint(cId),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: cardColor,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: borderColor),
              boxShadow: isDark ? AppShadows.darkCard : AppShadows.card,
            ),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: const Color(0xFFF59E0B).withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.pending_actions_rounded, color: Color(0xFFD97706), size: 24),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            cId,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                              color: titleColor,
                              fontFamily: 'monospace',
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF59E0B).withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(color: const Color(0xFFF59E0B)),
                            ),
                            child: Text(
                              status,
                              style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.w700, color: Color(0xFFD97706)),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(category, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: titleColor)),
                      const SizedBox(height: 3),
                      Text(
                        '$count box(es) · Saved by $annotator',
                        style: TextStyle(fontSize: 11.5, color: subColor),
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right_rounded, color: _kTextGrey),
              ],
            ),
          ),
        );
      },
    );
  }

  // ============================================================================
  // SECTION 0: HUMAN ANNOTATION VERIFICATION CARD (Improvement 4)
  // ============================================================================
  Widget _buildAnnotationVerificationCard(
    Color cardColor,
    Color borderColor,
    Color titleColor,
    Color subColor,
    Color brandPrimary,
    bool isDark,
  ) {
    final status = _annotationStatus.toUpperCase();
    Color statusColor;
    Color statusBg;
    if (status.contains('VERIFIED') || status.contains('EXPORT_ELIGIBLE')) {
      statusColor = const Color(0xFF10B981);
      statusBg = const Color(0xFF10B981).withValues(alpha: 0.14);
    } else if (status.contains('REJECTED')) {
      statusColor = const Color(0xFFEF4444);
      statusBg = const Color(0xFFEF4444).withValues(alpha: 0.14);
    } else if (status.contains('PENDING')) {
      statusColor = const Color(0xFFF59E0B);
      statusBg = const Color(0xFFF59E0B).withValues(alpha: 0.14);
    } else {
      statusColor = const Color(0xFF3B82F6);
      statusBg = const Color(0xFF3B82F6).withValues(alpha: 0.14);
    }

    final isReviewer = ApiService.currentUser?.isReviewerOrAdmin ?? false;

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
          // Header Status Badge
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'ANNOTATION LIFECYCLE',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.5,
                  color: subColor,
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3.5),
                decoration: BoxDecoration(
                  color: statusBg,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: statusColor, width: 1.0),
                ),
                child: Text(
                  status,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: statusColor,
                    letterSpacing: 0.3,
                  ),
                ),
              ),
            ],
          ),
          if (_loadingAnnotations) ...[
            const SizedBox(height: 8),
            const LinearProgressIndicator(minHeight: 2),
          ],
          const SizedBox(height: 12),

          // Visual defect preview with overlays
          _buildAnnotationOverlayPreview(isDark, borderColor),
          const SizedBox(height: 14),

          // Legend Bar: AI Prediction (Blue), Human Annotation (Red), Selected (Amber)
          _buildLegendBar(isDark),
          const SizedBox(height: 14),

          // Filter Buttons: All, AI, Human, Hide
          Row(
            children: [
              _buildFilterChip('ALL', 'All Boxes', isDark, brandPrimary),
              const SizedBox(width: 6),
              _buildFilterChip('AI', 'AI (Blue)', isDark, const Color(0xFF2563EB)),
              const SizedBox(width: 6),
              _buildFilterChip('HUMAN', 'Human (Red)', isDark, const Color(0xFFDC2626)),
              const SizedBox(width: 6),
              _buildFilterChip('NONE', 'Hide', isDark, _kTextGrey),
            ],
          ),
          const SizedBox(height: 16),

          // AI Predictions Table / List
          _buildBoxesSubsection(
            title: 'AI DEFECT PREDICTIONS (${_predictedBoxes.length})',
            color: const Color(0xFF2563EB),
            boxes: _predictedBoxes,
            isAi: true,
            titleColor: titleColor,
            subColor: subColor,
            isDark: isDark,
          ),
          const SizedBox(height: 14),

          // Human Annotations Table / List
          _buildBoxesSubsection(
            title: 'HUMAN GROUND TRUTH ANNOTATIONS (${_humanAnnotations.length})',
            color: const Color(0xFFDC2626),
            boxes: _humanAnnotations,
            isAi: false,
            titleColor: titleColor,
            subColor: subColor,
            isDark: isDark,
          ),
          const SizedBox(height: 14),

          // Audit Details Card
          _buildAuditInfoCard(titleColor, subColor, isDark),
          const SizedBox(height: 14),

          // Dataset Training Eligibility Badge
          _buildEligibilityCard(titleColor, subColor, isDark),
          const SizedBox(height: 16),

          // Reviewer Action Buttons
          if (isReviewer) ...[
            Row(
              children: [
                Expanded(
                  child: ElevatedButton.icon(
                    icon: _verifyingAnnotations
                        ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                        : const Icon(Icons.check_circle_rounded, size: 16),
                    label: const Text('Approve', style: TextStyle(fontWeight: FontWeight.w700)),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF1B7A3E),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    onPressed: _verifyingAnnotations ? null : _confirmApprove,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.cancel_outlined, size: 16, color: Color(0xFFDC2626)),
                    label: const Text('Reject', style: TextStyle(fontWeight: FontWeight.w700, color: Color(0xFFDC2626))),
                    style: OutlinedButton.styleFrom(
                      side: const BorderSide(color: Color(0xFFDC2626), width: 1.3),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    onPressed: _verifyingAnnotations ? null : _promptRejectDialog,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: TextButton.icon(
                icon: const Icon(Icons.crop_free_rounded, size: 16),
                label: const Text('Edit in Annotation Studio', style: TextStyle(fontWeight: FontWeight.w700)),
                style: TextButton.styleFrom(
                  foregroundColor: brandPrimary,
                  padding: const EdgeInsets.symmetric(vertical: 10),
                ),
                onPressed: () {
                  Navigator.of(context)
                      .push<bool>(
                        MaterialPageRoute(
                          builder: (_) => OfficerImageAnnotationScreen(
                            complaintId: _activeComplaintId,
                            category: _displayCategory,
                            imageUrl: widget.imageUrl,
                            initialPredictions: _predictedBoxes,
                            initialAnnotations: _humanAnnotations,
                          ),
                        ),
                      )
                      .then((saved) {
                        if (saved == true) {
                          _fetchAnnotations();
                        }
                      });
                },
              ),
            ),
          ] else ...[
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.amber.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Colors.amber.shade700),
              ),
              child: Row(
                children: const [
                  Icon(Icons.lock_outline_rounded, color: Color(0xFFB45309), size: 16),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Citizen accounts have read-only access. Approval and rejection are restricted to municipal reviewers.',
                      style: TextStyle(fontSize: 11.5, color: Color(0xFF92400E)),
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

  Widget _buildFilterChip(String filterKey, String label, bool isDark, Color activeColor) {
    final bool isSelected = _boxFilter == filterKey;
    return Expanded(
      child: GestureDetector(
        onTap: () => setState(() => _boxFilter = filterKey),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 6),
          decoration: BoxDecoration(
            color: isSelected
                ? activeColor.withValues(alpha: isDark ? 0.25 : 0.15)
                : (isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9)),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: isSelected ? activeColor : (isDark ? AppDarkColors.border : const Color(0xFFCBD5E1)),
              width: isSelected ? 1.5 : 1.0,
            ),
          ),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 11,
              fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
              color: isSelected ? activeColor : (isDark ? AppDarkColors.textSecondary : _kTextDark),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLegendBar(bool isDark) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF162536) : const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: isDark ? AppDarkColors.border : const Color(0xFFE2E8F0)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: [
          _legendItem(const Color(0xFF2563EB), 'AI Prediction', isDark),
          _legendItem(const Color(0xFFDC2626), 'Human Annotation', isDark),
          _legendItem(const Color(0xFFF59E0B), 'Selected Box', isDark),
        ],
      ),
    );
  }

  Widget _legendItem(Color color, String label, bool isDark) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 12,
          height: 12,
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.25),
            border: Border.all(color: color, width: 2.0),
            borderRadius: BorderRadius.circular(3),
          ),
        ),
        const SizedBox(width: 5),
        Text(
          label,
          style: TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w700,
            color: isDark ? AppDarkColors.textSecondary : _kTextDark,
          ),
        ),
      ],
    );
  }

  Widget _buildAnnotationOverlayPreview(bool isDark, Color borderColor) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Container(
        height: 220,
        width: double.infinity,
        color: Colors.black,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final double containerW = constraints.maxWidth;
            final double containerH = constraints.maxHeight;

            final double s = (_imgNaturalWidth > 0 && _imgNaturalHeight > 0)
                ? (containerW / _imgNaturalWidth < containerH / _imgNaturalHeight
                    ? containerW / _imgNaturalWidth
                    : containerH / _imgNaturalHeight)
                : 1.0;
            final double rw = _imgNaturalWidth * s;
            final double rh = _imgNaturalHeight * s;
            final double dx = (containerW - rw) / 2.0;
            final double dy = (containerH - rh) / 2.0;

            final List<Widget> overlayWidgets = [];

            // Background Image
            if (_loadedImageBytes != null) {
              overlayWidgets.add(
                Center(
                  child: Image.memory(
                    _loadedImageBytes!,
                    fit: BoxFit.contain,
                    width: containerW,
                    height: containerH,
                  ),
                ),
              );
            } else {
              overlayWidgets.add(
                Center(
                  child: Image.network(
                    (widget.imageUrl != null && widget.imageUrl!.isNotEmpty)
                        ? (widget.imageUrl!.startsWith('http')
                            ? widget.imageUrl!
                            : (widget.imageUrl!.startsWith('/') ? '$baseUrl${widget.imageUrl}' : '$baseUrl/${widget.imageUrl}'))
                        : '$baseUrl/complaints/$_activeComplaintId/image',
                    fit: BoxFit.contain,
                    width: containerW,
                    height: containerH,
                    errorBuilder: (_, _, _) => const Center(
                      child: Text('Image not available', style: TextStyle(color: Colors.white54, fontSize: 12)),
                    ),
                  ),
                ),
              );
            }

            // Draw AI prediction boxes if filter allows
            if (_boxFilter == 'ALL' || _boxFilter == 'AI') {
              for (int i = 0; i < _predictedBoxes.length; i++) {
                final b = _predictedBoxes[i];
                final coords = b['coordinates'] as List<dynamic>?;
                if (coords != null && coords.length == 4) {
                  final ymin = (coords[0] as num).toDouble();
                  final xmin = (coords[1] as num).toDouble();
                  final ymax = (coords[2] as num).toDouble();
                  final xmax = (coords[3] as num).toDouble();

                  final boxTop = dy + ymin * rh;
                  final boxLeft = dx + xmin * rw;
                  final boxW = (xmax - xmin) * rw;
                  final boxH = (ymax - ymin) * rh;

                  final isSelected = _selectedBoxKey == 'ai_$i';

                  overlayWidgets.add(
                    Positioned(
                      top: boxTop,
                      left: boxLeft,
                      width: boxW.clamp(8.0, rw),
                      height: boxH.clamp(8.0, rh),
                      child: GestureDetector(
                        onTap: () => setState(() => _selectedBoxKey = 'ai_$i'),
                        child: Container(
                          decoration: BoxDecoration(
                            border: Border.all(
                              color: isSelected ? const Color(0xFFF59E0B) : const Color(0xFF2563EB),
                              width: isSelected ? 3.0 : 2.0,
                            ),
                            color: (isSelected ? const Color(0xFFF59E0B) : const Color(0xFF2563EB)).withValues(alpha: 0.18),
                          ),
                          child: Align(
                            alignment: Alignment.topLeft,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                              color: const Color(0xFF2563EB),
                              child: Text(
                                'AI: ${b['label'] ?? 'defect'}',
                                style: const TextStyle(fontSize: 9, color: Colors.white, fontWeight: FontWeight.w700),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                }
              }
            }

            // Draw Human annotation boxes if filter allows
            if (_boxFilter == 'ALL' || _boxFilter == 'HUMAN') {
              for (int i = 0; i < _humanAnnotations.length; i++) {
                final b = _humanAnnotations[i];
                final coords = b['coordinates'] as List<dynamic>?;
                if (coords != null && coords.length == 4) {
                  final ymin = (coords[0] as num).toDouble();
                  final xmin = (coords[1] as num).toDouble();
                  final ymax = (coords[2] as num).toDouble();
                  final xmax = (coords[3] as num).toDouble();

                  final boxTop = dy + ymin * rh;
                  final boxLeft = dx + xmin * rw;
                  final boxW = (xmax - xmin) * rw;
                  final boxH = (ymax - ymin) * rh;

                  final boxId = b['id'] ?? 'human_$i';
                  final isSelected = _selectedBoxKey == boxId;

                  overlayWidgets.add(
                    Positioned(
                      top: boxTop,
                      left: boxLeft,
                      width: boxW.clamp(8.0, rw),
                      height: boxH.clamp(8.0, rh),
                      child: GestureDetector(
                        onTap: () => setState(() => _selectedBoxKey = boxId),
                        child: Container(
                          decoration: BoxDecoration(
                            border: Border.all(
                              color: isSelected ? const Color(0xFFF59E0B) : const Color(0xFFDC2626),
                              width: isSelected ? 3.0 : 2.0,
                            ),
                            color: (isSelected ? const Color(0xFFF59E0B) : const Color(0xFFDC2626)).withValues(alpha: 0.20),
                          ),
                          child: Align(
                            alignment: Alignment.topLeft,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                              color: const Color(0xFFDC2626),
                              child: Text(
                                'Human: ${b['label'] ?? 'defect'}',
                                style: const TextStyle(fontSize: 9, color: Colors.white, fontWeight: FontWeight.w700),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                }
              }
            }

            return Stack(children: overlayWidgets);
          },
        ),
      ),
    );
  }

  Widget _buildBoxesSubsection({
    required String title,
    required Color color,
    required List<Map<String, dynamic>> boxes,
    required bool isAi,
    required Color titleColor,
    required Color subColor,
    required bool isDark,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(width: 8, height: 8, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
            const SizedBox(width: 6),
            Text(
              title,
              style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: color, letterSpacing: 0.4),
            ),
          ],
        ),
        const SizedBox(height: 6),
        if (boxes.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Text(
              isAi ? 'No AI prediction boxes recorded for this complaint.' : 'No human ground truth boxes drawn yet.',
              style: TextStyle(fontSize: 11.5, color: subColor, fontStyle: FontStyle.italic),
            ),
          )
        else
          ...boxes.asMap().entries.map((entry) {
            final idx = entry.key;
            final box = entry.value;
            final key = isAi ? 'ai_$idx' : (box['id'] ?? 'human_$idx');
            final isSelected = _selectedBoxKey == key;

            final classId = box['canonical_class_id'] ?? box['class_id'] ?? 0;
            final label = box['label'] ?? _kCanonicalClassNames[classId] ?? 'defect';
            final conf = box['confidence'];
            final coords = box['coordinates'] as List<dynamic>? ?? [0, 0, 0, 0];
            final coordStr = coords.map((c) => (c as num).toStringAsFixed(3)).join(', ');

            return InkWell(
              onTap: () => setState(() => _selectedBoxKey = key),
              borderRadius: BorderRadius.circular(8),
              child: Container(
                margin: const EdgeInsets.symmetric(vertical: 3),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: isSelected
                      ? const Color(0xFFF59E0B).withValues(alpha: isDark ? 0.20 : 0.12)
                      : (isDark ? const Color(0xFF1E293B) : const Color(0xFFF8FAFC)),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: isSelected ? const Color(0xFFF59E0B) : (isDark ? AppDarkColors.border : const Color(0xFFE2E8F0)),
                  ),
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        'Class $classId',
                        style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: color),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Text(
                                label,
                                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: titleColor),
                              ),
                              if (conf != null) ...[
                                const SizedBox(width: 6),
                                Text(
                                  '(${(conf * 100).toStringAsFixed(1)}%)',
                                  style: TextStyle(fontSize: 11, color: subColor, fontWeight: FontWeight.w600),
                                ),
                              ],
                              if (!isAi && box['id'] != null) ...[
                                const Spacer(),
                                Text(
                                  box['id'].toString(),
                                  style: TextStyle(fontSize: 9.5, color: subColor, fontFamily: 'monospace'),
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Box: [$coordStr]',
                            style: TextStyle(fontSize: 10.5, color: subColor, fontFamily: 'monospace'),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          }),
      ],
    );
  }

  Widget _buildAuditInfoCard(Color titleColor, Color subColor, bool isDark) {
    final audit = _verificationAudit ?? {};
    final verifiedBy = audit['verified_by'];
    final verifiedAt = audit['verified_at'];
    final action = audit['action'];
    final rejectionReason = audit['rejection_reason'];

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF162536) : const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: isDark ? AppDarkColors.border : const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'AUDIT TRAIL & VERIFICATION DETAILS',
            style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: subColor, letterSpacing: 0.4),
          ),
          const SizedBox(height: 6),
          _auditRow('Current Status', _annotationStatus, titleColor, subColor),
          if (action != null) _auditRow('Decision', action, titleColor, subColor),
          if (verifiedBy != null) _auditRow('Verified By', verifiedBy, titleColor, subColor),
          if (verifiedAt != null) _auditRow('Verified At', verifiedAt, titleColor, subColor),
          if (rejectionReason != null && rejectionReason.toString().isNotEmpty)
            _auditRow('Rejection Reason', rejectionReason.toString(), const Color(0xFFDC2626), subColor),
          if (_annotationHistory != null && _annotationHistory!.isNotEmpty)
            _auditRow('Revision Count', '${_annotationHistory!.length} prior version(s)', titleColor, subColor),
        ],
      ),
    );
  }

  Widget _buildEligibilityCard(Color titleColor, Color subColor, bool isDark) {
    final eligibility = _datasetEligibility ?? {};
    final isEligible = eligibility['eligible'] == true;
    final reasons = eligibility['reasons'] as List<dynamic>? ?? [];

    final badgeColor = isEligible ? const Color(0xFF10B981) : const Color(0xFFF59E0B);

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: badgeColor.withValues(alpha: isDark ? 0.15 : 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: badgeColor.withValues(alpha: 0.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                isEligible ? Icons.verified_rounded : Icons.info_outline_rounded,
                size: 16,
                color: badgeColor,
              ),
              const SizedBox(width: 6),
              Text(
                isEligible ? 'EXPORT ELIGIBLE (Retraining Qualified)' : 'DATASET RETRAINING ELIGIBILITY',
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: badgeColor, letterSpacing: 0.4),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            isEligible
                ? 'Passed all 7 dataset criteria: Verified status, valid geometry, canonical classes, image integrity, and provenance.'
                : 'Not yet qualified for training export. Prerequisites: Approved status by authorized reviewer and passing dataset geometry/provenance checks.',
            style: TextStyle(fontSize: 11.5, color: isDark ? AppDarkColors.textPrimary : _kTextDark),
          ),
          if (reasons.isNotEmpty) ...[
            const SizedBox(height: 6),
            ...reasons.map(
              (r) => Text('• $r', style: TextStyle(fontSize: 10.5, color: subColor)),
            ),
          ],
        ],
      ),
    );
  }

  Widget _auditRow(String label, String value, Color titleColor, Color subColor) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2.0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 120,
            child: Text(label, style: TextStyle(fontSize: 11, color: subColor, fontWeight: FontWeight.w500)),
          ),
          Expanded(
            child: Text(value, style: TextStyle(fontSize: 11.5, color: titleColor, fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
  }

  // ============================================================================
  // PRESERVED COMPLAINT INFO, AI ANALYSIS, HUMAN ML LABEL & BANNER WIDGETS
  // ============================================================================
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
            _activeComplaintId,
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
                      : '$baseUrl/complaints/$_activeComplaintId/image',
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
          if (_loadingAnnotations) ...[
            const SizedBox(height: 8),
            const LinearProgressIndicator(minHeight: 2),
          ],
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

  Widget _buildVerificationActionBanner(String message, bool isDark) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF1B7A3E).withValues(alpha: isDark ? 0.20 : 0.12),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFF1B7A3E), width: 1.5),
      ),
      child: Row(
        children: [
          const Icon(Icons.verified_rounded, color: Color(0xFF1B7A3E), size: 24),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Annotation Decision Persisted',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: Color(0xFF1B7A3E)),
                ),
                const SizedBox(height: 2),
                Text(
                  message,
                  style: TextStyle(fontSize: 12.5, color: isDark ? AppDarkColors.textPrimary : _kTextDark),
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
