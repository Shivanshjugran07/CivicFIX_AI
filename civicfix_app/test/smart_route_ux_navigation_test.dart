import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:flutter_map/flutter_map.dart';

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
    ApiService.searchDestinationsHandler = null;
    ApiService.getNearbyEmergencyPlacesHandler = null;
    ApiService.getNearbyCityPlacesHandler = null;
    ApiService.getWeatherHandler = null;
    ApiService.positionStreamHandler = null;
    ApiService.lastNearbyComplaints = [];
    VoiceGuidanceService.resetForTest();
  });

  const mockStepsPrimary = [
    SmartRouteStep(
      instruction: 'Head east on Rajpur Road toward Clock Tower circle for a scenic city drive',
      name: 'Rajpur Road',
      distanceMeters: 450.0,
      durationSeconds: 65.0,
      maneuverType: 'depart',
      maneuverModifier: '',
    ),
    SmartRouteStep(
      instruction: 'Turn slight right onto Subhash Road at the central junction',
      name: 'Subhash Road',
      distanceMeters: 650.0,
      durationSeconds: 95.0,
      maneuverType: 'turn',
      maneuverModifier: 'right',
    ),
    SmartRouteStep(
      instruction: 'Arrive at Clock Tower',
      name: 'Clock Tower',
      distanceMeters: 187.5,
      durationSeconds: 15.0,
      maneuverType: 'arrive',
      maneuverModifier: '',
    ),
  ];

  const mockStepsAlternative = [
    SmartRouteStep(
      instruction: 'Head north on Circular Road',
      name: 'Circular Road',
      distanceMeters: 800.0,
      durationSeconds: 110.0,
      maneuverType: 'depart',
      maneuverModifier: '',
    ),
    SmartRouteStep(
      instruction: 'Arrive at Clock Tower',
      name: 'Clock Tower',
      distanceMeters: 600.0,
      durationSeconds: 80.0,
      maneuverType: 'arrive',
      maneuverModifier: '',
    ),
  ];

  final mockRoutePrimary = SmartRoute(
    id: 'route_primary_01',
    name: 'Rajpur Main Corridor',
    distanceMeters: 1287.5,
    durationSeconds: 175.0,
    coordinates: const [
      LatLng(30.3165, 78.0322),
      LatLng(30.3175, 78.0345),
      LatLng(30.3190, 78.0370),
      LatLng(30.3243, 78.0418),
    ],
    steps: mockStepsPrimary,
    isFastest: true,
    isShortest: false,
    isCivicSmart: true,
    civicScoreStatus: 'scored',
    civicRiskScore: 12.0,
    civicRiskLevel: 'Low',
    nearbyComplaintsCount: 1,
    categoryBreakdown: const {'Pothole / Road Damage': 1},
  );

  final mockRouteAlt = SmartRoute(
    id: 'route_alt_02',
    name: 'Subhash Bypass',
    distanceMeters: 1400.0,
    durationSeconds: 190.0,
    coordinates: const [
      LatLng(30.3165, 78.0322),
      LatLng(30.3200, 78.0360),
      LatLng(30.3243, 78.0418),
    ],
    steps: mockStepsAlternative,
    isFastest: false,
    isShortest: true,
    isCivicSmart: false,
    civicScoreStatus: 'scored',
    civicRiskScore: 28.0,
    civicRiskLevel: 'Moderate',
    nearbyComplaintsCount: 2,
    categoryBreakdown: const {'Pothole / Road Damage': 1, 'Waterlogging / Drainage': 1},
  );

  // =========================================================================
  // Major Change 1: Search & Weather Non-Overlap
  // =========================================================================
  group('Major Change 1 — Search Focus & Floating Overlay Non-Overlap', () {
    testWidgets('1. Focusing search suppresses floating weather chip and complaint cards', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      ApiService.getWeatherHandler = ({required lat, required lon, locationName, forceRefresh = false}) async {
        return WeatherInfo(
          isAvailable: true,
          status: 'ok',
          locationName: 'Dehradun',
          latitude: lat,
          longitude: lon,
          current: WeatherCurrent(
            time: DateTime.now().toIso8601String(),
            temperatureC: 24.5,
            apparentTemperatureC: 25.0,
            relativeHumidityPct: 55,
            precipitationMm: 0.0,
            rainMm: 0.0,
            condition: 'Clear Sky',
            icon: 'clear',
            windSpeedKmh: 8.0,
          ),
          totalForecastRainMm: 0.0,
        );
      };

      await tester.pumpWidget(
        const MaterialApp(
          home: SmartRouteScreen(
            initialOriginLat: 30.3165,
            initialOriginLon: 78.0322,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Tap weather toggle to show floating weather chip/card
      final weatherBtn = find.byKey(const Key('weather_toggle_button'));
      expect(weatherBtn, findsOneWidget);
      await tester.tap(weatherBtn);
      await tester.pumpAndSettle();

      // Weather card is now visible
      expect(find.byKey(const Key('weather_summary_card')), findsOneWidget);

      // Focus destination search field
      final searchField = find.byKey(const Key('smart_route_search_input'));
      expect(searchField, findsOneWidget);
      await tester.tap(searchField);
      await tester.pumpAndSettle();

      // Weather card must be cleanly hidden while search is active
      expect(find.byKey(const Key('weather_summary_card')), findsNothing);
    });

    testWidgets('2. Typing search query displays suggestions dropdown without overlap', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      ApiService.searchDestinationsHandler = (query, {proximityLat, proximityLon}) async {
        return [
          const DestinationPlace(
            title: 'Paltan Bazaar, Dehradun',
            subtitle: 'Commercial Market',
            latitude: 30.3200,
            longitude: 78.0400,
          ),
          const DestinationPlace(
            title: 'Pacific Mall, Dehradun',
            subtitle: 'Shopping Center',
            latitude: 30.3600,
            longitude: 78.0700,
          ),
        ];
      };

      await tester.pumpWidget(
        const MaterialApp(
          home: SmartRouteScreen(
            initialOriginLat: 30.3165,
            initialOriginLon: 78.0322,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final searchField = find.byKey(const Key('smart_route_search_input'));
      await tester.enterText(searchField, 'Paltan');
      await tester.pump(const Duration(milliseconds: 600)); // Debounce
      await tester.pumpAndSettle();

      expect(find.text('Paltan Bazaar, Dehradun'), findsOneWidget);
      expect(find.text('Pacific Mall, Dehradun'), findsOneWidget);
    });
  });

  // =========================================================================
  // Major Change 2: Dedicated Turn-by-Turn Directions View
  // =========================================================================
  group('Major Change 2 — Dedicated Route Steps & Maneuvers View', () {
    testWidgets('3. Tapping View Steps displays full dedicated directions view', (tester) async {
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
        return [mockRoutePrimary, mockRouteAlt];
      };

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

      // Tap "View Steps" action chip
      final stepsBtn = find.byKey(const Key('directions_action_button'));
      expect(stepsBtn, findsOneWidget);
      await tester.tap(stepsBtn);
      await tester.pumpAndSettle();

      // Directions sheet is rendered
      expect(find.byKey(const Key('steps_view_sheet')), findsOneWidget);
      expect(find.text('Turn-by-turn Directions'), findsOneWidget);

      // Verify all maneuver steps are present
      expect(find.textContaining('Rajpur Road'), findsWidgets);
      expect(find.textContaining('Subhash Road'), findsWidgets);
      expect(find.textContaining('Arrive at Clock Tower'), findsWidgets);

      // Back button closes steps view
      await tester.tap(find.text('Back'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('steps_view_sheet')), findsNothing);
    });

    testWidgets('4. Route switcher pills in steps view switch active maneuvers', (tester) async {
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
        return [mockRoutePrimary, mockRouteAlt];
      };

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

      // Open steps view
      await tester.tap(find.byKey(const Key('directions_action_button')));
      await tester.pumpAndSettle();

      // Initially shows primary route step
      expect(find.textContaining('Head east on Rajpur Road'), findsOneWidget);

      // Switch to alternative route pill
      final altPill = find.byKey(const Key('steps_route_pill_1'));
      expect(altPill, findsOneWidget);
      await tester.tap(altPill);
      await tester.pumpAndSettle();

      // Now shows alternative route step
      expect(find.textContaining('Head north on Circular Road'), findsOneWidget);
    });

    testWidgets('5. Empty steps state renders truthful notice without crashing', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final routeNoSteps = SmartRoute(
        id: 'route_no_steps',
        name: 'Direct Path',
        distanceMeters: 500.0,
        durationSeconds: 60.0,
        coordinates: const [LatLng(30.3165, 78.0322), LatLng(30.3190, 78.0350)],
        steps: const [],
        isCivicSmart: true,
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
        return [routeNoSteps];
      };

      await tester.pumpWidget(
        const MaterialApp(
          home: SmartRouteScreen(
            initialOriginLat: 30.3165,
            initialOriginLon: 78.0322,
            initialDestLat: 30.3190,
            initialDestLon: 78.0350,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('directions_action_button')));
      await tester.pumpAndSettle();

      expect(find.text('Turn-by-turn maneuvers not available from routing service for this segment.'), findsOneWidget);
    });
  });

  // =========================================================================
  // Major Change 3: Action Area Buttons (START, DIRECTIONS, SHARE, DETAILS, CALL, SAVE)
  // =========================================================================
  group('Major Change 3 — Route Action Buttons', () {
    testWidgets('6. Action Area displays all standard chips and omits CALL when phone is missing', (tester) async {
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
        return [mockRoutePrimary];
      };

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

      // Action Area chips
      expect(find.byKey(const Key('directions_action_button')), findsOneWidget);
      expect(find.byKey(const Key('share_route_action_button')), findsOneWidget);
      expect(find.byKey(const Key('destination_details_action_button')), findsOneWidget);
      expect(find.byKey(const Key('save_route_action_button')), findsOneWidget);
      expect(find.byKey(const Key('start_navigation_button')), findsOneWidget);

      // CALL button must NOT exist because destination has no phone number
      expect(find.byKey(const Key('call_destination_action_button')), findsNothing);
    });

    testWidgets('7. Details action chip opens destination details bottom sheet', (tester) async {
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
        return [mockRoutePrimary];
      };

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

      await tester.tap(find.byKey(const Key('destination_details_action_button')));
      await tester.pumpAndSettle();

      expect(find.text('Clock Tower'), findsWidgets);
      expect(find.text('Active Civic Hazards Along Corridor'), findsOneWidget);
      expect(find.text('Current Weather & Rain Forecast'), findsOneWidget);
      expect(find.text('Corridor Waterlogging Assessment'), findsOneWidget);
    });

    testWidgets('8. Save action chip toggles saved bookmark state and displays snackbar', (tester) async {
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
        return [mockRoutePrimary];
      };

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

      // Tap Save chip
      final saveBtn = find.byKey(const Key('save_route_action_button'));
      await tester.ensureVisible(saveBtn);
      await tester.tap(saveBtn);
      await tester.pumpAndSettle();

      expect(find.text('Route saved for quick access.'), findsOneWidget);
      expect(find.text('Saved'), findsOneWidget);

      // Wait for first snackbar to dismiss before tapping to unsave
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();

      // Tap again to unsave
      await tester.tap(saveBtn);
      await tester.pumpAndSettle();

      expect(find.text('Route removed from saved list.'), findsOneWidget);
      expect(find.text('Save'), findsOneWidget);
    });
  });

  // =========================================================================
  // Major Change 4: Google Maps-Style Route Preview & Polylines
  // =========================================================================
  group('Major Change 4 — Google Maps-Style Route Preview', () {
    testWidgets('9. Route preview sheet displays Destination Header with ETA and mode toggle', (tester) async {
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
        return [mockRoutePrimary, mockRouteAlt];
      };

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

      expect(find.text('Clock Tower'), findsWidgets);
      expect(find.textContaining('Arrive by'), findsOneWidget);
      expect(find.byKey(const Key('travel_mode_preview_toggle')), findsOneWidget);

      // Subheader shows available routes count
      expect(find.text('Available Routes (2)'), findsOneWidget);

      // Route cards show duration and civic risk level
      expect(find.text('Civic-Smart'), findsOneWidget);
      expect(find.text('Fastest'), findsOneWidget);
      expect(find.text('Shortest'), findsOneWidget);
    });

    testWidgets('10. Polylines render with Teal for selected and Slate for alternatives', (tester) async {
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
        return [mockRoutePrimary, mockRouteAlt];
      };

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

      final polylineFinder = find.byType(PolylineLayer);
      expect(polylineFinder, findsOneWidget);

      final polylineWidget = tester.widget<PolylineLayer>(polylineFinder);
      expect(polylineWidget.polylines.length, greaterThanOrEqualTo(2));

      // The selected route polyline has Teal color (0xFF0D9488)
      final hasTealSelected = polylineWidget.polylines.any((p) => p.color == const Color(0xFF0D9488));
      expect(hasTealSelected, isTrue);

      // The alternative route polyline has Slate color (0xFF64748B)
      final hasSlateAlt = polylineWidget.polylines.any((p) => p.color == const Color(0xFF64748B));
      expect(hasSlateAlt, isTrue);
    });
  });

  // =========================================================================
  // Major Change 5: Live Navigation Bottom HUD & Arrival Dialog
  // =========================================================================
  group('Major Change 5 — Live Navigation HUD & Arrival Flow', () {
    testWidgets('11. Live Navigation Bottom HUD contains Overview button and toggles camera mode', (tester) async {
      ApiService.getSmartRoutesHandler = ({
        required originLat,
        required originLon,
        required destLat,
        required destLon,
        waypoints,
        mode,
        maxAlternatives = 3,
      }) async {
        return [mockRoutePrimary];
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

      // Start navigation
      await tester.tap(find.byKey(const Key('start_navigation_button')));
      await tester.pumpAndSettle();

      // Overview button in bottom HUD
      final overviewBtn = find.byKey(const Key('overview_navigation_button'));
      expect(overviewBtn, findsOneWidget);

      // Tap Overview button
      await tester.tap(overviewBtn);
      await tester.pumpAndSettle();

      // Recenter button restores auto-center
      final recenterBtn = find.byKey(const Key('recenter_navigation_button'));
      expect(recenterBtn, findsOneWidget);
      await tester.tap(recenterBtn);
      await tester.pumpAndSettle();

      // Cleanly stop navigation
      await tester.tap(find.byKey(const Key('stop_navigation_button')));
      await tester.pumpAndSettle();

      await streamController.close();
    });

    testWidgets('12. Moving within 25m of destination triggers Arrival Dialog with summary', (tester) async {
      ApiService.getSmartRoutesHandler = ({
        required originLat,
        required originLon,
        required destLat,
        required destLon,
        waypoints,
        mode,
        maxAlternatives = 3,
      }) async {
        return [mockRoutePrimary];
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

      // Simulate GPS position right at destination (< 15 meters)
      controller.onPositionUpdate(createTestPosition(
        latitude: 30.3243,
        longitude: 78.0418,
        accuracy: 3.0,
      ));
      await tester.pumpAndSettle();

      // Arrival Dialog is displayed
      expect(find.text('You Have Arrived!'), findsOneWidget);
      expect(find.textContaining('Arrived at Clock Tower.'), findsOneWidget);
      expect(find.byKey(const Key('arrival_done_button')), findsOneWidget);

      // Tapping Done closes dialog and returns to preview
      await tester.tap(find.byKey(const Key('arrival_done_button')));
      await tester.pumpAndSettle();

      expect(find.text('You Have Arrived!'), findsNothing);
      expect(find.byKey(const Key('navigation_hud_top')), findsNothing);

      controller.stopNavigation();
      await streamController.close();
    });
  });
}
