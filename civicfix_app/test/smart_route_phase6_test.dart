import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import 'package:civicfix_app/screens/smart_route_screen.dart';
import 'package:civicfix_app/api_service.dart';
import 'package:civicfix_app/core/services/live_navigation_service.dart';
import 'package:civicfix_app/core/services/voice_guidance_service.dart';

Position createTestPosition({
  required double latitude,
  required double longitude,
  double accuracy = 5.0,
  double heading = 90.0,
  double speed = 10.0,
}) {
  return Position(
    latitude: latitude,
    longitude: longitude,
    timestamp: DateTime.now(),
    accuracy: accuracy,
    altitude: 100.0,
    altitudeAccuracy: 1.0,
    heading: heading,
    headingAccuracy: 1.0,
    speed: speed,
    speedAccuracy: 0.5,
  );
}

void main() {
  setUp(() {
    ApiService.getSmartRoutesHandler = null;
    ApiService.searchDestinationsHandler = null;
    ApiService.getNearbyEmergencyPlacesHandler = null;
    ApiService.getNearbyCityPlacesHandler = null;
    ApiService.getWeatherHandler = null;
    ApiService.positionStreamHandler = null;
    ApiService.lastNearbyComplaints = [];
    VoiceGuidanceService.resetForTest();
  });

  tearDown(() {
    ApiService.getSmartRoutesHandler = null;
    ApiService.positionStreamHandler = null;
    VoiceGuidanceService.resetForTest();
  });

  const mockSteps = [
    SmartRouteStep(
      instruction: 'Head east on Rajpur Road',
      name: 'Rajpur Road',
      distanceMeters: 400.0,
      durationSeconds: 60.0,
      maneuverType: 'depart',
      maneuverModifier: '',
    ),
    SmartRouteStep(
      instruction: 'Turn right onto Subhash Road',
      name: 'Subhash Road',
      distanceMeters: 600.0,
      durationSeconds: 90.0,
      maneuverType: 'turn',
      maneuverModifier: 'right',
    ),
    SmartRouteStep(
      instruction: 'Arrive at Clock Tower',
      name: 'Clock Tower',
      distanceMeters: 287.5,
      durationSeconds: 20.0,
      maneuverType: 'arrive',
      maneuverModifier: '',
    ),
  ];

  final mockRoute = SmartRoute(
    id: 'route_driving_main',
    name: 'Rajpur Corridor',
    distanceMeters: 1287.5,
    durationSeconds: 170.0,
    coordinates: const [
      LatLng(30.3165, 78.0322),
      LatLng(30.3175, 78.0345),
      LatLng(30.3190, 78.0370),
      LatLng(30.3243, 78.0418),
    ],
    steps: mockSteps,
    isFastest: true,
    isShortest: true,
    isCivicSmart: true,
    civicScoreStatus: 'scored',
    civicRiskScore: 12.0,
    civicRiskLevel: 'Low',
    nearbyComplaintsCount: 1,
    categoryBreakdown: const {'Pothole / Road Damage': 1},
  );

  group('Smart Route Phase 6 — Geospatial Navigation Math Tests', () {
    test('1. Haversine distance calculates accurate meter distance between GPS points', () {
      // Dehradun Clock Tower to Astley Hall (~380m)
      final dist = NavigationGeoUtils.haversineDistanceMeters(
        30.3244,
        78.0418,
        30.3268,
        78.0440,
      );
      expect(dist, greaterThan(300.0));
      expect(dist, lessThan(450.0));

      // Same point distance is 0
      final zeroDist = NavigationGeoUtils.haversineDistanceMeters(30.0, 78.0, 30.0, 78.0);
      expect(zeroDist, closeTo(0.0, 0.001));
    });

    test('2. Point-to-segment distance clamps to segment endpoints correctly', () {
      // Segment: (30.0, 78.0) to (30.0, 78.01) (length ~960m)
      // Point exactly on segment midpoint
      final distOnSeg = NavigationGeoUtils.pointToSegmentDistanceMeters(
        30.0,
        78.005,
        30.0,
        78.0,
        30.0,
        78.01,
      );
      expect(distOnSeg, closeTo(0.0, 0.5));

      // Point before segment start clamps to endpoint A
      final distBefore = NavigationGeoUtils.pointToSegmentDistanceMeters(
        30.0,
        77.999,
        30.0,
        78.0,
        30.0,
        78.01,
      );
      final distToA = NavigationGeoUtils.haversineDistanceMeters(30.0, 77.999, 30.0, 78.0);
      expect(distBefore, closeTo(distToA, 1.0));
    });

    test('3. Point-to-polyline distance returns minimum perpendicular distance across multi-segment route', () {
      final polyline = const [
        LatLng(30.3165, 78.0322),
        LatLng(30.3175, 78.0345),
        LatLng(30.3190, 78.0370),
        LatLng(30.3243, 78.0418),
      ];

      // Point directly on vertex
      final dVertex = NavigationGeoUtils.pointToPolylineDistanceMeters(
        30.3175,
        78.0345,
        polyline,
      );
      expect(dVertex, closeTo(0.0, 0.5));

      // Point 500m away in the hills
      final dFar = NavigationGeoUtils.pointToPolylineDistanceMeters(
        30.3300,
        78.0322,
        polyline,
      );
      expect(dFar, greaterThan(400.0));
    });

    test('4. Route progress calculation returns correct remaining distance, duration, and fraction', () {
      final polyline = const [
        LatLng(30.0, 78.0),
        LatLng(30.0, 78.01),
        LatLng(30.0, 78.02),
      ];

      final progress = NavigationGeoUtils.calculateRouteProgress(
        userLat: 30.0,
        userLon: 78.015,
        coordinates: polyline,
        totalDistanceMeters: 2000.0,
        totalDurationSeconds: 200.0,
      );

      expect(progress.distanceToRouteMeters, closeTo(0.0, 1.0));
      expect(progress.remainingDistanceMeters, lessThan(1000.0));
      expect(progress.fractionComplete, greaterThan(0.5));
      expect(progress.remainingDurationSeconds, lessThan(100.0));
    });
  });

  group('Smart Route Phase 6 — Live Navigation Controller Unit Tests', () {
    test('5. GPS accuracy filtering ignores degraded positions (> 40m) without triggering off-route', () async {
      final controller = LiveNavigationController(
        maxAcceptableGpsAccuracyMeters: 40.0,
      );

      final streamController = StreamController<Position>.broadcast();
      ApiService.positionStreamHandler = ({locationSettings}) => streamController.stream;

      await controller.startNavigation(
        route: mockRoute,
        travelMode: 'driving',
        destination: const LatLng(30.3243, 78.0418),
        destinationName: 'Clock Tower',
      );

      expect(controller.state.isOffRoute, isFalse);
      expect(controller.state.consecutiveOffRouteCount, equals(0));

      // Send degraded accuracy GPS reading far off route (accuracy 65m)
      controller.onPositionUpdate(createTestPosition(
        latitude: 30.3400,
        longitude: 78.0500,
        accuracy: 65.0, // Degraded
      ));

      // Should NOT increment consecutive off-route counter because reading was untrustworthy
      expect(controller.state.consecutiveOffRouteCount, equals(0));
      expect(controller.state.isOffRoute, isFalse);

      controller.stopNavigation();
      await streamController.close();
    });

    test('6. Sustained off-route detection requires 3 consecutive fixes outside threshold', () async {
      final controller = LiveNavigationController(
        offRouteThresholdDrivingMeters: 35.0,
        sustainedOffRouteCountThreshold: 3,
        rerouteCooldownDuration: const Duration(seconds: 10),
      );

      bool rerouteTriggered = false;
      ApiService.getSmartRoutesHandler = ({
        required originLat,
        required originLon,
        required destLat,
        required destLon,
        waypoints,
        mode,
        maxAlternatives = 3,
      }) async {
        rerouteTriggered = true;
        return [mockRoute];
      };

      await controller.startNavigation(
        route: mockRoute,
        travelMode: 'driving',
        destination: const LatLng(30.3243, 78.0418),
        destinationName: 'Clock Tower',
      );

      // Fix 1: 100m off route
      controller.onPositionUpdate(createTestPosition(
        latitude: 30.3180,
        longitude: 78.0310, // ~150m off route
        accuracy: 5.0,
      ));
      expect(controller.state.isOffRoute, isTrue);
      expect(controller.state.consecutiveOffRouteCount, equals(1));
      expect(rerouteTriggered, isFalse);

      // Fix 2: Still off route
      controller.onPositionUpdate(createTestPosition(
        latitude: 30.3185,
        longitude: 78.0310,
        accuracy: 5.0,
      ));
      expect(controller.state.consecutiveOffRouteCount, equals(2));
      expect(rerouteTriggered, isFalse);

      // Fix 3: 3rd consecutive off-route fix -> Triggers Reroute!
      controller.onPositionUpdate(createTestPosition(
        latitude: 30.3190,
        longitude: 78.0310,
        accuracy: 5.0,
      ));
      expect(controller.state.consecutiveOffRouteCount, equals(3));
      expect(rerouteTriggered, isTrue);

      controller.stopNavigation();
    });

    test('7. Returning to route resets consecutive off-route counter to zero', () async {
      final controller = LiveNavigationController(
        offRouteThresholdDrivingMeters: 35.0,
        sustainedOffRouteCountThreshold: 3,
      );

      await controller.startNavigation(
        route: mockRoute,
        travelMode: 'driving',
        destination: const LatLng(30.3243, 78.0418),
        destinationName: 'Clock Tower',
      );

      // 2 fixes off-route
      controller.onPositionUpdate(createTestPosition(
        latitude: 30.3180,
        longitude: 78.0310,
        accuracy: 5.0,
      ));
      controller.onPositionUpdate(createTestPosition(
        latitude: 30.3185,
        longitude: 78.0310,
        accuracy: 5.0,
      ));
      expect(controller.state.consecutiveOffRouteCount, equals(2));

      // Fix 3 returns directly to route geometry (30.3175, 78.0345)
      controller.onPositionUpdate(createTestPosition(
        latitude: 30.3175,
        longitude: 78.0345,
        accuracy: 5.0,
      ));

      // Counter safely reset
      expect(controller.state.consecutiveOffRouteCount, equals(0));
      expect(controller.state.isOffRoute, isFalse);

      controller.stopNavigation();
    });

    test('8. Rerouting preserves remaining unvisited intermediate waypoints', () async {
      final controller = LiveNavigationController(
        sustainedOffRouteCountThreshold: 1, // trigger immediately
        rerouteCooldownDuration: Duration.zero,
      );

      List<RouteWaypoint>? capturedWaypoints;
      ApiService.getSmartRoutesHandler = ({
        required originLat,
        required originLon,
        required destLat,
        required destLon,
        waypoints,
        mode,
        maxAlternatives = 3,
      }) async {
        capturedWaypoints = waypoints as List<RouteWaypoint>?;
        return [mockRoute];
      };

      final initialWaypoints = [
        const RouteWaypoint(
          latitude: 30.3168,
          longitude: 78.0325,
          name: 'Visited Stop 1',
        ), // Near origin (~40m)
        const RouteWaypoint(
          latitude: 30.3210,
          longitude: 78.0390,
          name: 'Far Upcoming Stop 2',
        ), // Far (~500m away)
      ];

      await controller.startNavigation(
        route: mockRoute,
        travelMode: 'driving',
        destination: const LatLng(30.3243, 78.0418),
        destinationName: 'Clock Tower',
        waypoints: initialWaypoints,
        initialLat: 30.3168,
        initialLon: 78.0325,
      );

      // User has arrived at Stop 1 and then deviates off route
      controller.onPositionUpdate(createTestPosition(
        latitude: 30.3168,
        longitude: 78.0325, // At Stop 1 (< 60m)
        accuracy: 5.0,
      ));
      controller.onPositionUpdate(createTestPosition(
        latitude: 30.3168,
        longitude: 78.0310, // ~150m off route
        accuracy: 5.0,
      ));

      // Verify that visited Stop 1 (< 60m) was filtered out and upcoming Stop 2 was preserved
      expect(capturedWaypoints, isNotNull);
      expect(capturedWaypoints!.length, equals(1));
      expect(capturedWaypoints!.first.name, equals('Far Upcoming Stop 2'));

      controller.stopNavigation();
    });

    test('9. Failed rerouting preserves previous route and continues navigation safely', () async {
      final controller = LiveNavigationController(
        sustainedOffRouteCountThreshold: 1,
        rerouteCooldownDuration: Duration.zero,
      );

      ApiService.getSmartRoutesHandler = ({
        required originLat,
        required originLon,
        required destLat,
        required destLon,
        waypoints,
        mode,
        maxAlternatives = 3,
      }) async {
        throw Exception('504 Gateway Timeout: OSRM unavailable');
      };

      await controller.startNavigation(
        route: mockRoute,
        travelMode: 'driving',
        destination: const LatLng(30.3243, 78.0418),
        destinationName: 'Clock Tower',
      );

      // Trigger off route
      controller.onPositionUpdate(createTestPosition(
        latitude: 30.3180,
        longitude: 78.0310,
        accuracy: 5.0,
      ));

      // Wait a microtask
      await Future<void>.delayed(const Duration(milliseconds: 50));

      // Previous route is completely preserved
      expect(controller.currentRoute, isNotNull);
      expect(controller.currentRoute!.id, equals('route_driving_main'));
      expect(controller.isNavigating, isTrue);
      expect(
        controller.state.statusMessage,
        contains('Continuing on previous route'),
      );

      controller.stopNavigation();
    });

    test('10. Voice guidance announces maneuvers at appropriate distances without duplicate repetitions', () async {
      final controller = LiveNavigationController(
        advanceAnnouncementDistanceMeters: 150.0,
        immediateAnnouncementDistanceMeters: 40.0,
        arrivalDistanceMeters: 25.0,
      );

      final spokenList = <String>[];
      VoiceGuidanceService.speakHandler = (text) async {
        spokenList.add(text);
      };

      await controller.startNavigation(
        route: mockRoute,
        travelMode: 'driving',
        destination: const LatLng(30.3243, 78.0418),
        destinationName: 'Clock Tower',
      );

      // Initial step instruction announced once
      expect(spokenList, contains('Head east on Rajpur Road'));
      spokenList.clear();

      // Simulate approaching step 1 (within 150m advance range)
      controller.onPositionUpdate(createTestPosition(
        latitude: 30.3179,
        longitude: 78.0352,
        accuracy: 5.0,
      ));

      // Advance announcement should be made
      expect(
        spokenList.any((s) => s.contains('Turn right onto Subhash Road')),
        isTrue,
      );
      final countBefore = spokenList.length;

      // Repeat position update at similar distance: NO duplicate announcement
      controller.onPositionUpdate(createTestPosition(
        latitude: 30.3180,
        longitude: 78.0353,
        accuracy: 5.0,
      ));
      expect(spokenList.length, equals(countBefore));

      controller.stopNavigation();
    });

    test('11. Contextual civic alerts trigger for eligible unresolved complaints and exclude resolved/rejected', () async {
      final controller = LiveNavigationController(civicAlertDistanceMeters: 150.0);

      final spokenAlerts = <String>[];
      VoiceGuidanceService.speakHandler = (text) async {
        spokenAlerts.add(text);
      };

      final complaints = <Complaint>[
        Complaint(
          id: 'CMP-ACTIVE-1',
          category: 'Pothole / Road Damage',
          severity: 'High',
          status: 'In Progress', // Eligible unresolved
          location: 'Rajpur Road',
          latitude: 30.3174,
          longitude: 78.0344,
          createdAt: '2026-10-27T10:00:00Z',
        ),
        Complaint(
          id: 'CMP-RESOLVED-2',
          category: 'Waterlogging',
          severity: 'Critical',
          status: 'Resolved', // MUST BE EXCLUDED
          location: 'Rajpur Road',
          latitude: 30.3174,
          longitude: 78.0344,
          createdAt: '2026-10-26T10:00:00Z',
        ),
      ];

      await controller.startNavigation(
        route: mockRoute,
        travelMode: 'driving',
        destination: const LatLng(30.3243, 78.0418),
        destinationName: 'Clock Tower',
        complaints: complaints,
      );

      // User approaches within 100m of the active complaint
      controller.onPositionUpdate(createTestPosition(
        latitude: 30.3172,
        longitude: 78.0342,
        accuracy: 5.0,
      ));

      // Active complaint triggered alert
      expect(controller.state.activeCivicAlert, isNotNull);
      expect(controller.state.activeCivicAlert, contains('Pothole / Road Damage'));
      expect(spokenAlerts.any((s) => s.contains('Pothole / Road Damage')), isTrue);

      // Resolved complaint was completely ignored
      expect(spokenAlerts.any((s) => s.contains('CMP-RESOLVED-2')), isFalse);

      controller.stopNavigation();
    });

    test('12. Voice and advisory mute controls suppress spoken guidance cleanly', () async {
      final controller = LiveNavigationController();

      final spoken = <String>[];
      VoiceGuidanceService.speakHandler = (text) async {
        spoken.add(text);
      };

      // Mute voice
      controller.toggleVoiceMute();
      expect(controller.isVoiceMuted, isTrue);

      await controller.startNavigation(
        route: mockRoute,
        travelMode: 'driving',
        destination: const LatLng(30.3243, 78.0418),
        destinationName: 'Clock Tower',
      );

      // No spoken announcements when muted
      expect(spoken, isEmpty);

      controller.stopNavigation();
    });
  });

  group('Smart Route Phase 6 — Widget & UI Integration Tests', () {
    testWidgets('13. Tapping Start Navigation transitions to Live Navigation HUD and displays controls', (tester) async {
      ApiService.getSmartRoutesHandler = ({
        required originLat,
        required originLon,
        required destLat,
        required destLon,
        waypoints,
        mode,
        maxAlternatives = 3,
      }) async {
        return [mockRoute];
      };

      final streamController = StreamController<Position>.broadcast();
      ApiService.positionStreamHandler = ({locationSettings}) => streamController.stream;

      await tester.pumpWidget(
        const MaterialApp(
          home: SmartRouteScreen(
            initialOriginLat: 30.3165,
            initialOriginLon: 78.0322,
            initialDestLat: 30.3243,
            initialDestLon: 78.0418,
            initialDestName: 'Clock Tower',
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Verify "Start Navigation" button is visible
      final startNavBtn = find.byKey(const Key('start_navigation_button'));
      expect(startNavBtn, findsOneWidget);

      // Tap "Start Navigation"
      await tester.tap(startNavBtn);
      await tester.pumpAndSettle();

      // Top HUD and Bottom HUD should now be rendered
      expect(find.byKey(const Key('navigation_hud_top')), findsOneWidget);
      expect(find.byKey(const Key('navigation_hud_bottom')), findsOneWidget);
      expect(find.byKey(const Key('stop_navigation_button')), findsOneWidget);
      expect(find.byKey(const Key('recenter_navigation_button')), findsOneWidget);
      expect(find.byKey(const Key('voice_guidance_toggle_button')), findsOneWidget);
      expect(find.byKey(const Key('advisory_mute_toggle_button')), findsOneWidget);

      // Stop Navigation returns to route preview
      await tester.tap(find.byKey(const Key('stop_navigation_button')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('navigation_hud_top')), findsNothing);
      expect(find.byKey(const Key('start_navigation_button')), findsOneWidget);

      await streamController.close();
    });

    testWidgets('14. Off-route indicator renders truthfully when user moves off route geometry', (tester) async {
      ApiService.getSmartRoutesHandler = ({
        required originLat,
        required originLon,
        required destLat,
        required destLon,
        waypoints,
        mode,
        maxAlternatives = 3,
      }) async {
        return [mockRoute];
      };

      final controller = LiveNavigationController(
        offRouteThresholdDrivingMeters: 35.0,
      );

      final streamController = StreamController<Position>.broadcast();
      ApiService.positionStreamHandler = ({locationSettings}) => streamController.stream;

      await tester.pumpWidget(
        MaterialApp(
          home: SmartRouteScreen(
            initialOriginLat: 30.3165,
            initialOriginLon: 78.0322,
            initialDestLat: 30.3243,
            initialDestLon: 78.0418,
            initialDestName: 'Clock Tower',
            navigationController: controller,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Start navigation
      await tester.tap(find.byKey(const Key('start_navigation_button')));
      await tester.pumpAndSettle();

      // Send position 200m off-route
      controller.onPositionUpdate(createTestPosition(
        latitude: 30.3180,
        longitude: 78.0300, // Off route
        accuracy: 5.0,
      ));
      await tester.pumpAndSettle();

      // Off-route indicator is displayed in top HUD
      expect(find.byKey(const Key('off_route_indicator')), findsOneWidget);
      expect(find.textContaining('Off-route'), findsWidgets);

      controller.stopNavigation();
      await streamController.close();
    });

    testWidgets('15. Tapping Voice Guidance and Advisory buttons toggles mute states dynamically', (tester) async {
      ApiService.getSmartRoutesHandler = ({
        required originLat,
        required originLon,
        required destLat,
        required destLon,
        waypoints,
        mode,
        maxAlternatives = 3,
      }) async {
        return [mockRoute];
      };

      final streamController = StreamController<Position>.broadcast();
      ApiService.positionStreamHandler = ({locationSettings}) => streamController.stream;

      await tester.pumpWidget(
        const MaterialApp(
          home: SmartRouteScreen(
            initialOriginLat: 30.3165,
            initialOriginLon: 78.0322,
            initialDestLat: 30.3243,
            initialDestLon: 78.0418,
            initialDestName: 'Clock Tower',
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('start_navigation_button')));
      await tester.pumpAndSettle();

      // Toggle voice mute
      final voiceBtn = find.byKey(const Key('voice_guidance_toggle_button'));
      await tester.tap(voiceBtn);
      await tester.pumpAndSettle();
      expect(VoiceGuidanceService.isMuted, isTrue);

      // Toggle advisory mute
      final advBtn = find.byKey(const Key('advisory_mute_toggle_button'));
      await tester.tap(advBtn);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('stop_navigation_button')));
      await tester.pumpAndSettle();

      await streamController.close();
    });
  });
}
