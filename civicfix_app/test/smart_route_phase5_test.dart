import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

import 'package:civicfix_app/screens/smart_route_screen.dart';
import 'package:civicfix_app/api_service.dart';

void main() {
  setUp(() {
    ApiService.getSmartRoutesHandler = null;
    ApiService.searchDestinationsHandler = null;
    ApiService.getNearbyEmergencyPlacesHandler = null;
    ApiService.getNearbyCityPlacesHandler = null;
    ApiService.getWeatherHandler = null;
    ApiService.lastNearbyComplaints = [];
  });

  tearDown(() {
    ApiService.getSmartRoutesHandler = null;
    ApiService.searchDestinationsHandler = null;
    ApiService.getNearbyEmergencyPlacesHandler = null;
    ApiService.getNearbyCityPlacesHandler = null;
    ApiService.getWeatherHandler = null;
    ApiService.lastNearbyComplaints = [];
  });

  SmartRoute createMockRoute({
    String id = 'route_0',
    String name = 'Fastest & Shortest Route',
    double distance = 3500.0,
    double duration = 480.0,
    bool isCivicSmart = true,
    bool isFastest = true,
    bool isShortest = true,
  }) {
    return SmartRoute(
      id: id,
      name: name,
      distanceMeters: distance,
      durationSeconds: duration,
      coordinates: const [
        LatLng(30.3165, 78.0322),
        LatLng(30.3200, 78.0350),
        LatLng(30.3243, 78.0418),
      ],
      steps: const [
        SmartRouteStep(
          instruction: 'Head north on Rajpur Road',
          name: 'Rajpur Road',
          distanceMeters: 1500.0,
          durationSeconds: 200.0,
        ),
      ],
      isFastest: isFastest,
      isShortest: isShortest,
      isCivicSmart: isCivicSmart,
      civicRiskScore: 12.0,
      civicRiskLevel: 'Low',
      nearbyComplaintsCount: 1,
      categoryBreakdown: const {'Pothole': 1},
      recommendationReason: 'Low civic risk corridor.',
    );
  }

  group('Smart Route Phase 5 — City Assist & Essential Places Tests', () {
    testWidgets('1. Travel Mode Toggle changes between Driving and Walking Mode and recalculates route', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      String capturedMode = 'driving';

      ApiService.getSmartRoutesHandler = ({
        required double originLat,
        required double originLon,
        required double destLat,
        required double destLon,
        int maxAlternatives = 3,
        List<RouteWaypoint>? waypoints,
        String mode = 'driving',
      }) async {
        capturedMode = mode;
        return [
          createMockRoute(
            name: mode == 'walking' ? 'Walking Route' : 'Fastest & Shortest Route',
          ),
        ];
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
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));

      // Initial driving mode
      expect(capturedMode, equals('driving'));
      expect(find.byKey(const Key('travel_mode_badge')), findsOneWidget);
      expect(find.text('Driving Route'), findsOneWidget);

      // Toggle to walking mode
      final toggleFinder = find.byKey(const Key('travel_mode_toggle_button'));
      expect(toggleFinder, findsOneWidget);

      await tester.tap(toggleFinder);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));

      expect(capturedMode, equals('walking'));
      expect(find.text('Pedestrian Route'), findsOneWidget);
    });

    testWidgets('2. City Assist Button opens bottom sheet with 3 main tabs', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      ApiService.getNearbyCityPlacesHandler = ({
        required double lat,
        required double lon,
        required String category,
        int radiusMeters = 5000,
        int limit = 10,
        String? query,
      }) async {
        return [];
      };

      await tester.pumpWidget(
        const MaterialApp(
          home: SmartRouteScreen(
            initialOriginLat: 30.3165,
            initialOriginLon: 78.0322,
          ),
        ),
      );
      await tester.pump();

      final assistBtn = find.byKey(const Key('city_assist_button'));
      expect(assistBtn, findsOneWidget);

      await tester.tap(assistBtn);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.byKey(const Key('city_assist_sheet')), findsOneWidget);
      expect(find.text('City Assist & Essential Places'), findsOneWidget);
      expect(find.byKey(const Key('tab_essential_stops')), findsOneWidget);
      expect(find.byKey(const Key('tab_hungry_mode')), findsOneWidget);
      expect(find.byKey(const Key('tab_walk_explore')), findsOneWidget);
    });

    testWidgets('3. Essential Stops discovery returns provider-backed places with truthful details', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      String capturedCategory = '';

      ApiService.getNearbyCityPlacesHandler = ({
        required double lat,
        required double lon,
        required String category,
        int radiusMeters = 5000,
        int limit = 10,
        String? query,
      }) async {
        capturedCategory = category;
        return [
          const CityPlace(
            id: 'pharm_101',
            name: 'Apollo 24/7 Pharmacy',
            category: 'pharmacy',
            categoryLabel: 'Pharmacy',
            address: '56 Rajpur Road, Dehradun',
            latitude: 30.3210,
            longitude: 78.0350,
            distanceMeters: 350.0,
            phone: '+91 135 2555555',
            openingHours: '24 Hours',
            source: 'Geoapify Places',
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
      await tester.pump();

      await tester.tap(find.byKey(const Key('city_assist_button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      // Select Pharmacy chip
      final pharmChip = find.byKey(const Key('chip_cat_pharmacy'));
      expect(pharmChip, findsOneWidget);

      await tester.tap(pharmChip);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(capturedCategory, equals('pharmacy'));
      expect(find.text('Apollo 24/7 Pharmacy'), findsOneWidget);
      expect(find.text('56 Rajpur Road, Dehradun'), findsOneWidget);
      expect(find.text('350 m away'), findsOneWidget);
      expect(find.text('+91 135 2555555'), findsOneWidget);
      expect(find.text('24 Hours'), findsOneWidget);
      expect(find.textContaining('Source: Geoapify Places'), findsOneWidget);
      expect(find.textContaining('CivicFix does not guarantee live availability'), findsOneWidget);
    });

    testWidgets('4. Hungry Mode allows place search and displays restaurant results', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      String capturedCategory = '';
      String? capturedQuery;

      ApiService.getNearbyCityPlacesHandler = ({
        required double lat,
        required double lon,
        required String category,
        int radiusMeters = 5000,
        int limit = 10,
        String? query,
      }) async {
        capturedCategory = category;
        capturedQuery = query;
        if (query == 'pizza') {
          return [
            const CityPlace(
              id: 'rest_pizza_1',
              name: 'Woodfire Pizza Corner',
              category: 'restaurant',
              categoryLabel: 'Restaurant',
              address: 'Astley Hall, Dehradun',
              latitude: 30.3230,
              longitude: 78.0380,
              distanceMeters: 620.0,
              source: 'Geoapify Places',
            ),
          ];
        }
        return [
          const CityPlace(
            id: 'rest_general_1',
            name: 'City Dine Cafe',
            category: 'restaurant',
            categoryLabel: 'Restaurant',
            address: 'Paltan Bazar',
            latitude: 30.3180,
            longitude: 78.0330,
            distanceMeters: 200.0,
            source: 'Geoapify Places',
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
      await tester.pump();

      await tester.tap(find.byKey(const Key('city_assist_button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      // Tap Hungry Mode tab
      await tester.tap(find.byKey(const Key('tab_hungry_mode')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(capturedCategory, equals('restaurant'));
      expect(find.byKey(const Key('city_places_search_input')), findsOneWidget);

      // Search for "pizza"
      await tester.enterText(find.byKey(const Key('city_places_search_input')), 'pizza');
      await tester.tap(find.byKey(const Key('city_places_search_button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(capturedQuery, equals('pizza'));
      expect(find.text('Woodfire Pizza Corner'), findsOneWidget);
    });

    testWidgets('5. Navigation Action "Go Here" sets destination and calculates route', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      double? routedDestLat;
      double? routedDestLon;

      ApiService.getNearbyCityPlacesHandler = ({
        required double lat,
        required double lon,
        required String category,
        int radiusMeters = 5000,
        int limit = 10,
        String? query,
      }) async {
        return [
          const CityPlace(
            id: 'fuel_target',
            name: 'HP Petrol Pump',
            category: 'fuel',
            categoryLabel: 'Petrol Station',
            address: 'Gandhi Road',
            latitude: 30.3190,
            longitude: 78.0340,
            distanceMeters: 250.0,
          ),
        ];
      };

      ApiService.getSmartRoutesHandler = ({
        required double originLat,
        required double originLon,
        required double destLat,
        required double destLon,
        int maxAlternatives = 3,
        List<RouteWaypoint>? waypoints,
        String mode = 'driving',
      }) async {
        routedDestLat = destLat;
        routedDestLon = destLon;
        return [createMockRoute()];
      };

      await tester.pumpWidget(
        const MaterialApp(
          home: SmartRouteScreen(
            initialOriginLat: 30.3165,
            initialOriginLon: 78.0322,
          ),
        ),
      );
      await tester.pump();

      await tester.tap(find.byKey(const Key('city_assist_button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      // Tap "Go Here"
      final goHereBtn = find.byKey(const Key('set_destination_button_fuel_target'));
      expect(goHereBtn, findsOneWidget);

      await tester.tap(goHereBtn);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));

      expect(routedDestLat, equals(30.3190));
      expect(routedDestLon, equals(78.0340));
    });

    testWidgets('6. Along My Route "Add Stop" adds intermediate waypoint, shows marker, and updates journey', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      List<RouteWaypoint>? receivedWaypoints;

      ApiService.getNearbyCityPlacesHandler = ({
        required double lat,
        required double lon,
        required String category,
        int radiusMeters = 5000,
        int limit = 10,
        String? query,
      }) async {
        return [
          const CityPlace(
            id: 'atm_stop',
            name: 'SBI ATM',
            category: 'atm',
            categoryLabel: 'ATM',
            address: 'Clock Tower Market',
            latitude: 30.3220,
            longitude: 78.0370,
            distanceMeters: 400.0,
          ),
        ];
      };

      ApiService.getSmartRoutesHandler = ({
        required double originLat,
        required double originLon,
        required double destLat,
        required double destLon,
        int maxAlternatives = 3,
        List<RouteWaypoint>? waypoints,
        String mode = 'driving',
      }) async {
        receivedWaypoints = waypoints;
        return [
          createMockRoute(
            name: (waypoints != null && waypoints.isNotEmpty)
                ? 'Multi-Stop Route (1 stop)'
                : 'Fastest Route',
          ),
        ];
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
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));

      // Open City Assist sheet
      await tester.tap(find.byKey(const Key('city_assist_button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      // Tap "Add Stop"
      final addStopBtn = find.byKey(const Key('add_waypoint_button_atm_stop'));
      expect(addStopBtn, findsOneWidget);

      await tester.tap(addStopBtn);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));

      // Verify route recalculation received intermediate waypoint
      expect(receivedWaypoints, isNotNull);
      expect(receivedWaypoints!.length, equals(1));
      expect(receivedWaypoints![0].name, equals('SBI ATM'));

      // Check Along My Route section is displayed
      expect(find.byKey(const Key('along_my_route_section')), findsOneWidget);
      expect(find.text('Along My Route Stops'), findsOneWidget);
      expect(find.byKey(const Key('waypoint_item_0')), findsOneWidget);
      expect(find.byKey(const Key('waypoint_marker_0')), findsOneWidget);
    });

    testWidgets('7. Removing an intermediate stop updates journey and preserves original destination', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      List<RouteWaypoint>? receivedWaypoints;
      double? finalDestLat;

      ApiService.getNearbyCityPlacesHandler = ({
        required double lat,
        required double lon,
        required String category,
        int radiusMeters = 5000,
        int limit = 10,
        String? query,
      }) async {
        return [
          const CityPlace(
            id: 'ev_stop',
            name: 'Tata EV Fast Charger',
            category: 'ev_charging',
            categoryLabel: 'EV Charging',
            address: 'Subhash Road',
            latitude: 30.3215,
            longitude: 78.0360,
            distanceMeters: 300.0,
          ),
        ];
      };

      ApiService.getSmartRoutesHandler = ({
        required double originLat,
        required double originLon,
        required double destLat,
        required double destLon,
        int maxAlternatives = 3,
        List<RouteWaypoint>? waypoints,
        String mode = 'driving',
      }) async {
        receivedWaypoints = waypoints;
        finalDestLat = destLat;
        return [createMockRoute()];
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
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));

      // Add stop
      await tester.tap(find.byKey(const Key('city_assist_button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      await tester.tap(find.byKey(const Key('add_waypoint_button_ev_stop')));
      await tester.pump();
      await tester.pump(const Duration(seconds: 3)); // dismiss SnackBar

      expect(find.byKey(const Key('waypoint_item_0')), findsOneWidget);

      // Now remove stop
      final removeBtn = find.byKey(const Key('remove_waypoint_0'));
      expect(removeBtn, findsOneWidget);
      await tester.ensureVisible(removeBtn);
      await tester.pumpAndSettle();

      await tester.tap(removeBtn);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));

      // Verify intermediate stops is now empty or null, but destination is preserved
      expect(receivedWaypoints, isNull);
      expect(finalDestLat, equals(30.3243));
      expect(find.byKey(const Key('waypoint_item_0')), findsNothing);
    });

    testWidgets('8. Empty search results displays friendly state without crashing', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      ApiService.getNearbyCityPlacesHandler = ({
        required double lat,
        required double lon,
        required String category,
        int radiusMeters = 5000,
        int limit = 10,
        String? query,
      }) async {
        return [];
      };

      await tester.pumpWidget(
        const MaterialApp(
          home: SmartRouteScreen(
            initialOriginLat: 30.3165,
            initialOriginLon: 78.0322,
          ),
        ),
      );
      await tester.pump();

      await tester.tap(find.byKey(const Key('city_assist_button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('No places found for this category nearby.'), findsOneWidget);
    });

    testWidgets('9. Places API failure displays error message and Retry button', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      int callAttempts = 0;

      ApiService.getNearbyCityPlacesHandler = ({
        required double lat,
        required double lon,
        required String category,
        int radiusMeters = 5000,
        int limit = 10,
        String? query,
      }) async {
        callAttempts++;
        if (callAttempts == 1) {
          throw Exception('Service unavailable');
        }
        return [
          const CityPlace(
            id: 'recovered_place',
            name: 'Central Parking',
            category: 'parking',
            categoryLabel: 'Parking',
            address: 'Main Road',
            latitude: 30.3170,
            longitude: 78.0330,
            distanceMeters: 100.0,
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
      await tester.pump();

      await tester.tap(find.byKey(const Key('city_assist_button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.byKey(const Key('city_places_retry_button')), findsOneWidget);

      // Tap Retry
      await tester.tap(find.byKey(const Key('city_places_retry_button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(callAttempts, equals(2));
      expect(find.text('Central Parking'), findsOneWidget);
    });
  });
}
