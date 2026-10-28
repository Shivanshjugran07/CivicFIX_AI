import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import '../../api_service.dart';
import 'voice_guidance_service.dart';

/// Navigation session status states.
enum NavigationSessionStatus {
  idle,
  navigating,
  rerouting,
  arrived,
  stopped,
}

/// Geospatial utility functions for point-to-polyline distance, projection, and progress.
class NavigationGeoUtils {
  static const double earthRadiusMeters = 6371000.0;

  static double degreesToRadians(double degrees) => degrees * (math.pi / 180.0);

  /// Computes Great-Circle (Haversine) distance between two GPS coordinates in meters.
  static double haversineDistanceMeters(
    double lat1,
    double lon1,
    double lat2,
    double lon2,
  ) {
    final dLat = degreesToRadians(lat2 - lat1);
    final dLon = degreesToRadians(lon2 - lon1);
    final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(degreesToRadians(lat1)) *
            math.cos(degreesToRadians(lat2)) *
            math.sin(dLon / 2) *
            math.sin(dLon / 2);
    final c = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
    return earthRadiusMeters * c;
  }

  /// Computes shortest distance from point P to line segment AB in meters using local tangent projection.
  static double pointToSegmentDistanceMeters(
    double pLat,
    double pLon,
    double aLat,
    double aLon,
    double bLat,
    double bLon,
  ) {
    final midLatRad = degreesToRadians((aLat + bLat) / 2.0);
    final cosMidLat = math.cos(midLatRad);
    const metersPerDegLat = 111132.95;
    final metersPerDegLon = 111132.95 * cosMidLat;

    final dxB = (bLon - aLon) * metersPerDegLon;
    final dyB = (bLat - aLat) * metersPerDegLat;
    final dxP = (pLon - aLon) * metersPerDegLon;
    final dyP = (pLat - aLat) * metersPerDegLat;

    final segLenSq = dxB * dxB + dyB * dyB;
    if (segLenSq == 0.0) {
      return math.sqrt(dxP * dxP + dyP * dyP);
    }

    final t = (dxP * dxB + dyP * dyB) / segLenSq;
    final tClamped = t.clamp(0.0, 1.0);

    final projX = dxB * tClamped;
    final projY = dyB * tClamped;

    final distX = dxP - projX;
    final distY = dyP - projY;

    return math.sqrt(distX * distX + distY * distY);
  }

  /// Computes shortest distance in meters from point P to a list of LatLng coordinates.
  static double pointToPolylineDistanceMeters(
    double pLat,
    double pLon,
    List<LatLng> coordinates,
  ) {
    if (coordinates.isEmpty) return double.infinity;
    if (coordinates.length == 1) {
      return haversineDistanceMeters(
        pLat,
        pLon,
        coordinates[0].latitude,
        coordinates[0].longitude,
      );
    }

    double minDistance = double.infinity;
    for (int i = 0; i < coordinates.length - 1; i++) {
      final a = coordinates[i];
      final b = coordinates[i + 1];
      final dist = pointToSegmentDistanceMeters(
        pLat,
        pLon,
        a.latitude,
        a.longitude,
        b.latitude,
        b.longitude,
      );
      if (dist < minDistance) {
        minDistance = dist;
        if (minDistance == 0.0) break;
      }
    }
    return minDistance;
  }

  /// Calculates route progress and remaining distance/duration along the polyline.
  static RouteProgressResult calculateRouteProgress({
    required double userLat,
    required double userLon,
    required List<LatLng> coordinates,
    required double totalDistanceMeters,
    required double totalDurationSeconds,
  }) {
    if (coordinates.isEmpty) {
      return const RouteProgressResult(
        distanceToRouteMeters: double.infinity,
        closestSegmentIndex: 0,
        remainingDistanceMeters: 0,
        remainingDurationSeconds: 0,
        fractionComplete: 0.0,
      );
    }

    if (coordinates.length == 1) {
      final dist = haversineDistanceMeters(
        userLat,
        userLon,
        coordinates[0].latitude,
        coordinates[0].longitude,
      );
      return RouteProgressResult(
        distanceToRouteMeters: dist,
        closestSegmentIndex: 0,
        remainingDistanceMeters: dist,
        remainingDurationSeconds: totalDurationSeconds,
        fractionComplete: 0.0,
      );
    }

    int bestSegmentIdx = 0;
    double minPerpDistance = double.infinity;
    double bestT = 0.0;

    for (int i = 0; i < coordinates.length - 1; i++) {
      final a = coordinates[i];
      final b = coordinates[i + 1];

      final midLatRad = degreesToRadians((a.latitude + b.latitude) / 2.0);
      final cosMidLat = math.cos(midLatRad);
      const metersPerDegLat = 111132.95;
      final metersPerDegLon = 111132.95 * cosMidLat;

      final dxB = (b.longitude - a.longitude) * metersPerDegLon;
      final dyB = (b.latitude - a.latitude) * metersPerDegLat;
      final dxP = (userLon - a.longitude) * metersPerDegLon;
      final dyP = (userLat - a.latitude) * metersPerDegLat;

      final segLenSq = dxB * dxB + dyB * dyB;
      double dist;
      double t = 0.0;
      if (segLenSq == 0.0) {
        dist = math.sqrt(dxP * dxP + dyP * dyP);
      } else {
        t = ((dxP * dxB + dyP * dyB) / segLenSq).clamp(0.0, 1.0);
        final projX = dxB * t;
        final projY = dyB * t;
        final distX = dxP - projX;
        final distY = dyP - projY;
        dist = math.sqrt(distX * distX + distY * distY);
      }

      if (dist < minPerpDistance) {
        minPerpDistance = dist;
        bestSegmentIdx = i;
        bestT = t;
      }
    }

    // Remaining distance along polyline from projection point
    final a = coordinates[bestSegmentIdx];
    final b = coordinates[bestSegmentIdx + 1];
    final projLat = a.latitude + bestT * (b.latitude - a.latitude);
    final projLon = a.longitude + bestT * (b.longitude - a.longitude);

    double remainingMeters = haversineDistanceMeters(
      projLat,
      projLon,
      b.latitude,
      b.longitude,
    );

    for (int i = bestSegmentIdx + 1; i < coordinates.length - 1; i++) {
      remainingMeters += haversineDistanceMeters(
        coordinates[i].latitude,
        coordinates[i].longitude,
        coordinates[i + 1].latitude,
        coordinates[i + 1].longitude,
      );
    }

    final effTotal = math.max(1.0, totalDistanceMeters);
    final clampedRemaining = remainingMeters.clamp(0.0, effTotal);
    final fraction = (1.0 - (clampedRemaining / effTotal)).clamp(0.0, 1.0);
    final remainingDuration = totalDurationSeconds * (1.0 - fraction);

    return RouteProgressResult(
      distanceToRouteMeters: minPerpDistance,
      closestSegmentIndex: bestSegmentIdx,
      remainingDistanceMeters: clampedRemaining,
      remainingDurationSeconds: math.max(0.0, remainingDuration),
      fractionComplete: fraction,
    );
  }
}

/// Represents the calculated progress along a route.
class RouteProgressResult {
  final double distanceToRouteMeters;
  final int closestSegmentIndex;
  final double remainingDistanceMeters;
  final double remainingDurationSeconds;
  final double fractionComplete;

  const RouteProgressResult({
    required this.distanceToRouteMeters,
    required this.closestSegmentIndex,
    required this.remainingDistanceMeters,
    required this.remainingDurationSeconds,
    required this.fractionComplete,
  });
}

/// Snapshot of the live navigation state.
class NavigationState {
  final NavigationSessionStatus status;
  final double currentLat;
  final double currentLon;
  final double accuracy;
  final double heading;
  final double speed;
  final double distanceToRouteMeters;
  final bool isOffRoute;
  final int consecutiveOffRouteCount;
  final double remainingDistanceMeters;
  final double remainingDurationSeconds;
  final int currentStepIndex;
  final SmartRouteStep? currentStep;
  final SmartRouteStep? nextStep;
  final double distanceToNextManeuverMeters;
  final String statusMessage;
  final String? activeCivicAlert;
  final String? activeWeatherAlert;
  final bool isVoiceMuted;
  final bool isAdvisoryMuted;
  final double progressFraction;

  const NavigationState({
    this.status = NavigationSessionStatus.idle,
    this.currentLat = 0.0,
    this.currentLon = 0.0,
    this.accuracy = 0.0,
    this.heading = 0.0,
    this.speed = 0.0,
    this.distanceToRouteMeters = 0.0,
    this.isOffRoute = false,
    this.consecutiveOffRouteCount = 0,
    this.remainingDistanceMeters = 0.0,
    this.remainingDurationSeconds = 0.0,
    this.currentStepIndex = 0,
    this.currentStep,
    this.nextStep,
    this.distanceToNextManeuverMeters = 0.0,
    this.statusMessage = 'Ready',
    this.activeCivicAlert,
    this.activeWeatherAlert,
    this.isVoiceMuted = false,
    this.isAdvisoryMuted = false,
    this.progressFraction = 0.0,
  });

  String get formattedRemainingDistance {
    if (remainingDistanceMeters >= 1000) {
      return '${(remainingDistanceMeters / 1000).toStringAsFixed(1)} km';
    }
    return '${remainingDistanceMeters.round()} m';
  }

  String get formattedRemainingDuration {
    final mins = (remainingDurationSeconds / 60).round();
    if (mins >= 60) {
      final hours = mins ~/ 60;
      final remMins = mins % 60;
      return '${hours}h ${remMins}m';
    }
    return '${math.max(1, mins)} min';
  }
}

/// Configurable controller managing real-time GPS following, off-route detection,
/// dynamic rerouting, voice guidance, and contextual alerts.
class LiveNavigationController extends ChangeNotifier {
  // Configurable thresholds
  double offRouteThresholdDrivingMeters;
  double offRouteThresholdWalkingMeters;
  int sustainedOffRouteCountThreshold;
  double maxAcceptableGpsAccuracyMeters;
  Duration rerouteCooldownDuration;
  double advanceAnnouncementDistanceMeters;
  double immediateAnnouncementDistanceMeters;
  double arrivalDistanceMeters;
  double civicAlertDistanceMeters;

  // Active Session State
  NavigationSessionStatus _status = NavigationSessionStatus.idle;
  SmartRoute? _currentRoute;
  String _travelMode = 'driving';
  List<RouteWaypoint> _waypoints = [];
  LatLng? _destinationPoint;
  String _destinationName = 'Destination';
  List<Complaint> _civicComplaints = [];
  WeatherInfo? _weatherInfo;

  NavigationState _state = const NavigationState();
  NavigationState get state => _state;

  // Stream & Timer management
  StreamSubscription<Position>? _positionSubscription;
  DateTime? _lastRerouteTime;
  bool _isRerouting = false;

  // Voice & Advisory tracking
  final Set<String> _announcedStepKeys = {};
  final Set<String> _alertedComplaintIds = {};
  final Set<String> _visitedWaypointKeys = {};
  bool _isVoiceMuted = false;
  bool _isAdvisoryMuted = false;

  LiveNavigationController({
    this.offRouteThresholdDrivingMeters = 35.0,
    this.offRouteThresholdWalkingMeters = 25.0,
    this.sustainedOffRouteCountThreshold = 3,
    this.maxAcceptableGpsAccuracyMeters = 40.0,
    this.rerouteCooldownDuration = const Duration(seconds: 12),
    this.advanceAnnouncementDistanceMeters = 150.0,
    this.immediateAnnouncementDistanceMeters = 40.0,
    this.arrivalDistanceMeters = 25.0,
    this.civicAlertDistanceMeters = 150.0,
  });

  SmartRoute? get currentRoute => _currentRoute;
  String get travelMode => _travelMode;
  bool get isNavigating => _status == NavigationSessionStatus.navigating || _status == NavigationSessionStatus.rerouting;
  bool get isVoiceMuted => _isVoiceMuted;
  bool get isAdvisoryMuted => _isAdvisoryMuted;

  /// Starts a live navigation session on the selected route.
  Future<bool> startNavigation({
    required SmartRoute route,
    required String travelMode,
    required LatLng destination,
    required String destinationName,
    List<RouteWaypoint> waypoints = const [],
    List<Complaint> complaints = const [],
    WeatherInfo? weatherInfo,
    double? initialLat,
    double? initialLon,
  }) async {
    stopNavigation();

    _currentRoute = route;
    _travelMode = travelMode;
    _destinationPoint = destination;
    _destinationName = destinationName;
    _waypoints = List.from(waypoints);
    _civicComplaints = complaints;
    _weatherInfo = weatherInfo;

    _status = NavigationSessionStatus.navigating;
    _announcedStepKeys.clear();
    _alertedComplaintIds.clear();
    _visitedWaypointKeys.clear();
    if (initialLat != null && initialLon != null) {
      for (final wp in _waypoints) {
        final d = NavigationGeoUtils.haversineDistanceMeters(
          initialLat,
          initialLon,
          wp.latitude,
          wp.longitude,
        );
        if (d <= 60.0) {
          _visitedWaypointKeys.add('${wp.latitude},${wp.longitude}');
        }
      }
    }
    _lastRerouteTime = null;
    _isRerouting = false;

    // Initial weather advisory check
    String? initialWeatherAlert;
    if (_weatherInfo != null && _weatherInfo!.rainExpected) {
      initialWeatherAlert = 'Rain advisory: Wet conditions in area';
    }

    final initialStep = route.steps.isNotEmpty ? route.steps.first : null;
    final nextStep = route.steps.length > 1 ? route.steps[1] : null;

    _state = NavigationState(
      status: NavigationSessionStatus.navigating,
      currentLat: initialLat ?? (route.coordinates.isNotEmpty ? route.coordinates.first.latitude : 0.0),
      currentLon: initialLon ?? (route.coordinates.isNotEmpty ? route.coordinates.first.longitude : 0.0),
      distanceToRouteMeters: 0.0,
      remainingDistanceMeters: route.distanceMeters,
      remainingDurationSeconds: route.durationSeconds,
      currentStepIndex: 0,
      currentStep: initialStep,
      nextStep: nextStep,
      distanceToNextManeuverMeters: initialStep?.distanceMeters ?? 0.0,
      statusMessage: 'Navigating via ${route.name}',
      activeWeatherAlert: initialWeatherAlert,
      isVoiceMuted: _isVoiceMuted,
      isAdvisoryMuted: _isAdvisoryMuted,
      progressFraction: 0.0,
    );
    notifyListeners();

    // Initial voice instruction
    if (initialStep != null && !_isVoiceMuted) {
      VoiceGuidanceService.speak(initialStep.instruction);
      _announcedStepKeys.add('0:initial');
    }

    // Subscribe to device position stream
    try {
      _positionSubscription = ApiService.getPositionStream().listen(
        onPositionUpdate,
        onError: (err) {
          _state = NavigationState(
            status: _status,
            statusMessage: 'GPS signal lost: $err',
            isVoiceMuted: _isVoiceMuted,
            isAdvisoryMuted: _isAdvisoryMuted,
          );
          notifyListeners();
        },
      );
    } catch (e) {
      _state = NavigationState(
        status: NavigationSessionStatus.idle,
        statusMessage: 'Failed to access GPS: $e',
        isVoiceMuted: _isVoiceMuted,
        isAdvisoryMuted: _isAdvisoryMuted,
      );
      _status = NavigationSessionStatus.idle;
      notifyListeners();
      return false;
    }

    return true;
  }

  /// Processes a single GPS position update from device stream or tests.
  void onPositionUpdate(Position pos) {
    if (_status != NavigationSessionStatus.navigating &&
        _status != NavigationSessionStatus.rerouting) {
      return;
    }

    final route = _currentRoute;
    if (route == null || route.coordinates.isEmpty) return;

    // 1. Accuracy Check: Ignore inaccurate readings (drift/tunnel)
    final isAccuracyDegraded = pos.accuracy > maxAcceptableGpsAccuracyMeters;

    // 2. Point-to-polyline calculations
    final progress = NavigationGeoUtils.calculateRouteProgress(
      userLat: pos.latitude,
      userLon: pos.longitude,
      coordinates: route.coordinates,
      totalDistanceMeters: route.distanceMeters,
      totalDurationSeconds: route.durationSeconds,
    );

    final offRouteThreshold = (_travelMode == 'walking')
        ? offRouteThresholdWalkingMeters
        : offRouteThresholdDrivingMeters;

    int newConsecutiveOffRoute = _state.consecutiveOffRouteCount;
    bool isOffRoute = _state.isOffRoute;

    if (!isAccuracyDegraded) {
      if (progress.distanceToRouteMeters > offRouteThreshold) {
        newConsecutiveOffRoute++;
        isOffRoute = true;
      } else {
        newConsecutiveOffRoute = 0;
        isOffRoute = false;
      }
    }

    // Track visited intermediate waypoints (< 60m away)
    for (final wp in _waypoints) {
      final key = '${wp.latitude},${wp.longitude}';
      if (!_visitedWaypointKeys.contains(key)) {
        final dist = NavigationGeoUtils.haversineDistanceMeters(
          pos.latitude,
          pos.longitude,
          wp.latitude,
          wp.longitude,
        );
        if (dist <= 60.0) {
          _visitedWaypointKeys.add(key);
        }
      }
    }

    // 3. Step Progression & Maneuver Determination
    final traversedDistance = math.max(0.0, route.distanceMeters - progress.remainingDistanceMeters);
    int currentStepIdx = 0;
    double accumulatedStepDist = 0.0;

    for (int i = 0; i < route.steps.length; i++) {
      accumulatedStepDist += route.steps[i].distanceMeters;
      if (traversedDistance < accumulatedStepDist) {
        currentStepIdx = i;
        break;
      }
      currentStepIdx = i;
    }

    final currentStep = (currentStepIdx < route.steps.length)
        ? route.steps[currentStepIdx]
        : null;
    final nextStep = (currentStepIdx + 1 < route.steps.length)
        ? route.steps[currentStepIdx + 1]
        : null;

    final distToNextManeuver = math.max(0.0, accumulatedStepDist - traversedDistance);

    // 4. Check for Destination Arrival
    if (progress.remainingDistanceMeters <= arrivalDistanceMeters) {
      _status = NavigationSessionStatus.arrived;
      _positionSubscription?.cancel();
      _positionSubscription = null;
      if (!_announcedStepKeys.contains('arrival') && !_isVoiceMuted) {
        _announcedStepKeys.add('arrival');
        VoiceGuidanceService.speak('You have arrived at your destination.');
      }
      _state = NavigationState(
        status: NavigationSessionStatus.arrived,
        currentLat: pos.latitude,
        currentLon: pos.longitude,
        accuracy: pos.accuracy,
        heading: pos.heading,
        speed: pos.speed,
        distanceToRouteMeters: progress.distanceToRouteMeters,
        isOffRoute: false,
        consecutiveOffRouteCount: 0,
        remainingDistanceMeters: 0.0,
        remainingDurationSeconds: 0.0,
        currentStepIndex: currentStepIdx,
        currentStep: currentStep,
        nextStep: null,
        distanceToNextManeuverMeters: 0.0,
        statusMessage: 'Arrived at $_destinationName',
        progressFraction: 1.0,
        isVoiceMuted: _isVoiceMuted,
        isAdvisoryMuted: _isAdvisoryMuted,
      );
      notifyListeners();
      return;
    }

    // 5. Voice Guidance Maneuver Announcements
    if (nextStep != null && !_isVoiceMuted) {
      final advanceKey = '$currentStepIdx:advance';
      final immediateKey = '$currentStepIdx:immediate';

      if (distToNextManeuver <= advanceAnnouncementDistanceMeters &&
          distToNextManeuver > immediateAnnouncementDistanceMeters &&
          !_announcedStepKeys.contains(advanceKey)) {
        _announcedStepKeys.add(advanceKey);
        VoiceGuidanceService.speak(
          'In ${distToNextManeuver.round()} meters, ${nextStep.instruction}',
        );
      } else if (distToNextManeuver <= immediateAnnouncementDistanceMeters &&
          !_announcedStepKeys.contains(immediateKey)) {
        _announcedStepKeys.add(immediateKey);
        VoiceGuidanceService.speak(nextStep.instruction);
      }
    }

    // 6. Contextual Civic Hazard Alerts
    String? currentCivicAlert = _state.activeCivicAlert;
    for (final c in _civicComplaints) {
      if (!ApiService.isEligibleCivicComplaint(c) ||
          c.latitude == null ||
          c.longitude == null) {
        continue;
      }
      final distToComplaint = NavigationGeoUtils.haversineDistanceMeters(
        pos.latitude,
        pos.longitude,
        c.latitude!,
        c.longitude!,
      );
      if (distToComplaint <= civicAlertDistanceMeters &&
          !_alertedComplaintIds.contains(c.id)) {
        _alertedComplaintIds.add(c.id);
        final alertText = ApiService.isWaterloggingComplaint(c)
            ? 'Reported: Waterlogging ahead (${distToComplaint.round()}m)'
            : 'Reported: ${c.category} ahead (${distToComplaint.round()}m)';
        currentCivicAlert = alertText;
        if (!_isAdvisoryMuted && !_isVoiceMuted) {
          VoiceGuidanceService.speak(alertText);
        }
        break;
      }
    }

    // 7. Update State
    String statusMsg = 'On route to $_destinationName';
    if (isOffRoute) {
      statusMsg = 'Off-route (${progress.distanceToRouteMeters.round()}m)';
    }

    _state = NavigationState(
      status: _status,
      currentLat: pos.latitude,
      currentLon: pos.longitude,
      accuracy: pos.accuracy,
      heading: pos.heading,
      speed: pos.speed,
      distanceToRouteMeters: progress.distanceToRouteMeters,
      isOffRoute: isOffRoute,
      consecutiveOffRouteCount: newConsecutiveOffRoute,
      remainingDistanceMeters: progress.remainingDistanceMeters,
      remainingDurationSeconds: progress.remainingDurationSeconds,
      currentStepIndex: currentStepIdx,
      currentStep: currentStep,
      nextStep: nextStep,
      distanceToNextManeuverMeters: distToNextManeuver,
      statusMessage: statusMsg,
      activeCivicAlert: currentCivicAlert,
      activeWeatherAlert: _state.activeWeatherAlert,
      isVoiceMuted: _isVoiceMuted,
      isAdvisoryMuted: _isAdvisoryMuted,
      progressFraction: progress.fractionComplete,
    );
    notifyListeners();

    // 8. Sustained Off-Route Check -> Dynamic Rerouting
    if (newConsecutiveOffRoute >= sustainedOffRouteCountThreshold &&
        !_isRerouting &&
        (_lastRerouteTime == null ||
            DateTime.now().difference(_lastRerouteTime!) >= rerouteCooldownDuration)) {
      triggerReroute(pos.latitude, pos.longitude);
    }
  }

  /// Triggers a dynamic reroute request from current GPS coordinates to destination.
  Future<bool> triggerReroute(double userLat, double userLon) async {
    if (_isRerouting || _destinationPoint == null) return false;

    _isRerouting = true;
    _status = NavigationSessionStatus.rerouting;

    _state = NavigationState(
      status: NavigationSessionStatus.rerouting,
      currentLat: userLat,
      currentLon: userLon,
      distanceToRouteMeters: _state.distanceToRouteMeters,
      isOffRoute: true,
      consecutiveOffRouteCount: _state.consecutiveOffRouteCount,
      remainingDistanceMeters: _state.remainingDistanceMeters,
      remainingDurationSeconds: _state.remainingDurationSeconds,
      currentStepIndex: _state.currentStepIndex,
      currentStep: _state.currentStep,
      nextStep: _state.nextStep,
      distanceToNextManeuverMeters: _state.distanceToNextManeuverMeters,
      statusMessage: 'Off-route detected: Calculating new route...',
      activeCivicAlert: _state.activeCivicAlert,
      activeWeatherAlert: _state.activeWeatherAlert,
      isVoiceMuted: _isVoiceMuted,
      isAdvisoryMuted: _isAdvisoryMuted,
      progressFraction: _state.progressFraction,
    );
    notifyListeners();

    if (!_isVoiceMuted) {
      VoiceGuidanceService.speak('Off-route. Calculating new route.');
    }

    _lastRerouteTime = DateTime.now();

    try {
      // Filter out intermediate waypoints that were already visited
      final remainingWaypoints = _waypoints.where((wp) {
        final key = '${wp.latitude},${wp.longitude}';
        return !_visitedWaypointKeys.contains(key);
      }).toList();

      final newRoutes = await ApiService.getSmartRoutes(
        originLat: userLat,
        originLon: userLon,
        destLat: _destinationPoint!.latitude,
        destLon: _destinationPoint!.longitude,
        waypoints: remainingWaypoints,
        mode: _travelMode,
      );

      if (newRoutes.isNotEmpty) {
        final rerouted = newRoutes.first;
        _currentRoute = rerouted;
        _waypoints = remainingWaypoints;
        _status = NavigationSessionStatus.navigating;
        _isRerouting = false;

        _announcedStepKeys.clear();
        final firstStep = rerouted.steps.isNotEmpty ? rerouted.steps.first : null;
        final nextStep = rerouted.steps.length > 1 ? rerouted.steps[1] : null;

        _state = NavigationState(
          status: NavigationSessionStatus.navigating,
          currentLat: userLat,
          currentLon: userLon,
          distanceToRouteMeters: 0.0,
          isOffRoute: false,
          consecutiveOffRouteCount: 0,
          remainingDistanceMeters: rerouted.distanceMeters,
          remainingDurationSeconds: rerouted.durationSeconds,
          currentStepIndex: 0,
          currentStep: firstStep,
          nextStep: nextStep,
          distanceToNextManeuverMeters: firstStep?.distanceMeters ?? 0.0,
          statusMessage: 'New route calculated via ${rerouted.name}',
          activeCivicAlert: _state.activeCivicAlert,
          activeWeatherAlert: _state.activeWeatherAlert,
          isVoiceMuted: _isVoiceMuted,
          isAdvisoryMuted: _isAdvisoryMuted,
          progressFraction: 0.0,
        );
        notifyListeners();

        if (firstStep != null && !_isVoiceMuted) {
          VoiceGuidanceService.speak('New route calculated. ${firstStep.instruction}');
          _announcedStepKeys.add('0:initial');
        }
        return true;
      }
    } catch (_) {
      // Fallback: Preserve previous route on reroute failure
    }

    _isRerouting = false;
    _status = NavigationSessionStatus.navigating;

    _state = NavigationState(
      status: NavigationSessionStatus.navigating,
      currentLat: userLat,
      currentLon: userLon,
      distanceToRouteMeters: _state.distanceToRouteMeters,
      isOffRoute: true,
      consecutiveOffRouteCount: _state.consecutiveOffRouteCount,
      remainingDistanceMeters: _state.remainingDistanceMeters,
      remainingDurationSeconds: _state.remainingDurationSeconds,
      currentStepIndex: _state.currentStepIndex,
      currentStep: _state.currentStep,
      nextStep: _state.nextStep,
      distanceToNextManeuverMeters: _state.distanceToNextManeuverMeters,
      statusMessage: 'Rerouting unavailable. Continuing on previous route.',
      activeCivicAlert: _state.activeCivicAlert,
      activeWeatherAlert: _state.activeWeatherAlert,
      isVoiceMuted: _isVoiceMuted,
      isAdvisoryMuted: _isAdvisoryMuted,
      progressFraction: _state.progressFraction,
    );
    notifyListeners();
    return false;
  }

  /// Safely changes travel mode during active navigation and triggers dynamic recalculation.
  Future<bool> changeTravelMode(String newMode) async {
    if (newMode == _travelMode || _destinationPoint == null) return false;
    _travelMode = newMode;
    final currentLat = _state.currentLat != 0.0 ? _state.currentLat : _destinationPoint!.latitude;
    final currentLon = _state.currentLon != 0.0 ? _state.currentLon : _destinationPoint!.longitude;

    if (!_isVoiceMuted) {
      final modeName = newMode == 'walking' ? 'Walking' : 'Driving';
      VoiceGuidanceService.speak('Switched to $modeName mode. Calculating new route.');
    }

    return triggerReroute(currentLat, currentLon);
  }

  /// Toggles voice guidance mute state.
  void toggleVoiceMute() {
    _isVoiceMuted = !_isVoiceMuted;
    VoiceGuidanceService.setMuted(_isVoiceMuted);
    _state = NavigationState(
      status: _state.status,
      currentLat: _state.currentLat,
      currentLon: _state.currentLon,
      accuracy: _state.accuracy,
      heading: _state.heading,
      speed: _state.speed,
      distanceToRouteMeters: _state.distanceToRouteMeters,
      isOffRoute: _state.isOffRoute,
      consecutiveOffRouteCount: _state.consecutiveOffRouteCount,
      remainingDistanceMeters: _state.remainingDistanceMeters,
      remainingDurationSeconds: _state.remainingDurationSeconds,
      currentStepIndex: _state.currentStepIndex,
      currentStep: _state.currentStep,
      nextStep: _state.nextStep,
      distanceToNextManeuverMeters: _state.distanceToNextManeuverMeters,
      statusMessage: _state.statusMessage,
      activeCivicAlert: _state.activeCivicAlert,
      activeWeatherAlert: _state.activeWeatherAlert,
      isVoiceMuted: _isVoiceMuted,
      isAdvisoryMuted: _isAdvisoryMuted,
      progressFraction: _state.progressFraction,
    );
    notifyListeners();
  }

  /// Toggles advisory alert mute state.
  void toggleAdvisoryMute() {
    _isAdvisoryMuted = !_isAdvisoryMuted;
    _state = NavigationState(
      status: _state.status,
      currentLat: _state.currentLat,
      currentLon: _state.currentLon,
      accuracy: _state.accuracy,
      heading: _state.heading,
      speed: _state.speed,
      distanceToRouteMeters: _state.distanceToRouteMeters,
      isOffRoute: _state.isOffRoute,
      consecutiveOffRouteCount: _state.consecutiveOffRouteCount,
      remainingDistanceMeters: _state.remainingDistanceMeters,
      remainingDurationSeconds: _state.remainingDurationSeconds,
      currentStepIndex: _state.currentStepIndex,
      currentStep: _state.currentStep,
      nextStep: _state.nextStep,
      distanceToNextManeuverMeters: _state.distanceToNextManeuverMeters,
      statusMessage: _state.statusMessage,
      activeCivicAlert: _isAdvisoryMuted ? null : _state.activeCivicAlert,
      activeWeatherAlert: _state.activeWeatherAlert,
      isVoiceMuted: _isVoiceMuted,
      isAdvisoryMuted: _isAdvisoryMuted,
      progressFraction: _state.progressFraction,
    );
    notifyListeners();
  }

  /// Stops navigation and cleans up subscriptions.
  void stopNavigation() {
    _positionSubscription?.cancel();
    _positionSubscription = null;
    VoiceGuidanceService.stop();
    _status = NavigationSessionStatus.stopped;
    _isRerouting = false;

    _state = const NavigationState(
      status: NavigationSessionStatus.stopped,
      statusMessage: 'Navigation stopped',
    );
    notifyListeners();
  }

  @override
  void dispose() {
    stopNavigation();
    super.dispose();
  }
}
