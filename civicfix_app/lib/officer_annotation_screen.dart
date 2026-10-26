import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'api_service.dart';
import 'widgets/operational_portal_ui.dart';

/// Decodes natural image dimensions synchronously from PNG or JPEG headers.
/// Falls back to 640x640 if headers cannot be parsed.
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

/// Calculates the exact displayed image rectangle inside [containerSize]
/// under [BoxFit.contain] with [Alignment.center], accounting for letterbox/pillarbox padding.
Rect getDisplayedImageRect({
  required Size containerSize,
  required Size imageSize,
}) {
  if (containerSize.width <= 0 || containerSize.height <= 0 ||
      imageSize.width <= 0 || imageSize.height <= 0) {
    return Offset.zero & containerSize;
  }
  final fittedSizes = applyBoxFit(BoxFit.contain, imageSize, containerSize);
  return Alignment.center.inscribe(fittedSizes.destination, Offset.zero & containerSize);
}

/// Checks whether a screen-local coordinate falls inside the displayed image rectangle.
bool isPointInsideImage(Offset localPos, Rect imageRect) {
  return imageRect.contains(localPos);
}

/// Converts screen-local touch coordinates into image-relative normalized [0.0, 1.0] coordinates.
Offset localToNormalized(Offset localPos, Rect imageRect) {
  if (imageRect.width <= 0 || imageRect.height <= 0) return Offset.zero;
  final nx = ((localPos.dx - imageRect.left) / imageRect.width).clamp(0.0, 1.0);
  final ny = ((localPos.dy - imageRect.top) / imageRect.height).clamp(0.0, 1.0);
  return Offset(nx, ny);
}

/// Converts image-relative normalized [0.0, 1.0] coordinates into screen-local coordinates.
Offset normalizedToLocal(Offset normPos, Rect imageRect) {
  return Offset(
    imageRect.left + normPos.dx * imageRect.width,
    imageRect.top + normPos.dy * imageRect.height,
  );
}

/// Converts a normalized bounding box [x1, y1, x2, y2] into a screen-local [Rect]
/// positioned accurately within the displayed image rectangle.
Rect normalizedBoxToLocalRect(List<double> bbox, Rect imageRect) {
  if (bbox.length < 4) return Rect.zero;
  final l = imageRect.left + bbox[0].clamp(0.0, 1.0) * imageRect.width;
  final t = imageRect.top + bbox[1].clamp(0.0, 1.0) * imageRect.height;
  final r = imageRect.left + bbox[2].clamp(0.0, 1.0) * imageRect.width;
  final b = imageRect.top + bbox[3].clamp(0.0, 1.0) * imageRect.height;
  final w = math.max(r - l, 0.0);
  final h = math.max(b - t, 0.0);
  return Rect.fromLTWH(l, t, w, h);
}

/// Converts a normalized bounding box [x1, y1, x2, y2] to original image pixel coordinates.
Rect normalizedBoxToPixelRect(List<double> bbox, Size pixelSize) {
  if (bbox.length < 4) return Rect.zero;
  final x1 = bbox[0].clamp(0.0, 1.0) * pixelSize.width;
  final y1 = bbox[1].clamp(0.0, 1.0) * pixelSize.height;
  final x2 = bbox[2].clamp(0.0, 1.0) * pixelSize.width;
  final y2 = bbox[3].clamp(0.0, 1.0) * pixelSize.height;
  return Rect.fromLTRB(x1, y1, math.max(x2, x1), math.max(y2, y1));
}

/// Converts original image pixel coordinates to a normalized bounding box [x1, y1, x2, y2].
List<double> pixelRectToNormalizedBox(Rect pixelRect, Size pixelSize) {
  if (pixelSize.width <= 0 || pixelSize.height <= 0) {
    return [0.0, 0.0, 0.0, 0.0];
  }
  final x1 = (pixelRect.left / pixelSize.width).clamp(0.0, 1.0);
  final y1 = (pixelRect.top / pixelSize.height).clamp(0.0, 1.0);
  final x2 = (pixelRect.right / pixelSize.width).clamp(0.0, 1.0);
  final y2 = (pixelRect.bottom / pixelSize.height).clamp(0.0, 1.0);
  return [
    double.parse(x1.toStringAsFixed(4)),
    double.parse(y1.toStringAsFixed(4)),
    double.parse(math.max(x2, x1).toStringAsFixed(4)),
    double.parse(math.max(y2, y1).toStringAsFixed(4)),
  ];
}

/// Canonical 7 CivicFix defect classes mapped strictly to YOLO IDs.
/// Invariant: Never sort alphabetically or alter these IDs.
const Map<int, String> kCanonicalDefectClassNames = {
  0: 'pothole',
  1: 'road_crack',
  2: 'garbage_waste',
  3: 'street_light',
  4: 'water_leak',
  5: 'waterlog',
  6: 'traffic_light',
};

const Map<int, String> kCanonicalDefectClassLabels = {
  0: 'Pothole',
  1: 'Road Crack',
  2: 'Garbage / Waste',
  3: 'Street Light',
  4: 'Water Leak',
  5: 'Waterlogging / Drainage',
  6: 'Traffic Light / Signal',
};

const Map<int, Color> kCanonicalDefectClassColors = {
  0: Color(0xFFDC2626), // Pothole - Red
  1: Color(0xFFEA580C), // Road Crack - Orange
  2: Color(0xFFD97706), // Garbage - Amber
  3: Color(0xFF2563EB), // Street Light - Blue
  4: Color(0xFF0D9488), // Water Leak - Teal
  5: Color(0xFF0284C7), // Waterlog - Sky
  6: Color(0xFF9333EA), // Traffic Light - Purple
};

/// Interaction mode for the annotation canvas.
enum AnnotationMode {
  draw, // Touch/pointer creates new bounding boxes or selects/moves/resizes
  panZoom, // Touch/pointer pans and zooms the underlying image
}

/// Dedicated Screen 3: Human Image Annotation Interface.
/// Provides authorized municipal reviewers with pixel-accurate bounding box annotation.
class OfficerImageAnnotationScreen extends StatefulWidget {
  final String complaintId;
  final String? category;
  final String? imageUrl;
  final String? imageStoragePath;
  final Uint8List? initialImageBytes;
  final Size? naturalImageSize;
  final List<dynamic>? initialPredictions;
  final List<dynamic>? initialAnnotations;
  final Future<Map<String, dynamic>> Function(String)? customAnnotationsLoader;
  final Future<void> Function(String, List<Map<String, dynamic>>, String?)? customAnnotationsSaver;

  const OfficerImageAnnotationScreen({
    super.key,
    required this.complaintId,
    this.category,
    this.imageUrl,
    this.imageStoragePath,
    this.initialImageBytes,
    this.naturalImageSize,
    this.initialPredictions,
    this.initialAnnotations,
    this.customAnnotationsLoader,
    this.customAnnotationsSaver,
  });

  @override
  State<OfficerImageAnnotationScreen> createState() =>
      _OfficerImageAnnotationScreenState();
}

class _OfficerImageAnnotationScreenState
    extends State<OfficerImageAnnotationScreen> {
  // Annotation state
  final List<Map<String, dynamic>> _humanAnnotations = [];
  final List<Map<String, dynamic>> _predictedBoxes = [];
  int? _selectedBoxIndex;
  int _activeClassId = 0;
  AnnotationMode _mode = AnnotationMode.draw;
  bool _hasUnsavedChanges = false;

  // Drawing state in normalized coordinates (0..1)
  Offset? _drawStartNorm;
  Offset? _drawCurrentNorm;

  // Move drag state
  Offset? _dragStartNorm;
  List<double>? _boxBeforeDrag;

  // Image and async state
  Uint8List? _imageBytes;
  Size? _naturalImageSize;
  bool _loading = true;
  bool _saving = false;
  String? _error;
  String? _successMessage;
  final TransformationController _transformController = TransformationController();

  @override
  void initState() {
    super.initState();
    _activeClassId = _resolveInitialClassId();
    _naturalImageSize = widget.naturalImageSize;
    if (_naturalImageSize == null && widget.initialImageBytes != null) {
      _naturalImageSize = getImageSizeFromBytes(widget.initialImageBytes!);
    }
    _loadData();
  }

  @override
  void dispose() {
    _transformController.dispose();
    super.dispose();
  }

  int _resolveInitialClassId() {
    final cat = (widget.category ?? '').toLowerCase();
    if (cat.contains('crack')) return 1;
    if (cat.contains('garbage') || cat.contains('waste')) return 2;
    if (cat.contains('street') || cat.contains('light')) return 3;
    if (cat.contains('leak')) return 4;
    if (cat.contains('waterlog') || cat.contains('drainage')) return 5;
    if (cat.contains('signal') || cat.contains('traffic')) return 6;
    return 0; // Default pothole
  }

  Future<void> _loadData() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      // 1. Load Image bytes
      final bytes = widget.initialImageBytes ??
          await ApiService.fetchComplaintImageBytes(
            widget.complaintId,
            rawImageUrl: widget.imageUrl,
          );

      // 2. Load existing annotations
      List<dynamic> loadedHuman = [];
      List<dynamic> loadedPred = [];

      if (widget.initialAnnotations != null) {
        loadedHuman = widget.initialAnnotations!;
      } else if (widget.customAnnotationsLoader != null) {
        final res = await widget.customAnnotationsLoader!(widget.complaintId);
        loadedHuman = res['annotations'] ?? [];
        loadedPred = res['predicted_boxes'] ?? [];
      } else {
        try {
          final res = await ApiService.getComplaintAnnotations(widget.complaintId);
          loadedHuman = res['annotations'] ?? [];
          loadedPred = res['predicted_boxes'] ?? [];
        } catch (_) {
          // Graceful fallback: annotations endpoint optional
        }
      }

      if (widget.initialPredictions != null && loadedPred.isEmpty) {
        loadedPred = widget.initialPredictions!;
      }

      if (!mounted) return;
      final resolvedSize = widget.naturalImageSize ?? getImageSizeFromBytes(bytes);
      setState(() {
        _imageBytes = bytes;
        _naturalImageSize = resolvedSize;
        _humanAnnotations.clear();
        for (final item in loadedHuman) {
          if (item is Map) {
            _humanAnnotations.add(_normalizeAnnotation(Map<String, dynamic>.from(item)));
          }
        }
        _predictedBoxes.clear();
        for (final item in loadedPred) {
          if (item is Map) {
            _predictedBoxes.add(Map<String, dynamic>.from(item));
          }
        }
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Failed to load image or annotation data: $e';
      });
    }
  }

  Map<String, dynamic> _normalizeAnnotation(Map<String, dynamic> item) {
    int cid = (item['class_id'] as num?)?.toInt() ?? 0;
    if (cid < 0 || cid > 6) cid = 0;
    final cname = kCanonicalDefectClassNames[cid] ?? 'pothole';

    List<double> bbox = [0.1, 0.1, 0.5, 0.5];
    if (item['bbox'] is List) {
      final raw = (item['bbox'] as List).map((v) => (v as num).toDouble()).toList();
      if (raw.length == 4) {
        final x1 = raw[0].clamp(0.0, 0.99);
        final y1 = raw[1].clamp(0.0, 0.99);
        final x2 = raw[2].clamp(x1 + 0.01, 1.0);
        final y2 = raw[3].clamp(y1 + 0.01, 1.0);
        bbox = [x1, y1, x2, y2];
      }
    }

    return {
      if (item['id'] != null) 'id': item['id'],
      'class_id': cid,
      'class_name': cname,
      'bbox': bbox,
      'source': item['source'] ?? 'human',
      if (item['status'] != null) 'status': item['status'],
      if (item['confidence'] != null) 'confidence': item['confidence'],
      if (item['created_at'] != null) 'created_at': item['created_at'],
    };
  }

  Future<void> _handleSave() async {
    // Validate role
    final user = ApiService.currentUser;
    if (user != null && !user.isReviewerOrAdmin) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Access denied: Citizen accounts cannot save annotations.'),
          backgroundColor: Color(0xFFDC2626),
        ),
      );
      return;
    }

    // Validate bounds
    for (int i = 0; i < _humanAnnotations.length; i++) {
      final b = (_humanAnnotations[i]['bbox'] as List<dynamic>).map((e) => (e as num).toDouble()).toList();
      if (b[0] >= b[2] || b[1] >= b[3]) {
        setState(() => _error = 'Annotation #${i + 1} has invalid geometry (x1 must be < x2 and y1 < y2).');
        return;
      }
    }

    setState(() {
      _saving = true;
      _error = null;
      _successMessage = null;
    });

    try {
      if (widget.customAnnotationsSaver != null) {
        await widget.customAnnotationsSaver!(widget.complaintId, _humanAnnotations, null);
      } else {
        await ApiService.saveComplaintAnnotations(
          complaintId: widget.complaintId,
          annotations: _humanAnnotations,
          notes: 'Annotated via CivicFix AI Operational Annotation Studio',
        );
      }

      if (!mounted) return;
      setState(() {
        _saving = false;
        _hasUnsavedChanges = false;
        _successMessage = 'Successfully saved ${_humanAnnotations.length} human ground-truth annotations!';
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(_successMessage!),
          backgroundColor: opBrandGreen,
          behavior: SnackBarBehavior.floating,
        ),
      );

      // Return true to caller
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = 'Failed to persist annotations: $e';
      });
    }
  }

  void _handleCancel() {
    if (_hasUnsavedChanges) {
      showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Discard Unsaved Annotations?'),
          content: const Text(
            'You have unsaved annotation changes. If you leave now, these bounding boxes will not be saved.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Keep Editing'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFDC2626)),
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Discard & Exit', style: TextStyle(color: Colors.white)),
            ),
          ],
        ),
      ).then((discard) {
        if (discard == true && mounted) {
          Navigator.of(context).pop(false);
        }
      });
    } else {
      Navigator.of(context).pop(false);
    }
  }

  void _deleteBox(int index) {
    HapticFeedback.lightImpact();
    setState(() {
      _humanAnnotations.removeAt(index);
      if (_selectedBoxIndex == index) {
        _selectedBoxIndex = null;
      } else if (_selectedBoxIndex != null && _selectedBoxIndex! > index) {
        _selectedBoxIndex = _selectedBoxIndex! - 1;
      }
      _hasUnsavedChanges = true;
    });
  }

  void _changeBoxClass(int boxIndex, int newClassId) {
    if (newClassId < 0 || newClassId > 6) return;
    HapticFeedback.selectionClick();
    setState(() {
      _humanAnnotations[boxIndex]['class_id'] = newClassId;
      _humanAnnotations[boxIndex]['class_name'] = kCanonicalDefectClassNames[newClassId] ?? 'pothole';
      _hasUnsavedChanges = true;
    });
  }

  void _updateCoordinate(int boxIndex, int coordIdx, double newValue) {
    final box = List<double>.from(_humanAnnotations[boxIndex]['bbox']);
    box[coordIdx] = newValue.clamp(0.0, 1.0);
    // Ensure valid coordinates
    if (coordIdx == 0 && box[0] >= box[2]) box[0] = math.max(0.0, box[2] - 0.02);
    if (coordIdx == 1 && box[1] >= box[3]) box[1] = math.max(0.0, box[3] - 0.02);
    if (coordIdx == 2 && box[2] <= box[0]) box[2] = math.min(1.0, box[0] + 0.02);
    if (coordIdx == 3 && box[3] <= box[1]) box[3] = math.min(1.0, box[1] + 0.02);

    setState(() {
      _humanAnnotations[boxIndex]['bbox'] = box;
      _hasUnsavedChanges = true;
    });
  }

  void _onHandleDrag(int boxIdx, int handleIdx, DragUpdateDetails details, Rect imageRect) {
    if (imageRect.width <= 0 || imageRect.height <= 0) return;
    final b = List<double>.from(_humanAnnotations[boxIdx]['bbox']);
    final dx = details.delta.dx / imageRect.width;
    final dy = details.delta.dy / imageRect.height;

    switch (handleIdx) {
      case 0: // Top-Left
        b[0] = (b[0] + dx).clamp(0.0, b[2] - 0.02);
        b[1] = (b[1] + dy).clamp(0.0, b[3] - 0.02);
        break;
      case 1: // Top-Center
        b[1] = (b[1] + dy).clamp(0.0, b[3] - 0.02);
        break;
      case 2: // Top-Right
        b[2] = (b[2] + dx).clamp(b[0] + 0.02, 1.0);
        b[1] = (b[1] + dy).clamp(0.0, b[3] - 0.02);
        break;
      case 3: // Center-Right
        b[2] = (b[2] + dx).clamp(b[0] + 0.02, 1.0);
        break;
      case 4: // Bottom-Right
        b[2] = (b[2] + dx).clamp(b[0] + 0.02, 1.0);
        b[3] = (b[3] + dy).clamp(b[1] + 0.02, 1.0);
        break;
      case 5: // Bottom-Center
        b[3] = (b[3] + dy).clamp(b[1] + 0.02, 1.0);
        break;
      case 6: // Bottom-Left
        b[0] = (b[0] + dx).clamp(0.0, b[2] - 0.02);
        b[3] = (b[3] + dy).clamp(b[1] + 0.02, 1.0);
        break;
      case 7: // Center-Left
        b[0] = (b[0] + dx).clamp(0.0, b[2] - 0.02);
        break;
    }

    setState(() {
      _humanAnnotations[boxIdx]['bbox'] = [
        double.parse(b[0].toStringAsFixed(4)),
        double.parse(b[1].toStringAsFixed(4)),
        double.parse(b[2].toStringAsFixed(4)),
        double.parse(b[3].toStringAsFixed(4)),
      ];
      _hasUnsavedChanges = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_hasUnsavedChanges,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _handleCancel();
      },
      child: Scaffold(
        backgroundColor: const Color(0xFFF7F5EC),
        appBar: AppBar(
          backgroundColor: Colors.white,
          elevation: 1,
          iconTheme: const IconThemeData(color: opForestGreen),
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Text(
                    'CivicFix ',
                    style: TextStyle(
                      color: opForestGreen,
                      fontWeight: FontWeight.w900,
                      fontSize: 16,
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                    decoration: BoxDecoration(
                      color: opBrandGreen.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: const Text(
                      'AI ANNOTATION STUDIO',
                      style: TextStyle(
                        color: opBrandGreen,
                        fontWeight: FontWeight.w800,
                        fontSize: 10,
                      ),
                    ),
                  ),
                ],
              ),
              Text(
                'Complaint #${widget.complaintId} • Canonical Ground-Truth',
                style: const TextStyle(
                  color: opSlateText,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          actions: [
            // Mode Switcher: Draw vs Pan/Zoom
            Container(
              margin: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
              decoration: BoxDecoration(
                color: const Color(0xFFF0EEE6),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: opBorder),
              ),
              child: Row(
                children: [
                  _modeButton(
                    icon: Icons.edit_rounded,
                    label: 'Draw',
                    active: _mode == AnnotationMode.draw,
                    onTap: () => setState(() => _mode = AnnotationMode.draw),
                  ),
                  _modeButton(
                    icon: Icons.pan_tool_rounded,
                    label: 'Pan/Zoom',
                    active: _mode == AnnotationMode.panZoom,
                    onTap: () => setState(() => _mode = AnnotationMode.panZoom),
                  ),
                ],
              ),
            ),
            IconButton(
              icon: const Icon(Icons.close_rounded, color: opSlateText),
              tooltip: 'Cancel',
              onPressed: _handleCancel,
            ),
          ],
        ),
        body: _loading
            ? const Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CircularProgressIndicator(color: opBrandGreen),
                    SizedBox(height: 12),
                    Text(
                      'Loading original complaint evidence...',
                      style: TextStyle(color: opSlateText, fontSize: 13, fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              )
            : Column(
                children: [
                  // Error Banner
                  if (_error != null)
                    Container(
                      width: double.infinity,
                      color: const Color(0xFFFEE2E2),
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      child: Row(
                        children: [
                          const Icon(Icons.error_outline_rounded, color: Color(0xFFDC2626), size: 18),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _error!,
                              style: const TextStyle(color: Color(0xFF991B1B), fontSize: 12, fontWeight: FontWeight.w600),
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.close, size: 16, color: Color(0xFF991B1B)),
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(),
                            onPressed: () => setState(() => _error = null),
                          ),
                        ],
                      ),
                    ),

                  // Top Class Palette Selector
                  _buildClassPalette(),

                  // Legend Bar (AI: Blue, Human: Red, Selected: Amber)
                  _buildLegendBar(),

                  // Canvas Viewport (Image + Bounding Boxes)
                  Expanded(
                    flex: 3,
                    child: Container(
                      color: Colors.black87,
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          return _buildCanvas();
                        },
                      ),
                    ),
                  ),

                  // Bottom Drawer / List of Annotations & Action Controls
                  Expanded(
                    flex: 2,
                    child: _buildAnnotationInspectorPanel(),
                  ),
                ],
              ),
        bottomNavigationBar: _buildBottomActionBar(),
      ),
    );
  }

  Widget _modeButton({
    required IconData icon,
    required String label,
    required bool active,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(7),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
        decoration: BoxDecoration(
          color: active ? opForestGreen : Colors.transparent,
          borderRadius: BorderRadius.circular(7),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 14,
              color: active ? Colors.white : opSlateText,
            ),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: active ? FontWeight.w800 : FontWeight.w600,
                color: active ? Colors.white : opDarkText,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildClassPalette() {
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Text(
                'Active Defect Class: ',
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: opSlateText),
              ),
              Text(
                '#$_activeClassId ${kCanonicalDefectClassLabels[_activeClassId]}',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: kCanonicalDefectClassColors[_activeClassId],
                ),
              ),
              const Spacer(),
              Text(
                '${_humanAnnotations.length} Human Boxes',
                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: opBrandGreen),
              ),
              if (_predictedBoxes.isNotEmpty) ...[
                const SizedBox(width: 8),
                Text(
                  '(${_predictedBoxes.length} AI Hints)',
                  style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Color(0xFF2563EB)),
                ),
              ],
            ],
          ),
          const SizedBox(height: 6),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: kCanonicalDefectClassLabels.entries.map((e) {
                final cid = e.key;
                final label = e.value;
                final isSelected = _activeClassId == cid;
                final color = kCanonicalDefectClassColors[cid]!;

                return Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    label: Text(
                      '$cid: $label',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                        color: isSelected ? Colors.white : opDarkText,
                      ),
                    ),
                    selected: isSelected,
                    selectedColor: color,
                    backgroundColor: const Color(0xFFF0EEE6),
                    visualDensity: VisualDensity.compact,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    onSelected: (val) {
                      if (val) {
                        HapticFeedback.selectionClick();
                        setState(() {
                          _activeClassId = cid;
                          if (_selectedBoxIndex != null && _selectedBoxIndex! < _humanAnnotations.length) {
                            _changeBoxClass(_selectedBoxIndex!, cid);
                          }
                        });
                      }
                    },
                  ),
                );
              }).toList(),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLegendBar() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      decoration: const BoxDecoration(
        color: Color(0xFFFBF9F3),
        border: Border(bottom: BorderSide(color: opBorder, width: 0.8)),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            const Text(
              'LEGEND: ',
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.8,
                color: opSlateText,
              ),
            ),
            _legendItem('AI Prediction', const Color(0xFF2563EB)),
            const SizedBox(width: 14),
            _legendItem('Human Annotation', const Color(0xFFDC2626)),
            const SizedBox(width: 14),
            _legendItem('Selected Box', const Color(0xFFF59E0B)),
          ],
        ),
      ),
    );
  }

  Widget _legendItem(String label, Color color) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 11,
          height: 11,
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.22),
            border: Border.all(color: color, width: 1.8),
            borderRadius: BorderRadius.circular(2.5),
          ),
        ),
        const SizedBox(width: 5),
        Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: color,
          ),
        ),
      ],
    );
  }

  Widget _buildCanvas() {
    if (_imageBytes == null) {
      return const Center(
        child: Text('No image available to annotate', style: TextStyle(color: Colors.white70)),
      );
    }

    final imageSize = _naturalImageSize ?? getImageSizeFromBytes(_imageBytes!);

    return InteractiveViewer(
      transformationController: _transformController,
      panEnabled: _mode == AnnotationMode.panZoom,
      scaleEnabled: _mode == AnnotationMode.panZoom,
      minScale: 0.8,
      maxScale: 5.0,
      child: Center(
        child: AspectRatio(
          aspectRatio: 1.0,
          child: LayoutBuilder(
            builder: (ctx, innerBox) {
              final containerSize = Size(innerBox.maxWidth, innerBox.maxHeight);
              final imageRect = getDisplayedImageRect(
                containerSize: containerSize,
                imageSize: imageSize,
              );

              return Stack(
                fit: StackFit.expand,
                children: [
                  // 1. Complaint Image
                  Image.memory(
                    _imageBytes!,
                    fit: BoxFit.contain,
                    errorBuilder: (_, _, _) => const Center(
                      child: Text('Failed to render image bytes', style: TextStyle(color: Colors.white70)),
                    ),
                  ),

                  // 2. Candidate 1 YOLO AI Prediction Overlay (Blue Distinct Style)
                  ..._predictedBoxes.map((pred) {
                    final b = (pred['bbox'] as List<dynamic>?)?.map((e) => (e as num).toDouble()).toList();
                    if (b == null || b.length != 4) return const SizedBox.shrink();

                    final localRect = normalizedBoxToLocalRect(b, imageRect);
                    final label = pred['class_name'] ?? 'Candidate 1 Pred';
                    final conf = pred['confidence'] != null ? ' (${((pred['confidence'] as num) * 100).toStringAsFixed(1)}%)' : '';

                    return Positioned(
                      left: localRect.left,
                      top: localRect.top,
                      width: math.max(localRect.width, 8),
                      height: math.max(localRect.height, 8),
                      child: IgnorePointer(
                        child: Container(
                          decoration: BoxDecoration(
                            border: Border.all(
                              color: const Color(0xFF2563EB),
                              width: 2.0,
                              style: BorderStyle.solid,
                            ),
                            color: const Color(0xFF2563EB).withValues(alpha: 0.10),
                          ),
                          child: Align(
                            alignment: Alignment.topLeft,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                              color: const Color(0xFF2563EB),
                              child: Text(
                                'AI: $label$conf',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 9,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  }),

                  // 3. Human Ground-Truth Bounding Boxes (Red Distinct Style, Amber Highlighted when Selected)
                  ...List.generate(_humanAnnotations.length, (idx) {
                    final item = _humanAnnotations[idx];
                    final b = (item['bbox'] as List<dynamic>).map((e) => (e as num).toDouble()).toList();
                    final isSelected = _selectedBoxIndex == idx;
                    final cid = (item['class_id'] as num).toInt();
                    final boxColor = isSelected ? const Color(0xFFF59E0B) : const Color(0xFFDC2626);

                    final localRect = normalizedBoxToLocalRect(b, imageRect);

                    return Positioned(
                      left: localRect.left,
                      top: localRect.top,
                      width: math.max(localRect.width, 12),
                      height: math.max(localRect.height, 12),
                      child: GestureDetector(
                        onTap: () {
                          if (_mode == AnnotationMode.draw) {
                            HapticFeedback.selectionClick();
                            setState(() {
                              _selectedBoxIndex = idx;
                              _activeClassId = cid;
                            });
                          }
                        },
                        child: Container(
                          decoration: BoxDecoration(
                            border: Border.all(
                              color: boxColor,
                              width: isSelected ? 3.0 : 2.0,
                            ),
                            color: boxColor.withValues(alpha: isSelected ? 0.22 : 0.12),
                          ),
                          child: Stack(
                            clipBehavior: Clip.none,
                            children: [
                              // Class Badge
                              Positioned(
                                left: 0,
                                top: -16,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                  decoration: BoxDecoration(
                                    color: boxColor,
                                    borderRadius: BorderRadius.circular(3),
                                  ),
                                  child: Text(
                                    '#$cid ${kCanonicalDefectClassLabels[cid]} [Human]',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 9.5,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                ),
                              ),

                              // If selected, display 8 resize grab handles
                              if (isSelected && _mode == AnnotationMode.draw) ...[
                                _grabHandle(Alignment.topLeft, imageRect, idx, 0),
                                _grabHandle(Alignment.topCenter, imageRect, idx, 1),
                                _grabHandle(Alignment.topRight, imageRect, idx, 2),
                                _grabHandle(Alignment.centerRight, imageRect, idx, 3),
                                _grabHandle(Alignment.bottomRight, imageRect, idx, 4),
                                _grabHandle(Alignment.bottomCenter, imageRect, idx, 5),
                                _grabHandle(Alignment.bottomLeft, imageRect, idx, 6),
                                _grabHandle(Alignment.centerLeft, imageRect, idx, 7),
                              ],
                            ],
                          ),
                        ),
                      ),
                    );
                  }),

                  // 4. In-progress Box Drawing Overlay
                  if (_drawStartNorm != null && _drawCurrentNorm != null)
                    _buildInProgressBox(imageRect),

                  // 5. Drawing Gesture Detector Layer
                  if (_mode == AnnotationMode.draw)
                    Positioned.fill(
                      child: GestureDetector(
                        key: const ValueKey('canvas_gesture_detector'),
                        behavior: HitTestBehavior.translucent,
                        onPanStart: (details) {
                          final RenderBox rb = ctx.findRenderObject() as RenderBox;
                          final local = rb.globalToLocal(details.globalPosition);

                          // Ignore touches outside the displayed image (letterbox/pillarbox)
                          if (!isPointInsideImage(local, imageRect)) {
                            return;
                          }

                          final normPos = localToNormalized(local, imageRect);
                          final normX = normPos.dx;
                          final normY = normPos.dy;

                          // Check if tapped inside an existing box to move it
                          int? hitIndex;
                          for (int i = _humanAnnotations.length - 1; i >= 0; i--) {
                            final b = (_humanAnnotations[i]['bbox'] as List<dynamic>).map((e) => (e as num).toDouble()).toList();
                            if (normX >= b[0] && normX <= b[2] && normY >= b[1] && normY <= b[3]) {
                              hitIndex = i;
                              break;
                            }
                          }

                          if (hitIndex != null) {
                            setState(() {
                              _selectedBoxIndex = hitIndex;
                              _activeClassId = (_humanAnnotations[hitIndex!]['class_id'] as num).toInt();
                              _dragStartNorm = Offset(normX, normY);
                              _boxBeforeDrag = List<double>.from(_humanAnnotations[hitIndex]['bbox']);
                            });
                          } else {
                            // Start drawing new box
                            setState(() {
                              _selectedBoxIndex = null;
                              _drawStartNorm = Offset(normX, normY);
                              _drawCurrentNorm = Offset(normX, normY);
                              _dragStartNorm = null;
                              _boxBeforeDrag = null;
                            });
                          }
                        },
                        onPanUpdate: (details) {
                          if (_drawStartNorm == null && _dragStartNorm == null) return;
                          final RenderBox rb = ctx.findRenderObject() as RenderBox;
                          final local = rb.globalToLocal(details.globalPosition);
                          final normPos = localToNormalized(local, imageRect);
                          final normX = normPos.dx;
                          final normY = normPos.dy;

                          if (_drawStartNorm != null) {
                            setState(() {
                              _drawCurrentNorm = Offset(normX, normY);
                            });
                          } else if (_dragStartNorm != null && _boxBeforeDrag != null && _selectedBoxIndex != null) {
                            // Moving existing box
                            final dx = normX - _dragStartNorm!.dx;
                            final dy = normY - _dragStartNorm!.dy;
                            final orig = _boxBeforeDrag!;
                            final w = orig[2] - orig[0];
                            final h = orig[3] - orig[1];

                            var newX1 = (orig[0] + dx).clamp(0.0, 1.0 - w);
                            var newY1 = (orig[1] + dy).clamp(0.0, 1.0 - h);
                            var newX2 = newX1 + w;
                            var newY2 = newY1 + h;

                            setState(() {
                              _humanAnnotations[_selectedBoxIndex!]['bbox'] = [
                                double.parse(newX1.toStringAsFixed(4)),
                                double.parse(newY1.toStringAsFixed(4)),
                                double.parse(newX2.toStringAsFixed(4)),
                                double.parse(newY2.toStringAsFixed(4)),
                              ];
                              _hasUnsavedChanges = true;
                            });
                          }
                        },
                        onPanCancel: () {
                          setState(() {
                            _drawStartNorm = null;
                            _drawCurrentNorm = null;
                            _dragStartNorm = null;
                            _boxBeforeDrag = null;
                          });
                        },
                        onPanEnd: (details) {
                          if (_drawStartNorm != null && _drawCurrentNorm != null) {
                            final x1 = math.min(_drawStartNorm!.dx, _drawCurrentNorm!.dx).clamp(0.0, 0.99);
                            final x2 = math.max(_drawStartNorm!.dx, _drawCurrentNorm!.dx).clamp(0.01, 1.0);
                            final y1 = math.min(_drawStartNorm!.dy, _drawCurrentNorm!.dy).clamp(0.0, 0.99);
                            final y2 = math.max(_drawStartNorm!.dy, _drawCurrentNorm!.dy).clamp(0.01, 1.0);

                            if ((x2 - x1) >= 0.03 && (y2 - y1) >= 0.03) {
                              HapticFeedback.mediumImpact();
                              setState(() {
                                _humanAnnotations.add({
                                  'class_id': _activeClassId,
                                  'class_name': kCanonicalDefectClassNames[_activeClassId] ?? 'pothole',
                                  'bbox': [
                                    double.parse(x1.toStringAsFixed(4)),
                                    double.parse(y1.toStringAsFixed(4)),
                                    double.parse(x2.toStringAsFixed(4)),
                                    double.parse(y2.toStringAsFixed(4)),
                                  ],
                                });
                                _selectedBoxIndex = _humanAnnotations.length - 1;
                                _hasUnsavedChanges = true;
                              });
                            }
                          }
                          setState(() {
                            _drawStartNorm = null;
                            _drawCurrentNorm = null;
                            _dragStartNorm = null;
                            _boxBeforeDrag = null;
                          });
                        },
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildInProgressBox(Rect imageRect) {
    final normX1 = math.min(_drawStartNorm!.dx, _drawCurrentNorm!.dx);
    final normX2 = math.max(_drawStartNorm!.dx, _drawCurrentNorm!.dx);
    final normY1 = math.min(_drawStartNorm!.dy, _drawCurrentNorm!.dy);
    final normY2 = math.max(_drawStartNorm!.dy, _drawCurrentNorm!.dy);

    final x1 = imageRect.left + normX1 * imageRect.width;
    final x2 = imageRect.left + normX2 * imageRect.width;
    final y1 = imageRect.top + normY1 * imageRect.height;
    final y2 = imageRect.top + normY2 * imageRect.height;

    final color = kCanonicalDefectClassColors[_activeClassId] ?? opBrandGreen;

    return Positioned(
      key: const ValueKey('in_progress_box'),
      left: x1,
      top: y1,
      width: math.max(x2 - x1, 2),
      height: math.max(y2 - y1, 2),
      child: IgnorePointer(
        child: Container(
          decoration: BoxDecoration(
            border: Border.all(color: color, width: 2.2),
            color: color.withValues(alpha: 0.18),
          ),
        ),
      ),
    );
  }

  Widget _grabHandle(Alignment align, Rect imageRect, int boxIdx, int handleIdx) {
    const size = 12.0;
    return Align(
      alignment: align,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onPanUpdate: (d) => _onHandleDrag(boxIdx, handleIdx, d, imageRect),
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: Colors.white,
            shape: BoxShape.circle,
            border: Border.all(color: const Color(0xFFF59E0B), width: 2.5),
            boxShadow: const [
              BoxShadow(color: Colors.black26, blurRadius: 4, offset: Offset(0, 1)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAnnotationInspectorPanel() {
    return Container(
      color: Colors.white,
      child: Column(
        children: [
          // Inspector Header
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: const BoxDecoration(
              color: Color(0xFFFBF9F3),
              border: Border(bottom: BorderSide(color: opBorder)),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    const Icon(Icons.layers_rounded, size: 16, color: opForestGreen),
                    const SizedBox(width: 6),
                    Text(
                      'Ground-Truth Bounding Boxes (${_humanAnnotations.length})',
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                        color: opForestGreen,
                      ),
                    ),
                  ],
                ),
                Text(
                  _mode == AnnotationMode.draw
                      ? 'Tap canvas to draw • Drag to move'
                      : 'Pinch to zoom • Drag to pan',
                  style: const TextStyle(fontSize: 10.5, color: opSlateText, fontWeight: FontWeight.w500),
                ),
              ],
            ),
          ),

          // List of Annotations
          if (_predictedBoxes.isNotEmpty)
            Container(
              margin: const EdgeInsets.fromLTRB(12, 6, 12, 4),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: const Color(0xFFEFF6FF),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFF93C5FD)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Icon(Icons.psychology_outlined, size: 14, color: Color(0xFF2563EB)),
                      SizedBox(width: 5),
                      Text(
                        'AI Predictions Overlay • Read-Only Reference',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF1D4ED8),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  ..._predictedBoxes.map((pred) {
                    final b = (pred['bbox'] as List<dynamic>?)?.map((e) => (e as num).toDouble()).toList() ?? [0.0, 0.0, 0.0, 0.0];
                    final cname = pred['class_name'] ?? 'Candidate 1 Pred';
                    final cid = (pred['class_id'] as num?)?.toInt() ?? 0;
                    final conf = pred['confidence'] != null ? '${((pred['confidence'] as num) * 100).toStringAsFixed(1)}%' : 'N/A';
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                            decoration: BoxDecoration(
                              color: const Color(0xFF2563EB),
                              borderRadius: BorderRadius.circular(3),
                            ),
                            child: const Text('Source: AI', style: TextStyle(color: Colors.white, fontSize: 8.5, fontWeight: FontWeight.w800)),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              'Class #$cid: $cname • Conf: $conf',
                              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF1E40AF)),
                            ),
                          ),
                          Text(
                            '[${b[0].toStringAsFixed(2)}, ${b[1].toStringAsFixed(2)}, ${b[2].toStringAsFixed(2)}, ${b[3].toStringAsFixed(2)}]',
                            style: const TextStyle(fontSize: 9.5, fontFamily: 'monospace', fontWeight: FontWeight.w600, color: opSlateText),
                          ),
                        ],
                      ),
                    );
                  }),
                ],
              ),
            ),
          Expanded(
            child: _humanAnnotations.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.crop_free_rounded, size: 36, color: opSlateText.withValues(alpha: 0.5)),
                          const SizedBox(height: 8),
                          const Text(
                            'No bounding boxes added yet',
                            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: opDarkText),
                          ),
                          const SizedBox(height: 4),
                          const Text(
                            'Select a class above and drag on the image to draw a defect bounding box.',
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 11, color: opSlateText),
                          ),
                        ],
                      ),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    itemCount: _humanAnnotations.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 6),
                    itemBuilder: (ctx, idx) {
                      final item = _humanAnnotations[idx];
                      final isSelected = _selectedBoxIndex == idx;
                      final cid = (item['class_id'] as num).toInt();
                      final color = kCanonicalDefectClassColors[cid] ?? opBrandGreen;
                      final bbox = (item['bbox'] as List<dynamic>).map((e) => (e as num).toDouble()).toList();

                      return Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: isSelected ? const Color(0xFFF59E0B).withValues(alpha: 0.08) : const Color(0xFFFAFAFA),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: isSelected ? const Color(0xFFF59E0B) : const Color(0xFFDC2626),
                            width: isSelected ? 2.0 : 1.2,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                // Class indicator pill
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: color,
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: Text(
                                    '#${idx + 1}',
                                    style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w900),
                                  ),
                                ),
                                const SizedBox(width: 6),

                                // Source: Human Pill
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFDC2626).withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(3),
                                    border: Border.all(color: const Color(0xFFDC2626), width: 0.8),
                                  ),
                                  child: const Text(
                                    'Source: Human',
                                    style: TextStyle(
                                      color: Color(0xFFDC2626),
                                      fontSize: 9,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),

                                // Class Selector Dropdown
                                Expanded(
                                  child: DropdownButtonHideUnderline(
                                    child: DropdownButton<int>(
                                      value: cid,
                                      isDense: true,
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w800,
                                        color: color,
                                      ),
                                      items: kCanonicalDefectClassLabels.entries.map((entry) {
                                        return DropdownMenuItem<int>(
                                          value: entry.key,
                                          child: Text('${entry.key}: ${entry.value}'),
                                        );
                                      }).toList(),
                                      onChanged: (newCid) {
                                        if (newCid != null) {
                                          _changeBoxClass(idx, newCid);
                                        }
                                      },
                                    ),
                                  ),
                                ),

                                // Select Box Button
                                IconButton(
                                  icon: Icon(
                                    isSelected ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
                                    size: 18,
                                    color: isSelected ? color : opSlateText,
                                  ),
                                  tooltip: 'Select on Canvas',
                                  visualDensity: VisualDensity.compact,
                                  padding: EdgeInsets.zero,
                                  constraints: const BoxConstraints(),
                                  onPressed: () {
                                    HapticFeedback.selectionClick();
                                    setState(() {
                                      _selectedBoxIndex = isSelected ? null : idx;
                                    });
                                  },
                                ),
                                const SizedBox(width: 8),

                                // Delete Box Button
                                IconButton(
                                  icon: const Icon(Icons.delete_outline_rounded, size: 18, color: Color(0xFFDC2626)),
                                  tooltip: 'Delete Box',
                                  visualDensity: VisualDensity.compact,
                                  padding: EdgeInsets.zero,
                                  constraints: const BoxConstraints(),
                                  onPressed: () => _deleteBox(idx),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),

                            // Editable Coordinates Stepper / Sliders
                            Row(
                              children: [
                                _coordField('X1', bbox[0], (v) => _updateCoordinate(idx, 0, v)),
                                const SizedBox(width: 6),
                                _coordField('Y1', bbox[1], (v) => _updateCoordinate(idx, 1, v)),
                                const SizedBox(width: 6),
                                _coordField('X2', bbox[2], (v) => _updateCoordinate(idx, 2, v)),
                                const SizedBox(width: 6),
                                _coordField('Y2', bbox[3], (v) => _updateCoordinate(idx, 3, v)),
                              ],
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _coordField(String label, double val, ValueChanged<double> onChanged) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: opBorder),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              '$label: ',
              style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.w700, color: opSlateText),
            ),
            Text(
              val.toStringAsFixed(3),
              style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w800, fontFamily: 'monospace', color: opDarkText),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBottomActionBar() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: opBorder)),
      ),
      child: SafeArea(
        top: false,
        child: Row(
          children: [
            Expanded(
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  side: const BorderSide(color: opBorder),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                onPressed: _handleCancel,
                child: const Text(
                  'Cancel',
                  style: TextStyle(color: opDarkText, fontWeight: FontWeight.w700),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              flex: 2,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: opBrandGreen,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  elevation: 0,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                icon: _saving
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                      )
                    : const Icon(Icons.check_circle_outline_rounded, size: 18),
                label: Text(
                  _saving ? 'Saving Ground Truth...' : 'Save Ground Truth (${_humanAnnotations.length})',
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                ),
                onPressed: _saving ? null : _handleSave,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
