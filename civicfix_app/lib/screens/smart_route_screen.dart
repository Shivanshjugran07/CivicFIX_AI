import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../api_service.dart';
import '../core/services/emergency_platform_service.dart';
import '../core/services/live_navigation_service.dart';
import '../core/services/permission_service.dart';

class SmartRouteScreen extends StatefulWidget {
  final double? initialOriginLat;
  final double? initialOriginLon;
  final double? initialDestLat;
  final double? initialDestLon;
  final String? initialDestName;
  final LiveNavigationController? navigationController;

  const SmartRouteScreen({
    super.key,
    this.initialOriginLat,
    this.initialOriginLon,
    this.initialDestLat,
    this.initialDestLon,
    this.initialDestName,
    this.navigationController,
  });

  @override
  State<SmartRouteScreen> createState() => _SmartRouteScreenState();
}

class _SmartRouteScreenState extends State<SmartRouteScreen> {
  final MapController _mapController = MapController();
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();

  // Location State
  double? _userLat;
  double? _userLon;
  bool _loadingLocation = false;
  String? _locationError;
  bool _locationPermissionDenied = false;

  // Destination State
  LatLng? _destinationPoint;
  String? _destinationName;
  String? _destinationAddress;
  String? _destinationPhone;
  bool _isRouteSaved = false;
  bool _isOverviewMode = false;
  bool _hasTriggeredArrivalDialog = false;

  bool get _isSearchActive =>
      _searchFocusNode.hasFocus ||
      (_showSearchResults && _searchResults.isNotEmpty) ||
      _isSearching;

  // Search State
  Timer? _debounceTimer;
  bool _isSearching = false;
  List<DestinationPlace> _searchResults = [];
  bool _showSearchResults = false;

  // Routing State
  bool _calculatingRoutes = false;
  String? _routeError;
  List<SmartRoute> _routes = [];
  int _selectedRouteIndex = 0;
  bool _showSteps = false;

  // Phase 2: Civic Intelligence State
  List<Complaint> _civicComplaints = [];
  bool _loadingComplaints = false;
  String? _complaintsError;
  Complaint? _selectedComplaint;
  bool _showCivicHazards = true;

  // Phase 3: Safety & Emergency Intelligence State
  bool _nightSafetyMode = false;
  bool _isTripSharingActive = false;
  String _emergencyPlaceType = 'hospital'; // 'hospital' or 'police'
  List<EmergencyPlace> _emergencyPlaces = [];
  bool _loadingEmergencyPlaces = false;
  String? _emergencyPlacesError;

  // Phase 4: Weather & Waterlogging Intelligence State
  WeatherInfo? _weatherInfo;
  bool _loadingWeather = false;
  String? _weatherError;
  bool _isSheetCollapsed = false;
  DateTime? _lastWeatherRefreshAttempt;
  bool _showWeatherCard = false;

  // Phase 5: City Assist & Essential Places State
  String _travelMode = 'driving'; // 'driving' or 'walking'
  final List<RouteWaypoint> _waypoints = [];
  String _cityAssistTab = 'essential'; // 'essential', 'hungry', 'explore'
  String _selectedCityCategory = 'fuel';
  List<CityPlace> _cityPlaces = [];
  bool _loadingCityPlaces = false;
  String? _cityPlacesError;
  String _cityPlacesSearchQuery = '';
  final TextEditingController _citySearchController = TextEditingController();

  // Phase 6: Advanced Live Navigation State
  late final LiveNavigationController _navController;
  bool _ownsNavController = false;
  bool _autoCenterCamera = true;
  bool _isStartingNavigation = false;

  @override
  void initState() {
    super.initState();

    if (widget.navigationController != null) {
      _navController = widget.navigationController!;
      _ownsNavController = false;
    } else {
      _navController = LiveNavigationController();
      _ownsNavController = true;
    }
    _navController.addListener(_onNavigationStateChanged);
    _searchFocusNode.addListener(_onSearchFocusChanged);

    _weatherInfo = ApiService.lastWeatherInfo;

    // Check local device time for night safety mode auto-activation (7 PM to 6 AM)
    final currentHour = DateTime.now().hour;
    if (currentHour >= 19 || currentHour < 6) {
      _nightSafetyMode = true;
    }

    if (widget.initialOriginLat != null && widget.initialOriginLon != null) {
      _userLat = widget.initialOriginLat;
      _userLon = widget.initialOriginLon;
      _fetchCivicComplaints();
      _fetchWeather();
    } else {
      _initUserLocation();
    }

    if (widget.initialDestLat != null && widget.initialDestLon != null) {
      _destinationPoint = LatLng(widget.initialDestLat!, widget.initialDestLon!);
      _destinationName = widget.initialDestName ?? 'Destination';
      _searchController.text = _destinationName!;
      if (_userLat != null && _userLon != null) {
        _fetchRoutes();
      }
    }
  }

  void _onSearchFocusChanged() {
    if (mounted) {
      setState(() {
        if (_searchFocusNode.hasFocus) {
          _showWeatherCard = false;
        }
      });
    }
  }

  void _onNavigationStateChanged() {
    if (!mounted) return;
    setState(() {
      if (_navController.isNavigating) {
        _userLat = _navController.state.currentLat;
        _userLon = _navController.state.currentLon;

        // If rerouting produced a new route, update _routes list
        final rerouted = _navController.currentRoute;
        if (rerouted != null &&
            (_routes.isEmpty || _routes[_selectedRouteIndex].id != rerouted.id)) {
          _routes = [rerouted];
          _selectedRouteIndex = 0;
        }

        if (_autoCenterCamera && !_isOverviewMode && _userLat != null && _userLon != null) {
          _mapController.move(LatLng(_userLat!, _userLon!), 17);
        }
      } else if (_navController.state.status == NavigationSessionStatus.arrived &&
          !_hasTriggeredArrivalDialog) {
        _hasTriggeredArrivalDialog = true;
        _showArrivalDialog();
      }
    });
  }

  @override
  void dispose() {
    _searchFocusNode.removeListener(_onSearchFocusChanged);
    _navController.removeListener(_onNavigationStateChanged);
    if (_ownsNavController) {
      _navController.dispose();
    }
    _debounceTimer?.cancel();
    _searchController.dispose();
    _searchFocusNode.dispose();
    _citySearchController.dispose();
    super.dispose();
  }

  Future<void> _initUserLocation() async {
    setState(() {
      _loadingLocation = true;
      _locationError = null;
      _locationPermissionDenied = false;
    });

    try {
      final status = await SmartPermissionManager.checkLocationStatus();
      if (status == CivicPermissionStatus.denied ||
          status == CivicPermissionStatus.permanentlyDenied ||
          status == CivicPermissionStatus.serviceDisabled) {
        final requested = await SmartPermissionManager.requestLocationPermission();
        if (requested != CivicPermissionStatus.granted) {
          if (mounted) {
            setState(() {
              _loadingLocation = false;
              _locationPermissionDenied = true;
              _locationError = requested == CivicPermissionStatus.serviceDisabled
                  ? 'Location services are disabled. Please enable GPS.'
                  : 'Location permission is required for real-time routing.';
            });
          }
          return;
        }
      }

      final locationResult = await ApiService.getCurrentLocation(
        onCoordinatesAvailable: (lat, lon) {
          if (!mounted) return;
          setState(() {
            _userLat = lat;
            _userLon = lon;
            _loadingLocation = false;
          });
          _mapController.move(LatLng(lat, lon), 15);
          _fetchCivicComplaints();
          _fetchWeather();
        },
      );

      if (!mounted) return;
      setState(() {
        _userLat = locationResult.latitude;
        _userLon = locationResult.longitude;
        _loadingLocation = false;
      });

      _mapController.move(
        LatLng(locationResult.latitude, locationResult.longitude),
        15,
      );

      _fetchCivicComplaints();
      if (_weatherInfo == null && !_loadingWeather) {
        _fetchWeather();
      }

      // If destination was already selected, fetch routes now
      if (_destinationPoint != null) {
        _fetchRoutes();
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingLocation = false;
        _locationError = ApiService.sanitizeErrorMessage(
          e,
          'Unable to acquire current location.',
        );
      });
    }
  }

  /// Fetches real unresolved citizen complaints from the backend.
  /// Filters strictly for active unresolved statuses; excludes Resolved and Rejected.
  Future<void> _fetchCivicComplaints({bool forceRefresh = false}) async {
    setState(() {
      _loadingComplaints = true;
      _complaintsError = null;
    });

    try {
      final all = await ApiService.getComplaints(forceRefresh: forceRefresh);
      final eligible = all.where(ApiService.isEligibleCivicComplaint).toList();

      if (!mounted) return;
      setState(() {
        _civicComplaints = eligible;
        _loadingComplaints = false;
        // If the previously selected complaint is no longer in the list, dismiss it
        if (_selectedComplaint != null &&
            !eligible.any((c) => c.id == _selectedComplaint!.id)) {
          _selectedComplaint = null;
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingComplaints = false;
        _complaintsError = ApiService.sanitizeErrorMessage(
          e,
          'Unable to load nearby civic hazards.',
        );
      });
    }
  }

  /// Phase 4: Fetches real-time weather and forecast using Open-Meteo.
  /// Gracefully sets loading and error states without disrupting route navigation.
    void _onManualWeatherRefresh() {
    final now = DateTime.now();
    if (_lastWeatherRefreshAttempt != null &&
        now.difference(_lastWeatherRefreshAttempt!).inSeconds < 30) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Weather was updated recently. Please wait a moment before refreshing.'),
          duration: Duration(seconds: 2),
        ),
      );
      return;
    }
    _lastWeatherRefreshAttempt = now;
    _fetchWeather(forceRefresh: true);
  }

  Future<void> _fetchWeather({bool forceRefresh = false}) async {
    if (_loadingWeather && !forceRefresh) return;
    final lat = _userLat ?? 30.3165;
    final lon = _userLon ?? 78.0322;
    setState(() {
      _loadingWeather = true;
      _weatherError = null;
    });

    try {
      final info = await ApiService.getWeather(
        lat: lat,
        lon: lon,
        locationName: _destinationName != null ? 'Route Corridor' : 'Current Location',
        forceRefresh: forceRefresh,
      );
      if (!mounted) return;
      setState(() {
        _weatherInfo = info;
        _loadingWeather = false;
        if (!info.isAvailable) {
          if (info.status == 'rate_limited') {
            _weatherError = 'Weather updates briefly paused (rate limit). Route navigation is fully active.';
          } else if (info.message != null) {
            _weatherError = info.message;
          }
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingWeather = false;
        _weatherError = ApiService.sanitizeErrorMessage(
          e,
          'Weather information temporarily unavailable.',
        );
      });
    }
  }

  void _onSearchChanged(String query) {
    _debounceTimer?.cancel();
    if (query.trim().length < 2) {
      setState(() {
        _searchResults = [];
        _showSearchResults = false;
      });
      return;
    }

    _debounceTimer = Timer(const Duration(milliseconds: 350), () async {
      final activeQuery = query.trim();
      setState(() => _isSearching = true);
      try {
        final results = await ApiService.searchDestinations(
          activeQuery,
          proximityLat: _userLat,
          proximityLon: _userLon,
        );
        if (!mounted) return;
        if (_searchController.text.trim() != activeQuery) return;
        setState(() {
          _searchResults = results;
          _showSearchResults = results.isNotEmpty;
          _isSearching = false;
        });
      } catch (e) {
        if (!mounted) return;
        if (_searchController.text.trim() != activeQuery) return;
        setState(() {
          _searchResults = [];
          _showSearchResults = false;
          _isSearching = false;
        });
      }
    });
  }

  void _selectDestination(DestinationPlace place) {
    _searchFocusNode.unfocus();
    setState(() {
      _destinationPoint = LatLng(place.latitude, place.longitude);
      _destinationName = place.title;
      _destinationAddress = place.subtitle;
      _destinationPhone = null;
      _isRouteSaved = false;
      _isOverviewMode = false;
      _hasTriggeredArrivalDialog = false;
      _searchController.text = place.title;
      _showSearchResults = false;
      _searchResults = [];
    });

    _mapController.move(_destinationPoint!, 15);
    _fetchRoutes();
  }

  Future<void> _handleMapTap(TapPosition tapPosition, LatLng point) async {
    _searchFocusNode.unfocus();
    if (_navController.isNavigating) {
      setState(() {
        _autoCenterCamera = false;
      });
      return;
    }

    // Alternative route selection via map tap (Major Change 4)
    if (_routes.length > 1) {
      int tappedRouteIndex = -1;
      double minDistance = 45.0; // 45m proximity threshold
      for (int i = 0; i < _routes.length; i++) {
        final dist = NavigationGeoUtils.pointToPolylineDistanceMeters(
          point.latitude,
          point.longitude,
          _routes[i].coordinates,
        );
        if (dist < minDistance) {
          minDistance = dist;
          tappedRouteIndex = i;
        }
      }
      if (tappedRouteIndex != -1 && tappedRouteIndex != _selectedRouteIndex) {
        setState(() {
          _selectedRouteIndex = tappedRouteIndex;
          _fitCameraToSelectedRoute();
        });
        return;
      }
    }

    setState(() {
      _destinationPoint = point;
      _destinationName =
          '${point.latitude.toStringAsFixed(4)}, ${point.longitude.toStringAsFixed(4)}';
      _destinationAddress =
          '${point.latitude.toStringAsFixed(4)}, ${point.longitude.toStringAsFixed(4)}';
      _destinationPhone = null;
      _isRouteSaved = false;
      _isOverviewMode = false;
      _hasTriggeredArrivalDialog = false;
      _searchController.text = _destinationName!;
      _showSearchResults = false;
      _selectedComplaint = null;
    });

    // Reverse geocode tap location non-blockingly
    try {
      final name = await ApiService.reverseGeocodeCoordinates(
        point.latitude,
        point.longitude,
      );
      if (name != null && mounted) {
        setState(() {
          _destinationName = name;
          _destinationAddress = name;
          _searchController.text = name;
        });
      }
    } catch (_) {}

    _fetchRoutes();
  }

  Future<void> _fetchRoutes() async {
    if (_userLat == null || _userLon == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please wait for current GPS location before routing.'),
          duration: Duration(seconds: 2),
        ),
      );
      return;
    }
    if (_destinationPoint == null) return;

    setState(() {
      _calculatingRoutes = true;
      _routeError = null;
      _routes = [];
      _selectedRouteIndex = 0;
      _showSteps = false;
      _isSheetCollapsed = false;
    });

    try {
      final routes = await ApiService.getSmartRoutes(
        originLat: _userLat!,
        originLon: _userLon!,
        destLat: _destinationPoint!.latitude,
        destLon: _destinationPoint!.longitude,
        maxAlternatives: 3,
        waypoints: _waypoints.isNotEmpty ? _waypoints : null,
        mode: _travelMode,
      );

      if (!mounted) return;
      if (routes.isEmpty) {
        setState(() {
          _calculatingRoutes = false;
          _routeError = _travelMode == 'walking'
              ? 'No walkable routes found between origin and destination.'
              : 'No drivable routes found between origin and destination.';
        });
        return;
      }

      // Merge any nearby complaints from the Phase 2 backend response
      if (ApiService.lastNearbyComplaints.isNotEmpty) {
        final existingIds = _civicComplaints.map((c) => c.id).toSet();
        final merged = List<Complaint>.from(_civicComplaints);
        for (final c in ApiService.lastNearbyComplaints) {
          if (!existingIds.contains(c.id)) {
            merged.add(c);
            existingIds.add(c.id);
          }
        }
        _civicComplaints = merged;
      }

      // Default selection to Civic-Smart route if available
      int initialIdx = routes.indexWhere((r) => r.isCivicSmart);
      if (initialIdx == -1) initialIdx = 0;

      setState(() {
        _routes = routes;
        _calculatingRoutes = false;
        _selectedRouteIndex = initialIdx;
        if (ApiService.lastWeatherInfo != null) {
          _weatherInfo = ApiService.lastWeatherInfo;
        }
      });

      _fitCameraToSelectedRoute();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _calculatingRoutes = false;
        _routeError = ApiService.sanitizeErrorMessage(
          e,
          'Unable to calculate routes. Please check your connection and try again.',
        );
      });
    }
  }

  void _fitCameraToSelectedRoute() {
    if (_routes.isEmpty) return;
    final selectedRoute = _routes[_selectedRouteIndex];
    if (selectedRoute.coordinates.isEmpty) return;

    final points = [
      if (_userLat != null && _userLon != null) LatLng(_userLat!, _userLon!),
      for (final wp in _waypoints) LatLng(wp.latitude, wp.longitude),
      ?_destinationPoint,
      ...selectedRoute.coordinates,
    ];

    double minLat = points.first.latitude;
    double maxLat = points.first.latitude;
    double minLon = points.first.longitude;
    double maxLon = points.first.longitude;

    for (final p in points) {
      if (p.latitude < minLat) minLat = p.latitude;
      if (p.latitude > maxLat) maxLat = p.latitude;
      if (p.longitude < minLon) minLon = p.longitude;
      if (p.longitude > maxLon) maxLon = p.longitude;
    }

    final bounds = LatLngBounds(
      LatLng(minLat, minLon),
      LatLng(maxLat, maxLon),
    );

    final bottomPad = _isSheetCollapsed ? 120.0 : 600.0;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      try {
        _mapController.fitCamera(
          CameraFit.bounds(
            bounds: bounds,
            padding: EdgeInsets.only(
              top: 120,
              bottom: bottomPad,
              left: 45,
              right: 45,
            ),
          ),
        );
      } catch (_) {}
    });
  }

  void _clearRoute() {
    _navController.stopNavigation();
    setState(() {
      _destinationPoint = null;
      _destinationName = null;
      _destinationAddress = null;
      _destinationPhone = null;
      _isRouteSaved = false;
      _isOverviewMode = false;
      _hasTriggeredArrivalDialog = false;
      _searchController.clear();
      _routes = [];
      _routeError = null;
      _showSteps = false;
      _showSearchResults = false;
      _selectedComplaint = null;
      _isTripSharingActive = false;
    });
    if (_userLat != null && _userLon != null) {
      _mapController.move(LatLng(_userLat!, _userLon!), 15);
    }
  }

  Future<void> _startNavigation() async {
    if (_isStartingNavigation || _navController.isNavigating) {
      return;
    }
    if (_routes.isEmpty || _selectedRouteIndex >= _routes.length || _destinationPoint == null) {
      return;
    }
    _isStartingNavigation = true;
    try {
      _hasTriggeredArrivalDialog = false;
      _isOverviewMode = false;

      // Explicitly verify GPS & location permissions before starting tracking
      // If a test position stream handler is configured, bypass hardware GPS check
      if (ApiService.positionStreamHandler == null) {
        final status = await SmartPermissionManager.checkLocationStatus();
        if (status != CivicPermissionStatus.granted) {
          final requested = await SmartPermissionManager.requestLocationPermission();
          if (requested != CivicPermissionStatus.granted) {
            if (!mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  requested == CivicPermissionStatus.serviceDisabled
                      ? 'Location services are disabled. Please enable GPS to navigate.'
                      : 'Location permission is required for live navigation. Please allow access.',
                ),
                backgroundColor: const Color(0xFFEF4444),
                action: SnackBarAction(
                  label: 'Settings',
                  textColor: Colors.white,
                  onPressed: () => SmartPermissionManager.openAppSettings(),
                ),
              ),
            );
            return;
          }
        }
      }

      final selectedRoute = _routes[_selectedRouteIndex];
      _autoCenterCamera = true;

      if (_userLat == null || _userLon == null) {
        try {
          final loc = await ApiService.getCurrentLocation();
          _userLat = loc.latitude;
          _userLon = loc.longitude;
        } catch (_) {}
      }

      final started = await _navController.startNavigation(
        route: selectedRoute,
        travelMode: _travelMode,
        destination: _destinationPoint!,
        destinationName: _destinationName ?? 'Destination',
        waypoints: _waypoints,
        complaints: _civicComplaints,
        weatherInfo: _weatherInfo,
        initialLat: _userLat,
        initialLon: _userLon,
      );

      if (started && mounted) {
        if (_userLat != null && _userLon != null) {
          _mapController.move(LatLng(_userLat!, _userLon!), 17);
        }
      }
    } finally {
      _isStartingNavigation = false;
    }
  }

  void _stopNavigation() {
    _navController.stopNavigation();
    if (mounted) {
      setState(() {
        _fitCameraToSelectedRoute();
      });
    }
  }

  void _recenterCamera() {
    _autoCenterCamera = true;
    if (_userLat != null && _userLon != null) {
      _mapController.move(
        LatLng(_userLat!, _userLon!),
        _navController.isNavigating ? 17 : 15,
      );
    } else {
      _initUserLocation();
    }
  }

  String _formatEta(double remainingDurationSeconds) {
    final arrivalTime = DateTime.now().add(
      Duration(seconds: math.max(0, remainingDurationSeconds.round())),
    );
    final hour = arrivalTime.hour == 0
        ? 12
        : (arrivalTime.hour > 12 ? arrivalTime.hour - 12 : arrivalTime.hour);
    final minute = arrivalTime.minute.toString().padLeft(2, '0');
    final period = arrivalTime.hour >= 12 ? 'PM' : 'AM';
    return '$hour:$minute $period';
  }

  // ---------------- Visual Category & Risk Helpers ----------------
  Color _getCategoryColor(String category) {
    final cat = category.toLowerCase();
    if (cat.contains('pothole') || cat.contains('damage') || cat.contains('crack')) {
      return const Color(0xFFEA580C); // Vibrant Orange
    }
    if (cat.contains('garbage') || cat.contains('waste')) {
      return const Color(0xFF059669); // Emerald Green
    }
    if (cat.contains('light') || cat.contains('lamp')) {
      return const Color(0xFFD97706); // Amber / Yellow
    }
    if (cat.contains('drainage') || cat.contains('waterlog')) {
      return const Color(0xFF2563EB); // Royal Blue
    }
    if (cat.contains('leak')) {
      return const Color(0xFF0284C7); // Sky Blue
    }
    if (cat.contains('traffic') || cat.contains('signal')) {
      return const Color(0xFFDC2626); // Crimson Red
    }
    return const Color(0xFF7C3AED); // Purple for Other Civic Issue
  }

  IconData _getCategoryIcon(String category) {
    final cat = category.toLowerCase();
    if (cat.contains('pothole') || cat.contains('damage') || cat.contains('crack')) {
      return Icons.warning_amber_rounded;
    }
    if (cat.contains('garbage') || cat.contains('waste')) {
      return Icons.delete_outline_rounded;
    }
    if (cat.contains('light') || cat.contains('lamp')) {
      return Icons.lightbulb_outline_rounded;
    }
    if (cat.contains('drainage') || cat.contains('waterlog')) {
      return Icons.flood_outlined;
    }
    if (cat.contains('leak')) {
      return Icons.water_drop_outlined;
    }
    if (cat.contains('traffic') || cat.contains('signal')) {
      return Icons.traffic_rounded;
    }
    return Icons.report_problem_outlined;
  }

  Color _getRiskLevelColor(String level) {
    final l = level.toLowerCase();
    if (l.contains('critical') || l.contains('high')) {
      return const Color(0xFFEF4444);
    }
    if (l.contains('moderate') || l.contains('medium')) {
      return const Color(0xFFD97706);
    }
    return const Color(0xFF10B981); // Low / Clean
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final defaultCenter = _userLat != null && _userLon != null
        ? LatLng(_userLat!, _userLon!)
        : const LatLng(30.3165, 78.0322);

    return Scaffold(
      backgroundColor: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
      body: Stack(
        children: [
          // 1. Interactive FlutterMap
          FlutterMap(
            mapController: _mapController,
            options: MapOptions(
              initialCenter: defaultCenter,
              initialZoom: _userLat != null ? 15 : 12,
              minZoom: 4,
              maxZoom: 19,
              onTap: _handleMapTap,
              onPositionChanged: (position, hasGesture) {
                if (hasGesture && _autoCenterCamera) {
                  setState(() => _autoCenterCamera = false);
                }
              },
            ),
            children: [
              TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'com.civicfix.civicfix_app',
              ),

              // Polyline Layer for Routes (Major Change 4: Hierarchy & Contrast)
              if (_routes.isNotEmpty)
                PolylineLayer(
                  polylines: [
                    // Render non-selected alternative routes first (subtle Slate/Grey)
                    for (int i = 0; i < _routes.length; i++)
                      if (i != _selectedRouteIndex)
                        Polyline(
                          points: _routes[i].coordinates,
                          strokeWidth: 4.0,
                          color: const Color(0xFF64748B),
                        ),
                    // Render selected route prominently on top (Teal #0D9488 with Dark Teal casing #042F2E)
                    if (_selectedRouteIndex < _routes.length)
                      Polyline(
                        points: _routes[_selectedRouteIndex].coordinates,
                        strokeWidth: 6.0,
                        color: const Color(0xFF0D9488),
                        borderColor: const Color(0xFF042F2E),
                        borderStrokeWidth: 2.0,
                      ),
                  ],
                ),

              // Marker Layer for Origin, Destination, GPS, and Civic Complaints
              MarkerLayer(
                markers: [
                  // 1. Real Eligible Civic Complaints on Map
                  if (_showCivicHazards)
                    for (final c in _civicComplaints)
                      if (c.latitude != null && c.longitude != null)
                        Marker(
                          point: LatLng(c.latitude!, c.longitude!),
                          width: (_nightSafetyMode && ApiService.isStreetlightComplaint(c))
                              ? 46.0
                              : (ApiService.isWaterloggingComplaint(c) ? 42.0 : 38.0),
                          height: (_nightSafetyMode && ApiService.isStreetlightComplaint(c))
                              ? 46.0
                              : (ApiService.isWaterloggingComplaint(c) ? 42.0 : 38.0),
                          alignment: Alignment.center,
                          child: GestureDetector(
                            key: Key('complaint_marker_${c.id}'),
                            onTap: () {
                              setState(() {
                                _selectedComplaint = c;
                              });
                            },
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 200),
                              decoration: BoxDecoration(
                                color: (_nightSafetyMode && ApiService.isStreetlightComplaint(c))
                                    ? const Color(0xFFD97706)
                                    : (ApiService.isWaterloggingComplaint(c)
                                        ? const Color(0xFF0284C7)
                                        : _getCategoryColor(c.category)),
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: (_nightSafetyMode && ApiService.isStreetlightComplaint(c))
                                      ? const Color(0xFFFEF3C7)
                                      : (ApiService.isWaterloggingComplaint(c)
                                          ? (_selectedComplaint?.id == c.id ? Colors.white : const Color(0xFFBAE6FD))
                                          : (_selectedComplaint?.id == c.id
                                              ? Colors.white
                                              : Colors.white.withValues(alpha: 0.9))),
                                  width: (_nightSafetyMode && ApiService.isStreetlightComplaint(c))
                                      ? 3.5
                                      : (_selectedComplaint?.id == c.id ? 3.0 : 2.0),
                                ),
                                boxShadow: [
                                  if (_nightSafetyMode && ApiService.isStreetlightComplaint(c))
                                    BoxShadow(
                                      color: const Color(0xFFF59E0B).withValues(alpha: 0.65),
                                      blurRadius: 14,
                                      spreadRadius: 3,
                                    )
                                  else if (ApiService.isWaterloggingComplaint(c))
                                    BoxShadow(
                                      color: const Color(0xFF0284C7).withValues(alpha: _selectedComplaint?.id == c.id ? 0.6 : 0.35),
                                      blurRadius: _selectedComplaint?.id == c.id ? 10 : 6,
                                      spreadRadius: _selectedComplaint?.id == c.id ? 2 : 1,
                                      offset: const Offset(0, 2),
                                    )
                                  else
                                    BoxShadow(
                                      color: Colors.black.withValues(alpha: 0.28),
                                      blurRadius: _selectedComplaint?.id == c.id ? 8 : 4,
                                      offset: const Offset(0, 2),
                                    ),
                                ],
                              ),
                              child: Icon(
                                ApiService.isWaterloggingComplaint(c) ? Icons.water_drop_rounded : _getCategoryIcon(c.category),
                                color: Colors.white,
                                size: (_nightSafetyMode && ApiService.isStreetlightComplaint(c))
                                    ? 22
                                    : (ApiService.isWaterloggingComplaint(c) ? 20 : 18),
                              ),
                            ),
                          ),
                        ),

                  // 2. User Current Location Marker (Standard vs Active Navigation Marker)
                  if (_userLat != null && _userLon != null)
                    Marker(
                      key: _navController.isNavigating
                          ? const Key('live_navigation_marker')
                          : const Key('user_location_marker'),
                      point: LatLng(_userLat!, _userLon!),
                      width: _navController.isNavigating ? 52 : 48,
                      height: _navController.isNavigating ? 52 : 48,
                      child: Container(
                        decoration: BoxDecoration(
                          color: _navController.isNavigating
                              ? (_navController.state.isOffRoute
                                  ? const Color(0xFFEF4444)
                                  : const Color(0xFF0D9488))
                              : const Color(0xFF0D9488),
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 3.5),
                          boxShadow: [
                            BoxShadow(
                              color: (_navController.isNavigating && _navController.state.isOffRoute
                                      ? const Color(0xFFEF4444)
                                      : const Color(0xFF0D9488))
                                  .withValues(alpha: _navController.isNavigating ? 0.4 : 0.25),
                              blurRadius: _navController.isNavigating ? 12 : 8,
                              spreadRadius: _navController.isNavigating ? 2 : 0,
                            ),
                          ],
                        ),
                        child: Icon(
                          _navController.isNavigating
                              ? (_navController.state.isOffRoute
                                  ? Icons.warning_rounded
                                  : Icons.navigation_rounded)
                              : Icons.my_location_rounded,
                          color: Colors.white,
                          size: _navController.isNavigating ? 26 : 22,
                        ),
                      ),
                    ),

                  // 3. Destination Marker
                  if (_destinationPoint != null)
                    Marker(
                      point: _destinationPoint!,
                      width: 46,
                      height: 46,
                      alignment: Alignment.topCenter,
                      child: Container(
                        decoration: BoxDecoration(
                          color: const Color(0xFFEF4444),
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 3.0),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.3),
                              blurRadius: 6,
                            ),
                          ],
                        ),
                        child: const Icon(
                          Icons.place_rounded,
                          color: Colors.white,
                          size: 24,
                        ),
                      ),
                    ),

                  // 4. Intermediate Waypoint Markers (Along My Route)
                  for (int i = 0; i < _waypoints.length; i++)
                    Marker(
                      point: LatLng(_waypoints[i].latitude, _waypoints[i].longitude),
                      width: 40,
                      height: 40,
                      child: Container(
                        key: Key('waypoint_marker_$i'),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF59E0B),
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 2.5),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.3),
                              blurRadius: 6,
                              offset: const Offset(0, 2),
                            ),
                          ],
                        ),
                        child: Center(
                          child: Text(
                            '${i + 1}',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 14,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),

          // 2. Top Header: Live Navigation HUD Banner OR Destination Search Bar
          if (_navController.isNavigating)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: _buildLiveNavigationTopHud(isDark),
            )
          else
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Search Bar Container
                  Container(
                    decoration: BoxDecoration(
                      color: isDark ? const Color(0xFF1E293B) : Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.12),
                          blurRadius: 16,
                          offset: const Offset(0, 4),
                        ),
                      ],
                      border: Border.all(
                        color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                      ),
                    ),
                    child: Row(
                      children: [
                        IconButton(
                          icon: Icon(
                            Icons.arrow_back_rounded,
                            color: isDark ? Colors.white : const Color(0xFF1E293B),
                          ),
                          onPressed: () => Navigator.of(context).pop(),
                        ),
                        Expanded(
                          child: TextField(
                            key: const Key('smart_route_search_input'),
                            controller: _searchController,
                            focusNode: _searchFocusNode,
                            onChanged: _onSearchChanged,
                            style: TextStyle(
                              fontSize: 15,
                              color: isDark ? Colors.white : const Color(0xFF1E293B),
                            ),
                            decoration: InputDecoration(
                              hintText: 'Search destination or tap map...',
                              hintStyle: TextStyle(
                                fontSize: 14,
                                color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                              ),
                              border: InputBorder.none,
                              contentPadding: const EdgeInsets.symmetric(vertical: 14),
                            ),
                          ),
                        ),
                        if (_isSearching)
                          const Padding(
                            padding: EdgeInsets.symmetric(horizontal: 12),
                            child: SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Color(0xFF0D9488),
                              ),
                            ),
                          )
                        else if (_searchController.text.isNotEmpty)
                          IconButton(
                            icon: const Icon(Icons.clear_rounded, size: 20),
                            color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                            onPressed: _clearRoute,
                          ),
                      ],
                    ),
                  ),

                  // Search Results Dropdown List
                  if (_showSearchResults && _searchResults.isNotEmpty)
                    Container(
                      margin: const EdgeInsets.only(top: 8),
                      constraints: BoxConstraints(
                        maxHeight: math.max(
                          120.0,
                          math.min(
                            280.0,
                            MediaQuery.of(context).size.height -
                                MediaQuery.of(context).viewInsets.bottom -
                                140.0,
                          ),
                        ),
                      ),
                      decoration: BoxDecoration(
                        color: isDark ? const Color(0xFF1E293B) : Colors.white,
                        borderRadius: BorderRadius.circular(16),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.18),
                            blurRadius: 18,
                            offset: const Offset(0, 6),
                          ),
                        ],
                        border: Border.all(
                          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                        ),
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(16),
                        child: ListView.separated(
                          key: const Key('search_results_list'),
                          padding: EdgeInsets.zero,
                          shrinkWrap: true,
                          itemCount: _searchResults.length,
                          separatorBuilder: (_, _) => Divider(
                            height: 1,
                            color: isDark ? const Color(0xFF334155) : const Color(0xFFF1F5F9),
                          ),
                          itemBuilder: (context, index) {
                            final place = _searchResults[index];
                            return Material(
                              color: Colors.transparent,
                              child: ListTile(
                                leading: Container(
                                  padding: const EdgeInsets.all(8),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF0D9488).withValues(alpha: 0.12),
                                    shape: BoxShape.circle,
                                  ),
                                  child: const Icon(
                                    Icons.place_outlined,
                                    color: Color(0xFF0D9488),
                                    size: 20,
                                  ),
                                ),
                                title: Text(
                                  place.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                    color: isDark ? Colors.white : const Color(0xFF0F172A),
                                  ),
                                ),
                                subtitle: Text(
                                  place.subtitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                                  ),
                                ),
                                trailing: place.distanceMeters != null
                                    ? Text(
                                        place.distanceMeters! >= 1000
                                            ? '${(place.distanceMeters! / 1000).toStringAsFixed(1)} km'
                                            : '${place.distanceMeters!.round()} m',
                                        style: const TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w500,
                                          color: Color(0xFF0D9488),
                                        ),
                                      )
                                    : null,
                                onTap: () => _selectDestination(place),
                              ),
                            );
                          },
                        ),
                      ),
                    ),

                  // Permission / GPS Warning Banner
                  if (_locationPermissionDenied)
                    Container(
                      margin: const EdgeInsets.only(top: 8),
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFFBEB),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: const Color(0xFFFDE68A)),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.location_off_rounded, color: Color(0xFFD97706), size: 20),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              _locationError ?? 'Location permission denied.',
                              style: const TextStyle(
                                fontSize: 12,
                                color: Color(0xFF92400E),
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: _initUserLocation,
                            child: const Text('Enable GPS', style: TextStyle(fontWeight: FontWeight.bold)),
                          ),
                        ],
                      ),
                    ),

                  // Complaint Loading or Error Non-Intrusive Banner
                  if (_complaintsError != null)
                    Container(
                      margin: const EdgeInsets.only(top: 8),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFEF2F2),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: const Color(0xFFFECACA)),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.info_outline_rounded, size: 16, color: Color(0xFFDC2626)),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _complaintsError!,
                              style: const TextStyle(fontSize: 11, color: Color(0xFF991B1B)),
                            ),
                          ),
                          TextButton(
                            onPressed: () => _fetchCivicComplaints(forceRefresh: true),
                            child: const Text('Retry Hazards', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                          ),
                        ],
                      ),
                    ),

                  // Phase 3: Active Trip Sharing Status Banner
                  if (_isTripSharingActive)
                    Container(
                      key: const Key('trip_sharing_active_banner'),
                      margin: const EdgeInsets.only(top: 8),
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      decoration: BoxDecoration(
                        color: isDark ? const Color(0xFF064E3B) : const Color(0xFFECFDF5),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: isDark ? const Color(0xFF059669) : const Color(0xFFA7F3D0),
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.08),
                            blurRadius: 8,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(6),
                            decoration: BoxDecoration(
                              color: const Color(0xFF10B981).withValues(alpha: 0.2),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Icons.share_location_rounded,
                              color: Color(0xFF10B981),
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
                                  'Trip Sharing Active',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                    color: isDark ? const Color(0xFF6EE7B7) : const Color(0xFF065F46),
                                  ),
                                ),
                                Text(
                                  _destinationName != null
                                      ? 'To $_destinationName'
                                      : 'Live coordinates & ETA shared with trusted contacts',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: isDark ? const Color(0xFFA7F3D0) : const Color(0xFF047857),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          TextButton(
                            key: const Key('stop_sharing_button'),
                            onPressed: () {
                              setState(() => _isTripSharingActive = false);
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text('Trip sharing stopped. Location updates discontinued.'),
                                  duration: Duration(seconds: 2),
                                ),
                              );
                            },
                            style: TextButton.styleFrom(
                              foregroundColor: const Color(0xFFDC2626),
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                            ),
                            child: const Text(
                              'Stop Sharing',
                              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),

          // 3. Compact Complaint Detail Card OR Weather Summary Card
          // Major Change 1: Automatically suppressed when search is active or navigation is running
          if (!_navController.isNavigating && !_isSearchActive) ...[
            if (_selectedComplaint != null)
              Positioned(
                top: 130,
                left: 16,
                right: 72, // Keep room for floating action buttons
                child: _buildComplaintDetailCard(isDark),
              )
            else if (_showWeatherCard)
              Positioned(
                top: 130,
                left: 16,
                right: 72, // Keep room for floating action buttons
                child: _buildWeatherSummaryCard(isDark),
              )
            else
              Positioned(
                top: 130,
                left: 16,
                child: _buildWeatherCompactPill(isDark),
              ),
          ],

          // 4. Compact Floating Action Cluster (Right Side)
          if (!_navController.isNavigating) ...[
            // Distinct Emergency SOS Button (Top Right)
            Positioned(
              top: 130,
              right: 16,
              child: _buildMapActionButton(
                key: const Key('emergency_sos_button'),
                icon: Icons.emergency_rounded,
                tooltip: 'Emergency & Safety Hub',
                backgroundColor: const Color(0xFFDC2626),
                iconColor: Colors.white,
                onTap: _openEmergencySafetyHub,
                isDark: isDark,
              ),
            ),

            // Compact Tools Capsule (Weather, Night Safety, Mode, City Assist, Share Trip, Hazards, Refresh)
            Positioned(
              top: 184,
              right: 16,
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
                decoration: BoxDecoration(
                  color: (isDark ? const Color(0xFF1E293B) : Colors.white)
                      .withValues(alpha: 0.95),
                  borderRadius: BorderRadius.circular(22),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.18),
                      blurRadius: 12,
                      offset: const Offset(0, 3),
                    ),
                  ],
                  border: Border.all(
                    color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Weather & Rain Intelligence Toggle Button
                    _buildCompactClusterButton(
                      key: const Key('weather_toggle_button'),
                      icon: _showWeatherCard ? Icons.cloud_rounded : Icons.cloud_outlined,
                      tooltip: _showWeatherCard ? 'Hide Weather & Rain' : 'Show Weather & Rain',
                      iconColor: const Color(0xFF0284C7),
                      onTap: () {
                        setState(() => _showWeatherCard = !_showWeatherCard);
                        if (_showWeatherCard && _weatherInfo == null && !_loadingWeather) {
                          _fetchWeather();
                        }
                      },
                      isDark: isDark,
                    ),
                    // Night Safety Mode Toggle Button
                    _buildCompactClusterButton(
                      key: const Key('night_safety_toggle_button'),
                      icon: _nightSafetyMode ? Icons.nightlight_round : Icons.wb_sunny_outlined,
                      tooltip: _nightSafetyMode ? 'Night Safety: Active' : 'Night Safety: Inactive',
                      iconColor: _nightSafetyMode ? const Color(0xFFF59E0B) : null,
                      onTap: () {
                        setState(() => _nightSafetyMode = !_nightSafetyMode);
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              _nightSafetyMode
                                  ? 'Night Safety Mode enabled. Highlighting streetlight defect reports.'
                                  : 'Night Safety Mode disabled.',
                            ),
                            duration: const Duration(seconds: 2),
                          ),
                        );
                      },
                      isDark: isDark,
                    ),
                    // Travel Mode (Drive / Walk) Toggle Button
                    _buildCompactClusterButton(
                      key: const Key('travel_mode_toggle_button'),
                      icon: _travelMode == 'walking'
                          ? Icons.directions_walk_rounded
                          : Icons.directions_car_rounded,
                      tooltip: _travelMode == 'walking'
                          ? 'Pedestrian Mode (Active)'
                          : 'Driving Mode (Active)',
                      iconColor: _travelMode == 'walking' ? const Color(0xFF0D9488) : null,
                      onTap: () {
                        setState(() {
                          _travelMode = _travelMode == 'walking' ? 'driving' : 'walking';
                        });
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              _travelMode == 'walking'
                                  ? 'Switched to Walking Mode (OSRM Pedestrian Routing).'
                                  : 'Switched to Driving Mode.',
                            ),
                            duration: const Duration(seconds: 2),
                          ),
                        );
                        if (_destinationPoint != null && _userLat != null && _userLon != null) {
                          _fetchRoutes();
                        }
                      },
                      isDark: isDark,
                    ),
                    // City Assist & Essential Places Button
                    _buildCompactClusterButton(
                      key: const Key('city_assist_button'),
                      icon: Icons.explore_rounded,
                      tooltip: 'City Assist & Essential Places',
                      iconColor: const Color(0xFF4F46E5),
                      onTap: _openCityAssistSheet,
                      isDark: isDark,
                    ),
                    // Consent-Based Trip Sharing Button
                    _buildCompactClusterButton(
                      key: const Key('share_trip_button'),
                      icon: _isTripSharingActive ? Icons.share_location_rounded : Icons.share_rounded,
                      tooltip: _isTripSharingActive ? 'Trip Sharing Active' : 'Share Trip Progress',
                      iconColor: _isTripSharingActive ? const Color(0xFF059669) : null,
                      onTap: _openShareTripDialog,
                      isDark: isDark,
                    ),
                    // Civic Hazards Toggle Button
                    _buildCompactClusterButton(
                      icon: _showCivicHazards ? Icons.shield_rounded : Icons.shield_outlined,
                      tooltip: _showCivicHazards ? 'Hide Civic Hazards' : 'Show Civic Hazards',
                      iconColor: _showCivicHazards ? const Color(0xFF0D9488) : null,
                      onTap: () {
                        setState(() {
                          _showCivicHazards = !_showCivicHazards;
                        });
                      },
                      isDark: isDark,
                    ),
                    // Refresh Civic Data Button
                    _buildCompactClusterButton(
                      icon: Icons.refresh_rounded,
                      tooltip: 'Refresh Civic Data',
                      loading: _loadingComplaints,
                      onTap: () async {
                        await _fetchCivicComplaints(forceRefresh: true);
                        if (_destinationPoint != null && _userLat != null) {
                          _fetchRoutes();
                        }
                      },
                      isDark: isDark,
                    ),
                  ],
                ),
              ),
            ),

            // Bottom Recenter & Zoom Pill (Positioned neatly above bottom sheet)
            Positioned(
              bottom: _routes.isNotEmpty ? (_isSheetCollapsed ? 90.0 : 260.0) : 32.0,
              right: 16,
              child: Container(
                decoration: BoxDecoration(
                  color: (isDark ? const Color(0xFF1E293B) : Colors.white)
                      .withValues(alpha: 0.95),
                  borderRadius: BorderRadius.circular(18),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.16),
                      blurRadius: 10,
                      offset: const Offset(0, 2),
                    ),
                  ],
                  border: Border.all(
                    color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      icon: _loadingLocation
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Color(0xFF0D9488),
                              ),
                            )
                          : const Icon(Icons.my_location_rounded),
                      tooltip: 'Recenter GPS',
                      iconSize: 20,
                      color: const Color(0xFF0D9488),
                      onPressed: _loadingLocation
                          ? null
                          : () {
                              if (_userLat != null && _userLon != null) {
                                _mapController.move(LatLng(_userLat!, _userLon!), 15);
                              } else {
                                _initUserLocation();
                              }
                            },
                    ),
                    if (_routes.isNotEmpty)
                      IconButton(
                        icon: const Icon(Icons.zoom_out_map_rounded),
                        tooltip: 'Fit Route',
                        iconSize: 20,
                        color: isDark ? Colors.white70 : const Color(0xFF475569),
                        onPressed: _fitCameraToSelectedRoute,
                      ),
                    Divider(
                      height: 1,
                      indent: 6,
                      endIndent: 6,
                      color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                    ),
                    IconButton(
                      icon: const Icon(Icons.add_rounded),
                      tooltip: 'Zoom In',
                      iconSize: 20,
                      color: isDark ? Colors.white70 : const Color(0xFF475569),
                      onPressed: () {
                        _mapController.move(
                          _mapController.camera.center,
                          _mapController.camera.zoom + 1,
                        );
                      },
                    ),
                    IconButton(
                      icon: const Icon(Icons.remove_rounded),
                      tooltip: 'Zoom Out',
                      iconSize: 20,
                      color: isDark ? Colors.white70 : const Color(0xFF475569),
                      onPressed: () {
                        _mapController.move(
                          _mapController.camera.center,
                          _mapController.camera.zoom - 1,
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
          ],

          // 5. Calculating Routes Loading Indicator
          if (_calculatingRoutes)
            Center(
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 24),
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF1E293B) : Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.15),
                      blurRadius: 18,
                    ),
                  ],
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.5,
                        color: Color(0xFF0D9488),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Flexible(
                      child: Text(
                        'Calculating civic routes...',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: isDark ? Colors.white : const Color(0xFF0F172A),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),

          // 6. Route Error Card
          if (_routeError != null && !_calculatingRoutes)
            Positioned(
              bottom: 30,
              left: 16,
              right: 16,
              child: Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF1E293B) : Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.15),
                      blurRadius: 16,
                    ),
                  ],
                  border: Border.all(color: const Color(0xFFFCA5A5)),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.error_outline_rounded, color: Color(0xFFEF4444)),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            _routeError!,
                            style: TextStyle(
                              fontSize: 13,
                              color: isDark ? Colors.white : const Color(0xFF1E293B),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        TextButton(
                          onPressed: _clearRoute,
                          child: const Text('Cancel'),
                        ),
                        const SizedBox(width: 8),
                        ElevatedButton(
                          onPressed: _fetchRoutes,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF0D9488),
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                          ),
                          child: const Text('Retry'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),

          // 7. Route Comparison & Civic-Smart Bottom Sheet OR Live Navigation Bottom HUD
          if (_navController.isNavigating)
            Positioned(
              bottom: 0,
              left: 0,
              right: 0,
              child: _buildLiveNavigationBottomHud(isDark),
            )
          else if (_routes.isNotEmpty && !_calculatingRoutes)
            Positioned(
              bottom: 0,
              left: 0,
              right: 0,
              child: _buildRouteComparisonSheet(isDark),
            ),
        ],
      ),
    );
  }

  // ---------------- Detail Card for Tapped Complaint ----------------
  Widget _buildComplaintDetailCard(bool isDark) {
    final c = _selectedComplaint!;
    final isWaterlogging = ApiService.isWaterloggingComplaint(c);
    final catColor = isWaterlogging ? const Color(0xFF0284C7) : _getCategoryColor(c.category);
    final isHigh = c.severity.toLowerCase() == 'high' || c.severity.toLowerCase() == 'critical';

    return Container(
      key: const Key('complaint_detail_card'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.18),
            blurRadius: 18,
            offset: const Offset(0, 4),
          ),
        ],
        border: Border.all(
          color: isWaterlogging
              ? const Color(0xFF0284C7).withValues(alpha: 0.5)
              : (isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header: Category Icon, Name, and Close Button
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: catColor.withValues(alpha: 0.15),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  isWaterlogging ? Icons.water_drop_rounded : _getCategoryIcon(c.category),
                  size: 18,
                  color: catColor,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  isWaterlogging ? 'Waterlogging / Drainage Hazard' : c.category,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: isDark ? Colors.white : const Color(0xFF0F172A),
                  ),
                ),
              ),
              InkWell(
                key: const Key('complaint_detail_close_button'),
                onTap: () => setState(() => _selectedComplaint = null),
                borderRadius: BorderRadius.circular(12),
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: Icon(
                    Icons.close_rounded,
                    size: 18,
                    color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),

          // Badges: Severity, Status, and Waterlogging Tag
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              if (isWaterlogging)
                _buildPillBadge(
                  'Waterlogging Report',
                  const Color(0xFF0284C7),
                ),
              _buildPillBadge(
                'Severity: ${c.severity}',
                isHigh ? const Color(0xFFEF4444) : const Color(0xFFD97706),
              ),
              _buildPillBadge(
                'Status: ${c.status}',
                const Color(0xFF0D9488),
              ),
              if (c.distanceToRouteMeters != null)
                _buildPillBadge(
                  '${c.distanceToRouteMeters!.round()}m from route',
                  const Color(0xFF0369A1),
                ),
              if (c.roadDamageScore != null && c.roadDamageScore! > 0)
                _buildPillBadge(
                  'Damage: ${c.roadDamageScore}/100',
                  const Color(0xFFEA580C),
                ),
            ],
          ),
          const SizedBox(height: 8),

          // Location
          if (c.location.isNotEmpty)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.place_outlined, size: 14, color: Color(0xFF64748B)),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    c.location,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF475569),
                    ),
                  ),
                ),
              ],
            ),

          // Truthful Waterlogging Disclaimer
          if (isWaterlogging) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: const Color(0xFF0284C7).withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: const Color(0xFF0284C7).withValues(alpha: 0.25),
                ),
              ),
              child: Row(
                children: [
                  const Icon(Icons.info_outline_rounded, size: 14, color: Color(0xFF0284C7)),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Citizen Report: Indicates reported street waterlogging or drainage issues, not an automated flood sensor gauge.',
                      style: TextStyle(
                        fontSize: 10,
                        fontStyle: FontStyle.italic,
                        color: isDark ? const Color(0xFFBAE6FD) : const Color(0xFF0369A1),
                      ),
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

  // ---------------- Phase 4: Weather Widgets & Helpers ----------------
  IconData _getWeatherIcon(String? iconType) {
    final t = (iconType ?? '').toLowerCase();
    if (t.contains('rain') || t.contains('shower')) {
      return Icons.grain_rounded;
    }
    if (t.contains('drizzle') || t.contains('water')) {
      return Icons.water_drop_rounded;
    }
    if (t.contains('thunder')) {
      return Icons.thunderstorm_rounded;
    }
    if (t.contains('snow') || t.contains('sleet')) {
      return Icons.ac_unit_rounded;
    }
    if (t.contains('cloud') || t.contains('overcast')) {
      return Icons.cloud_rounded;
    }
    if (t.contains('fog')) {
      return Icons.blur_on_rounded;
    }
    return Icons.wb_sunny_rounded;
  }

  Widget _buildWeatherMetricPill({
    required IconData icon,
    required String label,
    required Color color,
    required bool isDark,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: color),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w600,
              color: isDark ? Colors.white : color,
            ),
          ),
        ],
      ),
    );
  }

  String _getFormattedWeatherTime() {
    if (_weatherInfo?.fetchedAt != null) {
      try {
        final dt = DateTime.parse(_weatherInfo!.fetchedAt!).toLocal();
        final h = dt.hour == 0 ? 12 : (dt.hour > 12 ? dt.hour - 12 : dt.hour);
        final m = dt.minute.toString().padLeft(2, '0');
        final ampm = dt.hour >= 12 ? 'PM' : 'AM';
        return '$h:$m $ampm';
      } catch (_) {}
    }
    return 'Just now';
  }

  Widget _buildWeatherCompactPill(bool isDark) {
    final hasCurrent = _weatherInfo?.current != null;
    final temp = hasCurrent
        ? '${_weatherInfo!.current!.temperatureC.round()}°C'
        : 'Weather';

    return Tooltip(
      message: 'View Weather & Rain Intelligence',
      child: GestureDetector(
        key: const Key('weather_pill_button'),
        onTap: () {
          setState(() => _showWeatherCard = true);
          if (_weatherInfo == null && !_loadingWeather) {
            _fetchWeather();
          }
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: (isDark ? const Color(0xFF1E293B) : Colors.white).withValues(alpha: 0.95),
            borderRadius: BorderRadius.circular(20),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.15),
                blurRadius: 10,
                offset: const Offset(0, 2),
              ),
            ],
            border: Border.all(
              color: const Color(0xFF0284C7).withValues(alpha: 0.4),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                _getWeatherIcon(_weatherInfo?.current?.icon),
                size: 15,
                color: const Color(0xFF0284C7),
              ),
              const SizedBox(width: 5),
              Text(
                temp,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: isDark ? Colors.white : const Color(0xFF0F172A),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildWeatherSummaryCard(bool isDark) {
    final double rainMm = _weatherInfo?.current?.precipitationMm ?? 0.0;
    final int rainProb = _weatherInfo?.maxRainProbabilityPct ?? 0;
    final bool hasHighRain = rainMm >= 5.0 || rainProb >= 60;
    final bool hasCivicWaterlogging = _civicComplaints.any((c) =>
        c.category.toLowerCase().contains('water') ||
        c.category.toLowerCase().contains('flood'));

    return Container(
      key: const Key('weather_summary_card'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.16),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header: Icon, Location, Refresh & Close
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: const Color(0xFF0284C7).withValues(alpha: 0.15),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  _getWeatherIcon(_weatherInfo?.current?.icon),
                  size: 16,
                  color: const Color(0xFF0284C7),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _weatherInfo?.locationName.isNotEmpty == true
                          ? 'Weather: ${_weatherInfo!.locationName}'
                          : 'Weather & Precipitation',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                        color: isDark ? Colors.white : const Color(0xFF0F172A),
                      ),
                    ),
                    Text(
                      _weatherInfo != null
                          ? '${_weatherInfo!.forecastPeriod} • Updated: ${_getFormattedWeatherTime()}'
                          : 'Live Open-Meteo Forecast',
                      style: TextStyle(
                        fontSize: 10,
                        color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                      ),
                    ),
                  ],
                ),
              ),
              if (_loadingWeather)
                const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF0284C7)),
                )
              else
                InkWell(
                  key: const Key('weather_refresh_button'),
                  onTap: _onManualWeatherRefresh,
                  borderRadius: BorderRadius.circular(12),
                  child: const Padding(
                    padding: EdgeInsets.all(4),
                    child: Icon(Icons.refresh_rounded, size: 18, color: Color(0xFF0284C7)),
                  ),
                ),
              const SizedBox(width: 4),
              InkWell(
                key: const Key('weather_close_button'),
                onTap: () => setState(() => _showWeatherCard = false),
                borderRadius: BorderRadius.circular(12),
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: Icon(
                    Icons.close_rounded,
                    size: 18,
                    color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),

          // Content States: Loading, Error/Unavailable, or Live Weather
          if (_loadingWeather && _weatherInfo == null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: [
                  const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF0284C7)),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'Loading live weather data...',
                    style: TextStyle(
                      fontSize: 11,
                      color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                    ),
                  ),
                ],
              ),
            )
          else if (_weatherError != null || _weatherInfo?.isAvailable == false)
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: const Color(0xFFEF4444).withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  const Icon(Icons.cloud_off_rounded, size: 16, color: Color(0xFFEF4444)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _weatherError ?? _weatherInfo?.message ?? 'Weather data unavailable.',
                      style: TextStyle(
                        fontSize: 11,
                        color: isDark ? const Color(0xFFFCA5A5) : const Color(0xFFDC2626),
                      ),
                    ),
                  ),
                  TextButton(
                    key: const Key('weather_retry_button'),
                    onPressed: _onManualWeatherRefresh,
                    child: const Text('Retry Weather', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                  ),
                ],
              ),
            )
          else if (_weatherInfo != null && _weatherInfo!.current != null) ...[
            // Current Weather Conditions
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(
                  '${_weatherInfo!.current!.temperatureC.round()}°C',
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                    color: isDark ? Colors.white : const Color(0xFF0F172A),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  _weatherInfo!.current!.condition,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: isDark ? const Color(0xFF38BDF8) : const Color(0xFF0284C7),
                  ),
                ),
                const Spacer(),
                if (_weatherInfo!.isStale)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                    decoration: BoxDecoration(
                      color: const Color(0xFFD97706).withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: const Text(
                      'Cached • Stale',
                      style: TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: Color(0xFFD97706)),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),

            // Key Weather Metric Pills
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                _buildWeatherMetricPill(
                  icon: Icons.water_drop_rounded,
                  label: 'Rain: ${_weatherInfo!.current!.precipitationMm} mm',
                  color: const Color(0xFF0284C7),
                  isDark: isDark,
                ),
                _buildWeatherMetricPill(
                  icon: Icons.grain_rounded,
                  label: '${_weatherInfo!.maxRainProbabilityPct}% rain prob',
                  color: const Color(0xFF0D9488),
                  isDark: isDark,
                ),
                _buildWeatherMetricPill(
                  icon: Icons.air_rounded,
                  label: '${_weatherInfo!.current!.windSpeedKmh} km/h',
                  color: const Color(0xFF64748B),
                  isDark: isDark,
                ),
              ],
            ),

            // Truthful Waterlogging Advisory (Only when supported by actual rain or complaints)
            if (hasHighRain || hasCivicWaterlogging) ...[
              const SizedBox(height: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                decoration: BoxDecoration(
                  color: const Color(0xFF0284C7).withValues(alpha: isDark ? 0.2 : 0.1),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: const Color(0xFF0284C7).withValues(alpha: 0.3),
                  ),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.water_rounded, size: 14, color: Color(0xFF0284C7)),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        hasCivicWaterlogging && hasHighRain
                            ? 'Waterlogging Advisory: Active complaints & rain detected. Low-clearance vehicles advise caution.'
                            : (hasHighRain
                                ? 'Rain Advisory: Heavy rain forecasted (${rainMm.toStringAsFixed(1)} mm, $rainProb%). Risk of localized puddling.'
                                : 'Civic Advisory: Citizen waterlogging reports active in this area. Navigate with care.'),
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          color: isDark ? const Color(0xFF7DD3FC) : const Color(0xFF0369A1),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],

            // Hourly Forecast strip
            if (_weatherInfo!.forecastHourly.isNotEmpty) ...[
              const SizedBox(height: 8),
              SizedBox(
                height: 52,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: _weatherInfo!.forecastHourly.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 6),
                  itemBuilder: (context, idx) {
                    final h = _weatherInfo!.forecastHourly[idx];
                    return Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF1F5F9),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            h.formattedHour,
                            style: TextStyle(
                              fontSize: 9,
                              fontWeight: FontWeight.w600,
                              color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(_getWeatherIcon(h.icon), size: 12, color: const Color(0xFF0284C7)),
                              const SizedBox(width: 2),
                              Text(
                                '${h.temperatureC.round()}°',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.bold,
                                  color: isDark ? Colors.white : const Color(0xFF0F172A),
                                ),
                              ),
                            ],
                          ),
                          if (h.precipitationProbabilityPct > 0)
                            Text(
                              '${h.precipitationProbabilityPct}%',
                              style: const TextStyle(fontSize: 8, color: Color(0xFF0284C7)),
                            ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ],

            const SizedBox(height: 6),
            // Source & Attribution
            Text(
              '${_weatherInfo!.provider} (${_weatherInfo!.license}) • Units: °C, mm, km/h',
              style: TextStyle(
                fontSize: 9,
                color: isDark ? const Color(0xFF64748B) : const Color(0xFF94A3B8),
              ),
            ),
          ],
        ],
      ),
    );
  }

  // ---------------- Map Action Button ----------------
  Widget _buildMapActionButton({
    Key? key,
    required IconData icon,
    required String tooltip,
    required VoidCallback onTap,
    required bool isDark,
    bool loading = false,
    Color? iconColor,
    Color? backgroundColor,
  }) {
    final effectiveBg =
        backgroundColor ?? (isDark ? const Color(0xFF1E293B) : Colors.white);
    final effectiveIconColor =
        iconColor ?? (isDark ? Colors.white : const Color(0xFF1E293B));

    return Tooltip(
      message: tooltip,
      child: Material(
        color: effectiveBg,
        borderRadius: BorderRadius.circular(12),
        elevation: 3,
        shadowColor: Colors.black.withValues(alpha: 0.2),
        child: InkWell(
          key: key,
          borderRadius: BorderRadius.circular(12),
          onTap: loading ? null : onTap,
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: loading
                ? const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Color(0xFF0D9488),
                    ),
                  )
                : Icon(
                    icon,
                    size: 22,
                    color: effectiveIconColor,
                  ),
          ),
        ),
      ),
    );
  }

  // ---------------- Compact Cluster Button Helper ----------------
  Widget _buildCompactClusterButton({
    Key? key,
    required IconData icon,
    required String tooltip,
    required VoidCallback onTap,
    required bool isDark,
    bool loading = false,
    Color? iconColor,
  }) {
    final defaultColor = isDark ? Colors.white70 : const Color(0xFF334155);
    return Tooltip(
      message: tooltip,
      child: InkWell(
        key: key,
        onTap: loading ? null : onTap,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: loading
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Color(0xFF0D9488),
                  ),
                )
              : Icon(
                  icon,
                  size: 20,
                  color: iconColor ?? defaultColor,
                ),
        ),
      ),
    );
  }

  // ---------------- Route Comparison & Civic-Smart Bottom Sheet ----------------
  Widget _buildRouteComparisonSheet(bool isDark) {
    final selectedRoute = _routes[_selectedRouteIndex];
    final recommendedRoute = _routes.firstWhere(
      (r) => r.isCivicSmart,
      orElse: () => _routes.first,
    );

    if (_isSheetCollapsed) {
      return _buildCollapsedRouteBar(selectedRoute, isDark);
    }

    if (_showSteps) {
      return _buildStepsView(selectedRoute, isDark);
    }

    return _buildRoutePreviewSheet(selectedRoute, recommendedRoute, isDark);
  }

  Widget _buildCollapsedRouteBar(SmartRoute selectedRoute, bool isDark) {
    return Container(
      key: const Key('collapsed_route_bar'),
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.16),
            blurRadius: 16,
            offset: const Offset(0, -2),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Row(
          children: [
            Expanded(
              child: InkWell(
                onTap: () => setState(() => _isSheetCollapsed = false),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          selectedRoute.formattedDuration,
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                            color: isDark ? Colors.white : const Color(0xFF0F172A),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '(${selectedRoute.formattedDistance})',
                          style: TextStyle(
                            fontSize: 13,
                            color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        Icon(
                          Icons.shield_outlined,
                          size: 13,
                          color: _getRiskLevelColor(selectedRoute.civicRiskLevel),
                        ),
                        const SizedBox(width: 4),
                        Text(
                          selectedRoute.nearbyComplaintsCount == 0
                              ? 'Safe corridor • Tap to expand'
                              : '${selectedRoute.nearbyComplaintsCount} hazard(s) • Tap to expand',
                          style: TextStyle(
                            fontSize: 11,
                            color: isDark ? const Color(0xFFCBD5E1) : const Color(0xFF64748B),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            IconButton(
              icon: const Icon(Icons.expand_less_rounded),
              tooltip: 'Expand route details',
              onPressed: () => setState(() => _isSheetCollapsed = false),
            ),
            const SizedBox(width: 4),
            ElevatedButton.icon(
              key: const Key('start_navigation_button_collapsed'),
              onPressed: _startNavigation,
              icon: const Icon(Icons.navigation_rounded, size: 16),
              label: const Text('Start'),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF0D9488),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                elevation: 0,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ---------------- Major Change 2: Dedicated Steps View ----------------
  Widget _buildStepsView(SmartRoute selectedRoute, bool isDark) {
    return Container(
      key: const Key('steps_view_sheet'),
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.80,
      ),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.18),
            blurRadius: 20,
            offset: const Offset(0, -4),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Drag handle (tap to hide steps)
          GestureDetector(
            onTap: () => setState(() => _showSteps = false),
            child: Container(
              margin: const EdgeInsets.only(top: 10, bottom: 6),
              width: 38,
              height: 4,
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF475569) : const Color(0xFFCBD5E1),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),

          // Steps Header
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Row(
              children: [
                IconButton(
                  icon: const Icon(Icons.arrow_back_rounded, size: 22),
                  tooltip: 'Back to Route Overview',
                  onPressed: () => setState(() => _showSteps = false),
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Turn-by-turn Directions',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: isDark ? Colors.white : const Color(0xFF0F172A),
                        ),
                      ),
                      Text(
                        '${selectedRoute.formattedDuration} • ${selectedRoute.formattedDistance}',
                        style: TextStyle(
                          fontSize: 12,
                          color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                        ),
                      ),
                    ],
                  ),
                ),
                TextButton.icon(
                  key: const Key('view_steps_button'),
                  onPressed: () => setState(() => _showSteps = false),
                  icon: const Icon(Icons.expand_less_rounded, size: 18, color: Color(0xFF0D9488)),
                  label: const Text(
                    'Hide Steps',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF0D9488),
                    ),
                  ),
                ),
              ],
            ),
          ),

          // Route Switcher Pills Bar (if multiple routes)
          if (_routes.length > 1)
            Container(
              height: 38,
              margin: const EdgeInsets.only(bottom: 6),
              child: ListView.builder(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                scrollDirection: Axis.horizontal,
                itemCount: _routes.length,
                itemBuilder: (context, idx) {
                  final r = _routes[idx];
                  final isSelected = idx == _selectedRouteIndex;
                  String label;
                  if (r.isCivicSmart) {
                    label = 'Civic-Smart';
                  } else if (r.isFastest) {
                    label = 'Fastest';
                  } else if (r.isShortest) {
                    label = 'Shortest';
                  } else {
                    label = 'Route ${idx + 1}';
                  }

                  return GestureDetector(
                    key: Key('steps_route_pill_$idx'),
                    onTap: () {
                      setState(() => _selectedRouteIndex = idx);
                      _fitCameraToSelectedRoute();
                    },
                    child: Container(
                      margin: const EdgeInsets.only(right: 8),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(
                        color: isSelected
                            ? const Color(0xFF0D9488)
                            : (isDark ? const Color(0xFF0F172A) : const Color(0xFFF1F5F9)),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: isSelected
                              ? const Color(0xFF0D9488)
                              : (isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1)),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            label,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: isSelected
                                  ? Colors.white
                                  : (isDark ? Colors.white70 : const Color(0xFF334155)),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            r.formattedDuration,
                            style: TextStyle(
                              fontSize: 11,
                              color: isSelected
                                  ? Colors.white.withValues(alpha: 0.85)
                                  : (isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B)),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),

          const Divider(height: 1),

          // Maneuvers List (Dedicated, vertically scrollable)
          Expanded(
            child: selectedRoute.steps.isEmpty
                ? _buildEmptyStepsState(isDark)
                : ListView.separated(
                    key: const Key('route_steps_list'),
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    itemCount: selectedRoute.steps.length,
                    separatorBuilder: (_, _) => Divider(
                      height: 1,
                      color: isDark ? const Color(0xFF334155) : const Color(0xFFF1F5F9),
                    ),
                    itemBuilder: (context, stepIndex) {
                      final step = selectedRoute.steps[stepIndex];
                      final isIntermediateStop =
                          step.instruction.toLowerCase().contains('arrive at stop');
                      final isFinalArrival =
                          step.maneuverType == 'arrive' ||
                          step.instruction.toLowerCase().contains('arrive at destination');

                      if (isIntermediateStop) {
                        return Container(
                          margin: const EdgeInsets.symmetric(vertical: 6),
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF59E0B).withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: const Color(0xFFF59E0B).withValues(alpha: 0.35),
                            ),
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.place_rounded, color: Color(0xFFF59E0B), size: 20),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  step.instruction,
                                  softWrap: true,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 13,
                                    color: Color(0xFFD97706),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                      }

                      if (isFinalArrival) {
                        return Container(
                          margin: const EdgeInsets.symmetric(vertical: 6),
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: const Color(0xFF10B981).withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: const Color(0xFF10B981).withValues(alpha: 0.35),
                            ),
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.flag_rounded, color: Color(0xFF10B981), size: 20),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  step.instruction,
                                  softWrap: true,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 13,
                                    color: Color(0xFF059669),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                      }

                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: const Color(0xFF0D9488).withValues(alpha: 0.12),
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                _getManeuverIcon(step.maneuverType, step.maneuverModifier),
                                size: 18,
                                color: const Color(0xFF0D9488),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    step.instruction,
                                    softWrap: true,
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: isDark ? Colors.white : const Color(0xFF0F172A),
                                    ),
                                  ),
                                  if (step.name.isNotEmpty && step.name != step.instruction) ...[
                                    const SizedBox(height: 2),
                                    Text(
                                      step.name,
                                      softWrap: true,
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w500,
                                        color: isDark ? const Color(0xFF2DD4BF) : const Color(0xFF0F766E),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              step.distanceMeters >= 1000
                                  ? '${(step.distanceMeters / 1000).toStringAsFixed(1)} km'
                                  : '${step.distanceMeters.round()} m',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w500,
                                color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),

          // Bottom Action Bar in Steps View
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
              child: Row(
                children: [
                  OutlinedButton.icon(
                    onPressed: () => setState(() => _showSteps = false),
                    icon: const Icon(Icons.arrow_back_rounded, size: 16),
                    label: const Text('Back'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: isDark ? Colors.white : const Color(0xFF475569),
                      side: BorderSide(
                        color: isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1),
                      ),
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    icon: const Icon(Icons.share_rounded, size: 20),
                    tooltip: 'Share Route',
                    onPressed: _shareSelectedRoute,
                    style: IconButton.styleFrom(
                      backgroundColor: isDark ? const Color(0xFF334155) : const Color(0xFFF1F5F9),
                      padding: const EdgeInsets.all(12),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: ElevatedButton.icon(
                      key: const Key('start_navigation_button'),
                      onPressed: _startNavigation,
                      icon: const Icon(Icons.navigation_rounded, size: 18),
                      label: const Text('Start Navigation'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF0D9488),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        elevation: 0,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyStepsState(bool isDark) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.alt_route_rounded,
              size: 44,
              color: isDark ? const Color(0xFF64748B) : const Color(0xFF94A3B8),
            ),
            const SizedBox(height: 12),
            Text(
              'Turn-by-turn maneuvers not available from routing service for this segment.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: isDark ? Colors.white70 : const Color(0xFF475569),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Follow highlighted corridor on map.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTravelModePill({
    required String label,
    required IconData icon,
    required bool isActive,
    required Color activeColor,
    required bool isDark,
    required VoidCallback onTap,
  }) {
    return Expanded(
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            padding: const EdgeInsets.symmetric(vertical: 8),
            decoration: BoxDecoration(
              color: isActive
                  ? activeColor.withValues(alpha: isDark ? 0.25 : 0.12)
                  : (isDark ? const Color(0xFF0F172A) : const Color(0xFFF1F5F9)),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: isActive
                    ? activeColor
                    : (isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
                width: isActive ? 1.5 : 1.0,
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  icon,
                  size: 16,
                  color: isActive
                      ? activeColor
                      : (isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B)),
                ),
                const SizedBox(width: 6),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: isActive ? FontWeight.bold : FontWeight.w600,
                    color: isActive
                        ? (isDark ? Colors.white : activeColor)
                        : (isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B)),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ---------------- Major Change 4: Google Maps-Style Route Preview ----------------
  Widget _buildRoutePreviewSheet(
    SmartRoute selectedRoute,
    SmartRoute recommendedRoute,
    bool isDark,
  ) {
    final etaStr = _formatEta(selectedRoute.durationSeconds);

    return Container(
      constraints: BoxConstraints(
        maxHeight: math.min(
          560.0,
          MediaQuery.of(context).size.height * (_nightSafetyMode ? 0.88 : 0.85),
        ),
      ),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.16),
            blurRadius: 20,
            offset: const Offset(0, -4),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Drag Handle
          GestureDetector(
            onTap: () => setState(() => _isSheetCollapsed = true),
            child: Container(
              margin: const EdgeInsets.only(top: 8, bottom: 4),
              width: 38,
              height: 4,
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF475569) : const Color(0xFFCBD5E1),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),

          // Destination Header (Google Maps-Style)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _destinationName ?? 'Route Destination',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.bold,
                          color: isDark ? Colors.white : const Color(0xFF0F172A),
                        ),
                      ),
                      if (_destinationAddress != null) ...[
                        const SizedBox(height: 2),
                        Text(
                          _destinationAddress!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                          ),
                        ),
                      ],
                      const SizedBox(height: 2),
                      Text(
                        'Arrive by $etaStr • ${selectedRoute.formattedDuration} (${selectedRoute.formattedDistance})',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF0D9488),
                        ),
                      ),
                    ],
                  ),
                ),
                // Travel Mode Quick Switcher in Header
                InkWell(
                  key: const Key('travel_mode_preview_toggle'),
                  onTap: () {
                    setState(() {
                      _travelMode = _travelMode == 'walking' ? 'driving' : 'walking';
                    });
                    if (_destinationPoint != null && _userLat != null && _userLon != null) {
                      _fetchRoutes();
                    }
                  },
                  borderRadius: BorderRadius.circular(10),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: _travelMode == 'walking'
                          ? const Color(0xFF0D9488).withValues(alpha: 0.15)
                          : const Color(0xFF3B82F6).withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: _travelMode == 'walking'
                            ? const Color(0xFF0D9488).withValues(alpha: 0.4)
                            : const Color(0xFF3B82F6).withValues(alpha: 0.4),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          _travelMode == 'walking'
                              ? Icons.directions_walk_rounded
                              : Icons.directions_car_rounded,
                          size: 16,
                          color: _travelMode == 'walking'
                              ? const Color(0xFF0D9488)
                              : const Color(0xFF2563EB),
                        ),
                        const SizedBox(width: 4),
                        Text(
                          _travelMode == 'walking' ? 'Walk' : 'Drive',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: _travelMode == 'walking'
                                ? const Color(0xFF0D9488)
                                : const Color(0xFF2563EB),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 22),
                  tooltip: 'Minimize sheet',
                  onPressed: () => setState(() => _isSheetCollapsed = true),
                ),
              ],
            ),
          ),

          // Mode Selection Segment Pills (Drive / Walk)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Row(
              children: [
                _buildTravelModePill(
                  label: 'Drive',
                  icon: Icons.directions_car_rounded,
                  isActive: _travelMode == 'driving',
                  activeColor: const Color(0xFF2563EB),
                  isDark: isDark,
                  onTap: () {
                    if (_travelMode != 'driving') {
                      setState(() => _travelMode = 'driving');
                      _fetchRoutes();
                    }
                  },
                ),
                const SizedBox(width: 8),
                _buildTravelModePill(
                  label: 'Walk',
                  icon: Icons.directions_walk_rounded,
                  isActive: _travelMode == 'walking',
                  activeColor: const Color(0xFF0D9488),
                  isDark: isDark,
                  onTap: () {
                    if (_travelMode != 'walking') {
                      setState(() => _travelMode = 'walking');
                      _fetchRoutes();
                    }
                  },
                ),
              ],
            ),
          ),

          // Route Details / Available Routes subheader
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  _routes.length > 1
                      ? 'Available Routes (${_routes.length})'
                      : 'Route Details',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: isDark ? Colors.white70 : const Color(0xFF475569),
                  ),
                ),
              ],
            ),
          ),

          // Horizontal Route Cards Carousel (132px height)
          SizedBox(
            height: 132,
            child: ListView.builder(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              scrollDirection: Axis.horizontal,
              itemCount: _routes.length,
              itemBuilder: (context, index) {
                final route = _routes[index];
                final isSelected = index == _selectedRouteIndex;

                return GestureDetector(
                  onTap: () {
                    setState(() => _selectedRouteIndex = index);
                    _fitCameraToSelectedRoute();
                  },
                  child: Container(
                    width: 180,
                    margin: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    decoration: BoxDecoration(
                      color: isSelected
                          ? const Color(0xFF0D9488).withValues(alpha: isDark ? 0.2 : 0.1)
                          : (isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC)),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: isSelected
                            ? const Color(0xFF0D9488)
                            : (isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
                        width: isSelected ? 2 : 1,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Wrap(
                                spacing: 4,
                                runSpacing: 3,
                                children: [
                                  if (_routes.length == 1) ...[
                                    _buildPillBadge('Direct Route', const Color(0xFF0D9488)),
                                  ] else ...[
                                    if (route.isCivicSmart)
                                      _buildPillBadge('Civic-Smart', const Color(0xFF0D9488)),
                                    if (route.isFastest)
                                      _buildPillBadge('Fastest', const Color(0xFF10B981)),
                                    if (route.isShortest)
                                      _buildPillBadge('Shortest', const Color(0xFF3B82F6)),
                                    if (!route.isCivicSmart && !route.isFastest && !route.isShortest)
                                      _buildPillBadge('Alt ${index + 1}', const Color(0xFF64748B)),
                                  ],
                                ],
                              ),
                            ),
                            if (isSelected)
                              const Padding(
                                padding: EdgeInsets.only(left: 4),
                                child: Icon(
                                  Icons.check_circle_rounded,
                                  color: Color(0xFF0D9488),
                                  size: 18,
                                ),
                              ),
                          ],
                        ),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              route.formattedDuration,
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                                color: isDark ? Colors.white : const Color(0xFF0F172A),
                              ),
                            ),
                            Text(
                              route.formattedDistance,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w500,
                                color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                              ),
                            ),
                          ],
                        ),
                        Row(
                          children: [
                            Icon(
                              Icons.shield_outlined,
                              size: 13,
                              color: _getRiskLevelColor(route.civicRiskLevel),
                            ),
                            const SizedBox(width: 4),
                            Text(
                              route.nearbyComplaintsCount == 0
                                  ? '0 hazards'
                                  : '${route.nearbyComplaintsCount} hazard${route.nearbyComplaintsCount > 1 ? 's' : ''}',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                                color: _getRiskLevelColor(route.civicRiskLevel),
                              ),
                            ),
                            const Spacer(),
                            Icon(
                              Icons.water_drop_outlined,
                              size: 11,
                              color: route.waterloggingComplaintsCount > 0
                                  ? const Color(0xFF0284C7)
                                  : const Color(0xFF64748B),
                            ),
                            const SizedBox(width: 2),
                            Text(
                              '${route.waterloggingComplaintsCount}',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                                color: route.waterloggingComplaintsCount > 0
                                    ? const Color(0xFF0284C7)
                                    : const Color(0xFF64748B),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),

          // Single Route Notice if only 1 route returned
          if (_routes.length == 1)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
              child: Row(
                children: [
                  const Icon(Icons.info_outline_rounded, size: 14, color: Color(0xFF64748B)),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      _travelMode == 'walking'
                          ? 'OSRM returned 1 pedestrian route; no alternative route was available.'
                          : 'OSRM returned only 1 driving corridor; no alternative route was available.',
                      style: TextStyle(
                        fontSize: 11,
                        color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                      ),
                    ),
                  ),
                ],
              ),
            ),

          // Prominent Primary Start Navigation Button (Always visible on all screen sizes)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: SizedBox(
              width: double.infinity,
              height: 48,
              child: ElevatedButton.icon(
                key: const Key('start_navigation_button'),
                onPressed: _startNavigation,
                icon: const Icon(Icons.navigation_rounded, size: 20, color: Colors.white),
                label: const Text(
                  'Start Navigation',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                    letterSpacing: 0.2,
                  ),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF0D9488),
                  foregroundColor: Colors.white,
                  elevation: 2,
                  shadowColor: const Color(0xFF0D9488).withValues(alpha: 0.4),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
              ),
            ),
          ),

          // Action Area Buttons (Google Maps-Style Action Chips - Major Change 3)
          _buildRouteActionArea(selectedRoute, isDark),

          // Civic Recommendation & Intelligence Scrollable Area
          Flexible(
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Travel Mode & Stops Counter Badges
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
                    child: Row(
                      children: [
                        Container(
                          key: const Key('travel_mode_badge'),
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: _travelMode == 'walking'
                                ? const Color(0xFF0D9488).withValues(alpha: 0.15)
                                : const Color(0xFF3B82F6).withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                              color: _travelMode == 'walking'
                                  ? const Color(0xFF0D9488).withValues(alpha: 0.3)
                                  : const Color(0xFF3B82F6).withValues(alpha: 0.3),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                _travelMode == 'walking'
                                    ? Icons.directions_walk_rounded
                                    : Icons.directions_car_rounded,
                                size: 14,
                                color: _travelMode == 'walking'
                                    ? const Color(0xFF0D9488)
                                    : const Color(0xFF2563EB),
                              ),
                              const SizedBox(width: 4),
                              Text(
                                _travelMode == 'walking' ? 'Pedestrian Route' : 'Driving Route',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                  color: _travelMode == 'walking'
                                      ? const Color(0xFF0D9488)
                                      : const Color(0xFF2563EB),
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (_waypoints.isNotEmpty) ...[
                          const SizedBox(width: 8),
                          Container(
                            key: const Key('stops_count_badge'),
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF59E0B).withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                color: const Color(0xFFF59E0B).withValues(alpha: 0.3),
                              ),
                            ),
                            child: Text(
                              '${_waypoints.length} stop${_waypoints.length > 1 ? 's' : ''}',
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFFD97706),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),

                  // Along My Route Intermediate Stops List
                  if (_waypoints.isNotEmpty)
                    _buildAlongMyRouteSection(isDark),

                  // Civic-Smart Recommendation Card
                  _buildCivicRecommendationCard(selectedRoute, recommendedRoute, isDark),

                  // Night Safety Card
                  if (_nightSafetyMode)
                    _buildNightSafetyCard(selectedRoute, isDark),

                  // Weather & Waterlogging Card
                  _buildWaterloggingCard(selectedRoute, isDark),
                ],
              ),
            ),
          ),

          // Bottom Bar (Clear Route)
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: Center(
                child: OutlinedButton.icon(
                  onPressed: _clearRoute,
                  icon: const Icon(Icons.close_rounded, size: 16),
                  label: const Text('Clear Route', style: TextStyle(fontSize: 12)),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: isDark ? Colors.white70 : const Color(0xFF475569),
                    side: BorderSide(
                      color: isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1),
                    ),
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ---------------- Major Change 3: Action Area ----------------
  Widget _buildRouteActionArea(SmartRoute selectedRoute, bool isDark) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            // 1. Directions / View Steps Button
            _buildActionChip(
              key: const Key('directions_action_button'),
              icon: Icons.directions_rounded,
              label: 'View Steps',
              onTap: () => setState(() => _showSteps = true),
              isDark: isDark,
            ),
            const SizedBox(width: 8),

            // 2. Share Route Button
            _buildActionChip(
              key: const Key('share_route_action_button'),
              icon: Icons.share_rounded,
              label: 'Share',
              onTap: _shareSelectedRoute,
              isDark: isDark,
            ),
            const SizedBox(width: 8),

            // 3. Destination Details Button
            _buildActionChip(
              key: const Key('destination_details_action_button'),
              icon: Icons.info_outline_rounded,
              label: 'Details',
              onTap: () => _showDestinationDetailsDialog(selectedRoute),
              isDark: isDark,
            ),
            const SizedBox(width: 8),

            // 4. Conditional Call Button (Strictly only when destination phone is present)
            if (_destinationPhone != null && _destinationPhone!.trim().isNotEmpty) ...[
              _buildActionChip(
                key: const Key('call_destination_action_button'),
                icon: Icons.call_rounded,
                label: 'Call',
                color: const Color(0xFF10B981),
                onTap: _callDestination,
                isDark: isDark,
              ),
              const SizedBox(width: 8),
            ],

            // 5. Save / Bookmark Button
            _buildActionChip(
              key: const Key('save_route_action_button'),
              icon: _isRouteSaved ? Icons.bookmark_rounded : Icons.bookmark_border_rounded,
              label: _isRouteSaved ? 'Saved' : 'Save',
              color: _isRouteSaved ? const Color(0xFF0D9488) : null,
              onTap: _toggleSaveRoute,
              isDark: isDark,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildActionChip({
    Key? key,
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    required bool isDark,
    Color? color,
  }) {
    final effectiveColor = color ?? const Color(0xFF0D9488);
    return Material(
      color: effectiveColor.withValues(alpha: isDark ? 0.18 : 0.1),
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        key: key,
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: effectiveColor.withValues(alpha: 0.35),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 15, color: effectiveColor),
              const SizedBox(width: 5),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: isDark ? Colors.white : effectiveColor,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _shareSelectedRoute() async {
    if (_routes.isEmpty || _selectedRouteIndex >= _routes.length) return;
    final route = _routes[_selectedRouteIndex];
    final destName = _destinationName ?? 'Destination';
    final destAddr = _destinationAddress ?? '';
    final mode = _travelMode == 'walking' ? 'Walking' : 'Driving';
    final avoided = route.nearbyComplaintsCount;
    final destLat = _destinationPoint?.latitude ?? 0.0;
    final destLon = _destinationPoint?.longitude ?? 0.0;
    final gmapsUrl = 'https://www.google.com/maps/dir/?api=1&destination=$destLat,$destLon';

    final buffer = StringBuffer();
    buffer.writeln('CivicFix AI Smart Route: $destName');
    if (destAddr.isNotEmpty) {
      buffer.writeln('Address: $destAddr');
    }
    buffer.writeln('Mode: $mode');
    buffer.writeln('Estimated Travel Time: ${route.formattedDuration}');
    buffer.writeln('Distance: ${route.formattedDistance}');
    buffer.writeln('Civic Hazards Along Corridor: $avoided active hazard(s)');
    buffer.writeln('Google Maps: $gmapsUrl');
    buffer.writeln('');
    buffer.writeln('Generated by CivicFix AI Smart Route.');

    final text = buffer.toString().trim();
    await EmergencyPlatformService.shareTripProgress(
      text: text,
      subject: 'Route to $destName (CivicFix AI)',
    );
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Opening share options...'),
          duration: Duration(seconds: 2),
        ),
      );
    }
  }

  Future<void> _callDestination() async {
    if (_destinationPhone == null || _destinationPhone!.trim().isEmpty) return;
    final phone = _destinationPhone!.trim();
    final destName = _destinationName ?? 'Destination';

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dlgContext) => AlertDialog(
        title: Text('Call $destName?'),
        content: Text(
          'Do you want to dial $phone in your device dialer?\n\n'
          'CivicFix never places calls automatically without your explicit confirmation.',
          style: const TextStyle(fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dlgContext).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(dlgContext).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF0D9488),
              foregroundColor: Colors.white,
            ),
            child: const Text('Open Dialer'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      await EmergencyPlatformService.dialPhoneNumber(phone);
    }
  }

  void _toggleSaveRoute() {
    setState(() {
      _isRouteSaved = !_isRouteSaved;
    });
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          _isRouteSaved
              ? 'Route saved for quick access.'
              : 'Route removed from saved list.',
        ),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  void _showDestinationDetailsDialog(SmartRoute route) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return Container(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(ctx).size.height * 0.75,
          ),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 14),
                    decoration: BoxDecoration(
                      color: isDark ? const Color(0xFF475569) : const Color(0xFFCBD5E1),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0D9488).withValues(alpha: 0.15),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.place_rounded, color: Color(0xFF0D9488), size: 22),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _destinationName ?? 'Destination Details',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                              color: isDark ? Colors.white : const Color(0xFF0F172A),
                            ),
                          ),
                          if (_destinationAddress != null)
                            Text(
                              _destinationAddress!,
                              style: TextStyle(
                                fontSize: 12,
                                color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                const Divider(),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    _buildMetricTile(
                      title: 'Duration',
                      value: route.formattedDuration,
                      icon: Icons.timer_outlined,
                      isDark: isDark,
                    ),
                    _buildMetricTile(
                      title: 'Distance',
                      value: route.formattedDistance,
                      icon: Icons.straighten_rounded,
                      isDark: isDark,
                    ),
                    _buildMetricTile(
                      title: 'Risk Level',
                      value: route.civicRiskLevel,
                      icon: Icons.shield_outlined,
                      color: _getRiskLevelColor(route.civicRiskLevel),
                      isDark: isDark,
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Text(
                  'Active Civic Hazards Along Corridor',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: isDark ? Colors.white : const Color(0xFF0F172A),
                  ),
                ),
                const SizedBox(height: 6),
                if (route.categoryBreakdown.isEmpty)
                  Text(
                    'No active unresolved civic complaints detected within route buffer.',
                    style: TextStyle(
                      fontSize: 12,
                      color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                    ),
                  )
                else
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: route.categoryBreakdown.entries.map((e) {
                      final color = _getCategoryColor(e.key);
                      return Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: color.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: color.withValues(alpha: 0.3)),
                        ),
                        child: Text(
                          '${e.value} ${e.key}',
                          style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: color),
                        ),
                      );
                    }).toList(),
                  ),
                const SizedBox(height: 16),
                Text(
                  'Current Weather & Rain Forecast',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: isDark ? Colors.white : const Color(0xFF0F172A),
                  ),
                ),
                const SizedBox(height: 6),
                if (_weatherInfo?.current != null)
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFF0284C7).withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xFF0284C7).withValues(alpha: 0.3)),
                    ),
                    child: Row(
                      children: [
                        Icon(_getWeatherIcon(_weatherInfo!.current!.icon), color: const Color(0xFF0284C7), size: 28),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${_weatherInfo!.current!.condition} • ${_weatherInfo!.current!.temperatureC.round()}°C',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold,
                                  color: isDark ? Colors.white : const Color(0xFF0369A1),
                                ),
                              ),
                              Text(
                                'Wind: ${_weatherInfo!.current!.windSpeedKmh} km/h • Humidity: ${_weatherInfo!.current!.relativeHumidityPct}%',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  )
                else
                  Text(
                    'Weather information currently unavailable.',
                    style: TextStyle(
                      fontSize: 12,
                      color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                    ),
                  ),
                const SizedBox(height: 16),
                Text(
                  'Corridor Waterlogging Assessment',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: isDark ? Colors.white : const Color(0xFF0F172A),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  route.waterloggingIntelligence?.assessment.isNotEmpty == true
                      ? route.waterloggingIntelligence!.assessment
                      : (route.waterloggingComplaintsCount == 0
                          ? 'Zero unresolved waterlogging complaints detected along this corridor.'
                          : '${route.waterloggingComplaintsCount} waterlogging complaints reported.'),
                  style: TextStyle(
                    fontSize: 12,
                    color: isDark ? const Color(0xFFCBD5E1) : const Color(0xFF334155),
                  ),
                ),
                const SizedBox(height: 20),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildMetricTile({
    required String title,
    required String value,
    required IconData icon,
    required bool isDark,
    Color? color,
  }) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 20, color: color ?? const Color(0xFF0D9488)),
        const SizedBox(height: 4),
        Text(
          value,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.bold,
            color: isDark ? Colors.white : const Color(0xFF0F172A),
          ),
        ),
        Text(
          title,
          style: TextStyle(
            fontSize: 11,
            color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
          ),
        ),
      ],
    );
  }

  void _showArrivalDialog() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final selectedRoute = _routes.isNotEmpty && _selectedRouteIndex < _routes.length
        ? _routes[_selectedRouteIndex]
        : null;
    final avoided = selectedRoute?.nearbyComplaintsCount ?? 0;
    final dist = selectedRoute?.formattedDistance ?? '';

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dlgContext) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: const BoxDecoration(
                color: Color(0xFF10B981),
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.check_rounded, color: Colors.white, size: 24),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'You Have Arrived!',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: isDark ? Colors.white : const Color(0xFF0F172A),
                ),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Arrived at ${_destinationName ?? "your destination"}.',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: isDark ? const Color(0xFFCBD5E1) : const Color(0xFF334155),
              ),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                ),
              ),
              child: Column(
                children: [
                  if (dist.isNotEmpty)
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Total Distance', style: TextStyle(fontSize: 12, color: Color(0xFF64748B))),
                        Text(dist, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                      ],
                    ),
                  const SizedBox(height: 6),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Civic Hazards Avoided', style: TextStyle(fontSize: 12, color: Color(0xFF64748B))),
                      Text('$avoided', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF0D9488))),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'GPS tracking and voice guidance have been stopped.',
              style: TextStyle(fontSize: 11, fontStyle: FontStyle.italic, color: Color(0xFF64748B)),
            ),
          ],
        ),
        actions: [
          TextButton(
            key: const Key('arrival_new_route_button'),
            onPressed: () {
              Navigator.of(dlgContext).pop();
              _stopNavigation();
              _clearRoute();
            },
            child: const Text('Start New Route'),
          ),
          ElevatedButton(
            key: const Key('arrival_done_button'),
            onPressed: () {
              Navigator.of(dlgContext).pop();
              _stopNavigation();
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF0D9488),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }

  Widget _buildAlongMyRouteSection(bool isDark) {
    return Container(
      key: const Key('along_my_route_section'),
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  const Icon(Icons.alt_route_rounded, size: 14, color: Color(0xFFF59E0B)),
                  const SizedBox(width: 4),
                  Text(
                    'Along My Route Stops',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: isDark ? Colors.white : const Color(0xFF1E293B),
                    ),
                  ),
                ],
              ),
              Text(
                'Destination preserved',
                style: TextStyle(
                  fontSize: 10,
                  color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ..._waypoints.asMap().entries.map((entry) {
            final idx = entry.key;
            final wp = entry.value;
            return Container(
              key: Key('waypoint_item_$idx'),
              margin: const EdgeInsets.only(bottom: 3),
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF1E293B) : Colors.white,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(
                  color: isDark ? const Color(0xFF475569) : const Color(0xFFCBD5E1),
                ),
              ),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 9,
                    backgroundColor: const Color(0xFFF59E0B),
                    child: Text(
                      '${idx + 1}',
                      style: const TextStyle(fontSize: 10, color: Colors.white, fontWeight: FontWeight.bold),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      wp.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: isDark ? Colors.white : const Color(0xFF0F172A),
                      ),
                    ),
                  ),
                  IconButton(
                    key: Key('reorder_up_waypoint_$idx'),
                    icon: const Icon(Icons.arrow_upward_rounded, size: 14),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(minWidth: 22, minHeight: 22),
                    onPressed: idx > 0 ? () => _moveWaypointUp(idx) : null,
                  ),
                  IconButton(
                    key: Key('reorder_down_waypoint_$idx'),
                    icon: const Icon(Icons.arrow_downward_rounded, size: 14),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(minWidth: 22, minHeight: 22),
                    onPressed: idx < _waypoints.length - 1 ? () => _moveWaypointDown(idx) : null,
                  ),
                  IconButton(
                    key: Key('remove_waypoint_$idx'),
                    icon: const Icon(Icons.close_rounded, size: 14, color: Colors.red),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(minWidth: 22, minHeight: 22),
                    onPressed: () => _removeWaypoint(idx),
                  ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _buildCivicRecommendationCard(
    SmartRoute selectedRoute,
    SmartRoute recommendedRoute,
    bool isDark,
  ) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: isDark
            ? const Color(0xFF0F2F2D).withValues(alpha: 0.5)
            : const Color(0xFFF0FDF4),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: const Color(0xFF0D9488).withValues(alpha: 0.35),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              const Icon(
                Icons.verified_user_rounded,
                size: 16,
                color: Color(0xFF0D9488),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Civic-Smart Recommendation',
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: isDark ? const Color(0xFF2DD4BF) : const Color(0xFF0F766E),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: _getRiskLevelColor(selectedRoute.civicRiskLevel)
                      .withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  'Risk: ${selectedRoute.civicRiskLevel} (${selectedRoute.civicRiskScore.toStringAsFixed(1)})',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                    color: _getRiskLevelColor(selectedRoute.civicRiskLevel),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            recommendedRoute.recommendationReason ??
                'Civic risk score based on real unresolved citizen complaints along route corridor.',
            style: TextStyle(
              fontSize: 11,
              color: isDark ? const Color(0xFFCBD5E1) : const Color(0xFF334155),
            ),
          ),
          // Category breakdown chips if any hazards detected on active route
          if (selectedRoute.categoryBreakdown.isNotEmpty) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 4,
              runSpacing: 4,
              children: selectedRoute.categoryBreakdown.entries.map((entry) {
                return Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: _getCategoryColor(entry.key).withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    '${entry.value} ${entry.key}',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      color: _getCategoryColor(entry.key),
                    ),
                  ),
                );
              }).toList(),
            ),
          ],
          // Comparison between fastest route and recommended civic route
          if (_routes.length > 1) ...[
            Builder(
              builder: (context) {
                final fastestRoute = _routes.firstWhere(
                  (r) => r.isFastest,
                  orElse: () => _routes.first,
                );
                if (fastestRoute.id != recommendedRoute.id) {
                  final diffMinutes = ((recommendedRoute.durationSeconds - fastestRoute.durationSeconds) / 60).round();
                  final hazardsAvoided = fastestRoute.nearbyComplaintsCount - recommendedRoute.nearbyComplaintsCount;
                  return Container(
                    margin: const EdgeInsets.only(top: 6),
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: isDark ? const Color(0xFF1E293B) : Colors.white,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                      ),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.compare_arrows_rounded, size: 14, color: Color(0xFF0D9488)),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            'Fastest vs Civic-Smart: Avoids $hazardsAvoided hazard(s) for +$diffMinutes min extra time.',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                              color: isDark ? const Color(0xFF2DD4BF) : const Color(0xFF0F766E),
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                }
                return const SizedBox.shrink();
              },
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildNightSafetyCard(SmartRoute selectedRoute, bool isDark) {
    return Container(
      key: const Key('night_safety_insights_card'),
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E1E38) : const Color(0xFFFEF3C7),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: isDark ? const Color(0xFF6366F1) : const Color(0xFFF59E0B),
          width: 1.2,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.nightlight_round,
                size: 15,
                color: Color(0xFFD97706),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Night Safety & Streetlight Intelligence',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: isDark ? const Color(0xFFFDE68A) : const Color(0xFF92400E),
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: const Color(0xFFD97706).withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  '${selectedRoute.categoryBreakdown['Street Light'] ?? 0} streetlight report(s)',
                  style: const TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFFD97706),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Streetlight alerts are citizen reports of non-working lights, not photometric illumination measurements. Route choice remains at your discretion.',
            style: TextStyle(
              fontSize: 10,
              color: isDark ? const Color(0xFFCBD5E1) : const Color(0xFF78350F),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWaterloggingCard(SmartRoute selectedRoute, bool isDark) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: const Color(0xFF0284C7).withValues(alpha: isDark ? 0.15 : 0.08),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: const Color(0xFF0284C7).withValues(alpha: 0.25),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.water_drop_rounded,
                size: 15,
                color: Color(0xFF0284C7),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Weather & Waterlogging Intelligence',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: isDark ? const Color(0xFFBAE6FD) : const Color(0xFF0369A1),
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: const Color(0xFF0284C7).withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  '${selectedRoute.waterloggingComplaintsCount} waterlogging report(s)',
                  style: const TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF0284C7),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            selectedRoute.waterloggingIntelligence?.assessment.isNotEmpty == true
                ? selectedRoute.waterloggingIntelligence!.assessment
                : (selectedRoute.waterloggingComplaintsCount == 0
                    ? 'No unresolved waterlogging complaints reported along this route corridor.'
                    : '${selectedRoute.waterloggingComplaintsCount} waterlogging hazard(s) reported along route corridor.'),
            style: TextStyle(
              fontSize: 10,
              color: isDark ? const Color(0xFFCBD5E1) : const Color(0xFF334155),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Waterlogging estimates are derived from citizen reports and Open-Meteo weather data, not certified flood sensors. Route choice remains at your discretion.',
            style: TextStyle(
              fontSize: 9,
              fontStyle: FontStyle.italic,
              color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLiveNavigationTopHud(bool isDark) {
    final navState = _navController.state;
    final step = navState.currentStep;
    final nextStep = navState.nextStep;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Container(
          key: const Key('navigation_hud_top'),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF0F172A) : const Color(0xFF1E293B),
            borderRadius: BorderRadius.circular(20),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.25),
                blurRadius: 18,
                offset: const Offset(0, 4),
              ),
            ],
            border: Border.all(
              color: navState.isOffRoute
                  ? const Color(0xFFEF4444)
                  : const Color(0xFF0D9488).withValues(alpha: 0.5),
              width: 1.5,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Row 1: Maneuver Icon + Instruction
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: navState.isOffRoute
                          ? const Color(0xFFEF4444)
                          : const Color(0xFF0D9488),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      _getManeuverIcon(step?.maneuverType ?? '', step?.maneuverModifier),
                      color: Colors.white,
                      size: 24,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          step?.instruction ?? 'Follow route',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          navState.distanceToNextManeuverMeters >= 1000
                              ? 'In ${(navState.distanceToNextManeuverMeters / 1000).toStringAsFixed(1)} km'
                              : 'In ${navState.distanceToNextManeuverMeters.round()} m',
                          style: const TextStyle(
                            color: Color(0xFF94A3B8),
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),

              // Row 2: Next step preview if available
              if (nextStep != null) ...[
                const SizedBox(height: 8),
                Text(
                  'Then: ${nextStep.instruction}',
                  style: const TextStyle(
                    color: Color(0xFFCBD5E1),
                    fontSize: 12,
                    fontWeight: FontWeight.w400,
                  ),
                ),
              ],

              // Row 3: Rerouting or Off-Route Badges
              if (navState.status == NavigationSessionStatus.rerouting) ...[
                const SizedBox(height: 10),
                Container(
                  key: const Key('rerouting_indicator'),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: const Color(0xFF2563EB).withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFF3B82F6)),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: 12,
                        height: 12,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Color(0xFF60A5FA),
                        ),
                      ),
                      SizedBox(width: 8),
                      Text(
                        'Rerouting: Finding best path...',
                        style: TextStyle(
                          color: Color(0xFF93C5FD),
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ] else if (navState.isOffRoute) ...[
                const SizedBox(height: 10),
                Container(
                  key: const Key('off_route_indicator'),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: const Color(0xFFDC2626).withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFFEF4444)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.warning_amber_rounded, size: 14, color: Color(0xFFFCA5A5)),
                      const SizedBox(width: 6),
                      Text(
                        'Off-route (${navState.distanceToRouteMeters.round()}m)',
                        style: const TextStyle(
                          color: Color(0xFFFCA5A5),
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              // Row 4: Civic Hazard Alert Banner
              if (navState.activeCivicAlert != null) ...[
                const SizedBox(height: 8),
                Container(
                  key: const Key('civic_hazard_alert_banner'),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: const Color(0xFFD97706).withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFFF59E0B)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.warning_amber_rounded, size: 14, color: Color(0xFFFCD34D)),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          navState.activeCivicAlert!,
                          style: const TextStyle(
                            color: Color(0xFFFDE68A),
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              // Row 5: Weather Advisory Banner
              if (navState.activeWeatherAlert != null) ...[
                const SizedBox(height: 6),
                Container(
                  key: const Key('weather_advisory_alert_banner'),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0284C7).withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFF38BDF8)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.water_drop_rounded, size: 14, color: Color(0xFF7DD3FC)),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          navState.activeWeatherAlert!,
                          style: const TextStyle(
                            color: Color(0xFFBAE6FD),
                            fontSize: 11,
                            fontWeight: FontWeight.w500,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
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
    );
  }

  Widget _buildLiveNavigationBottomHud(bool isDark) {
    final navState = _navController.state;

    return Container(
      key: const Key('navigation_hud_bottom'),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.18),
            blurRadius: 20,
            offset: const Offset(0, -4),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Drag / status pill
              Container(
                margin: const EdgeInsets.only(bottom: 12),
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF475569) : const Color(0xFFCBD5E1),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),

              // Duration, Arrival Time, Distance Summary
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(
                    navState.formattedRemainingDuration,
                    style: const TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF0D9488),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    _formatEta(navState.remainingDurationSeconds),
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                    ),
                  ),
                  const SizedBox(width: 8),
                  const Text('•', style: TextStyle(color: Color(0xFF94A3B8))),
                  const SizedBox(width: 8),
                  Text(
                    navState.formattedRemainingDistance,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 4),
              // Destination & Status Row
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'To ${_destinationName ?? 'Destination'}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        color: isDark ? Colors.white70 : const Color(0xFF334155),
                      ),
                    ),
                  ),
                  InkWell(
                    key: const Key('nav_travel_mode_switch'),
                    onTap: () {
                      final newMode = _navController.travelMode == 'driving' ? 'walking' : 'driving';
                      setState(() => _travelMode = newMode);
                      _navController.changeTravelMode(newMode);
                    },
                    borderRadius: BorderRadius.circular(6),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: _navController.travelMode == 'walking'
                            ? const Color(0xFF0D9488).withValues(alpha: 0.15)
                            : const Color(0xFF3B82F6).withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: _navController.travelMode == 'walking'
                              ? const Color(0xFF0D9488).withValues(alpha: 0.3)
                              : const Color(0xFF3B82F6).withValues(alpha: 0.3),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            _navController.travelMode == 'walking'
                                ? Icons.directions_walk_rounded
                                : Icons.directions_car_rounded,
                            size: 12,
                            color: _navController.travelMode == 'walking'
                                ? const Color(0xFF0D9488)
                                : const Color(0xFF2563EB),
                          ),
                          const SizedBox(width: 3),
                          Text(
                            _navController.travelMode == 'walking' ? 'Walk' : 'Drive',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                              color: _navController.travelMode == 'walking'
                                  ? const Color(0xFF0D9488)
                                  : const Color(0xFF2563EB),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    navState.statusMessage,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: navState.isOffRoute ? const Color(0xFFEF4444) : const Color(0xFF0D9488),
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 12),
              // Progress Bar
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: navState.progressFraction,
                  minHeight: 6,
                  backgroundColor: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                  valueColor: AlwaysStoppedAnimation<Color>(
                    navState.isOffRoute ? const Color(0xFFEF4444) : const Color(0xFF0D9488),
                  ),
                ),
              ),

              const SizedBox(height: 16),
              // Action Buttons Row
              Row(
                children: [
                  // Stop Navigation Button
                  Expanded(
                    child: ElevatedButton.icon(
                      key: const Key('stop_navigation_button'),
                      onPressed: _stopNavigation,
                      icon: const Icon(Icons.close_rounded, size: 18),
                      label: const Text('Stop Navigation'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFFEF4444),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        elevation: 0,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),

                  // Recenter Button
                  Container(
                    decoration: BoxDecoration(
                      color: isDark ? const Color(0xFF334155) : const Color(0xFFF1F5F9),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: IconButton(
                      key: const Key('recenter_navigation_button'),
                      icon: const Icon(Icons.my_location_rounded),
                      tooltip: 'Recenter on Position',
                      color: const Color(0xFF0D9488),
                      onPressed: () {
                        setState(() {
                          _isOverviewMode = false;
                        });
                        _recenterCamera();
                      },
                    ),
                  ),
                  const SizedBox(width: 8),

                  // Route Overview Button (Major Change 5)
                  Container(
                    decoration: BoxDecoration(
                      color: isDark ? const Color(0xFF334155) : const Color(0xFFF1F5F9),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: IconButton(
                      key: const Key('overview_navigation_button'),
                      icon: Icon(
                        _isOverviewMode ? Icons.navigation_rounded : Icons.map_outlined,
                      ),
                      tooltip: _isOverviewMode ? 'Follow Position' : 'Route Overview',
                      color: _isOverviewMode ? const Color(0xFFF59E0B) : const Color(0xFF0D9488),
                      onPressed: () {
                        setState(() {
                          _isOverviewMode = !_isOverviewMode;
                          if (_isOverviewMode) {
                            _fitCameraToSelectedRoute();
                          } else {
                            _recenterCamera();
                          }
                        });
                      },
                    ),
                  ),
                  const SizedBox(width: 8),

                  // Voice Guidance Mute Toggle
                  Container(
                    decoration: BoxDecoration(
                      color: isDark ? const Color(0xFF334155) : const Color(0xFFF1F5F9),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: IconButton(
                      key: const Key('voice_guidance_toggle_button'),
                      icon: Icon(
                        _navController.isVoiceMuted
                            ? Icons.volume_off_rounded
                            : Icons.volume_up_rounded,
                      ),
                      tooltip: _navController.isVoiceMuted
                          ? 'Unmute Voice Guidance'
                          : 'Mute Voice Guidance',
                      color: _navController.isVoiceMuted
                          ? const Color(0xFF94A3B8)
                          : const Color(0xFF0D9488),
                      onPressed: () {
                        setState(() {
                          _navController.toggleVoiceMute();
                        });
                      },
                    ),
                  ),
                  const SizedBox(width: 8),

                  // Advisory Mute Toggle
                  Container(
                    decoration: BoxDecoration(
                      color: isDark ? const Color(0xFF334155) : const Color(0xFFF1F5F9),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: IconButton(
                      key: const Key('advisory_mute_toggle_button'),
                      icon: Icon(
                        _navController.isAdvisoryMuted
                            ? Icons.notifications_off_outlined
                            : Icons.notifications_active_outlined,
                      ),
                      tooltip: _navController.isAdvisoryMuted
                          ? 'Unmute Advisories'
                          : 'Mute Advisories',
                      color: _navController.isAdvisoryMuted
                          ? const Color(0xFF94A3B8)
                          : const Color(0xFF0D9488),
                      onPressed: () {
                        setState(() {
                          _navController.toggleAdvisoryMute();
                        });
                      },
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

  Widget _buildPillBadge(String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.bold,
          color: color,
        ),
      ),
    );
  }

  Widget _buildTabButton({
    Key? key,
    required String label,
    required IconData icon,
    required bool isSelected,
    required VoidCallback onTap,
    required bool isDark,
  }) {
    return Expanded(
      child: GestureDetector(
        key: key,
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: isSelected
                ? const Color(0xFF4F46E5)
                : (isDark ? const Color(0xFF0F172A) : const Color(0xFFF1F5F9)),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: isSelected
                  ? const Color(0xFF4F46E5)
                  : (isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 16,
                color: isSelected
                    ? Colors.white
                    : (isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B)),
              ),
              const SizedBox(height: 2),
              Text(
                label,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                  color: isSelected
                      ? Colors.white
                      : (isDark ? const Color(0xFFCBD5E1) : const Color(0xFF334155)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _fetchCityPlaces({int radiusMeters = 5000}) async {
    final lat = _userLat ?? 30.3165;
    final lon = _userLon ?? 78.0322;
    final targetCategory = _selectedCityCategory;
    final targetQuery = _cityPlacesSearchQuery;

    setState(() {
      _loadingCityPlaces = true;
      _cityPlacesError = null;
    });

    try {
      final places = await ApiService.getNearbyCityPlaces(
        lat: lat,
        lon: lon,
        category: _selectedCityCategory,
        radiusMeters: radiusMeters,
        query: _cityPlacesSearchQuery.isNotEmpty ? _cityPlacesSearchQuery : null,
      );
      if (!mounted) return;
      if (_selectedCityCategory != targetCategory || _cityPlacesSearchQuery != targetQuery) return;
      setState(() {
        _cityPlaces = places;
        _loadingCityPlaces = false;
      });
    } catch (e) {
      if (!mounted) return;
      if (_selectedCityCategory != targetCategory || _cityPlacesSearchQuery != targetQuery) return;
      setState(() {
        _loadingCityPlaces = false;
        _cityPlacesError = ApiService.sanitizeErrorMessage(
          e,
          'Unable to load nearby places. Please check your connection and retry.',
        );
      });
    }
  }

  void _addWaypoint(CityPlace place) {
    if (_waypoints.length >= 10) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Maximum of 10 stops reached.'),
          duration: Duration(seconds: 2),
        ),
      );
      return;
    }
    setState(() {
      _waypoints.add(place.toWaypoint());
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Added "${place.name}" as stop #${_waypoints.length}.'),
        duration: const Duration(seconds: 2),
      ),
    );
    if (_destinationPoint != null && _userLat != null && _userLon != null) {
      _fetchRoutes();
    }
  }

  void _removeWaypoint(int index) {
    if (index >= 0 && index < _waypoints.length) {
      final removed = _waypoints.removeAt(index);
      setState(() {});
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Removed stop "${removed.name}".'),
          duration: const Duration(seconds: 2),
        ),
      );
      if (_destinationPoint != null && _userLat != null && _userLon != null) {
        _fetchRoutes();
      }
    }
  }

  void _moveWaypointUp(int index) {
    if (index > 0) {
      final item = _waypoints.removeAt(index);
      _waypoints.insert(index - 1, item);
      setState(() {});
      if (_destinationPoint != null && _userLat != null && _userLon != null) {
        _fetchRoutes();
      }
    }
  }

  void _moveWaypointDown(int index) {
    if (index < _waypoints.length - 1) {
      final item = _waypoints.removeAt(index);
      _waypoints.insert(index + 1, item);
      setState(() {});
      if (_destinationPoint != null && _userLat != null && _userLon != null) {
        _fetchRoutes();
      }
    }
  }

  void _openCityAssistSheet() {
    if (_cityPlaces.isEmpty && !_loadingCityPlaces) {
      _fetchCityPlaces();
    }

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) {
          final isDark = Theme.of(context).brightness == Brightness.dark;

          final essentialCategories = [
            {'cat': 'fuel', 'label': 'Petrol', 'icon': Icons.local_gas_station_rounded},
            {'cat': 'ev_charging', 'label': 'EV Station', 'icon': Icons.ev_station_rounded},
            {'cat': 'pharmacy', 'label': 'Pharmacy', 'icon': Icons.local_pharmacy_rounded},
            {'cat': 'atm', 'label': 'ATM', 'icon': Icons.atm_rounded},
            {'cat': 'toilet', 'label': 'Restroom', 'icon': Icons.wc_rounded},
            {'cat': 'parking', 'label': 'Parking', 'icon': Icons.local_parking_rounded},
          ];

          final hungryCategories = [
            {'cat': 'restaurant', 'label': 'Restaurants', 'icon': Icons.restaurant_rounded},
            {'cat': 'cafe', 'label': 'Cafes', 'icon': Icons.local_cafe_rounded},
          ];

          final exploreCategories = [
            {'cat': 'park', 'label': 'Parks & Gardens', 'icon': Icons.park_rounded},
            {'cat': 'attraction', 'label': 'Attractions', 'icon': Icons.attractions_rounded},
          ];

          List<Map<String, dynamic>> currentCategories;
          if (_cityAssistTab == 'hungry') {
            currentCategories = hungryCategories;
          } else if (_cityAssistTab == 'explore') {
            currentCategories = exploreCategories;
          } else {
            currentCategories = essentialCategories;
          }

          return Container(
            key: const Key('city_assist_sheet'),
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(context).size.height * 0.85,
            ),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1E293B) : Colors.white,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.25),
                  blurRadius: 24,
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Drag handle
                Container(
                  margin: const EdgeInsets.only(top: 10, bottom: 6),
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF475569) : const Color(0xFFCBD5E1),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),

                // Sheet Header
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: const Color(0xFF4F46E5).withValues(alpha: 0.15),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.explore_rounded,
                          color: Color(0xFF4F46E5),
                          size: 22,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'City Assist & Essential Places',
                              style: TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.bold,
                                color: isDark ? Colors.white : const Color(0xFF0F172A),
                              ),
                            ),
                            Text(
                              'Provider-backed discovery & multi-stop journey planning',
                              style: TextStyle(
                                fontSize: 11,
                                color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        key: const Key('city_assist_close_button'),
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () => Navigator.of(sheetContext).pop(),
                      ),
                    ],
                  ),
                ),

                // Main Mode Tabs: Essential Stops | Hungry Mode | Walk & Explore
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                  child: Row(
                    children: [
                      _buildTabButton(
                        key: const Key('tab_essential_stops'),
                        label: 'Essential',
                        icon: Icons.local_gas_station_rounded,
                        isSelected: _cityAssistTab == 'essential',
                        onTap: () {
                          setSheetState(() {
                            _cityAssistTab = 'essential';
                            _selectedCityCategory = 'fuel';
                            _cityPlacesSearchQuery = '';
                            _citySearchController.clear();
                          });
                          _fetchCityPlaces().then((_) {
                            if (mounted) setSheetState(() {});
                          });
                        },
                        isDark: isDark,
                      ),
                      const SizedBox(width: 6),
                      _buildTabButton(
                        key: const Key('tab_hungry_mode'),
                        label: 'Hungry Mode',
                        icon: Icons.restaurant_rounded,
                        isSelected: _cityAssistTab == 'hungry',
                        onTap: () {
                          setSheetState(() {
                            _cityAssistTab = 'hungry';
                            _selectedCityCategory = 'restaurant';
                            _cityPlacesSearchQuery = '';
                            _citySearchController.clear();
                          });
                          _fetchCityPlaces().then((_) {
                            if (mounted) setSheetState(() {});
                          });
                        },
                        isDark: isDark,
                      ),
                      const SizedBox(width: 6),
                      _buildTabButton(
                        key: const Key('tab_walk_explore'),
                        label: 'Walk & Explore',
                        icon: Icons.park_rounded,
                        isSelected: _cityAssistTab == 'explore',
                        onTap: () {
                          setSheetState(() {
                            _cityAssistTab = 'explore';
                            _selectedCityCategory = 'park';
                            _cityPlacesSearchQuery = '';
                            _citySearchController.clear();
                          });
                          _fetchCityPlaces().then((_) {
                            if (mounted) setSheetState(() {});
                          });
                        },
                        isDark: isDark,
                      ),
                    ],
                  ),
                ),

                // Category Sub-Chips
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                  child: Row(
                    children: currentCategories.map((item) {
                      final cat = item['cat'] as String;
                      final label = item['label'] as String;
                      final icon = item['icon'] as IconData;
                      final isSelected = _selectedCityCategory == cat;
                      return Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          key: Key('chip_cat_$cat'),
                          label: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                icon,
                                size: 14,
                                color: isSelected
                                    ? Colors.white
                                    : (isDark ? const Color(0xFF94A3B8) : const Color(0xFF475569)),
                              ),
                              const SizedBox(width: 4),
                              Text(label),
                            ],
                          ),
                          selected: isSelected,
                          selectedColor: const Color(0xFF4F46E5),
                          backgroundColor: isDark ? const Color(0xFF0F172A) : const Color(0xFFF1F5F9),
                          labelStyle: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: isSelected
                                ? Colors.white
                                : (isDark ? const Color(0xFFCBD5E1) : const Color(0xFF334155)),
                          ),
                          onSelected: (selected) {
                            if (selected) {
                              setSheetState(() {
                                _selectedCityCategory = cat;
                              });
                              _fetchCityPlaces().then((_) {
                                if (mounted) setSheetState(() {});
                              });
                            }
                          },
                        ),
                      );
                    }).toList(),
                  ),
                ),

                // Search Bar for Hungry Mode / Explore
                if (_cityAssistTab == 'hungry' || _cityAssistTab == 'explore')
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                    child: Row(
                      children: [
                        Expanded(
                          child: TextField(
                            key: const Key('city_places_search_input'),
                            controller: _citySearchController,
                            decoration: InputDecoration(
                              hintText: _cityAssistTab == 'hungry'
                                  ? 'Search food, dishes or cafes...'
                                  : 'Search parks or sights...',
                              prefixIcon: const Icon(Icons.search_rounded, size: 18),
                              isDense: true,
                              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                              filled: true,
                              fillColor: isDark ? const Color(0xFF0F172A) : const Color(0xFFF1F5F9),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(10),
                                borderSide: BorderSide.none,
                              ),
                            ),
                            onSubmitted: (val) {
                              setSheetState(() {
                                _cityPlacesSearchQuery = val.trim();
                              });
                              _fetchCityPlaces().then((_) {
                                if (mounted) setSheetState(() {});
                              });
                            },
                          ),
                        ),
                        const SizedBox(width: 8),
                        ElevatedButton(
                          key: const Key('city_places_search_button'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF4F46E5),
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                          onPressed: () {
                            setSheetState(() {
                              _cityPlacesSearchQuery = _citySearchController.text.trim();
                            });
                            _fetchCityPlaces().then((_) {
                              if (mounted) setSheetState(() {});
                            });
                          },
                          child: const Text('Search', style: TextStyle(fontSize: 12)),
                        ),
                      ],
                    ),
                  ),

                const Divider(height: 1),

                // Results List
                Expanded(
                  child: _loadingCityPlaces
                      ? const Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF4F46E5)),
                              SizedBox(height: 12),
                              Text('Discovering verified places near you...', style: TextStyle(fontSize: 12)),
                            ],
                          ),
                        )
                      : _cityPlacesError != null
                          ? Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.error_outline_rounded, color: Colors.red, size: 36),
                                  const SizedBox(height: 8),
                                  Text(_cityPlacesError!, style: const TextStyle(fontSize: 12)),
                                  const SizedBox(height: 12),
                                  ElevatedButton(
                                    key: const Key('city_places_retry_button'),
                                    onPressed: () {
                                      _fetchCityPlaces().then((_) {
                                        if (mounted) setSheetState(() {});
                                      });
                                    },
                                    child: const Text('Retry'),
                                  ),
                                ],
                              ),
                            )
                          : _cityPlaces.isEmpty
                              ? Center(
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Icons.place_outlined,
                                        size: 40,
                                        color: isDark ? const Color(0xFF64748B) : const Color(0xFF94A3B8),
                                      ),
                                      const SizedBox(height: 8),
                                      Text(
                                        'No places found for this category nearby.',
                                        style: TextStyle(
                                          fontSize: 13,
                                          color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                                        ),
                                      ),
                                      const SizedBox(height: 12),
                                      OutlinedButton.icon(
                                        key: const Key('city_places_expand_radius_button'),
                                        onPressed: () {
                                          _fetchCityPlaces(radiusMeters: 10000).then((_) {
                                            if (mounted) setSheetState(() {});
                                          });
                                        },
                                        icon: const Icon(Icons.radar_rounded, size: 16),
                                        label: const Text('Expand Search Radius (10 km)'),
                                      ),
                                    ],
                                  ),
                                )
                              : ListView.builder(
                                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                                  itemCount: _cityPlaces.length,
                                  itemBuilder: (context, idx) {
                                    final place = _cityPlaces[idx];
                                    return Container(
                                      key: Key('city_place_card_${place.id}'),
                                      margin: const EdgeInsets.only(bottom: 10),
                                      padding: const EdgeInsets.all(12),
                                      decoration: BoxDecoration(
                                        color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
                                        borderRadius: BorderRadius.circular(12),
                                        border: Border.all(
                                          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                                        ),
                                      ),
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Expanded(
                                                child: Column(
                                                  crossAxisAlignment: CrossAxisAlignment.start,
                                                  children: [
                                                    Text(
                                                      place.name,
                                                      style: TextStyle(
                                                        fontSize: 14,
                                                        fontWeight: FontWeight.bold,
                                                        color: isDark ? Colors.white : const Color(0xFF0F172A),
                                                      ),
                                                    ),
                                                    const SizedBox(height: 2),
                                                    Text(
                                                      place.address,
                                                      style: TextStyle(
                                                        fontSize: 11,
                                                        color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                              Container(
                                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                                decoration: BoxDecoration(
                                                  color: const Color(0xFF4F46E5).withValues(alpha: 0.12),
                                                  borderRadius: BorderRadius.circular(6),
                                                ),
                                                child: Text(
                                                  place.formattedDistance,
                                                  style: const TextStyle(
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.bold,
                                                    color: Color(0xFF4F46E5),
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                          if (place.phone != null || place.openingHours != null) ...[
                                            const SizedBox(height: 6),
                                            Wrap(
                                              spacing: 8,
                                              runSpacing: 4,
                                              children: [
                                                if (place.phone != null)
                                                  Row(
                                                    key: Key('city_place_phone_${place.id}'),
                                                    mainAxisSize: MainAxisSize.min,
                                                    children: [
                                                      const Icon(Icons.phone_rounded, size: 12, color: Color(0xFF10B981)),
                                                      const SizedBox(width: 4),
                                                      Text(
                                                        place.phone!,
                                                        style: const TextStyle(fontSize: 11, color: Color(0xFF10B981)),
                                                      ),
                                                    ],
                                                  ),
                                                if (place.openingHours != null)
                                                  Row(
                                                    key: Key('city_place_hours_${place.id}'),
                                                    mainAxisSize: MainAxisSize.min,
                                                    children: [
                                                      const Icon(Icons.schedule_rounded, size: 12, color: Color(0xFFF59E0B)),
                                                      const SizedBox(width: 4),
                                                      Text(
                                                        place.openingHours!,
                                                        style: const TextStyle(fontSize: 11, color: Color(0xFFF59E0B)),
                                                      ),
                                                    ],
                                                  ),
                                              ],
                                            ),
                                          ],
                                          const SizedBox(height: 8),
                                          Row(
                                            mainAxisAlignment: MainAxisAlignment.end,
                                            children: [
                                              Text(
                                                'Source: ${place.source}',
                                                style: TextStyle(
                                                  fontSize: 9,
                                                  color: isDark ? const Color(0xFF64748B) : const Color(0xFF94A3B8),
                                                ),
                                              ),
                                              const Spacer(),
                                              OutlinedButton.icon(
                                                key: Key('set_destination_button_${place.id}'),
                                                style: OutlinedButton.styleFrom(
                                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                                  visualDensity: VisualDensity.compact,
                                                ),
                                                icon: const Icon(Icons.navigation_rounded, size: 14),
                                                label: const Text('Go Here', style: TextStyle(fontSize: 11)),
                                                onPressed: () {
                                                  Navigator.of(sheetContext).pop();
                                                  setState(() {
                                                    _destinationPoint = LatLng(place.latitude, place.longitude);
                                                    _destinationName = place.name;
                                                    _destinationAddress = place.address;
                                                    _destinationPhone = place.phone;
                                                    _isRouteSaved = false;
                                                    _isOverviewMode = false;
                                                    _hasTriggeredArrivalDialog = false;
                                                    _searchController.text = place.name;
                                                  });
                                                  _mapController.move(_destinationPoint!, 15);
                                                  _fetchRoutes();
                                                },
                                              ),
                                              const SizedBox(width: 6),
                                              ElevatedButton.icon(
                                                key: Key('add_waypoint_button_${place.id}'),
                                                style: ElevatedButton.styleFrom(
                                                  backgroundColor: const Color(0xFFF59E0B),
                                                  foregroundColor: Colors.white,
                                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                                  visualDensity: VisualDensity.compact,
                                                ),
                                                icon: const Icon(Icons.add_location_alt_rounded, size: 14),
                                                label: const Text('Add Stop', style: TextStyle(fontSize: 11)),
                                                onPressed: () {
                                                  Navigator.of(sheetContext).pop();
                                                  _addWaypoint(place);
                                                },
                                              ),
                                            ],
                                          ),
                                        ],
                                      ),
                                    );
                                  },
                                ),
                ),

                // Disclaimer Banner
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF1F5F9),
                  child: Text(
                    'Places and operating hours are provided by public mapping services. CivicFix does not guarantee live availability.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 10,
                      color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  IconData _getManeuverIcon(String type, String? modifier) {
    final t = type.toLowerCase();
    final m = (modifier ?? '').toLowerCase();

    if (t == 'arrive') return Icons.flag_rounded;
    if (t == 'depart') return Icons.trip_origin_rounded;
    if (t == 'roundabout') return Icons.replay_rounded;
    if (t == 'merge') return Icons.merge_type_rounded;

    if (m.contains('left')) return Icons.turn_left_rounded;
    if (m.contains('right')) return Icons.turn_right_rounded;
    if (m.contains('straight')) return Icons.straight_rounded;
    if (m.contains('u-turn')) return Icons.u_turn_left_rounded;

    return Icons.arrow_forward_rounded;
  }

  // =========================================================================
  // Phase 3: Safety & Emergency Intelligence Handlers
  // =========================================================================

  Future<void> _fetchEmergencyPlaces(String placeType) async {
    final lat = _userLat ?? 30.3165;
    final lon = _userLon ?? 78.0322;

    setState(() {
      _emergencyPlaceType = placeType;
      _loadingEmergencyPlaces = true;
      _emergencyPlacesError = null;
    });

    try {
      final results = await ApiService.getNearbyEmergencyPlaces(
        lat: lat,
        lon: lon,
        placeType: placeType,
        radiusMeters: 8000,
      );
      if (!mounted) return;
      setState(() {
        _emergencyPlaces = results;
        _loadingEmergencyPlaces = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingEmergencyPlaces = false;
        _emergencyPlacesError = ApiService.sanitizeErrorMessage(
          e,
          'Unable to search nearby emergency facilities.',
        );
      });
    }
  }

  void _openEmergencySafetyHub() {
    if (_emergencyPlaces.isEmpty || _emergencyPlaceType != 'hospital') {
      _fetchEmergencyPlaces('hospital');
    }

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) {
          final isDark = Theme.of(context).brightness == Brightness.dark;
          return Container(
            key: const Key('emergency_safety_hub_sheet'),
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(context).size.height * 0.85,
            ),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1E293B) : Colors.white,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.25),
                  blurRadius: 24,
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Drag handle
                Container(
                  margin: const EdgeInsets.only(top: 10, bottom: 6),
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF475569) : const Color(0xFFCBD5E1),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),

                // Hub Header
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: const Color(0xFFDC2626).withValues(alpha: 0.15),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.emergency_rounded,
                          color: Color(0xFFDC2626),
                          size: 22,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Emergency & Safety Hub',
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                                color: isDark ? Colors.white : const Color(0xFF0F172A),
                              ),
                            ),
                            Text(
                              'Verified facilities & national emergency dispatch',
                              style: TextStyle(
                                fontSize: 12,
                                color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        key: const Key('emergency_hub_close_button'),
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () => Navigator.of(sheetContext).pop(),
                      ),
                    ],
                  ),
                ),

                const Divider(height: 1),

                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                    children: [
                      // 1. National 112 Helpline Button (Requires explicit tap & confirmation)
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [Color(0xFFDC2626), Color(0xFFB91C1C)],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                          borderRadius: BorderRadius.circular(16),
                          boxShadow: [
                            BoxShadow(
                              color: const Color(0xFFDC2626).withValues(alpha: 0.35),
                              blurRadius: 12,
                              offset: const Offset(0, 4),
                            ),
                          ],
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.all(8),
                                  decoration: BoxDecoration(
                                    color: Colors.white.withValues(alpha: 0.2),
                                    shape: BoxShape.circle,
                                  ),
                                  child: const Icon(
                                    Icons.phone_in_talk_rounded,
                                    color: Colors.white,
                                    size: 22,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                const Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Call 112 — National Emergency',
                                        style: TextStyle(
                                          color: Colors.white,
                                          fontSize: 16,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                      Text(
                                        'All India 24x7: Police, Fire, Ambulance',
                                        style: TextStyle(
                                          color: Color(0xFFFEE2E2),
                                          fontSize: 12,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            SizedBox(
                              width: double.infinity,
                              child: ElevatedButton.icon(
                                key: const Key('call_112_button'),
                                onPressed: () => _confirmAndDial112(context),
                                icon: const Icon(Icons.call_rounded, size: 18),
                                label: const Text('Open 112 in Phone Dialer'),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: Colors.white,
                                  foregroundColor: const Color(0xFFDC2626),
                                  elevation: 0,
                                  padding: const EdgeInsets.symmetric(vertical: 12),
                                  textStyle: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 14,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),

                      const SizedBox(height: 16),

                      // 2. Facility Type Selector Tabs (Hospitals vs Police Stations)
                      Row(
                        children: [
                          Expanded(
                            child: InkWell(
                              key: const Key('emergency_tab_hospital'),
                              borderRadius: BorderRadius.circular(12),
                              onTap: () {
                                setSheetState(() => _emergencyPlaceType = 'hospital');
                                _fetchEmergencyPlaces('hospital').then((_) {
                                  if (mounted) setSheetState(() {});
                                });
                              },
                              child: Container(
                                padding: const EdgeInsets.symmetric(vertical: 10),
                                decoration: BoxDecoration(
                                  color: _emergencyPlaceType == 'hospital'
                                      ? const Color(0xFF0D9488)
                                      : (isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                alignment: Alignment.center,
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Icon(
                                      Icons.local_hospital_rounded,
                                      size: 18,
                                      color: _emergencyPlaceType == 'hospital'
                                          ? Colors.white
                                          : (isDark ? const Color(0xFF94A3B8) : const Color(0xFF475569)),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      'Hospitals',
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.bold,
                                        color: _emergencyPlaceType == 'hospital'
                                            ? Colors.white
                                            : (isDark ? const Color(0xFF94A3B8) : const Color(0xFF475569)),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: InkWell(
                              key: const Key('emergency_tab_police'),
                              borderRadius: BorderRadius.circular(12),
                              onTap: () {
                                setSheetState(() => _emergencyPlaceType = 'police');
                                _fetchEmergencyPlaces('police').then((_) {
                                  if (mounted) setSheetState(() {});
                                });
                              },
                              child: Container(
                                padding: const EdgeInsets.symmetric(vertical: 10),
                                decoration: BoxDecoration(
                                  color: _emergencyPlaceType == 'police'
                                      ? const Color(0xFF2563EB)
                                      : (isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                alignment: Alignment.center,
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Icon(
                                      Icons.local_police_rounded,
                                      size: 18,
                                      color: _emergencyPlaceType == 'police'
                                          ? Colors.white
                                          : (isDark ? const Color(0xFF94A3B8) : const Color(0xFF475569)),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      'Police Stations',
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.bold,
                                        color: _emergencyPlaceType == 'police'
                                            ? Colors.white
                                            : (isDark ? const Color(0xFF94A3B8) : const Color(0xFF475569)),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),

                      const SizedBox(height: 12),

                      // 3. Facility List View / Loading / Error
                      if (_loadingEmergencyPlaces)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 36),
                          child: Center(
                            child: Column(
                              children: [
                                SizedBox(
                                  width: 28,
                                  height: 28,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2.5,
                                    color: Color(0xFF0D9488),
                                  ),
                                ),
                                SizedBox(height: 12),
                                Text(
                                  'Locating verified facilities within 8 km...',
                                  style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                                ),
                              ],
                            ),
                          ),
                        )
                      else if (_emergencyPlacesError != null)
                        Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFEF2F2),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: const Color(0xFFFECACA)),
                          ),
                          child: Column(
                            children: [
                              Text(
                                _emergencyPlacesError!,
                                style: const TextStyle(fontSize: 12, color: Color(0xFF991B1B)),
                                textAlign: TextAlign.center,
                              ),
                              const SizedBox(height: 8),
                              ElevatedButton(
                                onPressed: () {
                                  _fetchEmergencyPlaces(_emergencyPlaceType).then((_) {
                                    if (mounted) setSheetState(() {});
                                  });
                                },
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFFDC2626),
                                  foregroundColor: Colors.white,
                                ),
                                child: const Text('Retry Search'),
                              ),
                            ],
                          ),
                        )
                      else if (_emergencyPlaces.isEmpty)
                        Container(
                          padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 16),
                          alignment: Alignment.center,
                          child: Column(
                            children: [
                              Icon(
                                _emergencyPlaceType == 'hospital'
                                    ? Icons.local_hospital_outlined
                                    : Icons.local_police_outlined,
                                size: 40,
                                color: const Color(0xFF94A3B8),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                'No ${_emergencyPlaceType == 'hospital' ? 'hospitals' : 'police stations'} found within 8 km.',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: isDark ? Colors.white : const Color(0xFF1E293B),
                                ),
                              ),
                              const SizedBox(height: 4),
                              const Text(
                                'Please call 112 for direct emergency services dispatch.',
                                style: TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                                textAlign: TextAlign.center,
                              ),
                            ],
                          ),
                        )
                      else
                        ..._emergencyPlaces.map((place) => _buildEmergencyPlaceCard(
                              place: place,
                              isDark: isDark,
                              onNavigate: () {
                                Navigator.of(sheetContext).pop();
                                _navigateToEmergencyPlace(place);
                              },
                              onCall: () => _confirmAndDialFacility(context, place),
                            )),

                      const SizedBox(height: 12),

                      // 4. Truthful Medical Disclaimer
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                          ),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Icon(Icons.info_outline_rounded, size: 14, color: Color(0xFF64748B)),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Facility operational status, ICU/emergency bed availability, doctors, and ambulance dispatch are not tracked in real-time. Contact the facility directly in emergencies.',
                                style: TextStyle(
                                  fontSize: 10,
                                  color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                                ),
                              ),
                            ),
                          ],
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
    );
  }

  Future<void> _confirmAndDial112(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dlgContext) => AlertDialog(
        actionsOverflowButtonSpacing: 8,
        actionsOverflowDirection: VerticalDirection.down,
        title: const Row(
          children: [
            Icon(Icons.warning_amber_rounded, color: Color(0xFFDC2626)),
            SizedBox(width: 8),
            Expanded(child: Text('Call Emergency 112?')),
          ],
        ),
        content: const Text(
          'This will open India’s 112 National Emergency Helpline in your device dialer. '
          'CivicFix never places calls automatically without your explicit confirmation.',
          style: TextStyle(fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dlgContext).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            key: const Key('confirm_dial_112_button'),
            onPressed: () => Navigator.of(dlgContext).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
              foregroundColor: Colors.white,
            ),
            child: const Text('Open Dialer'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      await EmergencyPlatformService.dialPhoneNumber('112');
    }
  }

  Future<void> _confirmAndDialFacility(
      BuildContext context, EmergencyPlace place) async {
    if (place.phone == null || place.phone!.trim().isEmpty) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dlgContext) => AlertDialog(
        actionsOverflowButtonSpacing: 8,
        actionsOverflowDirection: VerticalDirection.down,
        title: Text('Call ${place.name}?'),
        content: Text(
          'Do you want to dial ${place.phone!} in your device dialer?\n\n'
          'Phone numbers are supplied by official mapping records and verified sources.',
          style: const TextStyle(fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dlgContext).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            key: const Key('confirm_dial_facility_button'),
            onPressed: () => Navigator.of(dlgContext).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF0D9488),
              foregroundColor: Colors.white,
            ),
            child: const Text('Open Dialer'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      await EmergencyPlatformService.dialPhoneNumber(place.phone!);
    }
  }

  void _navigateToEmergencyPlace(EmergencyPlace place) {
    setState(() {
      _destinationPoint = LatLng(place.latitude, place.longitude);
      _destinationName = place.name;
      _destinationAddress = place.address;
      _destinationPhone = place.phone;
      _isRouteSaved = false;
      _isOverviewMode = false;
      _hasTriggeredArrivalDialog = false;
      _searchController.text = place.name;
      _showSearchResults = false;
      _selectedComplaint = null;
    });

    _mapController.move(_destinationPoint!, 15);
    _fetchRoutes();

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Calculating Civic-Smart Route to ${place.name}...'),
        backgroundColor: const Color(0xFF0D9488),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Widget _buildEmergencyPlaceCard({
    required EmergencyPlace place,
    required bool isDark,
    required VoidCallback onNavigate,
    required VoidCallback onCall,
  }) {
    final isHospital = place.placeType.toLowerCase().contains('hospital');
    final accentColor =
        isHospital ? const Color(0xFF0D9488) : const Color(0xFF2563EB);

    return Container(
      key: Key('emergency_place_card_${place.name}'),
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: accentColor.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  isHospital
                      ? Icons.local_hospital_rounded
                      : Icons.local_police_rounded,
                  color: accentColor,
                  size: 20,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      place.name,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                        color: isDark ? Colors.white : const Color(0xFF0F172A),
                      ),
                    ),
                    if (place.address.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        place.address,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          color: isDark
                              ? const Color(0xFF94A3B8)
                              : const Color(0xFF64748B),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (place.distanceMeters != null)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: accentColor.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    place.formattedDistance,
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                      color: accentColor,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              if (place.phone != null && place.phone!.trim().isNotEmpty) ...[
                OutlinedButton.icon(
                  key: Key('call_place_${place.name}'),
                  onPressed: onCall,
                  icon: const Icon(Icons.phone_rounded, size: 14),
                  label: Text(
                    place.phone!,
                    style: const TextStyle(fontSize: 11),
                  ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF059669),
                    side: const BorderSide(color: Color(0xFF10B981)),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8)),
                  ),
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: ElevatedButton.icon(
                  key: Key('navigate_place_${place.name}'),
                  onPressed: onNavigate,
                  icon: const Icon(Icons.directions_rounded, size: 16),
                  label: const Text('Navigate Route'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: accentColor,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8)),
                    elevation: 0,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _openShareTripDialog() async {
    final routeDesc = _routes.isNotEmpty
        ? '${_routes[_selectedRouteIndex].name} (${_routes[_selectedRouteIndex].formattedDistance}, ${_routes[_selectedRouteIndex].formattedDuration})'
        : 'Direct route navigation';
    final dest = _destinationName ??
        (_destinationPoint != null
            ? '${_destinationPoint!.latitude.toStringAsFixed(4)}, ${_destinationPoint!.longitude.toStringAsFixed(4)}'
            : 'Selected Destination');

    final originLat = _userLat ?? 30.3165;
    final originLon = _userLon ?? 78.0322;
    final mapLink =
        'https://www.openstreetmap.org/?mlat=$originLat&mlon=$originLon#map=16/$originLat/$originLon';
    final timestamp = DateTime.now().toLocal().toString().split('.').first;

    final shareText = '''
CivicFix Trip Progress:
• Destination: $dest
• Route: $routeDesc
• Shared at: $timestamp
• Live Map Location: $mapLink

Shared securely via CivicFix AI. Passwords and credentials are never shared.'''
        .trim();

    final isDark = Theme.of(context).brightness == Brightness.dark;

    await showDialog(
      context: context,
      builder: (dlgContext) => AlertDialog(
        key: const Key('share_trip_dialog'),
        actionsOverflowButtonSpacing: 8,
        actionsOverflowDirection: VerticalDirection.down,
        title: const Row(
          children: [
            Icon(Icons.share_location_rounded, color: Color(0xFF0D9488)),
            SizedBox(width: 8),
            Expanded(child: Text('Share Trip Progress')),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Consent-Based Trip Sharing',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
              ),
              const SizedBox(height: 6),
              Text(
                'You are sharing your current trip summary and map link with trusted contacts. '
                'CivicFix does NOT track you continuously in the background.',
                style: TextStyle(
                  fontSize: 12,
                  color:
                      isDark ? const Color(0xFF94A3B8) : const Color(0xFF475569),
                ),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color:
                      isDark ? const Color(0xFF0F172A) : const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: isDark
                        ? const Color(0xFF334155)
                        : const Color(0xFFE2E8F0),
                  ),
                ),
                child: Text(
                  shareText,
                  style: const TextStyle(fontSize: 11, fontFamily: 'monospace'),
                ),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: const Color(0xFFECFDF5),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFFA7F3D0)),
                ),
                child: const Row(
                  children: [
                    Icon(Icons.lock_outline_rounded,
                        size: 14, color: Color(0xFF059669)),
                    SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'Your authentication tokens and passwords are never transmitted.',
                        style:
                            TextStyle(fontSize: 10, color: Color(0xFF065F46)),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dlgContext).pop(),
            child: const Text('Cancel'),
          ),
          OutlinedButton(
            key: const Key('copy_trip_details_button'),
            onPressed: () async {
              Navigator.of(dlgContext).pop();
              await Clipboard.setData(ClipboardData(text: shareText));
              if (!mounted) return;
              setState(() => _isTripSharingActive = true);
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text(
                      'Trip details copied to clipboard. Sharing status active.'),
                  duration: Duration(seconds: 2),
                ),
              );
            },
            child: const Text('Copy Details'),
          ),
          ElevatedButton(
            key: const Key('confirm_share_trip_button'),
            onPressed: () async {
              Navigator.of(dlgContext).pop();
              setState(() => _isTripSharingActive = true);
              await EmergencyPlatformService.shareTripProgress(
                text: shareText,
                subject: 'CivicFix Trip: Heading to $dest',
              );
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text(
                        'Trip progress shared via device apps. Status banner active.'),
                    duration: Duration(seconds: 2),
                  ),
                );
              }
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF0D9488),
              foregroundColor: Colors.white,
            ),
            child: const Text('Share via Apps'),
          ),
        ],
      ),
    );
  }
}

class PositionBar extends StatelessWidget {
  final double? top;
  final double? bottom;
  final double? left;
  final double? right;
  final Widget child;

  const PositionBar({
    super.key,
    this.top,
    this.bottom,
    this.left,
    this.right,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return Positioned(
      top: top,
      bottom: bottom,
      left: left,
      right: right,
      child: child,
    );
  }
}
