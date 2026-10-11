import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' hide Path;

import '../api_service.dart';
import 'operational_portal_ui.dart';

// ============================================================================
// CIVICFIX AI — GIS INCIDENT COMMAND CENTER SCREEN
// ============================================================================
// Dedicated full-screen interactive municipal GIS command map for officers.
// Features:
// - Live OpenStreetMap & Tactical Municipal Vector Grid
// - Category-specific icon/emoji badges with priority-colored border rings
// - Micro-offset for coincident coordinates
// - Interactive bottom sheet incident dossiers with direct navigation
// - Filter bottom sheet (Category, Priority, Status, Date)
// - Map layers & display options (Satellite disabled as unavailable)
// - Real spatial hotspot cluster detection (~500m radius)
// - Comprehensive dual-encoding visual legend (WHAT vs URGENCY)
// ============================================================================

class GisCommandCenterMapScreen extends StatefulWidget {
  final List<dynamic>? complaints;
  final String? initialSelectedId;
  final Future<Map<String, dynamic>> Function()? customComplaintsLoader;
  final void Function(BuildContext context, String complaintId)? onNavigateToDetail;

  const GisCommandCenterMapScreen({
    super.key,
    this.complaints,
    this.initialSelectedId,
    this.customComplaintsLoader,
    this.onNavigateToDetail,
  });

  @override
  State<GisCommandCenterMapScreen> createState() =>
      _GisCommandCenterMapScreenState();
}

class _GisCommandCenterMapScreenState extends State<GisCommandCenterMapScreen>
    with SingleTickerProviderStateMixin {
  final MapController _mapController = MapController();

  List<Map<String, dynamic>> _complaints = [];
  bool _isLoading = false;
  String? _errorMessage;

  // Selected incident
  String? _selectedComplaintId;

  // Layer settings: 'standard' (OSM) or 'tactical' (Vector Canvas)
  String _baseLayer = 'standard';

  // Filters
  String? _selectedCategory; // null = all
  String? _selectedPriority; // null = all
  String? _selectedStatus; // null = all
  String _selectedDateFilter = 'all'; // 'all', '24h', '7d', '30d'

  // Display toggles
  bool _showHighPriority = true;
  bool _showMediumPriority = true;
  bool _showLowPriority = true;
  bool _showHotspots = false;
  bool _showMiniLegend = false;

  // Map center & zoom defaults (Dehradun Municipal Corporation Area)
  static const LatLng _defaultCenter = LatLng(30.3165, 78.0322);
  static const double _defaultZoom = 13.5;

  @override
  void initState() {
    super.initState();
    _selectedComplaintId = widget.initialSelectedId;
    if (widget.complaints != null && widget.complaints!.isNotEmpty) {
      _complaints = widget.complaints!
          .map((c) => Map<String, dynamic>.from(c as Map))
          .toList();
    } else {
      _loadComplaints();
    }
  }

  Future<void> _loadComplaints() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      if (widget.customComplaintsLoader != null) {
        final res = await widget.customComplaintsLoader!();
        final list = (res['complaints'] as List<dynamic>? ?? [])
            .map((c) => Map<String, dynamic>.from(c as Map))
            .toList();
        if (mounted) {
          setState(() {
            _complaints = list;
            _isLoading = false;
          });
          _fitAllMarkers();
        }
      } else {
        final res = await ApiService.getOfficerComplaints();
        final list = (res['complaints'] as List<dynamic>? ?? [])
            .map((c) => Map<String, dynamic>.from(c as Map))
            .toList();
        if (mounted) {
          setState(() {
            _complaints = list;
            _isLoading = false;
          });
          _fitAllMarkers();
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage = e.toString().replaceFirst('Exception: ', '');
          _isLoading = false;
        });
      }
    }
  }

  // ==========================================================================
  // COORDINATE PARSING & MICRO-OFFSET HANDLING
  // ==========================================================================
  double? _parseCoord(dynamic val) {
    if (val == null) return null;
    if (val is num) return val.toDouble();
    return double.tryParse(val.toString().trim());
  }

  bool _isValidCoord(double? lat, double? lng) {
    if (lat == null || lng == null) return false;
    if (lat < -90 || lat > 90 || lng < -180 || lng > 180) return false;
    if (lat.abs() < 0.0001 && lng.abs() < 0.0001) return false;
    return true;
  }

  Map<String, LatLng> _computeMarkerCoordinates(
      List<Map<String, dynamic>> items) {
    final Map<String, List<Map<String, dynamic>>> coordGroups = {};
    for (final item in items) {
      final lat = _parseCoord(item['latitude']);
      final lng = _parseCoord(item['longitude']);
      if (_isValidCoord(lat, lng)) {
        final key = '${lat!.toStringAsFixed(5)}_${lng!.toStringAsFixed(5)}';
        coordGroups.putIfAbsent(key, () => []).add(item);
      }
    }

    final Map<String, LatLng> result = {};
    for (final entry in coordGroups.entries) {
      final group = entry.value;
      if (group.length == 1) {
        final item = group.first;
        final id = item['id']?.toString() ?? '';
        final lat = _parseCoord(item['latitude'])!;
        final lng = _parseCoord(item['longitude'])!;
        result[id] = LatLng(lat, lng);
      } else {
        // Distribute coincident markers in a subtle micro-circle (~20m)
        const offsetRadius = 0.00020;
        for (int i = 0; i < group.length; i++) {
          final item = group[i];
          final id = item['id']?.toString() ?? '';
          final baseLat = _parseCoord(item['latitude'])!;
          final baseLng = _parseCoord(item['longitude'])!;
          final angle = (2 * math.pi * i) / group.length;
          final dLat = offsetRadius * math.cos(angle);
          final dLng = offsetRadius * math.sin(angle);
          result[id] = LatLng(baseLat + dLat, baseLng + dLng);
        }
      }
    }
    return result;
  }

  // ==========================================================================
  // FILTERING LOGIC
  // ==========================================================================
  List<Map<String, dynamic>> get _filteredComplaints {
    return _complaints.where((c) {
      // 1. Priority filter
      final prio = (c['priority'] ?? c['severity'] ?? 'medium')
          .toString()
          .toLowerCase();
      if (prio == 'high' && !_showHighPriority) return false;
      if (prio == 'medium' && !_showMediumPriority) return false;
      if (prio == 'low' && !_showLowPriority) return false;

      if (_selectedPriority != null &&
          prio != _selectedPriority!.toLowerCase()) {
        return false;
      }

      // 2. Category filter
      if (_selectedCategory != null) {
        final cat = (c['category'] ?? '').toString().toLowerCase();
        if (!cat.contains(_selectedCategory!.toLowerCase())) return false;
      }

      // 3. Status filter
      if (_selectedStatus != null) {
        final st = (c['status'] ?? '').toString().toLowerCase();
        if (st != _selectedStatus!.toLowerCase()) return false;
      }

      // 4. Date filter
      if (_selectedDateFilter != 'all') {
        final reportedAtStr = c['reported_at'] as String?;
        if (reportedAtStr != null) {
          final dt = DateTime.tryParse(reportedAtStr);
          if (dt != null) {
            final now = DateTime.now();
            final diff = now.difference(dt);
            if (_selectedDateFilter == '24h' && diff.inHours > 24) return false;
            if (_selectedDateFilter == '7d' && diff.inDays > 7) return false;
            if (_selectedDateFilter == '30d' && diff.inDays > 30) return false;
          }
        }
      }

      return true;
    }).toList();
  }

  int get _activeFilterCount {
    int count = 0;
    if (_selectedCategory != null) count++;
    if (_selectedPriority != null) count++;
    if (_selectedStatus != null) count++;
    if (_selectedDateFilter != 'all') count++;
    if (!_showHighPriority || !_showMediumPriority || !_showLowPriority) {
      count++;
    }
    return count;
  }

  // ==========================================================================
  // CAMERA CONTROLS
  // ==========================================================================
  void _zoomIn() {
    final current = _mapController.camera.zoom;
    _mapController.move(_mapController.camera.center, current + 1.0);
  }

  void _zoomOut() {
    final current = _mapController.camera.zoom;
    _mapController.move(_mapController.camera.center, current - 1.0);
  }

  void _fitAllMarkers() {
    final filtered = _filteredComplaints;
    final validPoints = <LatLng>[];

    for (final c in filtered) {
      final lat = _parseCoord(c['latitude']);
      final lng = _parseCoord(c['longitude']);
      if (_isValidCoord(lat, lng)) {
        validPoints.add(LatLng(lat!, lng!));
      }
    }

    if (validPoints.isEmpty) {
      _mapController.move(_defaultCenter, _defaultZoom);
      return;
    }

    if (validPoints.length == 1) {
      _mapController.move(validPoints.first, 15.5);
      return;
    }

    try {
      _mapController.fitCamera(
        CameraFit.coordinates(
          coordinates: validPoints,
          padding: const EdgeInsets.symmetric(horizontal: 48, vertical: 64),
          maxZoom: 16.5,
          minZoom: 10.0,
        ),
      );
    } catch (_) {
      _mapController.move(validPoints.first, 14.0);
    }
  }

  void _centerOnComplaint(Map<String, dynamic> c) {
    final lat = _parseCoord(c['latitude']);
    final lng = _parseCoord(c['longitude']);
    if (_isValidCoord(lat, lng)) {
      _mapController.move(LatLng(lat!, lng!), 16.5);
    }
  }

  // ==========================================================================
  // SPATIAL HOTSPOT CLUSTERING (~500m radius)
  // ==========================================================================
  List<_SpatialHotspot> _computeHotspots() {
    final valid = <Map<String, dynamic>>[];
    for (final item in _filteredComplaints) {
      final lat = _parseCoord(item['latitude']);
      final lng = _parseCoord(item['longitude']);
      if (_isValidCoord(lat, lng)) {
        valid.add(item);
      }
    }

    final visited = <Map<String, dynamic>>{};
    final clusters = <_SpatialHotspot>[];
    const radiusDeg = 0.0050; // ~500 meters

    for (final item in valid) {
      if (visited.contains(item)) continue;
      final itemLat = _parseCoord(item['latitude'])!;
      final itemLng = _parseCoord(item['longitude'])!;

      final clusterItems = [item];
      visited.add(item);

      for (final other in valid) {
        if (visited.contains(other)) continue;
        final oLat = _parseCoord(other['latitude'])!;
        final oLng = _parseCoord(other['longitude'])!;
        final dLat = itemLat - oLat;
        final dLng = itemLng - oLng;
        final dist = math.sqrt(dLat * dLat + dLng * dLng);
        if (dist <= radiusDeg) {
          clusterItems.add(other);
          visited.add(other);
        }
      }

      if (clusterItems.length >= 2) {
        double sumLat = 0;
        double sumLng = 0;
        for (final ci in clusterItems) {
          sumLat += _parseCoord(ci['latitude'])!;
          sumLng += _parseCoord(ci['longitude'])!;
        }
        final cLat = sumLat / clusterItems.length;
        final cLng = sumLng / clusterItems.length;

        final loc = clusterItems.first['location']?.toString() ?? 'Municipal Zone';
        clusters.add(_SpatialHotspot(
          centroid: LatLng(cLat, cLng),
          items: clusterItems,
          label: loc,
        ));
      }
    }

    clusters.sort((a, b) => b.count.compareTo(a.count));
    return clusters;
  }

  // ==========================================================================
  // BUILD METHOD
  // ==========================================================================
  @override
  Widget build(BuildContext context) {
    final filtered = _filteredComplaints;
    final totalGeoLocated = filtered.where((c) {
      final lat = _parseCoord(c['latitude']);
      final lng = _parseCoord(c['longitude']);
      return _isValidCoord(lat, lng);
    }).length;

    final selectedComplaint = _selectedComplaintId == null
        ? null
        : _complaints.firstWhere(
            (c) => c['id'] == _selectedComplaintId,
            orElse: () => <String, dynamic>{},
          );

    return Scaffold(
      backgroundColor: opCreamBg,
      body: SafeArea(
        child: Stack(
          children: [
            // 1. BASE MAP LAYER (Live OSM or Tactical Canvas)
            Positioned.fill(
              child: _baseLayer == 'standard'
                  ? _buildStandardMap(filtered)
                  : _buildTacticalGrid(filtered),
            ),

            // 2. TOP COMMAND HEADER / APP BAR
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: _buildCommandHeader(totalGeoLocated, filtered.length),
            ),

            // 3. ACTIVE FILTERS BANNER (If any filters applied)
            if (_activeFilterCount > 0)
              Positioned(
                top: 74,
                left: 12,
                right: 12,
                child: _buildActiveFiltersBanner(),
              ),

            // 4. FLOATING HUD CONTROLS (Right side column)
            Positioned(
              right: 12,
              bottom: (selectedComplaint != null && selectedComplaint.isNotEmpty)
                  ? 270
                  : 32,
              child: _buildFloatingControls(),
            ),

            // 5. MINI INCIDENT LEGEND OVERLAY (If toggled on)
            if (_showMiniLegend)
              Positioned(
                left: 12,
                bottom: (selectedComplaint != null && selectedComplaint.isNotEmpty)
                    ? 270
                    : 32,
                child: _buildMiniLegendOverlay(),
              ),

            // 6. INTERACTIVE INCIDENT DOSSIER BOTTOM SHEET / CARD
            if (selectedComplaint != null && selectedComplaint.isNotEmpty)
              Positioned(
                left: 10,
                right: 10,
                bottom: 10,
                child: _buildIncidentDetailCard(selectedComplaint),
              ),

            // 7. LOADING OVERLAY
            if (_isLoading)
              Positioned.fill(
                child: Container(
                  color: Colors.black.withValues(alpha: 0.25),
                  child: const Center(
                    child: CircularProgressIndicator(color: opForestGreen),
                  ),
                ),
              ),

            // 8. ERROR BANNER
            if (_errorMessage != null)
              Positioned(
                bottom: 20,
                left: 20,
                right: 20,
                child: _buildErrorBanner(),
              ),
          ],
        ),
      ),
    );
  }

  // ==========================================================================
  // TOP COMMAND HEADER
  // ==========================================================================
  Widget _buildCommandHeader(int geoCount, int totalFiltered) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: opSurface.withValues(alpha: 0.96),
        border: const Border(
          bottom: BorderSide(color: opBorder, width: 1.0),
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0F000000),
            blurRadius: 10,
            offset: Offset(0, 3),
          ),
        ],
      ),
      child: Row(
        children: [
          // Back button
          Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: () => Navigator.of(context).maybePop(),
              borderRadius: BorderRadius.circular(10),
              child: Container(
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(
                  color: opCreamBg,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: opBorder),
                ),
                child: const Icon(
                  Icons.arrow_back_rounded,
                  size: 20,
                  color: opForestGreen,
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),

          // Title & Live Count
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 5, vertical: 1.5),
                      decoration: BoxDecoration(
                        color: opForestGreen,
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: const Text(
                        'GIS',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 9,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 0.8,
                        ),
                      ),
                    ),
                    const SizedBox(width: 5),
                    const Text(
                      'INCIDENT COMMAND',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 0.8,
                        color: opForestGreen,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Row(
                  children: [
                    Container(
                      width: 6,
                      height: 6,
                      decoration: const BoxDecoration(
                        color: opBrandGreen,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 5),
                    Flexible(
                      child: Text(
                        '$geoCount Geo-located • Dehradun Division',
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: opSlateText,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),

          // Actions: Layers & Filters
          _headerActionButton(
            icon: Icons.layers_rounded,
            tooltip: 'Map Layers',
            onTap: _showLayersModal,
          ),
          const SizedBox(width: 6),
          _headerActionButton(
            icon: Icons.tune_rounded,
            tooltip: 'Filter Incidents',
            badgeCount: _activeFilterCount,
            onTap: _showFiltersModal,
          ),
          const SizedBox(width: 6),
          _headerActionButton(
            icon: Icons.refresh_rounded,
            tooltip: 'Refresh',
            onTap: _loadComplaints,
          ),
        ],
      ),
    );
  }

  Widget _headerActionButton({
    required IconData icon,
    required String tooltip,
    required VoidCallback onTap,
    int badgeCount = 0,
  }) {
    return Material(
      color: Colors.transparent,
      child: Tooltip(
        message: tooltip,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(10),
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Container(
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(
                  color: badgeCount > 0
                      ? opForestGreen.withValues(alpha: 0.08)
                      : opCreamBg,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: badgeCount > 0 ? opForestGreen : opBorder,
                  ),
                ),
                child: Icon(
                  icon,
                  size: 19,
                  color: badgeCount > 0 ? opForestGreen : opDarkText,
                ),
              ),
              if (badgeCount > 0)
                Positioned(
                  top: -4,
                  right: -4,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 4.5, vertical: 1.5),
                    decoration: BoxDecoration(
                      color: opForestGreen,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: Colors.white, width: 1.2),
                    ),
                    child: Text(
                      '$badgeCount',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 9,
                        fontWeight: FontWeight.w900,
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

  // ==========================================================================
  // ACTIVE FILTERS BANNER
  // ==========================================================================
  Widget _buildActiveFiltersBanner() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: opSurface.withValues(alpha: 0.94),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: opBorder),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0A000000),
            blurRadius: 6,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        children: [
          const Icon(Icons.filter_alt_rounded, size: 14, color: opForestGreen),
          const SizedBox(width: 6),
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  if (_selectedCategory != null)
                    _filterChip('Cat: $_selectedCategory', () {
                      setState(() => _selectedCategory = null);
                    }),
                  if (_selectedPriority != null)
                    _filterChip('Priority: $_selectedPriority', () {
                      setState(() => _selectedPriority = null);
                    }),
                  if (_selectedStatus != null)
                    _filterChip('Status: $_selectedStatus', () {
                      setState(() => _selectedStatus = null);
                    }),
                  if (_selectedDateFilter != 'all')
                    _filterChip('Date: $_selectedDateFilter', () {
                      setState(() => _selectedDateFilter = 'all');
                    }),
                  if (!_showHighPriority || !_showMediumPriority || !_showLowPriority)
                    _filterChip('Hidden Priorities', () {
                      setState(() {
                        _showHighPriority = true;
                        _showMediumPriority = true;
                        _showLowPriority = true;
                      });
                    }),
                ],
              ),
            ),
          ),
          InkWell(
            onTap: _resetAllFilters,
            child: const Padding(
              padding: EdgeInsets.symmetric(horizontal: 4, vertical: 2),
              child: Text(
                'Clear',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: opHighRed,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _filterChip(String text, VoidCallback onRemove) {
    return Container(
      margin: const EdgeInsets.only(right: 6),
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
      decoration: BoxDecoration(
        color: opCreamBg,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: opBorder),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            text,
            style: const TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              color: opDarkText,
            ),
          ),
          const SizedBox(width: 4),
          InkWell(
            onTap: onRemove,
            child: const Icon(Icons.close_rounded, size: 12, color: opSlateText),
          ),
        ],
      ),
    );
  }

  // ==========================================================================
  // FLOATING HUD CONTROLS
  // ==========================================================================
  Widget _buildFloatingControls() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Zoom In
        _floatingButton(
          icon: Icons.add_rounded,
          tooltip: 'Zoom In',
          onTap: _zoomIn,
        ),
        const SizedBox(height: 6),

        // Zoom Out
        _floatingButton(
          icon: Icons.remove_rounded,
          tooltip: 'Zoom Out',
          onTap: _zoomOut,
        ),
        const SizedBox(height: 6),

        // Fit All Bounds
        _floatingButton(
          icon: Icons.crop_free_rounded,
          tooltip: 'Fit All Incidents',
          onTap: _fitAllMarkers,
        ),
        const SizedBox(height: 12),

        // Hotspot toggle
        _floatingButton(
          icon: Icons.local_fire_department_rounded,
          tooltip: 'Toggle Hotspot Clusters',
          active: _showHotspots,
          activeColor: opHighRed,
          onTap: () {
            HapticFeedback.selectionClick();
            setState(() => _showHotspots = !_showHotspots);
          },
        ),
        const SizedBox(height: 6),

        // Legend toggle
        _floatingButton(
          icon: Icons.info_outline_rounded,
          tooltip: 'Toggle Incident Legend',
          active: _showMiniLegend,
          onTap: () {
            HapticFeedback.selectionClick();
            setState(() => _showMiniLegend = !_showMiniLegend);
          },
        ),
      ],
    );
  }

  Widget _floatingButton({
    required IconData icon,
    required String tooltip,
    required VoidCallback onTap,
    bool active = false,
    Color? activeColor,
  }) {
    final effectiveColor = activeColor ?? opForestGreen;
    return Material(
      color: Colors.transparent,
      child: Tooltip(
        message: tooltip,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: active ? effectiveColor : opSurface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: active ? effectiveColor : opBorder,
                width: 1.2,
              ),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x1A000000),
                  blurRadius: 8,
                  offset: Offset(0, 3),
                ),
              ],
            ),
            child: Icon(
              icon,
              size: 20,
              color: active ? Colors.white : opDarkText,
            ),
          ),
        ),
      ),
    );
  }

  // ==========================================================================
  // MINI LEGEND OVERLAY
  // ==========================================================================
  Widget _buildMiniLegendOverlay() {
    return Material(
      color: Colors.transparent,
      child: Container(
        width: 200,
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: opSurface.withValues(alpha: 0.95),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: opBorder),
          boxShadow: const [
            BoxShadow(
              color: Color(0x1F000000),
              blurRadius: 10,
              offset: Offset(0, 4),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'INCIDENT LEGEND',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 0.8,
                      color: opForestGreen,
                    ),
                  ),
                ),
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _showComprehensiveLegendModal,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: opForestGreen.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: const Text(
                      'More',
                      style: TextStyle(
                        fontSize: 9.5,
                        fontWeight: FontWeight.w800,
                        color: opBrandGreen,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const Divider(height: 12, thickness: 0.8, color: opBorder),
            const Text(
              'BORDER = URGENCY',
              style: TextStyle(
                fontSize: 8.5,
                fontWeight: FontWeight.w800,
                color: opSlateText,
              ),
            ),
            const SizedBox(height: 4),
            _legendItem('🔴 Red Ring', 'High Priority', opHighRed),
            _legendItem('🟠 Amber Ring', 'Medium Priority', opMedAmber),
            _legendItem('🟢 Green Ring', 'Low Priority', opBrandGreen),
            const SizedBox(height: 6),
            const Text(
              'ICON = WHAT',
              style: TextStyle(
                fontSize: 8.5,
                fontWeight: FontWeight.w800,
                color: opSlateText,
              ),
            ),
            const SizedBox(height: 4),
            const Text(
              '🕳️ Road  🗑️ Waste  💡 Light\n💧 Water  🌊 Drain  🚦 Traffic',
              style: TextStyle(fontSize: 9.5, height: 1.3),
            ),
          ],
        ),
      ),
    );
  }

  Widget _legendItem(String badge, String label, Color color) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1.5),
      child: Row(
        children: [
          Text(badge, style: const TextStyle(fontSize: 9.5)),
          const SizedBox(width: 4),
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 9.5,
                fontWeight: FontWeight.w600,
                color: color,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }

  // ==========================================================================
  // STANDARD OPENSTREETMAP VIEW
  // ==========================================================================
  Widget _buildStandardMap(List<Map<String, dynamic>> filtered) {
    final coordMap = _computeMarkerCoordinates(filtered);
    final hotspots = _showHotspots ? _computeHotspots() : <_SpatialHotspot>[];

    final markers = <Marker>[];

    // Add incident markers
    for (final c in filtered) {
      final id = c['id']?.toString() ?? '';
      final point = coordMap[id];
      if (point != null) {
        final isSelected = id == _selectedComplaintId;

        markers.add(
          Marker(
            point: point,
            width: isSelected ? 48 : 38,
            height: isSelected ? 48 : 38,
            alignment: Alignment.center,
            child: GestureDetector(
              onTap: () {
                HapticFeedback.selectionClick();
                setState(() {
                  _selectedComplaintId = id;
                });
                _centerOnComplaint(c);
              },
              child: OperationalCategoryMarkerBadge(
                complaint: c,
                size: isSelected ? 44 : 34,
                isSelected: isSelected,
              ),
            ),
          ),
        );
      }
    }

    // Add hotspot markers if toggled
    for (final hs in hotspots) {
      markers.add(
        Marker(
          point: hs.centroid,
          width: 70,
          height: 70,
          alignment: Alignment.center,
          child: GestureDetector(
            onTap: () {
              HapticFeedback.lightImpact();
              _mapController.move(hs.centroid, 16.0);
            },
            child: Container(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: opHighRed.withValues(alpha: 0.18),
                border: Border.all(
                  color: opHighRed.withValues(alpha: 0.60),
                  width: 2.0,
                ),
              ),
              child: Center(
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                  decoration: BoxDecoration(
                    color: opHighRed,
                    borderRadius: BorderRadius.circular(10),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x33000000),
                        blurRadius: 4,
                        offset: Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text('🔥', style: TextStyle(fontSize: 10)),
                      const SizedBox(width: 2),
                      Text(
                        '${hs.count}',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 10,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return FlutterMap(
      mapController: _mapController,
      options: MapOptions(
        initialCenter: _defaultCenter,
        initialZoom: _defaultZoom,
        minZoom: 6.0,
        maxZoom: 18.5,
        interactionOptions: const InteractionOptions(
          flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
        ),
        onTap: (_, _) {
          if (_selectedComplaintId != null) {
            setState(() {
              _selectedComplaintId = null;
            });
          }
        },
      ),
      children: [
        TileLayer(
          urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
          userAgentPackageName: 'com.civicfix.civicfix_app',
        ),
        MarkerLayer(markers: markers),
      ],
    );
  }

  // ==========================================================================
  // TACTICAL MUNICIPAL VECTOR GRID
  // ==========================================================================
  Widget _buildTacticalGrid(List<Map<String, dynamic>> filtered) {
    return _TacticalVectorGridWidget(
      complaints: filtered,
      selectedId: _selectedComplaintId,
      onSelect: (c) {
        setState(() {
          _selectedComplaintId = c['id']?.toString();
        });
      },
    );
  }

  // ==========================================================================
  // INTERACTIVE INCIDENT DOSSIER BOTTOM SHEET / CARD
  // ==========================================================================
  Widget _buildIncidentDetailCard(Map<String, dynamic> c) {
    final id = c['id']?.toString() ?? 'N/A';
    final category = c['category']?.toString() ?? 'Civic Incident';
    final priority = (c['priority'] ?? c['severity'] ?? 'medium').toString();
    final status = (c['status'] ?? 'submitted').toString().toUpperCase();
    final location = c['location']?.toString() ?? 'Municipal Area, Dehradun';
    final desc = c['citizen_description'] ?? c['description'] ?? 'No citizen description provided.';
    final lat = _parseCoord(c['latitude']);
    final lng = _parseCoord(c['longitude']);
    final reportedAt = c['reported_at']?.toString() ?? 'Recently';

    Color priorityColor = opMedAmber;
    if (priority.toLowerCase() == 'high') priorityColor = opHighRed;
    if (priority.toLowerCase() == 'low') priorityColor = opBrandGreen;

    Color statusColor = const Color(0xFF2563EB);
    if (status.contains('PROGRESS')) statusColor = opMedAmber;
    if (status.contains('RESOLV')) statusColor = opBrandGreen;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: opSurface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: opForestGreen, width: 1.5),
        boxShadow: const [
          BoxShadow(
            color: Color(0x1F000000),
            blurRadius: 18,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          // Top row: Category Badge + ID + Priority + Close
          Row(
            children: [
              OperationalCategoryMarkerBadge(
                complaint: c,
                size: 36,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      category,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w900,
                        color: opForestGreen,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'ID: $id',
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        fontFamily: 'monospace',
                        color: opSlateText,
                      ),
                    ),
                  ],
                ),
              ),
              // Status Pill
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: statusColor.withValues(alpha: 0.4)),
                ),
                child: Text(
                  status,
                  style: TextStyle(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w800,
                    color: statusColor,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              // Priority Pill
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(
                  color: priorityColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: priorityColor.withValues(alpha: 0.4)),
                ),
                child: Text(
                  priority.toUpperCase(),
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w900,
                    color: priorityColor,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              // Close button
              InkWell(
                onTap: () {
                  setState(() {
                    _selectedComplaintId = null;
                  });
                },
                borderRadius: BorderRadius.circular(16),
                child: Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: opCreamBg,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: const Icon(
                    Icons.close_rounded,
                    size: 16,
                    color: opSlateText,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),

          // Description snippet
          Text(
            desc,
            style: const TextStyle(
              fontSize: 12,
              color: opDarkText,
              height: 1.35,
            ),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 8),

          // Location & Coordinates row
          Row(
            children: [
              const Icon(Icons.location_on_rounded, size: 14, color: opForestGreen),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  location,
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: opSlateText,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (lat != null && lng != null) ...[
                const SizedBox(width: 8),
                InkWell(
                  onTap: () {
                    Clipboard.setData(
                      ClipboardData(text: '$lat, $lng'),
                    );
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Coordinates copied to clipboard'),
                        duration: Duration(seconds: 1),
                      ),
                    );
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: opCreamBg,
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(color: opBorder),
                    ),
                    child: Text(
                      '${lat.toStringAsFixed(4)}, ${lng.toStringAsFixed(4)}',
                      style: const TextStyle(
                        fontSize: 10,
                        fontFamily: 'monospace',
                        color: opForestGreen,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 6),

          // Reported timestamp
          Row(
            children: [
              const Icon(Icons.access_time_rounded, size: 13, color: opSlateText),
              const SizedBox(width: 4),
              Text(
                'Reported: $reportedAt',
                style: const TextStyle(
                  fontSize: 11,
                  color: opSlateText,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Action Buttons: View Details & Center
          Row(
            children: [
              // Center button
              if (lat != null && lng != null)
                InkWell(
                  onTap: () => _centerOnComplaint(c),
                  borderRadius: BorderRadius.circular(10),
                  child: Container(
                    padding: const EdgeInsets.all(9),
                    margin: const EdgeInsets.only(right: 8),
                    decoration: BoxDecoration(
                      color: opCreamBg,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: opBorder),
                    ),
                    child: const Icon(
                      Icons.my_location_rounded,
                      size: 18,
                      color: opForestGreen,
                    ),
                  ),
                ),

              // View Full Details Button
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: () {
                    if (widget.onNavigateToDetail != null) {
                      widget.onNavigateToDetail!(context, id);
                    } else {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text('Opening Incident Dossier $id'),
                        ),
                      );
                    }
                  },
                  icon: const Icon(Icons.open_in_new_rounded, size: 16),
                  label: const Text(
                    'VIEW COMPLAINT DOSSIER',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 0.8,
                    ),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: opForestGreen,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 11),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    elevation: 1,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ==========================================================================
  // FILTERS MODAL BOTTOM SHEET
  // ==========================================================================
  void _showFiltersModal() {
    showModalBottomSheet(
      context: context,
      backgroundColor: opSurface,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (modalCtx, setModalState) {
            final activeTotal = _filteredComplaints.length;

            return Padding(
              padding: EdgeInsets.only(
                left: 16,
                right: 16,
                top: 14,
                bottom: MediaQuery.of(modalCtx).viewInsets.bottom + 20,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Handle
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: opBorder,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),

                  // Header
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'FILTER GIS INCIDENTS',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 0.8,
                          color: opForestGreen,
                        ),
                      ),
                      TextButton(
                        onPressed: () {
                          _resetAllFilters();
                          setModalState(() {});
                          setState(() {});
                        },
                        child: const Text(
                          'Reset All',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: opHighRed,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const Divider(height: 16, color: opBorder),

                  // 1. Category Filter
                  const Text(
                    'INCIDENT CATEGORY',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.6,
                      color: opSlateText,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      _choiceChip('All Categories', _selectedCategory == null, () {
                        setModalState(() => _selectedCategory = null);
                        setState(() => _selectedCategory = null);
                      }),
                      ...[
                        'Pothole',
                        'Road',
                        'Waste',
                        'Streetlight',
                        'Water',
                        'Drainage',
                        'Traffic',
                      ].map((cat) {
                        final isSel = _selectedCategory == cat;
                        final emoji = CivicCategoryInfo.forCategory(cat).emoji;
                        return _choiceChip('$emoji $cat', isSel, () {
                          setModalState(() {
                            _selectedCategory = isSel ? null : cat;
                          });
                          setState(() {
                            _selectedCategory = isSel ? null : cat;
                          });
                        });
                      }),
                    ],
                  ),
                  const SizedBox(height: 14),

                  // 2. Priority Filter
                  const Text(
                    'URGENCY / PRIORITY',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.6,
                      color: opSlateText,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    children: [
                      _choiceChip('All Priorities', _selectedPriority == null, () {
                        setModalState(() => _selectedPriority = null);
                        setState(() => _selectedPriority = null);
                      }),
                      _choiceChip('🔴 High', _selectedPriority == 'High', () {
                        setModalState(() {
                          _selectedPriority =
                              _selectedPriority == 'High' ? null : 'High';
                        });
                        setState(() {});
                      }),
                      _choiceChip('🟠 Medium', _selectedPriority == 'Medium', () {
                        setModalState(() {
                          _selectedPriority =
                              _selectedPriority == 'Medium' ? null : 'Medium';
                        });
                        setState(() {});
                      }),
                      _choiceChip('🟢 Low', _selectedPriority == 'Low', () {
                        setModalState(() {
                          _selectedPriority =
                              _selectedPriority == 'Low' ? null : 'Low';
                        });
                        setState(() {});
                      }),
                    ],
                  ),
                  const SizedBox(height: 14),

                  // 3. Status Filter
                  const Text(
                    'RESOLUTION STATUS',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.6,
                      color: opSlateText,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    children: [
                      _choiceChip('All Statuses', _selectedStatus == null, () {
                        setModalState(() => _selectedStatus = null);
                        setState(() => _selectedStatus = null);
                      }),
                      _choiceChip('Submitted', _selectedStatus == 'submitted', () {
                        setModalState(() {
                          _selectedStatus =
                              _selectedStatus == 'submitted' ? null : 'submitted';
                        });
                        setState(() {});
                      }),
                      _choiceChip('In Progress', _selectedStatus == 'in_progress', () {
                        setModalState(() {
                          _selectedStatus =
                              _selectedStatus == 'in_progress' ? null : 'in_progress';
                        });
                        setState(() {});
                      }),
                      _choiceChip('Resolved', _selectedStatus == 'resolved', () {
                        setModalState(() {
                          _selectedStatus =
                              _selectedStatus == 'resolved' ? null : 'resolved';
                        });
                        setState(() {});
                      }),
                    ],
                  ),
                  const SizedBox(height: 14),

                  // 4. Date Filter
                  const Text(
                    'RECENCY',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.6,
                      color: opSlateText,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    children: [
                      _choiceChip('All Time', _selectedDateFilter == 'all', () {
                        setModalState(() => _selectedDateFilter = 'all');
                        setState(() => _selectedDateFilter = 'all');
                      }),
                      _choiceChip('Past 24 Hours', _selectedDateFilter == '24h', () {
                        setModalState(() => _selectedDateFilter = '24h');
                        setState(() => _selectedDateFilter = '24h');
                      }),
                      _choiceChip('Past 7 Days', _selectedDateFilter == '7d', () {
                        setModalState(() => _selectedDateFilter = '7d');
                        setState(() => _selectedDateFilter = '7d');
                      }),
                      _choiceChip('Past 30 Days', _selectedDateFilter == '30d', () {
                        setModalState(() => _selectedDateFilter = '30d');
                        setState(() => _selectedDateFilter = '30d');
                      }),
                    ],
                  ),
                  const SizedBox(height: 18),

                  // Bottom Action: Apply
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      onPressed: () {
                        Navigator.of(modalCtx).pop();
                        _fitAllMarkers();
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: opForestGreen,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      child: Text(
                        'APPLY FILTERS ($activeTotal MATCHING)',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 0.8,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _choiceChip(String label, bool isSelected, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: isSelected ? opForestGreen : opCreamBg,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: isSelected ? opForestGreen : opBorder,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
            color: isSelected ? Colors.white : opDarkText,
          ),
        ),
      ),
    );
  }

  void _resetAllFilters() {
    setState(() {
      _selectedCategory = null;
      _selectedPriority = null;
      _selectedStatus = null;
      _selectedDateFilter = 'all';
      _showHighPriority = true;
      _showMediumPriority = true;
      _showLowPriority = true;
    });
  }

  // ==========================================================================
  // LAYERS & OPTIONS MODAL BOTTOM SHEET
  // ==========================================================================
  void _showLayersModal() {
    showModalBottomSheet(
      context: context,
      backgroundColor: opSurface,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (modalCtx, setModalState) {
            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: opBorder,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'MAP LAYERS & DISPLAY OPTIONS',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 0.8,
                      color: opForestGreen,
                    ),
                  ),
                  const Divider(height: 16, color: opBorder),

                  // Base Layer Options
                  const Text(
                    'BASE LAYER',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.6,
                      color: opSlateText,
                    ),
                  ),
                  const SizedBox(height: 8),

                  // 1. Standard Live Map
                  _baseLayerTile(
                    title: 'Standard OpenStreetMap (Live)',
                    subtitle: 'Real street grid, road network, and municipal wards',
                    icon: Icons.map_rounded,
                    isSelected: _baseLayer == 'standard',
                    onTap: () {
                      setModalState(() => _baseLayer = 'standard');
                      setState(() => _baseLayer = 'standard');
                    },
                  ),
                  const SizedBox(height: 6),

                  // 2. Tactical Vector Grid
                  _baseLayerTile(
                    title: 'Tactical Municipal Grid',
                    subtitle: 'High-contrast vector grid schematic for field operations',
                    icon: Icons.grid_4x4_rounded,
                    isSelected: _baseLayer == 'tactical',
                    onTap: () {
                      setModalState(() => _baseLayer = 'tactical');
                      setState(() => _baseLayer = 'tactical');
                    },
                  ),
                  const SizedBox(height: 6),

                  // 3. Satellite Imagery (Disabled as per Section 7)
                  _baseLayerTile(
                    title: 'Satellite Imagery',
                    subtitle: 'Unavailable — No satellite tile provider configured',
                    icon: Icons.satellite_alt_rounded,
                    isSelected: false,
                    isDisabled: true,
                    onTap: () {},
                  ),
                  const SizedBox(height: 12),

                  // Display Toggles
                  const Text(
                    'PRIORITY VISIBILITY',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.6,
                      color: opSlateText,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      _priorityToggle('High (🔴)', _showHighPriority, opHighRed, (v) {
                        setModalState(() => _showHighPriority = v);
                        setState(() => _showHighPriority = v);
                      }),
                      const SizedBox(width: 8),
                      _priorityToggle('Med (🟠)', _showMediumPriority, opMedAmber, (v) {
                        setModalState(() => _showMediumPriority = v);
                        setState(() => _showMediumPriority = v);
                      }),
                      const SizedBox(width: 8),
                      _priorityToggle('Low (🟢)', _showLowPriority, opBrandGreen, (v) {
                        setModalState(() => _showLowPriority = v);
                        setState(() => _showLowPriority = v);
                      }),
                    ],
                  ),
                  const SizedBox(height: 12),

                  // Overlays
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: const Text(
                      'Spatial Hotspot Clusters (🔥)',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: opDarkText,
                      ),
                    ),
                    subtitle: const Text(
                      'Detect and highlight multi-incident clusters (~500m)',
                      style: TextStyle(fontSize: 11, color: opSlateText),
                    ),
                    value: _showHotspots,
                    activeColor: opForestGreen,
                    onChanged: (v) {
                      setModalState(() => _showHotspots = v);
                      setState(() => _showHotspots = v);
                    },
                  ),
                ],
              ),
            ),
          );
        },
        );
      },
    );
  }

  Widget _baseLayerTile({
    required String title,
    required String subtitle,
    required IconData icon,
    required bool isSelected,
    bool isDisabled = false,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: isDisabled ? null : onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: isDisabled
              ? const Color(0xFFF1F0E9)
              : isSelected
                  ? opForestGreen.withValues(alpha: 0.08)
                  : opCreamBg,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: isSelected
                ? opForestGreen
                : isDisabled
                    ? Colors.transparent
                    : opBorder,
            width: isSelected ? 1.5 : 1.0,
          ),
        ),
        child: Row(
          children: [
            Icon(
              icon,
              size: 20,
              color: isDisabled
                  ? Colors.grey
                  : isSelected
                      ? opForestGreen
                      : opSlateText,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                          color: isDisabled ? Colors.grey : opDarkText,
                        ),
                      ),
                      if (isDisabled) ...[
                        const SizedBox(width: 6),
                        const Icon(Icons.lock_outline_rounded,
                            size: 13, color: Colors.grey),
                      ],
                    ],
                  ),
                  const SizedBox(height: 1),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 10.5,
                      color: isDisabled ? Colors.grey : opSlateText,
                    ),
                  ),
                ],
              ),
            ),
            if (isSelected)
              const Icon(
                Icons.check_circle_rounded,
                size: 18,
                color: opForestGreen,
              ),
          ],
        ),
      ),
    );
  }

  Widget _priorityToggle(
      String label, bool value, Color color, ValueChanged<bool> onChanged) {
    return Expanded(
      child: InkWell(
        onTap: () => onChanged(!value),
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
          decoration: BoxDecoration(
            color: value ? color.withValues(alpha: 0.12) : opCreamBg,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: value ? color : opBorder,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: value ? color : opSlateText,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ==========================================================================
  // COMPREHENSIVE INCIDENT LEGEND MODAL
  // ==========================================================================
  void _showComprehensiveLegendModal() {
    showModalBottomSheet(
      context: context,
      backgroundColor: opSurface,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: opBorder,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                const Text(
                  'CIVICFIX DUAL-ENCODING MAP GUIDE',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 0.8,
                    color: opForestGreen,
                  ),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Visual language encoding issue category and resolution priority',
                  style: TextStyle(fontSize: 11.5, color: opSlateText),
                ),
                const Divider(height: 16, color: opBorder),

                // 1. WHAT (Icons)
                const Text(
                  '1. CATEGORY ICON (WHAT THE ISSUE IS)',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 0.6,
                    color: opForestGreen,
                  ),
                ),
                const SizedBox(height: 8),
                _legendDetailRow('🕳️', 'Pothole & Surface Hazard',
                    'Road cavities, sinkholes, and asphalt degradation'),
                _legendDetailRow('🛣️', 'Broken Road & Footpath',
                    'Cracked pavements, sidewalk breaks, and shoulder erosion'),
                _legendDetailRow('🗑️', 'Garbage & Solid Waste',
                    'Illegal dumping, overflowing dumpsters, and street litter'),
                _legendDetailRow('💡', 'Streetlight & Electrical',
                    'Dark streetlights, faulty poles, and exposed wiring'),
                _legendDetailRow('💧', 'Water Supply & Pipeline',
                    'Main leaks, low pressure, and pipeline bursts'),
                _legendDetailRow('🌊', 'Drainage & Sewage Hazard',
                    'Blocked storm drains, sewage overflows, and standing water'),
                _legendDetailRow('🚦', 'Traffic & Road Encroachment',
                    'Signal malfunctions, traffic obstructions, and unauthorized setups'),
                _legendDetailRow('⚠️', 'Other Municipal Hazards',
                    'General public infrastructure and civic safety concerns'),
                const SizedBox(height: 14),

                // 2. URGENCY (Borders)
                const Text(
                  '2. BORDER RING COLOR (URGENCY / PRIORITY)',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 0.6,
                    color: opForestGreen,
                  ),
                ),
                const SizedBox(height: 8),
                _priorityDetailRow(
                  '🔴 RED RING',
                  'HIGH PRIORITY',
                  'Severe public safety or infrastructure risk. 24h municipal SLA.',
                  opHighRed,
                ),
                _priorityDetailRow(
                  '🟠 AMBER RING',
                  'MEDIUM PRIORITY',
                  'Significant inconvenience or developing hazard. 48-72h SLA.',
                  opMedAmber,
                ),
                _priorityDetailRow(
                  '🟢 GREEN RING',
                  'LOW PRIORITY',
                  'Cosmetic or scheduled municipal maintenance task.',
                  opBrandGreen,
                ),
                const SizedBox(height: 16),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _legendDetailRow(String emoji, String title, String desc) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: opCreamBg,
              shape: BoxShape.circle,
              border: Border.all(color: opBorder),
            ),
            child: Center(
              child: Text(emoji, style: const TextStyle(fontSize: 16)),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: opDarkText,
                  ),
                ),
                Text(
                  desc,
                  style: const TextStyle(
                    fontSize: 11,
                    color: opSlateText,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _priorityDetailRow(
      String tag, String title, String desc, Color color) {
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 4),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(4),
            ),
            child: Text(
              tag,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 9.5,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w900,
                    color: color,
                  ),
                ),
                Text(
                  desc,
                  style: const TextStyle(
                    fontSize: 10.5,
                    color: opSlateText,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ==========================================================================
  // ERROR BANNER
  // ==========================================================================
  Widget _buildErrorBanner() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: opHighRed.withValues(alpha: 0.95),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          const Icon(Icons.error_outline_rounded,
              color: Colors.white, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              _errorMessage!,
              style: const TextStyle(color: Colors.white, fontSize: 12),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.close_rounded,
                color: Colors.white, size: 16),
            onPressed: () => setState(() => _errorMessage = null),
          ),
        ],
      ),
    );
  }
}

// ============================================================================
// SPATIAL HOTSPOT MODEL
// ============================================================================
class _SpatialHotspot {
  final LatLng centroid;
  final List<Map<String, dynamic>> items;
  final String label;

  _SpatialHotspot({
    required this.centroid,
    required this.items,
    required this.label,
  });

  int get count => items.length;
}

// ============================================================================
// TACTICAL MUNICIPAL VECTOR GRID WIDGET (BASE LAYER ALTERNATIVE)
// ============================================================================
class _TacticalVectorGridWidget extends StatefulWidget {
  final List<Map<String, dynamic>> complaints;
  final String? selectedId;
  final ValueChanged<Map<String, dynamic>> onSelect;

  const _TacticalVectorGridWidget({
    required this.complaints,
    required this.selectedId,
    required this.onSelect,
  });

  @override
  State<_TacticalVectorGridWidget> createState() =>
      _TacticalVectorGridWidgetState();
}

class _TacticalVectorGridWidgetState extends State<_TacticalVectorGridWidget> {
  final TransformationController _controller = TransformationController();

  @override
  Widget build(BuildContext context) {
    return Container(
      color: const Color(0xFF071912), // Deep tactical command background
      child: InteractiveViewer(
        transformationController: _controller,
        boundaryMargin: const EdgeInsets.all(200),
        minScale: 0.5,
        maxScale: 4.0,
        child: CustomPaint(
          size: const Size(1200, 1200),
          painter: _TacticalGridPainter(
            complaints: widget.complaints,
            selectedId: widget.selectedId,
          ),
          child: SizedBox(
            width: 1200,
            height: 1200,
            child: Stack(
              children: _buildTacticalMarkers(),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _buildTacticalMarkers() {
    final widgets = <Widget>[];

    // Compute bounding box for projection to 1200x1200 canvas
    double minLat = 30.20;
    double maxLat = 30.40;
    double minLng = 77.95;
    double maxLng = 78.18;

    for (final c in widget.complaints) {
      final latVal = c['latitude'];
      final lngVal = c['longitude'];
      double? lat = latVal is num ? latVal.toDouble() : double.tryParse(latVal.toString());
      double? lng = lngVal is num ? lngVal.toDouble() : double.tryParse(lngVal.toString());
      if (lat != null && lng != null) {
        if (lat < minLat) minLat = lat - 0.02;
        if (lat > maxLat) maxLat = lat + 0.02;
        if (lng < minLng) minLng = lng - 0.02;
        if (lng > maxLng) maxLng = lng + 0.02;
      }
    }

    final dLat = (maxLat - minLat).abs();
    final dLng = (maxLng - minLng).abs();

    for (final c in widget.complaints) {
      final id = c['id']?.toString() ?? '';
      final latVal = c['latitude'];
      final lngVal = c['longitude'];
      double? lat = latVal is num ? latVal.toDouble() : double.tryParse(latVal.toString());
      double? lng = lngVal is num ? lngVal.toDouble() : double.tryParse(lngVal.toString());

      if (lat != null && lng != null && dLat > 0 && dLng > 0) {
        final xNorm = (lng - minLng) / dLng;
        final yNorm = 1.0 - ((lat - minLat) / dLat);

        final x = 80 + xNorm * (1200 - 160);
        final y = 80 + yNorm * (1200 - 160);

        final isSelected = id == widget.selectedId;

        widgets.add(
          Positioned(
            left: x - 18,
            top: y - 18,
            child: GestureDetector(
              onTap: () {
                HapticFeedback.selectionClick();
                widget.onSelect(c);
              },
              child: OperationalCategoryMarkerBadge(
                complaint: c,
                size: isSelected ? 42 : 32,
                isSelected: isSelected,
              ),
            ),
          ),
        );
      }
    }

    return widgets;
  }
}

class _TacticalGridPainter extends CustomPainter {
  final List<Map<String, dynamic>> complaints;
  final String? selectedId;

  _TacticalGridPainter({
    required this.complaints,
    required this.selectedId,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final gridPaint = Paint()
      ..color = const Color(0xFF0F3D2C).withValues(alpha: 0.5)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;

    final radarPaint = Paint()
      ..color = const Color(0xFF138808).withValues(alpha: 0.15)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;

    // Draw coordinate grid
    const step = 80.0;
    for (double x = 0; x <= size.width; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), gridPaint);
    }
    for (double y = 0; y <= size.height; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    // Draw radar range rings at center
    final center = Offset(size.width / 2, size.height / 2);
    canvas.drawCircle(center, 120, radarPaint);
    canvas.drawCircle(center, 240, radarPaint);
    canvas.drawCircle(center, 380, radarPaint);
    canvas.drawCircle(center, 520, radarPaint);

    // Crosshairs at center
    final crossPaint = Paint()
      ..color = const Color(0xFF138808).withValues(alpha: 0.4)
      ..strokeWidth = 1.2;
    canvas.drawLine(Offset(center.dx - 20, center.dy),
        Offset(center.dx + 20, center.dy), crossPaint);
    canvas.drawLine(Offset(center.dx, center.dy - 20),
        Offset(center.dx, center.dy + 20), crossPaint);

    // HQ label at center
    final tp = TextPainter(
      text: const TextSpan(
        text: 'DEHRADUN MUNICIPAL HQ [30.3165°N, 78.0322°E]',
        style: TextStyle(
          color: Color(0xFF138808),
          fontSize: 10,
          fontWeight: FontWeight.w800,
          letterSpacing: 1.0,
        ),
      ),
      textDirection: TextDirection.ltr,
    );
    tp.layout();
    tp.paint(canvas, Offset(center.dx - tp.width / 2, center.dy + 10));
  }

  @override
  bool shouldRepaint(covariant _TacticalGridPainter oldDelegate) {
    return oldDelegate.selectedId != selectedId ||
        oldDelegate.complaints != complaints;
  }
}
