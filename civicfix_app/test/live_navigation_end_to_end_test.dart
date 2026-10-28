import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import 'package:civicfix_app/screens/smart_route_screen.dart';
import 'package:civicfix_app/api_service.dart';
import 'package:civicfix_app/core/services/live_navigation_service.dart';
import 'package:civicfix_app/core/services/voice_guidance_service.dart';

Position createTestGpsPosition({
  required double latitude,
  required double longitude,
  double accuracy = 5.0,
  double heading = 90.0,
  double speed = 8.0,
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
      instruction: 'Head north on Rajpur Road',
      name: 'Rajpur Road',
      distanceMeters: 300.0,
      durationSeconds: 45.0,
      maneuverType: 'depart',
      maneuverModifier: '',
    ),
    SmartRouteStep(
      instruction: 'Turn right onto Subhash Road',
      name: 'Subhash Road',
      distanceMeters: 400.0,
      durationSeconds: 60.0,
      maneuverType: 'turn',
      maneuverModifier: 'right',
    ),
    SmartRouteStep(
      instruction: 'Arrive at Clock Tower',
      name: 'Clock Tower',
      distanceMeters: 50.0,
      durationSeconds: 10.0,
      maneuverType: 'arrive',
      maneuverModifier: '',
    ),
  ];

  final mockRoute = SmartRoute(
    id: 'e2e_route_1',
    name: 'Via Rajpur Road',
    distanceMeters: 750.0,
    durationSeconds: 115.0,
    coordinates: const [
      LatLng(30.3165, 78.0322),
      LatLng(30.3195, 78.0322),
      LatLng(30.3195, 78.0362),
      LatLng(30.3200, 78.0362),
    ],
    steps: mockSteps,
    civicRiskScore: 10.0,
    civicRiskLevel: 'low',
    nearbyComplaintsCount: 0,
    isCivicSmart: true,
  );

  group('Complete End-to-End Live Navigation Test Suite', () {
    testWidgets('1. Start Navigation verifies origin GPS and launches Live Navigation HUD', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() => tester.view.resetPhysicalSize());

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
            initialDestLat: 30.3200,
            initialDestLon: 78.0362,
            initialDestName: 'Clock Tower',
          ),
        ),
      );
      await tester.pumpAndSettle();

      final startNavBtn = find.byKey(const Key('start_navigation_button'));
      expect(startNavBtn, findsOneWidget);

      await tester.tap(startNavBtn);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('navigation_hud_top')), findsOneWidget);
      expect(find.byKey(const Key('navigation_hud_bottom')), findsOneWidget);
      expect(find.text('Head north on Rajpur Road'), findsOneWidget);
      expect(find.byKey(const Key('stop_navigation_button')), findsOneWidget);

      await streamController.close();
    });

    testWidgets('2. Duplicate tap debounce blocks multiple concurrent navigation starts', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      int streamSubscriptionCount = 0;
      final streamController = StreamController<Position>.broadcast();
      ApiService.positionStreamHandler = ({locationSettings}) {
        streamSubscriptionCount++;
        return streamController.stream;
      };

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

      await tester.pumpWidget(
        const MaterialApp(
          home: SmartRouteScreen(
            initialOriginLat: 30.3165,
            initialOriginLon: 78.0322,
            initialDestLat: 30.3200,
            initialDestLon: 78.0362,
            initialDestName: 'Clock Tower',
          ),
        ),
      );
      await tester.pumpAndSettle();

      final startNavBtn = find.byKey(const Key('start_navigation_button'));
      // Rapid double-tap
      await tester.tap(startNavBtn);
      await tester.tap(startNavBtn);
      await tester.pumpAndSettle();

      // Only one subscription created
      expect(streamSubscriptionCount, equals(1));
      expect(find.byKey(const Key('navigation_hud_top')), findsOneWidget);

      await streamController.close();
    });

    test('3. GPS Stream lifecycle cleans up subscription when navigation is stopped', () async {
      final controller = LiveNavigationController();
      final streamController = StreamController<Position>.broadcast();
      ApiService.positionStreamHandler = ({locationSettings}) => streamController.stream;

      await controller.startNavigation(
        route: mockRoute,
        travelMode: 'driving',
        destination: const LatLng(30.3200, 78.0362),
        destinationName: 'Clock Tower',
      );

      expect(controller.isNavigating, isTrue);
      expect(streamController.hasListener, isTrue);

      controller.stopNavigation();

      expect(controller.isNavigating, isFalse);
      expect(streamController.hasListener, isFalse);

      controller.dispose();
      await streamController.close();
    });

    test('4. Progress updates decrease remaining distance and advance step maneuvers', () async {
      final controller = LiveNavigationController();
      final streamController = StreamController<Position>.broadcast();
      ApiService.positionStreamHandler = ({locationSettings}) => streamController.stream;

      final spoken = <String>[];
      VoiceGuidanceService.speakHandler = (text) async {
        spoken.add(text);
      };

      await controller.startNavigation(
        route: mockRoute,
        travelMode: 'driving',
        destination: const LatLng(30.3200, 78.0362),
        destinationName: 'Clock Tower',
        initialLat: 30.3165,
        initialLon: 78.0322,
      );

      // Initial announcement
      expect(spoken, contains('Head north on Rajpur Road'));

      // Move user 200m north along segment 1
      controller.onPositionUpdate(createTestGpsPosition(
        latitude: 30.3183,
        longitude: 78.0322,
      ));

      expect(controller.state.remainingDistanceMeters, lessThan(750.0));
      expect(controller.state.currentStepIndex, equals(0));

      // Move user to turn junction (300m north)
      controller.onPositionUpdate(createTestGpsPosition(
        latitude: 30.3195,
        longitude: 78.0322,
      ));

      // Step advances to Subhash Road
      expect(controller.state.currentStepIndex, equals(1));
      expect(controller.state.currentStep?.instruction, equals('Turn right onto Subhash Road'));

      controller.stopNavigation();
      await streamController.close();
    });

    test('5. Voice guidance deduplication prevents repeating the same maneuver key', () async {
      final controller = LiveNavigationController();
      final streamController = StreamController<Position>.broadcast();
      ApiService.positionStreamHandler = ({locationSettings}) => streamController.stream;

      final spoken = <String>[];
      VoiceGuidanceService.speakHandler = (text) async {
        spoken.add(text);
      };

      await controller.startNavigation(
        route: mockRoute,
        travelMode: 'driving',
        destination: const LatLng(30.3200, 78.0362),
        destinationName: 'Clock Tower',
      );

      spoken.clear();

      // Send 5 position fixes in the same 30m immediate zone
      for (int i = 0; i < 5; i++) {
        controller.onPositionUpdate(createTestGpsPosition(
          latitude: 30.3193 + (i * 0.00001),
          longitude: 78.0322,
        ));
      }

      // Instruction should only be spoken once, not 5 times
      final immediateSpeeches = spoken.where((s) => s.contains('Turn right onto Subhash Road')).toList();
      expect(immediateSpeeches.length, equals(1));

      controller.stopNavigation();
      await streamController.close();
    });

    test('6. Off-route detection triggers automatic dynamic rerouting after 3 consecutive fixes', () async {
      bool rerouteCalled = false;
      ApiService.getSmartRoutesHandler = ({
        required originLat,
        required originLon,
        required destLat,
        required destLon,
        waypoints,
        mode,
        maxAlternatives = 3,
      }) async {
        rerouteCalled = true;
        return [
          SmartRoute(
            id: 'rerouted_route',
            name: 'Via Alternative Bypass',
            distanceMeters: 900.0,
            durationSeconds: 140.0,
            coordinates: const [
              LatLng(30.3175, 78.0400),
              LatLng(30.3200, 78.0362),
            ],
            steps: const [
              SmartRouteStep(
                instruction: 'Head west toward Clock Tower',
                name: 'Bypass Road',
                distanceMeters: 900.0,
                durationSeconds: 140.0,
                maneuverType: 'depart',
                maneuverModifier: '',
              ),
            ],
            civicRiskScore: 5.0,
            civicRiskLevel: 'low',
            nearbyComplaintsCount: 0,
            isCivicSmart: true,
          ),
        ];
      };

      final controller = LiveNavigationController(
        offRouteThresholdDrivingMeters: 35.0,
        sustainedOffRouteCountThreshold: 3,
        rerouteCooldownDuration: Duration.zero,
      );

      final streamController = StreamController<Position>.broadcast();
      ApiService.positionStreamHandler = ({locationSettings}) => streamController.stream;

      await controller.startNavigation(
        route: mockRoute,
        travelMode: 'driving',
        destination: const LatLng(30.3200, 78.0362),
        destinationName: 'Clock Tower',
      );

      // 3 fixes 300m off-route
      controller.onPositionUpdate(createTestGpsPosition(latitude: 30.3175, longitude: 78.0400));
      expect(controller.state.consecutiveOffRouteCount, equals(1));
      expect(controller.state.isOffRoute, isTrue);

      controller.onPositionUpdate(createTestGpsPosition(latitude: 30.3175, longitude: 78.0400));
      expect(controller.state.consecutiveOffRouteCount, equals(2));

      controller.onPositionUpdate(createTestGpsPosition(latitude: 30.3175, longitude: 78.0400));

      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(rerouteCalled, isTrue);
      expect(controller.currentRoute?.id, equals('rerouted_route'));
      expect(controller.state.status, equals(NavigationSessionStatus.navigating));
      expect(controller.state.isOffRoute, isFalse);

      controller.stopNavigation();
      await streamController.close();
    });

    testWidgets('7. Destination arrival stops GPS stream, announces arrival, and triggers arrival UI', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final spoken = <String>[];
      VoiceGuidanceService.speakHandler = (text) async {
        spoken.add(text);
      };

      final controller = LiveNavigationController(arrivalDistanceMeters: 25.0);
      final streamController = StreamController<Position>.broadcast();
      ApiService.positionStreamHandler = ({locationSettings}) => streamController.stream;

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

      await tester.pumpWidget(
        MaterialApp(
          home: SmartRouteScreen(
            initialOriginLat: 30.3165,
            initialOriginLon: 78.0322,
            initialDestLat: 30.3200,
            initialDestLon: 78.0362,
            initialDestName: 'Clock Tower',
            navigationController: controller,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('start_navigation_button')));
      await tester.pumpAndSettle();

      // Send GPS position 10m from destination
      controller.onPositionUpdate(createTestGpsPosition(
        latitude: 30.3200,
        longitude: 78.0362,
      ));
      await tester.pumpAndSettle();

      expect(controller.state.status, equals(NavigationSessionStatus.arrived));
      expect(spoken, contains('You have arrived at your destination.'));
      expect(find.text('You Have Arrived!'), findsOneWidget);
      expect(find.byKey(const Key('arrival_done_button')), findsOneWidget);
      expect(find.byKey(const Key('arrival_new_route_button')), findsOneWidget);

      // Verify Start New Route button clears route and dismisses dialog
      await tester.tap(find.byKey(const Key('arrival_new_route_button')));
      await tester.pumpAndSettle();

      expect(find.text('You Have Arrived!'), findsNothing);
      expect(find.byKey(const Key('navigation_hud_top')), findsNothing);

      await streamController.close();
    });

    test('8. Changing travel mode during navigation triggers dynamic recalculation', () async {
      String requestedMode = '';
      ApiService.getSmartRoutesHandler = ({
        required originLat,
        required originLon,
        required destLat,
        required destLon,
        waypoints,
        mode,
        maxAlternatives = 3,
      }) async {
        requestedMode = mode;
        return [mockRoute];
      };

      final controller = LiveNavigationController();
      final streamController = StreamController<Position>.broadcast();
      ApiService.positionStreamHandler = ({locationSettings}) => streamController.stream;

      await controller.startNavigation(
        route: mockRoute,
        travelMode: 'driving',
        destination: const LatLng(30.3200, 78.0362),
        destinationName: 'Clock Tower',
      );

      expect(controller.travelMode, equals('driving'));

      // Switch to walking
      final success = await controller.changeTravelMode('walking');
      expect(success, isTrue);
      expect(controller.travelMode, equals('walking'));
      expect(requestedMode, equals('walking'));

      controller.stopNavigation();
      await streamController.close();
    });

    test('9. Rerouting preserves unvisited stops and excludes visited intermediate waypoints', () async {
      List<RouteWaypoint>? passedWaypoints;
      ApiService.getSmartRoutesHandler = ({
        required originLat,
        required originLon,
        required destLat,
        required destLon,
        waypoints,
        mode,
        maxAlternatives = 3,
      }) async {
        passedWaypoints = waypoints;
        return [mockRoute];
      };

      final controller = LiveNavigationController(
        offRouteThresholdDrivingMeters: 30.0,
        sustainedOffRouteCountThreshold: 2,
        rerouteCooldownDuration: Duration.zero,
      );

      final streamController = StreamController<Position>.broadcast();
      ApiService.positionStreamHandler = ({locationSettings}) => streamController.stream;

      const stop1 = RouteWaypoint(latitude: 30.3170, longitude: 78.0322, name: 'Visited Stop');
      const stop2 = RouteWaypoint(latitude: 30.3190, longitude: 78.0350, name: 'Unvisited Stop');

      await controller.startNavigation(
        route: mockRoute,
        travelMode: 'driving',
        destination: const LatLng(30.3200, 78.0362),
        destinationName: 'Clock Tower',
        waypoints: [stop1, stop2],
      );

      // Visit stop 1 (< 60m away)
      controller.onPositionUpdate(createTestGpsPosition(latitude: 30.3170, longitude: 78.0322));

      // Drift off-route twice 400m away
      controller.onPositionUpdate(createTestGpsPosition(latitude: 30.3100, longitude: 78.0400));
      controller.onPositionUpdate(createTestGpsPosition(latitude: 30.3100, longitude: 78.0400));

      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(passedWaypoints, isNotNull);
      expect(passedWaypoints!.length, equals(1));
      expect(passedWaypoints!.first.name, equals('Unvisited Stop'));

      controller.stopNavigation();
      await streamController.close();
    });

    test('10. Reroute failure preserves previous route and sets informative status message', () async {
      ApiService.getSmartRoutesHandler = ({
        required originLat,
        required originLon,
        required destLat,
        required destLon,
        waypoints,
        mode,
        maxAlternatives = 3,
      }) async {
        throw Exception('Upstream network timeout');
      };

      final controller = LiveNavigationController(
        offRouteThresholdDrivingMeters: 30.0,
        sustainedOffRouteCountThreshold: 2,
        rerouteCooldownDuration: Duration.zero,
      );

      final streamController = StreamController<Position>.broadcast();
      ApiService.positionStreamHandler = ({locationSettings}) => streamController.stream;

      await controller.startNavigation(
        route: mockRoute,
        travelMode: 'driving',
        destination: const LatLng(30.3200, 78.0362),
        destinationName: 'Clock Tower',
      );

      // Trigger reroute
      await controller.triggerReroute(30.3100, 78.0400);

      // Previous route preserved without crashing
      expect(controller.currentRoute?.id, equals('e2e_route_1'));
      expect(controller.state.statusMessage, contains('Rerouting unavailable. Continuing on previous route.'));

      controller.stopNavigation();
      await streamController.close();
    });
  });
}
