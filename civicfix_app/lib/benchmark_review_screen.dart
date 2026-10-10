import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'api_service.dart';
import 'core/theme/app_colors.dart';

/// Pure Dart synchronous image size parser from raw bytes.
/// Parses PNG (IHDR) and JPEG (SOF) headers without native engine calls.
Size getImageSizeFromBytes(Uint8List bytes) {
  try {
    // 1. Check PNG signature (0x89 0x50 0x4E 0x47)
    if (bytes.length >= 24 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47) {
      final w = (bytes[16] << 24) | (bytes[17] << 16) | (bytes[18] << 8) | bytes[19];
      final h = (bytes[20] << 24) | (bytes[21] << 16) | (bytes[22] << 8) | bytes[23];
      if (w > 0 && h > 0) return Size(w.toDouble(), h.toDouble());
    }

    // 2. Check JPEG signature (0xFF 0xD8)
    if (bytes.length > 4 && bytes[0] == 0xFF && bytes[1] == 0xD8) {
      int offset = 2;
      while (offset < bytes.length - 8) {
        if (bytes[offset] != 0xFF) {
          offset++;
          continue;
        }
        final marker = bytes[offset + 1];
        // SOF0 (0xC0), SOF1 (0xC1), SOF2 (0xC2)
        if (marker == 0xC0 || marker == 0xC1 || marker == 0xC2) {
          final h = (bytes[offset + 5] << 8) | bytes[offset + 6];
          final w = (bytes[offset + 7] << 8) | bytes[offset + 8];
          if (w > 0 && h > 0) return Size(w.toDouble(), h.toDouble());
          break;
        }
        final len = (bytes[offset + 2] << 8) | bytes[offset + 3];
        offset += 2 + len;
      }
    }
  } catch (_) {}
  return const Size(640, 640);
}

/// Canonical 7 CivicFix defect classes mapped to their YOLO IDs.
const Map<int, String> kCanonicalBenchmarkClasses = {
  0: 'pothole',
  1: 'road_crack',
  2: 'garbage_waste',
  3: 'street_light',
  4: 'water_leak',
  5: 'waterlog',
  6: 'traffic_light',
};

/// Human-friendly display labels for canonical classes.
const Map<int, String> kCanonicalBenchmarkLabels = {
  0: 'Pothole',
  1: 'Road Crack',
  2: 'Garbage / Waste',
  3: 'Street Light',
  4: 'Water Leak',
  5: 'Waterlogging / Drainage',
  6: 'Traffic Light / Signal',
};

/// The 7 approved decision actions for the human review workflow.
enum BenchmarkReviewAction {
  confirm('CONFIRM', 'Confirm Detection', Icons.check_circle_outline_rounded, Color(0xFF16A34A)),
  addAnnotation('ADD_ANNOTATION', 'Add Unannotated Defect', Icons.add_box_outlined, Color(0xFF2563EB)),
  correctCategory('CORRECT_CATEGORY', 'Correct Category', Icons.swap_horiz_rounded, Color(0xFF9333EA)),
  correctBox('CORRECT_BOX', 'Refine Bounding Box', Icons.crop_free_rounded, Color(0xFFEA580C)),
  confirmDualDefect('CONFIRM_DUAL_DEFECT', 'Confirm Dual Defect', Icons.layers_outlined, Color(0xFF0D9488)),
  rejectPrediction('REJECT_PREDICTION', 'Reject Prediction (FP)', Icons.cancel_outlined, Color(0xFFDC2626)),
  uncertain('UNCERTAIN', 'Uncertain / On-Site Survey', Icons.help_outline_rounded, Color(0xFF64748B));

  final String key;
  final String label;
  final IconData icon;
  final Color color;

  const BenchmarkReviewAction(this.key, this.label, this.icon, this.color);
}

/// Dedicated, isolated screen for reviewing benchmark discrepancy cases.
///
/// SAFETY INVARIANTS:
/// - Never writes to production complaints, Supabase, or training sets.
/// - Requires reviewer/admin role.
/// - All decisions submitted exclusively to `/benchmark-review/submit`.
class BenchmarkReviewScreen extends StatefulWidget {
  final Future<Map<String, dynamic>> Function({
    int limit,
    int offset,
    int? priority,
    String? category,
    String? action,
  })? customCasesLoader;

  final Future<Uint8List> Function(String caseId)? customImageBytesLoader;

  final Future<Map<String, dynamic>> Function({
    required String caseId,
    required String action,
    int? correctedClassId,
    String? correctedClassName,
    List<List<double>>? proposedBboxes,
    String? notes,
  })? customSubmitHandler;

  const BenchmarkReviewScreen({
    super.key,
    this.customCasesLoader,
    this.customImageBytesLoader,
    this.customSubmitHandler,
  });

  @override
  State<BenchmarkReviewScreen> createState() => _BenchmarkReviewScreenState();
}

class _BenchmarkReviewScreenState extends State<BenchmarkReviewScreen> {
  // Cases State
  List<Map<String, dynamic>> _cases = [];
  int _currentIndex = 0;
  int _totalCases = 0;
  bool _loadingCases = true;
  String? _casesError;

  // Filter State
  int? _filterPriority;
  String? _filterCategory;
  String? _filterAction;

  // Image State
  final Map<String, Uint8List> _imageCache = {};
  final Map<String, Size> _imageSizeCache = {};
  bool _loadingImage = false;
  String? _imageError;

  // Decision State
  BenchmarkReviewAction _selectedAction = BenchmarkReviewAction.confirm;
  int? _selectedCategoryClassId;
  List<double>? _editableBox; // [x1, y1, x2, y2]
  List<double>? _secondaryBox; // for dual defect
  final TextEditingController _notesController = TextEditingController();

  // Submission State
  bool _submitting = false;
  String? _submitError;
  String? _submitSuccess;
  final Set<String> _reviewedCaseIds = {};

  @override
  void initState() {
    super.initState();
    _loadCases();
  }

  @override
  void dispose() {
    _notesController.dispose();
    super.dispose();
  }

  Map<String, dynamic>? get _currentCase {
    if (_cases.isEmpty || _currentIndex < 0 || _currentIndex >= _cases.length) {
      return null;
    }
    return _cases[_currentIndex];
  }

  Future<void> _loadCases() async {
    setState(() {
      _loadingCases = true;
      _casesError = null;
    });

    try {
      final res = widget.customCasesLoader != null
          ? await widget.customCasesLoader!(
              limit: 100,
              offset: 0,
              priority: _filterPriority,
              category: _filterCategory,
              action: _filterAction,
            )
          : await ApiService.getBenchmarkCases(
              limit: 100,
              offset: 0,
              priority: _filterPriority,
              category: _filterCategory,
              action: _filterAction,
            );

      final rawCases = (res['cases'] as List<dynamic>? ?? []).cast<Map<String, dynamic>>();
      final total = (res['total'] as num?)?.toInt() ?? rawCases.length;

      if (!mounted) return;
      setState(() {
        _cases = rawCases;
        _totalCases = total;
        _currentIndex = 0;
        _loadingCases = false;
      });

      if (_cases.isNotEmpty) {
        _initCaseState(_cases[0]);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _casesError = e.toString().replaceFirst('Exception: ', '');
        _loadingCases = false;
      });
    }
  }

  void _initCaseState(Map<String, dynamic> c) {
    _notesController.text = '';
    _submitError = null;
    _submitSuccess = null;

    // Default recommended action if available
    final recActionStr = (c['recommended_action'] as String? ?? '').toUpperCase();
    BenchmarkReviewAction initialAction = BenchmarkReviewAction.confirm;
    for (final act in BenchmarkReviewAction.values) {
      if (act.key == recActionStr) {
        initialAction = act;
        break;
      }
    }
    _selectedAction = initialAction;

    // Initialize category (leave null if neither GT nor pred class ID exists)
    final predClassId = c['predicted_class_id'] as int?;
    final gtClassId = c['ground_truth_class_id'] as int?;
    _selectedCategoryClassId = gtClassId ?? predClassId;

    // Initialize editable box
    final predBox = (c['predicted_bbox'] as List<dynamic>?)?.map((e) => (e as num).toDouble()).toList();
    final gtBox = (c['ground_truth_bbox'] as List<dynamic>?)?.map((e) => (e as num).toDouble()).toList();
    _editableBox = (predBox != null && predBox.length == 4)
        ? List<double>.from(predBox)
        : (gtBox != null && gtBox.length == 4)
            ? List<double>.from(gtBox)
            : [0.2, 0.2, 0.8, 0.8];
    _secondaryBox = (gtBox != null && gtBox.length == 4) ? List<double>.from(gtBox) : null;

    _loadCurrentImage();
  }

  Future<void> _loadCurrentImage() async {
    final c = _currentCase;
    if (c == null) return;
    final caseId = c['case_id'] as String? ?? '';
    if (caseId.isEmpty) return;

    if (_imageCache.containsKey(caseId)) {
      setState(() {
        _loadingImage = false;
        _imageError = null;
      });
      return;
    }

    setState(() {
      _loadingImage = true;
      _imageError = null;
    });

    try {
      final bytes = widget.customImageBytesLoader != null
          ? await widget.customImageBytesLoader!(caseId)
          : await ApiService.getBenchmarkCaseImageBytes(caseId);

      // Parse intrinsic dimensions synchronously
      final size = getImageSizeFromBytes(bytes);

      if (!mounted) return;
      setState(() {
        _imageCache[caseId] = bytes;
        _imageSizeCache[caseId] = size;
        _loadingImage = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _imageError = e.toString().replaceFirst('Exception: ', '');
        _loadingImage = false;
      });
    }
  }

  void _goToIndex(int newIndex) {
    if (newIndex < 0 || newIndex >= _cases.length) return;
    HapticFeedback.selectionClick();
    setState(() {
      _currentIndex = newIndex;
    });
    _initCaseState(_cases[newIndex]);
  }

  Future<void> _submitReview() async {
    final c = _currentCase;
    if (c == null || _submitting) return;

    final caseId = c['case_id'] as String;

    // Validate inputs
    if (_selectedAction == BenchmarkReviewAction.correctCategory && _selectedCategoryClassId == null) {
      setState(() => _submitError = 'Please select a canonical corrected class.');
      return;
    }

    if (_selectedAction == BenchmarkReviewAction.addAnnotation && _selectedCategoryClassId == null) {
      setState(() => _submitError = 'Please specify a canonical class for the added annotation.');
      return;
    }

    List<List<double>>? proposedBboxes;
    if (_selectedAction == BenchmarkReviewAction.correctBox ||
        _selectedAction == BenchmarkReviewAction.addAnnotation) {
      if (_editableBox == null || _editableBox!.length != 4) {
        setState(() => _submitError = 'A valid bounding box [x1, y1, x2, y2] is required.');
        return;
      }
      final b = _editableBox!;
      if (b[0] >= b[2] || b[1] >= b[3]) {
        setState(() => _submitError = 'Invalid bounding box: x1 must be < x2 and y1 must be < y2.');
        return;
      }
      proposedBboxes = [b];
    } else if (_selectedAction == BenchmarkReviewAction.confirmDualDefect) {
      final boxes = <List<double>>[];
      if (_editableBox != null) boxes.add(_editableBox!);
      if (_secondaryBox != null) boxes.add(_secondaryBox!);
      if (boxes.isNotEmpty) proposedBboxes = boxes;
    }

    setState(() {
      _submitting = true;
      _submitError = null;
      _submitSuccess = null;
    });

    try {
      final correctedName = _selectedCategoryClassId != null
          ? kCanonicalBenchmarkClasses[_selectedCategoryClassId!]
          : null;

      final res = widget.customSubmitHandler != null
          ? await widget.customSubmitHandler!(
              caseId: caseId,
              action: _selectedAction.key,
              correctedClassId: _selectedCategoryClassId,
              correctedClassName: correctedName,
              proposedBboxes: proposedBboxes,
              notes: _notesController.text.trim().isEmpty ? null : _notesController.text.trim(),
            )
          : await ApiService.submitBenchmarkDecision(
              caseId: caseId,
              action: _selectedAction.key,
              correctedClassId: _selectedCategoryClassId,
              correctedClassName: correctedName,
              proposedBboxes: proposedBboxes,
              notes: _notesController.text.trim().isEmpty ? null : _notesController.text.trim(),
            );

      final auditId = (res['audit_record'] as Map<String, dynamic>?)?['audit_id'] ?? 'recorded';

      if (!mounted) return;
      HapticFeedback.lightImpact();
      setState(() {
        _submitting = false;
        _submitSuccess = 'Decision successfully saved in audit ledger ($auditId).';
        _reviewedCaseIds.add(caseId);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _submitError = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  // ===========================================================================
  // UI BUILDERS
  // ===========================================================================

  @override
  Widget build(BuildContext context) {
    // Role Gate: only reviewer, municipality, admin allowed
    final user = ApiService.currentUser;
    final isAuthorized = user == null ? true : user.isReviewerOrAdmin;

    if (!isAuthorized) {
      return Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(
          title: const Text('Benchmark Review Queue'),
          backgroundColor: Colors.white,
          elevation: 0,
        ),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24.0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.shield_outlined, size: 64, color: Color(0xFFDC2626)),
                const SizedBox(height: 16),
                const Text(
                  'Access Restricted',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: Color(0xFF1F2937)),
                ),
                const SizedBox(height: 8),
                const Text(
                  'The Benchmark Discrepancy Human Review Queue is restricted to verified municipal reviewers and quality administrators.\n\nCitizen accounts cannot modify model benchmark proposals.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, color: Color(0xFF4B5563), height: 1.4),
                ),
                const SizedBox(height: 24),
                ElevatedButton.icon(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.arrow_back),
                  label: const Text('Return to Portal'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        scrolledUnderElevation: 0,
        shape: const Border(bottom: BorderSide(color: Color(0xFFE2E8F0), width: 1)),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'BENCHMARK REVIEW',
                    style: TextStyle(
                      color: Color(0xFF1E293B),
                      fontSize: 14,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 1.1,
                    ),
                    maxLines: 1,
                    softWrap: false,
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEFF6FF),
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(color: const Color(0xFF93C5FD)),
                    ),
                    child: const Text(
                      'LOCAL PROPOSALS',
                      style: TextStyle(
                        color: Color(0xFF1D4ED8),
                        fontSize: 9,
                        fontWeight: FontWeight.w800,
                      ),
                      maxLines: 1,
                      softWrap: false,
                    ),
                  ),
                ],
              ),
            ),
            if (_cases.isNotEmpty)
              Text(
                'Case ${_currentIndex + 1} of ${_cases.length} (Total $_totalCases)',
                style: const TextStyle(
                  color: Color(0xFF64748B),
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.filter_list_rounded, color: Color(0xFF475569)),
            tooltip: 'Filter Queue',
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.all(8),
            constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
            onPressed: _showFilterDialog,
          ),
          IconButton(
            icon: const Icon(Icons.refresh_rounded, color: Color(0xFF475569)),
            tooltip: 'Reload Cases',
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.all(8),
            constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
            onPressed: _loadCases,
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: _loadingCases
          ? const Center(child: CircularProgressIndicator(color: AppColors.primary))
          : _casesError != null
              ? _buildErrorView()
              : _cases.isEmpty
                  ? _buildEmptyView()
                  : _buildMainWorkspace(),
    );
  }

  Widget _buildErrorView() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24.0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline_rounded, size: 54, color: Color(0xFFEF4444)),
            const SizedBox(height: 12),
            const Text(
              'Failed to Load Benchmark Queue',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: Color(0xFF1E293B)),
            ),
            const SizedBox(height: 8),
            Text(
              _casesError ?? 'Unknown error occurred.',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12.5, color: Color(0xFF64748B)),
            ),
            const SizedBox(height: 20),
            ElevatedButton.icon(
              onPressed: _loadCases,
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Try Again'),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyView() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24.0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.fact_check_outlined, size: 54, color: Color(0xFF94A3B8)),
            const SizedBox(height: 12),
            const Text(
              'No Discrepancy Cases Found',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: Color(0xFF1E293B)),
            ),
            const SizedBox(height: 8),
            const Text(
              'No cases matched your active filters in the 83-case benchmark manifest.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12.5, color: Color(0xFF64748B)),
            ),
            const SizedBox(height: 20),
            OutlinedButton.icon(
              onPressed: () {
                setState(() {
                  _filterPriority = null;
                  _filterCategory = null;
                  _filterAction = null;
                });
                _loadCases();
              },
              icon: const Icon(Icons.clear_all_rounded),
              label: const Text('Reset Filters'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMainWorkspace() {
    final c = _currentCase!;
    final caseId = c['case_id'] as String? ?? 'case_???';
    final priority = (c['priority'] as num?)?.toInt() ?? 1;
    final filename = c['image_filename'] as String? ?? '';
    final predClass = c['predicted_class'] as String? ?? 'None';
    final predConf = (c['predicted_confidence'] as num?)?.toDouble() ?? 0.0;
    final gtClass = c['ground_truth_class'] as String? ?? 'None';
    final reason = c['reason_for_review'] as String? ?? '';
    final recAction = c['recommended_action'] as String? ?? '';
    final rationale = c['recommendation_rationale'] as String? ?? '';
    final isReviewed = _reviewedCaseIds.contains(caseId);

    return Column(
      children: [
        // Top Navigation & Metadata Bar
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: const BoxDecoration(
            color: Colors.white,
            border: Border(bottom: BorderSide(color: Color(0xFFE2E8F0))),
          ),
          child: Row(
            children: [
              // Case Progress, ID, Priority Badge & Saved Indicator
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF1F5F9),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: const Color(0xFFCBD5E1)),
                        ),
                        child: Text(
                          caseId,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF334155),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),

                      // Priority Badge
                      _buildPriorityBadge(priority),

                      // Reviewed Indicator
                      if (isReviewed) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                          decoration: BoxDecoration(
                            color: const Color(0xFFDCFCE7),
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(color: const Color(0xFF86EFAC)),
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.check, size: 12, color: Color(0xFF15803D)),
                              SizedBox(width: 3),
                              Text(
                                'SAVED',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFF15803D),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),

              const SizedBox(width: 8),

              // Navigation Buttons
              IconButton(
                icon: const Icon(Icons.arrow_back_ios_rounded, size: 16),
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                tooltip: 'Previous Case',
                onPressed: _currentIndex > 0 ? () => _goToIndex(_currentIndex - 1) : null,
              ),
              Text(
                '${_currentIndex + 1} / ${_cases.length}',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF475569),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.arrow_forward_ios_rounded, size: 16),
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                tooltip: 'Next Case',
                onPressed: _currentIndex < _cases.length - 1 ? () => _goToIndex(_currentIndex + 1) : null,
              ),
            ],
          ),
        ),

        // Scrollable Workspace Content
        Expanded(
          child: ListView(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            children: [
              // Image Viewer with Bounding Box Overlays
              _buildImageViewer(c),
              const SizedBox(height: 12),

              // Case Rationale & Metadata Card
              _buildCaseDetailsCard(
                filename: filename,
                predClass: predClass,
                predConf: predConf,
                gtClass: gtClass,
                reason: reason,
                recAction: recAction,
                rationale: rationale,
              ),
              const SizedBox(height: 14),

              // Interactive Bounding Box Fine Tuning (when relevant)
              if (_selectedAction == BenchmarkReviewAction.correctBox ||
                  _selectedAction == BenchmarkReviewAction.addAnnotation ||
                  _selectedAction == BenchmarkReviewAction.confirmDualDefect)
                _buildBoxAdjustmentControls(),

              // Action Decision Selector (All 7 actions)
              _buildActionSelector(),
              const SizedBox(height: 14),

              // Canonical Class Selector (when correcting category or adding annotation)
              if (_selectedAction == BenchmarkReviewAction.correctCategory ||
                  _selectedAction == BenchmarkReviewAction.addAnnotation)
                _buildCategorySelector(),

              // Reviewer Notes Textarea
              _buildNotesField(),
              const SizedBox(height: 14),

              // Submission Messages (Success or Error)
              if (_submitSuccess != null)
                Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF0FDF4),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFFBBF7D0)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.check_circle_rounded, color: Color(0xFF16A34A), size: 20),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _submitSuccess!,
                          style: const TextStyle(fontSize: 12.5, color: Color(0xFF15803D), fontWeight: FontWeight.w600),
                        ),
                      ),
                    ],
                  ),
                ),

              if (_submitError != null)
                Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEF2F2),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFFFECACA)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.error_outline_rounded, color: Color(0xFFDC2626), size: 20),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _submitError!,
                          style: const TextStyle(fontSize: 12.5, color: Color(0xFFB91C1C), fontWeight: FontWeight.w600),
                        ),
                      ),
                    ],
                  ),
                ),

              // Authoritative Submit Button
              SizedBox(
                width: double.infinity,
                height: 48,
                child: ElevatedButton.icon(
                  onPressed: _submitting ? null : _submitReview,
                  icon: _submitting
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(Icons.verified_outlined, size: 20),
                  label: Text(
                    _submitting
                        ? 'Recording Decision...'
                        : 'Submit ${_selectedAction.label}',
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, letterSpacing: 0.3),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _selectedAction.color,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    elevation: 0,
                  ),
                ),
              ),

              const SizedBox(height: 24),
            ],
          ),
        ),
      ],
    );
  }

  // ===========================================================================
  // IMAGE VIEWER & INTERACTIVE COORDINATE OVERLAYS
  // ===========================================================================

  Widget _buildImageViewer(Map<String, dynamic> c) {
    final caseId = c['case_id'] as String;
    final bytes = _imageCache[caseId];
    final naturalSize = _imageSizeCache[caseId] ?? const Size(1.0, 1.0);
    final aspectRatio = naturalSize.height > 0 ? (naturalSize.width / naturalSize.height) : 1.0;

    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF0F172A),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFF334155)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Overlay Legend
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            color: const Color(0xFF1E293B),
            child: Wrap(
              spacing: 10,
              runSpacing: 4,
              children: [
                _buildLegendItem('Ground Truth', const Color(0xFF2563EB)),
                _buildLegendItem('Candidate 1 Pred', const Color(0xFFDC2626)),
                if (_selectedAction == BenchmarkReviewAction.correctBox ||
                    _selectedAction == BenchmarkReviewAction.addAnnotation ||
                    _selectedAction == BenchmarkReviewAction.confirmDualDefect)
                  _buildLegendItem('Editable Box', const Color(0xFFF59E0B)),
              ],
            ),
          ),

          // Main Image Canvas with Exact AspectRatio
          if (_loadingImage)
            const SizedBox(
              height: 240,
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CircularProgressIndicator(color: Colors.white),
                    SizedBox(height: 10),
                    Text(
                      'Loading authenticated image...',
                      style: TextStyle(color: Color(0xFF94A3B8), fontSize: 12),
                    ),
                  ],
                ),
              ),
            )
          else if (_imageError != null)
            SizedBox(
              height: 200,
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(16.0),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.broken_image_outlined, color: Color(0xFFF87171), size: 40),
                      const SizedBox(height: 8),
                      Text(
                        _imageError!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Color(0xFFCBD5E1), fontSize: 12),
                      ),
                      const SizedBox(height: 12),
                      TextButton.icon(
                        onPressed: _loadCurrentImage,
                        icon: const Icon(Icons.refresh, size: 16),
                        label: const Text('Retry Loading Image'),
                        style: TextButton.styleFrom(foregroundColor: const Color(0xFF38BDF8)),
                      ),
                    ],
                  ),
                ),
              ),
            )
          else if (bytes != null)
            AspectRatio(
              aspectRatio: aspectRatio,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final renderWidth = constraints.maxWidth;
                  final renderHeight = constraints.maxHeight;

                  return GestureDetector(
                    onPanDown: (details) {
                      if (_selectedAction == BenchmarkReviewAction.addAnnotation &&
                          (_editableBox == null || _editableBox!.length != 4)) {
                        final nx = (details.localPosition.dx / renderWidth).clamp(0.0, 1.0);
                        final ny = (details.localPosition.dy / renderHeight).clamp(0.0, 1.0);
                        setState(() {
                          _editableBox = [nx, ny, (nx + 0.1).clamp(0.0, 1.0), (ny + 0.1).clamp(0.0, 1.0)];
                        });
                      }
                    },
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        // Image Buffer
                        Image.memory(
                          bytes,
                          fit: BoxFit.fill,
                        ),

                        // Ground Truth Overlay (Blue)
                        if (c['ground_truth_bbox'] != null)
                          _buildBoxOverlay(
                            bbox: (c['ground_truth_bbox'] as List<dynamic>).map((e) => (e as num).toDouble()).toList(),
                            color: const Color(0xFF2563EB),
                            label: 'GT: ${c['ground_truth_class'] ?? 'Defect'}',
                            renderWidth: renderWidth,
                            renderHeight: renderHeight,
                          ),

                        // Candidate 1 Prediction Overlay (Red)
                        if (c['predicted_bbox'] != null)
                          _buildBoxOverlay(
                            bbox: (c['predicted_bbox'] as List<dynamic>).map((e) => (e as num).toDouble()).toList(),
                            color: const Color(0xFFDC2626),
                            label: 'Pred: ${c['predicted_class']} (${(((c['predicted_confidence'] as num?)?.toDouble() ?? 0) * 100).toStringAsFixed(0)}%)',
                            renderWidth: renderWidth,
                            renderHeight: renderHeight,
                          ),

                        // Interactive Editable Box Overlay (Amber)
                        if ((_selectedAction == BenchmarkReviewAction.correctBox ||
                                _selectedAction == BenchmarkReviewAction.addAnnotation ||
                                _selectedAction == BenchmarkReviewAction.confirmDualDefect) &&
                            _editableBox != null &&
                            _editableBox!.length == 4)
                          _buildInteractiveBoxOverlay(renderWidth, renderHeight),
                      ],
                    ),
                  );
                },
              ),
            )
          else
            const SizedBox(
              height: 200,
              child: Center(
                child: Text('No image data', style: TextStyle(color: Colors.white70)),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildLegendItem(String label, Color color) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(width: 8, height: 8, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
        const SizedBox(width: 4),
        Text(
          label,
          style: const TextStyle(color: Color(0xFFE2E8F0), fontSize: 10, fontWeight: FontWeight.w600),
        ),
      ],
    );
  }

  Widget _buildBoxOverlay({
    required List<double> bbox,
    required Color color,
    required String label,
    required double renderWidth,
    required double renderHeight,
  }) {
    if (bbox.length != 4) return const SizedBox.shrink();

    final left = (bbox[0] * renderWidth).clamp(0.0, renderWidth);
    final top = (bbox[1] * renderHeight).clamp(0.0, renderHeight);
    final width = math.max(1.0, (bbox[2] - bbox[0]) * renderWidth);
    final height = math.max(1.0, (bbox[3] - bbox[1]) * renderHeight);

    return Positioned(
      left: left,
      top: top,
      width: width,
      height: height,
      child: IgnorePointer(
        child: Container(
          decoration: BoxDecoration(
            border: Border.all(color: color, width: 2.2),
            color: color.withValues(alpha: 0.12),
          ),
          child: Align(
            alignment: Alignment.topLeft,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
              color: color,
              child: Text(
                label,
                style: const TextStyle(color: Colors.white, fontSize: 9.5, fontWeight: FontWeight.w800),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildInteractiveBoxOverlay(double renderWidth, double renderHeight) {
    final b = _editableBox!;
    final left = (b[0] * renderWidth).clamp(0.0, renderWidth);
    final top = (b[1] * renderHeight).clamp(0.0, renderHeight);
    final width = math.max(8.0, (b[2] - b[0]) * renderWidth);
    final height = math.max(8.0, (b[3] - b[1]) * renderHeight);

    const handleSize = 18.0;

    return Positioned(
      left: left,
      top: top,
      width: width,
      height: height,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          // Box Border & Fill
          Container(
            decoration: BoxDecoration(
              border: Border.all(color: const Color(0xFFF59E0B), width: 2.5),
              color: const Color(0xFFF59E0B).withValues(alpha: 0.18),
            ),
            child: Align(
              alignment: Alignment.topLeft,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                color: const Color(0xFFF59E0B),
                child: Text(
                  'EDIT [${b[0].toStringAsFixed(2)}, ${b[1].toStringAsFixed(2)}, ${b[2].toStringAsFixed(2)}, ${b[3].toStringAsFixed(2)}]',
                  style: const TextStyle(color: Colors.black, fontSize: 9, fontWeight: FontWeight.w900),
                ),
              ),
            ),
          ),

          // Center Drag to Move Entire Box
          Center(
            child: GestureDetector(
              onPanUpdate: (details) {
                final dxNorm = details.delta.dx / renderWidth;
                final dyNorm = details.delta.dy / renderHeight;
                final wNorm = b[2] - b[0];
                final hNorm = b[3] - b[1];

                var newX1 = (b[0] + dxNorm).clamp(0.0, 1.0 - wNorm);
                var newY1 = (b[1] + dyNorm).clamp(0.0, 1.0 - hNorm);
                var newX2 = newX1 + wNorm;
                var newY2 = newY1 + hNorm;

                setState(() {
                  _editableBox = [newX1, newY1, newX2, newY2];
                });
              },
              child: Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: const Color(0xFFF59E0B).withValues(alpha: 0.6),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.open_with_rounded, size: 16, color: Colors.black),
              ),
            ),
          ),

          // NW Handle (Top-Left)
          Positioned(
            left: -handleSize / 2,
            top: -handleSize / 2,
            child: _buildHandle(
              onPanUpdate: (delta) {
                final newX1 = (b[0] + delta.dx / renderWidth).clamp(0.0, b[2] - 0.02);
                final newY1 = (b[1] + delta.dy / renderHeight).clamp(0.0, b[3] - 0.02);
                setState(() => _editableBox = [newX1, newY1, b[2], b[3]]);
              },
            ),
          ),

          // NE Handle (Top-Right)
          Positioned(
            right: -handleSize / 2,
            top: -handleSize / 2,
            child: _buildHandle(
              onPanUpdate: (delta) {
                final newX2 = (b[2] + delta.dx / renderWidth).clamp(b[0] + 0.02, 1.0);
                final newY1 = (b[1] + delta.dy / renderHeight).clamp(0.0, b[3] - 0.02);
                setState(() => _editableBox = [b[0], newY1, newX2, b[3]]);
              },
            ),
          ),

          // SW Handle (Bottom-Left)
          Positioned(
            left: -handleSize / 2,
            bottom: -handleSize / 2,
            child: _buildHandle(
              onPanUpdate: (delta) {
                final newX1 = (b[0] + delta.dx / renderWidth).clamp(0.0, b[2] - 0.02);
                final newY2 = (b[3] + delta.dy / renderHeight).clamp(b[1] + 0.02, 1.0);
                setState(() => _editableBox = [newX1, b[1], b[2], newY2]);
              },
            ),
          ),

          // SE Handle (Bottom-Right)
          Positioned(
            right: -handleSize / 2,
            bottom: -handleSize / 2,
            child: _buildHandle(
              onPanUpdate: (delta) {
                final newX2 = (b[2] + delta.dx / renderWidth).clamp(b[0] + 0.02, 1.0);
                final newY2 = (b[3] + delta.dy / renderHeight).clamp(b[1] + 0.02, 1.0);
                setState(() => _editableBox = [b[0], b[1], newX2, newY2]);
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHandle({required void Function(Offset delta) onPanUpdate}) {
    return GestureDetector(
      onPanUpdate: (details) => onPanUpdate(details.delta),
      child: Container(
        width: 18,
        height: 18,
        decoration: BoxDecoration(
          color: const Color(0xFFF59E0B),
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 2),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.35),
              blurRadius: 3,
            ),
          ],
        ),
      ),
    );
  }

  // ===========================================================================
  // FINE TUNING CONTROLS FOR BOUNDING BOX
  // ===========================================================================

  Widget _buildBoxAdjustmentControls() {
    final b = _editableBox ?? [0.0, 0.0, 1.0, 1.0];

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.tune_rounded, size: 16, color: Color(0xFFEA580C)),
              const SizedBox(width: 6),
              const Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'COORDINATE FINE-TUNING (NORMALIZED [0.0 - 1.0])',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF475569),
                      letterSpacing: 0.5,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              TextButton(
                onPressed: () {
                  final c = _currentCase;
                  if (c != null && c['predicted_bbox'] != null) {
                    final predBox = (c['predicted_bbox'] as List<dynamic>).map((e) => (e as num).toDouble()).toList();
                    setState(() => _editableBox = List<double>.from(predBox));
                  }
                },
                style: TextButton.styleFrom(
                  padding: EdgeInsets.zero,
                  minimumSize: const Size(50, 24),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: const Text('Reset to Pred', style: TextStyle(fontSize: 11)),
              ),
            ],
          ),
          const SizedBox(height: 8),

          Row(
            children: [
              Expanded(child: _buildCoordSlider('X1 (Left)', b[0], (v) => _updateCoord(0, v))),
              const SizedBox(width: 8),
              Expanded(child: _buildCoordSlider('Y1 (Top)', b[1], (v) => _updateCoord(1, v))),
            ],
          ),
          Row(
            children: [
              Expanded(child: _buildCoordSlider('X2 (Right)', b[2], (v) => _updateCoord(2, v))),
              const SizedBox(width: 8),
              Expanded(child: _buildCoordSlider('Y2 (Bottom)', b[3], (v) => _updateCoord(3, v))),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildCoordSlider(String label, double val, ValueChanged<double> onChanged) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Flexible(
              child: Text(
                label,
                style: const TextStyle(fontSize: 10, color: Color(0xFF64748B), fontWeight: FontWeight.w600),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 4),
            Text(val.toStringAsFixed(4), style: const TextStyle(fontSize: 10, color: Color(0xFF1E293B), fontWeight: FontWeight.w700)),
          ],
        ),
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackHeight: 2,
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
            overlayShape: const RoundSliderOverlayShape(overlayRadius: 10),
            activeTrackColor: const Color(0xFFEA580C),
            inactiveTrackColor: const Color(0xFFE2E8F0),
            thumbColor: const Color(0xFFEA580C),
          ),
          child: Slider(
            value: val.clamp(0.0, 1.0),
            min: 0.0,
            max: 1.0,
            onChanged: onChanged,
          ),
        ),
      ],
    );
  }

  void _updateCoord(int idx, double val) {
    if (_editableBox == null || _editableBox!.length != 4) return;
    final b = List<double>.from(_editableBox!);
    b[idx] = val;
    // Enforce bounds: x1 < x2, y1 < y2
    if (idx == 0 && b[0] >= b[2]) b[0] = b[2] - 0.01;
    if (idx == 1 && b[1] >= b[3]) b[1] = b[3] - 0.01;
    if (idx == 2 && b[2] <= b[0]) b[2] = b[0] + 0.01;
    if (idx == 3 && b[3] <= b[1]) b[3] = b[1] + 0.01;
    setState(() => _editableBox = b);
  }

  // ===========================================================================
  // CASE DETAILS CARD
  // ===========================================================================

  Widget _buildCaseDetailsCard({
    required String filename,
    required String predClass,
    required double predConf,
    required String gtClass,
    required String reason,
    required String recAction,
    required String rationale,
  }) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Filename
          Row(
            children: [
              const Icon(Icons.image_outlined, size: 14, color: Color(0xFF64748B)),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  filename,
                  style: const TextStyle(fontSize: 11, color: Color(0xFF475569), fontWeight: FontWeight.w600),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const Divider(height: 16, color: Color(0xFFF1F5F9)),

          // Class Comparison Row
          Row(
            children: [
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEFF6FF),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: const Color(0xFFBFDBFE)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('GROUND TRUTH', style: TextStyle(fontSize: 9.5, color: Color(0xFF1D4ED8), fontWeight: FontWeight.w800)),
                      const SizedBox(height: 2),
                      Text(gtClass, style: const TextStyle(fontSize: 12, color: Color(0xFF1E293B), fontWeight: FontWeight.w700)),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEF2F2),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: const Color(0xFFFECACA)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('CANDIDATE 1 YOLOV8N', style: TextStyle(fontSize: 9.5, color: Color(0xFFDC2626), fontWeight: FontWeight.w800)),
                      const SizedBox(height: 2),
                      Text(
                        '$predClass (${(predConf * 100).toStringAsFixed(1)}%)',
                        style: const TextStyle(fontSize: 12, color: Color(0xFF1E293B), fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),

          // Discrepancy Reason
          Text(
            reason,
            style: const TextStyle(fontSize: 12, color: Color(0xFF334155), height: 1.35),
          ),

          if (rationale.isNotEmpty) ...[
            const SizedBox(height: 6),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.lightbulb_outline_rounded, size: 14, color: Color(0xFFD97706)),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    rationale,
                    style: const TextStyle(fontSize: 11, color: Color(0xFF92400E), fontStyle: FontStyle.italic),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  // ===========================================================================
  // ACTION SELECTOR (7 DECISION CHOICES)
  // ===========================================================================

  Widget _buildActionSelector() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'REVIEWER DECISION ACTION',
          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Color(0xFF475569), letterSpacing: 0.5),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: BenchmarkReviewAction.values.map((action) {
            final isSelected = _selectedAction == action;
            return ChoiceChip(
              avatar: Icon(action.icon, size: 14, color: isSelected ? Colors.white : action.color),
              label: Text(action.label),
              selected: isSelected,
              selectedColor: action.color,
              backgroundColor: Colors.white,
              labelStyle: TextStyle(
                fontSize: 11,
                fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                color: isSelected ? Colors.white : const Color(0xFF334155),
              ),
              side: BorderSide(color: isSelected ? action.color : const Color(0xFFCBD5E1)),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              onSelected: (selected) {
                if (selected) {
                  HapticFeedback.selectionClick();
                  setState(() {
                    _selectedAction = action;
                    _submitError = null;
                  });
                }
              },
            );
          }).toList(),
        ),
      ],
    );
  }

  // ===========================================================================
  // CANONICAL CATEGORY SELECTOR (7 CLASSES)
  // ===========================================================================

  Widget _buildCategorySelector() {
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.category_outlined, size: 16, color: Color(0xFF9333EA)),
              const SizedBox(width: 6),
              const Text(
                'CANONICAL CIVICFIX CLASS (SELECT ONE)',
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Color(0xFF475569), letterSpacing: 0.5),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: kCanonicalBenchmarkLabels.entries.map((entry) {
              final classId = entry.key;
              final label = entry.value;
              final isSelected = _selectedCategoryClassId == classId;
              return ChoiceChip(
                label: Text(label),
                selected: isSelected,
                selectedColor: const Color(0xFF9333EA),
                backgroundColor: const Color(0xFFF8FAFC),
                labelStyle: TextStyle(
                  fontSize: 11,
                  fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                  color: isSelected ? Colors.white : const Color(0xFF334155),
                ),
                side: BorderSide(color: isSelected ? const Color(0xFF9333EA) : const Color(0xFFCBD5E1)),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                onSelected: (selected) {
                  if (selected) {
                    HapticFeedback.selectionClick();
                    setState(() => _selectedCategoryClassId = classId);
                  }
                },
              );
            }).toList(),
          ),
        ],
      ),
    );
  }

  // ===========================================================================
  // REVIEWER NOTES FIELD
  // ===========================================================================

  Widget _buildNotesField() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'REVIEWER JUSTIFICATION NOTES (OPTIONAL)',
          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Color(0xFF475569), letterSpacing: 0.5),
        ),
        const SizedBox(height: 6),
        TextField(
          controller: _notesController,
          maxLines: 2,
          maxLength: 1000,
          style: const TextStyle(fontSize: 12.5, color: Color(0xFF1E293B)),
          decoration: InputDecoration(
            hintText: 'Enter justification (e.g. Unannotated pothole confirmed via asphalt depression)...',
            hintStyle: const TextStyle(fontSize: 12, color: Color(0xFF94A3B8)),
            filled: true,
            fillColor: Colors.white,
            counterStyle: const TextStyle(fontSize: 10, color: Color(0xFF94A3B8)),
            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: const BorderSide(color: AppColors.primary, width: 1.5),
            ),
          ),
        ),
      ],
    );
  }

  // ===========================================================================
  // BADGES & DIALOGS
  // ===========================================================================

  Widget _buildPriorityBadge(int priority) {
    Color bg;
    Color border;
    Color text;
    String label;

    switch (priority) {
      case 1:
        bg = const Color(0xFFFEF2F2);
        border = const Color(0xFFFECACA);
        text = const Color(0xFFDC2626);
        label = 'P1 HIGH';
        break;
      case 2:
        bg = const Color(0xFFFFFBEB);
        border = const Color(0xFFFDE68A);
        text = const Color(0xFFD97706);
        label = 'P2 DUAL/CONF';
        break;
      default:
        bg = const Color(0xFFF1F5F9);
        border = const Color(0xFFCBD5E1);
        text = const Color(0xFF475569);
        label = 'P3 AMBIG';
        break;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: border),
      ),
      child: Text(
        label,
        style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, color: text),
      ),
    );
  }

  void _showFilterDialog() {
    int? tempPriority = _filterPriority;
    String? tempCategory = _filterCategory;
    String? tempAction = _filterAction;

    showDialog<void>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (dialogCtx, setDialogState) {
            return AlertDialog(
              title: const Text('Filter Benchmark Queue', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Priority Tier', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      children: [
                        ChoiceChip(
                          label: const Text('All'),
                          selected: tempPriority == null,
                          onSelected: (s) => setDialogState(() => tempPriority = null),
                        ),
                        ChoiceChip(
                          label: const Text('P1 High'),
                          selected: tempPriority == 1,
                          onSelected: (s) => setDialogState(() => tempPriority = 1),
                        ),
                        ChoiceChip(
                          label: const Text('P2 Borderline'),
                          selected: tempPriority == 2,
                          onSelected: (s) => setDialogState(() => tempPriority = 2),
                        ),
                        ChoiceChip(
                          label: const Text('P3 Subtle'),
                          selected: tempPriority == 3,
                          onSelected: (s) => setDialogState(() => tempPriority = 3),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    const Text('Category', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 6),
                    DropdownButton<String?>(
                      isExpanded: true,
                      value: tempCategory,
                      hint: const Text('All Categories'),
                      items: [
                        const DropdownMenuItem(value: null, child: Text('All Categories')),
                        ...kCanonicalBenchmarkClasses.values.map(
                          (cat) => DropdownMenuItem(value: cat, child: Text(cat)),
                        ),
                      ],
                      onChanged: (v) => setDialogState(() => tempCategory = v),
                    ),
                    const SizedBox(height: 14),
                    const Text('Recommended Action', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 6),
                    DropdownButton<String?>(
                      isExpanded: true,
                      value: tempAction,
                      hint: const Text('All Actions'),
                      items: [
                        const DropdownMenuItem(value: null, child: Text('All Actions')),
                        ...BenchmarkReviewAction.values.map(
                          (act) => DropdownMenuItem(value: act.key, child: Text(act.label)),
                        ),
                      ],
                      onChanged: (v) => setDialogState(() => tempAction = v),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () {
                    setDialogState(() {
                      tempPriority = null;
                      tempCategory = null;
                      tempAction = null;
                    });
                  },
                  child: const Text('Reset'),
                ),
                ElevatedButton(
                  onPressed: () {
                    Navigator.of(dialogCtx).pop();
                    setState(() {
                      _filterPriority = tempPriority;
                      _filterCategory = tempCategory;
                      _filterAction = tempAction;
                    });
                    _loadCases();
                  },
                  child: const Text('Apply'),
                ),
              ],
            );
          },
        );
      },
    );
  }
}
