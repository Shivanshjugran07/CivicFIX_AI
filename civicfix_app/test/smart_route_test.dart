import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import 'package:civicfix_app/main.dart';
import 'package:civicfix_app/api_service.dart';
import 'package:civicfix_app/core/services/emergency_platform_service.dart';
import 'package:civicfix_app/screens/smart_route_screen.dart';

void main() {
  setUp(() {
    ApiService.getSmartRoutesHandler = null;
    ApiService.searchDestinationsHandler = null;
    ApiService.getNearbyEmergencyPlacesHandler = null;
    ApiService.lastNearbyComplaints = [];
    EmergencyPlatformService.onDialOverride = null;
    EmergencyPlatformService.onShareOverride = null;
  });

  tearDown(() {
    ApiService.getSmartRoutesHandler = null;
    ApiService.searchDestinationsHandler = null;
    ApiService.getNearbyEmergencyPlacesHandler = null;
    ApiService.lastNearbyComplaints = [];
    EmergencyPlatformService.onDialOverride = null;
    EmergencyPlatformService.onShareOverride = null;
  });

  group('Smart Route Phase 1 — Quick Action & Entry Point Tests', () {
    testWidgets('1. Smart Route Quick Action is visible and active on CitizenHomeScreen', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(
        const MaterialApp(
          home: HomeScreen(),
        ),
      );
      await tester.pump();

      // Find Smart Route Quick Action
      final smartRouteFinder = find.text('Smart Route');
      expect(smartRouteFinder, findsOneWidget);

      final iconFinder = find.byIcon(Icons.alt_route_rounded);
      expect(iconFinder, findsOneWidget);

      // Verify it does NOT have "coming soon" semantics
      expect(find.text('Smart Route, Coming soon'), findsNothing);
    });

    testWidgets('2. Tapping Smart Route Quick Action navigates to SmartRouteScreen', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(
        const MaterialApp(
          home: HomeScreen(),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Tap Smart Route Quick Action
      await tester.tap(find.text('Smart Route'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));

      expect(find.byType(SmartRouteScreen), findsOneWidget);
      expect(find.byKey(const Key('smart_route_search_input')), findsOneWidget);
    });
  });

  group('Smart Route Phase 1 & 2 — Map Screen, Routing, & Civic Intelligence Tests', () {
    testWidgets('3. SmartRouteScreen renders map, search field, and recenter button', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(
        const MaterialApp(
          home: SmartRouteScreen(
            initialOriginLat: 30.3165,
            initialOriginLon: 78.0322,
          ),
        ),
      );
      await tester.pump();

      expect(find.byType(FlutterMap), findsOneWidget);
      expect(find.byType(TileLayer), findsOneWidget);
      expect(find.byKey(const Key('smart_route_search_input')), findsOneWidget);
      expect(find.byIcon(Icons.my_location_rounded), findsWidgets);
    });

    testWidgets('4. Destination search triggers API and displays selectable results', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      ApiService.searchDestinationsHandler = (query, {proximityLat, proximityLon}) async {
        return [
          const DestinationPlace(
            title: 'Clock Tower',
            subtitle: 'Chakrata Road, Dehradun',
            latitude: 30.3243,
            longitude: 78.0418,
            distanceMeters: 1400.0,
          ),
          const DestinationPlace(
            title: 'ISBT Dehradun',
            subtitle: 'Haridwar Bypass Road, Dehradun',
            latitude: 30.2882,
            longitude: 78.0075,
            distanceMeters: 4200.0,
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

      // Enter search text
      await tester.enterText(find.byKey(const Key('smart_route_search_input')), 'Clock');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('search_results_list')), findsOneWidget);
      expect(find.text('Clock Tower'), findsOneWidget);
      expect(find.text('ISBT Dehradun'), findsOneWidget);
    });

    testWidgets('5. Selecting a destination triggers route calculation and displays Phase 2 recommendation', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final mockRoutes = [
        const SmartRoute(
          id: 'route_0',
          name: 'Fastest Route',
          distanceMeters: 3400.0,
          durationSeconds: 380.0,
          coordinates: [
            LatLng(30.3165, 78.0322),
            LatLng(30.3200, 78.0370),
            LatLng(30.3243, 78.0418),
          ],
          steps: [
            SmartRouteStep(
              instruction: 'Head out on Gandhi Road',
              name: 'Gandhi Road',
              distanceMeters: 1400.0,
              durationSeconds: 160.0,
              maneuverType: 'depart',
            ),
          ],
          isFastest: true,
          isShortest: false,
          isCivicSmart: true,
          civicRiskScore: 0.0,
          civicRiskLevel: 'Low',
          nearbyComplaintsCount: 0,
          recommendationReason: 'Fastest route has the lowest civic risk score.',
        ),
        const SmartRoute(
          id: 'route_1',
          name: 'Shortest Route',
          distanceMeters: 3100.0,
          durationSeconds: 460.0,
          coordinates: [
            LatLng(30.3165, 78.0322),
            LatLng(30.3180, 78.0350),
            LatLng(30.3243, 78.0418),
          ],
          steps: [],
          isFastest: false,
          isShortest: true,
          isCivicSmart: false,
          civicRiskScore: 25.0,
          civicRiskLevel: 'Moderate',
          nearbyComplaintsCount: 2,
        ),
      ];

      ApiService.getSmartRoutesHandler = ({
        required originLat,
        required originLon,
        required destLat,
        required destLon,
        maxAlternatives = 3,
      }) async {
        return mockRoutes;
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

      // Comparison Header
      expect(find.text('Available Routes (2)'), findsOneWidget);

      // Route Badges
      expect(find.text('Fastest'), findsOneWidget);
      expect(find.text('Shortest'), findsOneWidget);

      // Phase 2 Civic-Smart Recommendation Card & Badges
      expect(find.text('Civic-Smart Recommendation'), findsOneWidget);
      expect(find.text('Civic-Smart'), findsOneWidget);
      expect(find.text('Fastest route has the lowest civic risk score.'), findsOneWidget);

      // Polyline layer renders routes
      expect(find.byType(PolylineLayer), findsOneWidget);
    });

    testWidgets('6. Tapping alternative route switches selection and view steps displays maneuvers', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final mockRoutes = [
        const SmartRoute(
          id: 'route_0',
          name: 'Fastest Route',
          distanceMeters: 3400.0,
          durationSeconds: 380.0,
          coordinates: [LatLng(30.3165, 78.0322), LatLng(30.3243, 78.0418)],
          steps: [
            SmartRouteStep(
              instruction: 'Head out on Gandhi Road',
              name: 'Gandhi Road',
              distanceMeters: 1400.0,
              durationSeconds: 160.0,
              maneuverType: 'depart',
            ),
          ],
          isFastest: true,
          isShortest: false,
          isCivicSmart: true,
        ),
        const SmartRoute(
          id: 'route_1',
          name: 'Shortest Route',
          distanceMeters: 3100.0,
          durationSeconds: 460.0,
          coordinates: [LatLng(30.3165, 78.0322), LatLng(30.3243, 78.0418)],
          steps: [
            SmartRouteStep(
              instruction: 'Turn right onto Subhash Road',
              name: 'Subhash Road',
              distanceMeters: 3100.0,
              durationSeconds: 460.0,
              maneuverType: 'turn',
              maneuverModifier: 'right',
            ),
          ],
          isFastest: false,
          isShortest: true,
          isCivicSmart: false,
        ),
      ];

      ApiService.getSmartRoutesHandler = ({
        required originLat,
        required originLon,
        required destLat,
        required destLon,
        maxAlternatives = 3,
      }) async {
        return mockRoutes;
      };

      await tester.pumpWidget(
        const MaterialApp(
          home: SmartRouteScreen(
            initialOriginLat: 30.3165,
            initialOriginLon: 78.0322,
            initialDestLat: 30.3243,
            initialDestLon: 78.0418,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Tap "View Steps"
      await tester.tap(find.text('View Steps'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('route_steps_list')), findsOneWidget);
      expect(find.text('Head out on Gandhi Road'), findsOneWidget);

      // Select second route (Shortest)
      await tester.tap(find.text('Shortest'));
      await tester.pumpAndSettle();

      // Maneuvers update for selected route
      expect(find.text('Turn right onto Subhash Road'), findsOneWidget);
    });

    testWidgets('7. Route error displays truthful error card with Retry action and no fake data', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      ApiService.getSmartRoutesHandler = ({
        required originLat,
        required originLon,
        required destLat,
        required destLon,
        maxAlternatives = 3,
      }) async {
        throw Exception('No drivable route found between the specified origin and destination.');
      };

      await tester.pumpWidget(
        const MaterialApp(
          home: SmartRouteScreen(
            initialOriginLat: 30.3165,
            initialOriginLon: 78.0322,
            initialDestLat: 30.3243,
            initialDestLon: 78.0418,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('No drivable route found between the specified origin and destination.'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
      expect(find.byType(PolylineLayer), findsNothing);
    });

    test('8. Correct conversion of GeoJSON [lon, lat] coordinates into LatLng(lat, lon)', () {
      final rawRouteJson = {
        'id': 'route_0',
        'name': 'Standard Route',
        'distance_meters': 2500.0,
        'duration_seconds': 300.0,
        'geometry': {
          'type': 'LineString',
          'coordinates': [
            [78.0322, 30.3165], // [lon, lat]
            [78.0400, 30.3200],
            [78.0500, 30.3250],
          ],
        },
        'steps': [],
        'is_fastest': true,
        'is_shortest': true,
        'is_civic_smart': true,
        'civic_scoring': {
          'risk_score': 15.0,
          'risk_level': 'Low',
          'nearby_complaints_count': 1,
          'category_breakdown': {'Pothole / Road Damage': 1},
        },
      };

      final parsed = SmartRoute.fromJson(rawRouteJson);

      // Verify coordinate conversion
      expect(parsed.coordinates.length, 3);
      expect(parsed.coordinates[0].latitude, 30.3165);
      expect(parsed.coordinates[0].longitude, 78.0322);
      expect(parsed.coordinates[1].latitude, 30.3200);
      expect(parsed.coordinates[1].longitude, 78.0400);
      expect(parsed.coordinates[2].latitude, 30.3250);
      expect(parsed.coordinates[2].longitude, 78.0500);

      // Verify Phase 2 civic scoring fields
      expect(parsed.civicRiskScore, 15.0);
      expect(parsed.civicRiskLevel, 'Low');
      expect(parsed.nearbyComplaintsCount, 1);
      expect(parsed.categoryBreakdown['Pothole / Road Damage'], 1);

      // Verify formatted strings
      expect(parsed.formattedDistance, '2.5 km');
      expect(parsed.formattedDuration, '5 min');
    });

    testWidgets('9. Eligible complaint map markers rendered and tapping opens complaint detail card', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      // Prepopulate lastNearbyComplaints with real eligible complaint
      ApiService.lastNearbyComplaints = [
        Complaint(
          id: 'COMP-101',
          category: 'Pothole / Road Damage',
          severity: 'High',
          status: 'In Progress',
          location: 'Gandhi Road near Market',
          latitude: 30.3180,
          longitude: 78.0340,
          roadDamageScore: 82,
        ),
      ];

      final mockRoutes = [
        const SmartRoute(
          id: 'route_0',
          name: 'Standard Route',
          distanceMeters: 2000.0,
          durationSeconds: 240.0,
          coordinates: [LatLng(30.3165, 78.0322), LatLng(30.3243, 78.0418)],
          steps: [],
          isCivicSmart: true,
          civicRiskScore: 35.0,
          civicRiskLevel: 'Moderate',
          nearbyComplaintsCount: 1,
          categoryBreakdown: {'Pothole / Road Damage': 1},
        ),
      ];

      ApiService.getSmartRoutesHandler = ({
        required originLat,
        required originLon,
        required destLat,
        required destLon,
        maxAlternatives = 3,
      }) async {
        return mockRoutes;
      };

      await tester.pumpWidget(
        const MaterialApp(
          home: SmartRouteScreen(
            initialOriginLat: 30.3165,
            initialOriginLon: 78.0322,
            initialDestLat: 30.3243,
            initialDestLon: 78.0418,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Verify warning icon marker is present on map
      final markerFinder = find.byIcon(Icons.warning_amber_rounded);
      expect(markerFinder, findsOneWidget);

      // Tap marker to open detail card
      await tester.tap(markerFinder);
      await tester.pumpAndSettle();

      // Verify detail card contents
      expect(find.text('Pothole / Road Damage'), findsWidgets);
      expect(find.text('Severity: High'), findsOneWidget);
      expect(find.text('Status: In Progress'), findsOneWidget);
      expect(find.text('Damage: 82/100'), findsOneWidget);
      expect(find.text('Gandhi Road near Market'), findsOneWidget);

      // Close detail card
      final closeIcon = find.byKey(const Key('complaint_detail_close_button'));
      await tester.tap(closeIcon);
      await tester.pumpAndSettle();

      // Detail card is dismissed
      expect(find.text('Damage: 82/100'), findsNothing);
    });

    testWidgets('10. Resolved and Rejected complaints are excluded by isEligibleCivicComplaint', (tester) async {
      final resolvedComplaint = Complaint(
        id: 'C-RES',
        category: 'Pothole',
        severity: 'Medium',
        status: 'Resolved',
        location: 'Sector 5',
        latitude: 30.31,
        longitude: 78.03,
      );
      final rejectedComplaint = Complaint(
        id: 'C-REJ',
        category: 'Pothole',
        severity: 'Low',
        status: 'Rejected',
        location: 'Sector 6',
        latitude: 30.32,
        longitude: 78.04,
      );
      final activeComplaint = Complaint(
        id: 'C-ACT',
        category: 'Pothole',
        severity: 'High',
        status: 'In Progress',
        location: 'Sector 7',
        latitude: 30.33,
        longitude: 78.05,
      );
      final invalidCoordsComplaint = Complaint(
        id: 'C-INV',
        category: 'Pothole',
        severity: 'High',
        status: 'Submitted',
        location: 'Sector 8',
        latitude: null,
        longitude: null,
      );

      expect(ApiService.isEligibleCivicComplaint(resolvedComplaint), isFalse);
      expect(ApiService.isEligibleCivicComplaint(rejectedComplaint), isFalse);
      expect(ApiService.isEligibleCivicComplaint(invalidCoordsComplaint), isFalse);
      expect(ApiService.isEligibleCivicComplaint(activeComplaint), isTrue);
    });

    testWidgets('11. Single route fallback displays truthful notice', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final mockRoutes = [
        const SmartRoute(
          id: 'route_0',
          name: 'Standard Route',
          distanceMeters: 1800.0,
          durationSeconds: 220.0,
          coordinates: [LatLng(30.3165, 78.0322), LatLng(30.3243, 78.0418)],
          steps: [],
          isCivicSmart: true,
          recommendationReason: 'Single driving corridor returned by routing provider; no alternative route was available.',
        ),
      ];

      ApiService.getSmartRoutesHandler = ({
        required originLat,
        required originLon,
        required destLat,
        required destLon,
        maxAlternatives = 3,
      }) async {
        return mockRoutes;
      };

      await tester.pumpWidget(
        const MaterialApp(
          home: SmartRouteScreen(
            initialOriginLat: 30.3165,
            initialOriginLon: 78.0322,
            initialDestLat: 30.3243,
            initialDestLon: 78.0418,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Route Details'), findsOneWidget);
      expect(
        find.text('OSRM returned only 1 driving corridor; no alternative route was available.'),
        findsOneWidget,
      );
    });
  });

  group('Smart Route Phase 3 — Safety & Emergency Intelligence Tests', () {
    testWidgets('12. Emergency SOS button opens Emergency & Safety Hub modal sheet', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      ApiService.getNearbyEmergencyPlacesHandler = ({
        required lat,
        required lon,
        required placeType,
        radiusMeters = 8000,
      }) async {
        return [
          const EmergencyPlace(
            name: 'City Civil Hospital',
            placeType: 'hospital',
            address: 'Court Road, Dehradun',
            latitude: 30.3200,
            longitude: 78.0350,
            distanceMeters: 650.0,
            phone: '+91-135-2651234',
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

      // Find SOS button on right action bar
      final sosButtonFinder = find.byKey(const Key('emergency_sos_button'));
      expect(sosButtonFinder, findsOneWidget);

      await tester.tap(sosButtonFinder);
      await tester.pumpAndSettle();

      // Check bottom sheet is open
      expect(find.byKey(const Key('emergency_safety_hub_sheet')), findsOneWidget);
      expect(find.text('Emergency & Safety Hub'), findsOneWidget);
      expect(find.text('Call 112 — National Emergency'), findsOneWidget);
      expect(find.byKey(const Key('call_112_button')), findsOneWidget);
      expect(find.byKey(const Key('emergency_tab_hospital')), findsOneWidget);
      expect(find.byKey(const Key('emergency_tab_police')), findsOneWidget);
      expect(find.text('City Civil Hospital'), findsOneWidget);
      expect(find.text('650 m away'), findsOneWidget);
      expect(find.text('Court Road, Dehradun'), findsOneWidget);
    });

    testWidgets('13. 112 Helpline button requires deliberate confirmation and launches platform dialer', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      String? dialedNumber;
      EmergencyPlatformService.onDialOverride = (number) async {
        dialedNumber = number;
        return true;
      };

      ApiService.getNearbyEmergencyPlacesHandler = ({
        required lat,
        required lon,
        required placeType,
        radiusMeters = 8000,
      }) async => [];

      await tester.pumpWidget(
        const MaterialApp(
          home: SmartRouteScreen(
            initialOriginLat: 30.3165,
            initialOriginLon: 78.0322,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Tap SOS button
      await tester.tap(find.byKey(const Key('emergency_sos_button')));
      await tester.pumpAndSettle();

      // Tap 112 button
      await tester.tap(find.byKey(const Key('call_112_button')));
      await tester.pumpAndSettle();

      // Verify confirmation dialog appears — no auto-dialing!
      expect(dialedNumber, isNull);
      expect(find.text('Call Emergency 112?'), findsOneWidget);
      expect(
        find.text(
          'This will open India’s 112 National Emergency Helpline in your device dialer. '
          'CivicFix never places calls automatically without your explicit confirmation.',
        ),
        findsOneWidget,
      );

      // Confirm dialer launch
      await tester.tap(find.byKey(const Key('confirm_dial_112_button')));
      await tester.pumpAndSettle();

      expect(dialedNumber, equals('112'));
    });

    testWidgets('14. Switching to Police tab queries police facilities and facility phone opens dialer confirmation', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      String? queriedType;
      String? dialedNumber;
      EmergencyPlatformService.onDialOverride = (number) async {
        dialedNumber = number;
        return true;
      };

      ApiService.getNearbyEmergencyPlacesHandler = ({
        required lat,
        required lon,
        required placeType,
        radiusMeters = 8000,
      }) async {
        queriedType = placeType;
        if (placeType == 'police') {
          return [
            const EmergencyPlace(
              name: 'Kotwali Police Station',
              placeType: 'police',
              address: 'Paltan Bazaar, Dehradun',
              latitude: 30.3250,
              longitude: 78.0400,
              distanceMeters: 1200.0,
              phone: '+91-135-2623456',
            ),
          ];
        }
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
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('emergency_sos_button')));
      await tester.pumpAndSettle();

      // Switch to Police tab
      await tester.tap(find.byKey(const Key('emergency_tab_police')));
      await tester.pumpAndSettle();

      expect(queriedType, equals('police'));
      expect(find.text('Kotwali Police Station'), findsOneWidget);
      expect(find.text('1.2 km away'), findsOneWidget);

      // Tap phone button
      final callButton = find.byKey(const Key('call_place_Kotwali Police Station'));
      expect(callButton, findsOneWidget);
      await tester.tap(callButton);
      await tester.pumpAndSettle();

      // Verify confirmation dialog
      expect(find.text('Call Kotwali Police Station?'), findsOneWidget);
      expect(dialedNumber, isNull);

      await tester.tap(find.byKey(const Key('confirm_dial_facility_button')));
      await tester.pumpAndSettle();

      expect(dialedNumber, equals('+91-135-2623456'));
    });

    testWidgets('15. Tapping Navigate Route on emergency facility sets destination and triggers routing', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      bool routeRequested = false;
      ApiService.getNearbyEmergencyPlacesHandler = ({
        required lat,
        required lon,
        required placeType,
        radiusMeters = 8000,
      }) async {
        return [
          const EmergencyPlace(
            name: 'Doon Government Hospital',
            placeType: 'hospital',
            address: 'Parade Ground, Dehradun',
            latitude: 30.3220,
            longitude: 78.0380,
            distanceMeters: 800.0,
          ),
        ];
      };

      ApiService.getSmartRoutesHandler = ({
        required originLat,
        required originLon,
        required destLat,
        required destLon,
        maxAlternatives = 3,
      }) async {
        routeRequested = true;
        return [
          const SmartRoute(
            id: 'route_hosp',
            name: 'Hospital Corridor',
            distanceMeters: 900.0,
            durationSeconds: 150.0,
            coordinates: [LatLng(30.3165, 78.0322), LatLng(30.3220, 78.0380)],
            steps: [],
            isCivicSmart: true,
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

      await tester.tap(find.byKey(const Key('emergency_sos_button')));
      await tester.pumpAndSettle();

      // Tap Navigate Route
      final navButton = find.byKey(const Key('navigate_place_Doon Government Hospital'));
      expect(navButton, findsOneWidget);
      await tester.tap(navButton);
      await tester.pumpAndSettle();

      // Hub should be closed and route should be calculated
      expect(find.byKey(const Key('emergency_safety_hub_sheet')), findsNothing);
      expect(routeRequested, isTrue);
      expect(find.text('Doon Government Hospital'), findsWidgets);
    });

    testWidgets('16. Night Safety Mode toggle enables streetlight halo and displays Night Safety Insights Card', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final mockRoutes = [
        const SmartRoute(
          id: 'route_0',
          name: 'Main Illumination Road',
          distanceMeters: 2200.0,
          durationSeconds: 310.0,
          coordinates: [LatLng(30.3165, 78.0322), LatLng(30.3243, 78.0418)],
          steps: [],
          isCivicSmart: true,
          categoryBreakdown: {'Street Light': 2},
        ),
      ];

      ApiService.getSmartRoutesHandler = ({
        required originLat,
        required originLon,
        required destLat,
        required destLon,
        maxAlternatives = 3,
      }) async {
        return mockRoutes;
      };

      await tester.pumpWidget(
        const MaterialApp(
          home: SmartRouteScreen(
            initialOriginLat: 30.3165,
            initialOriginLon: 78.0322,
            initialDestLat: 30.3243,
            initialDestLon: 78.0418,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Find Night Safety toggle button
      final nightToggle = find.byKey(const Key('night_safety_toggle_button'));
      expect(nightToggle, findsOneWidget);

      // If Night Safety Mode is not active by default, tap to activate. If already active, it is active.
      // We can inspect whether the card is already present or tap it.
      if (find.byKey(const Key('night_safety_insights_card')).evaluate().isEmpty) {
        await tester.tap(nightToggle);
        await tester.pumpAndSettle();
      }

      // Check for Night Safety Insights Card
      expect(find.byKey(const Key('night_safety_insights_card')), findsOneWidget);
      expect(find.text('Night Safety & Streetlight Intelligence'), findsOneWidget);
      expect(
        find.text('Streetlight alerts are citizen reports of non-working lights, not photometric illumination measurements. Route choice remains at your discretion.'),
        findsOneWidget,
      );
    });

    testWidgets('17. Consent-based Trip Sharing dialog shows data preview and privacy statement; Stop Sharing dismisses banner', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      String? sharedContent;
      EmergencyPlatformService.onShareOverride = (text, subject) async {
        sharedContent = text;
        return true;
      };

      final mockRoutes = [
        const SmartRoute(
          id: 'route_0',
          name: 'Rajpur Road Express',
          distanceMeters: 2500.0,
          durationSeconds: 360.0,
          coordinates: [LatLng(30.3165, 78.0322), LatLng(30.3243, 78.0418)],
          steps: [],
          isCivicSmart: true,
        ),
      ];

      ApiService.getSmartRoutesHandler = ({
        required originLat,
        required originLon,
        required destLat,
        required destLon,
        maxAlternatives = 3,
      }) async {
        return mockRoutes;
      };

      await tester.pumpWidget(
        const MaterialApp(
          home: SmartRouteScreen(
            initialOriginLat: 30.3165,
            initialOriginLon: 78.0322,
            initialDestLat: 30.3243,
            initialDestLon: 78.0418,
            initialDestName: 'Pacific Mall',
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Tap Trip Sharing button
      final shareButton = find.byKey(const Key('share_trip_button'));
      expect(shareButton, findsOneWidget);
      await tester.tap(shareButton);
      await tester.pumpAndSettle();

      // Verify Consent-based Share Dialog
      expect(find.byKey(const Key('share_trip_dialog')), findsOneWidget);
      expect(find.text('Consent-Based Trip Sharing'), findsOneWidget);
      expect(
        find.text('Your authentication tokens and passwords are never transmitted.'),
        findsOneWidget,
      );

      // Confirm sharing via apps
      await tester.tap(find.byKey(const Key('confirm_share_trip_button')));
      await tester.pumpAndSettle();

      expect(sharedContent, isNotNull);
      expect(sharedContent, contains('Pacific Mall'));
      expect(sharedContent, contains('Rajpur Road Express'));
      expect(sharedContent, contains('https://www.openstreetmap.org/'));

      // Active sharing banner must now be visible
      expect(find.byKey(const Key('trip_sharing_active_banner')), findsOneWidget);
      expect(find.text('Trip Sharing Active'), findsOneWidget);

      // Tap Stop Sharing
      await tester.tap(find.byKey(const Key('stop_sharing_button')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('trip_sharing_active_banner')), findsNothing);
    });
  });

  group('Smart Route Phase 4 — Weather & Waterlogging Intelligence Tests', () {
    testWidgets('18. Weather toggle button displays Weather Summary Card with temperature, rain, and attribution', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      const mockWeather = WeatherInfo(
        isAvailable: true,
        status: 'ok',
        locationName: 'Dehradun City',
        latitude: 30.3165,
        longitude: 78.0322,
        maxRainProbabilityPct: 70,
        totalForecastRainMm: 3.5,
        rainExpected: true,
        provider: 'Open-Meteo',
        license: 'CC BY 4.0',
        current: WeatherCurrent(
          time: '2026-10-27T16:00',
          temperatureC: 24.2,
          apparentTemperatureC: 25.0,
          relativeHumidityPct: 80,
          precipitationMm: 2.5,
          rainMm: 2.5,
          weatherCode: 63,
          condition: 'Moderate Rain',
          icon: 'rain_moderate',
          windSpeedKmh: 14.0,
          isDay: true,
          isRaining: true,
        ),
        forecastHourly: [
          WeatherForecastItem(
            time: '2026-10-27T16:00',
            temperatureC: 24.0,
            precipitationProbabilityPct: 70,
            precipitationMm: 2.0,
            rainMm: 2.0,
            weatherCode: 63,
            condition: 'Moderate Rain',
            icon: 'rain_moderate',
          ),
          WeatherForecastItem(
            time: '2026-10-27T17:00',
            temperatureC: 23.0,
            precipitationProbabilityPct: 60,
            precipitationMm: 1.5,
            rainMm: 1.5,
            weatherCode: 61,
            condition: 'Slight Rain',
            icon: 'rain_light',
          ),
        ],
      );

      ApiService.getWeatherHandler = ({
        required lat,
        required lon,
        locationName,
        forceRefresh = false,
      }) async {
        return mockWeather;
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

      // Tap weather toggle button on right side of map
      final weatherBtn = find.byKey(const Key('weather_toggle_button'));
      expect(weatherBtn, findsOneWidget);
      await tester.tap(weatherBtn);
      await tester.pumpAndSettle();

      // Verify Weather Summary Card is visible
      expect(find.byKey(const Key('weather_summary_card')), findsOneWidget);
      expect(find.text('24°C'), findsOneWidget);
      expect(find.text('Moderate Rain'), findsWidgets);
      expect(find.text('Rain: 2.5 mm'), findsOneWidget);
      expect(find.text('70% rain prob'), findsOneWidget);
      expect(find.text('14.0 km/h'), findsOneWidget);
      expect(find.textContaining('Open-Meteo'), findsWidgets);
    });

    testWidgets('19. Weather refresh control triggers forceRefresh and close button minimizes card', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      int fetchCount = 0;
      ApiService.getWeatherHandler = ({
        required lat,
        required lon,
        locationName,
        forceRefresh = false,
      }) async {
        fetchCount++;
        return const WeatherInfo(
          isAvailable: true,
          status: 'ok',
          locationName: 'Dehradun',
          latitude: 30.3165,
          longitude: 78.0322,
          current: WeatherCurrent(
            time: '2026-10-27T12:00',
            temperatureC: 26.0,
            apparentTemperatureC: 26.0,
            relativeHumidityPct: 60,
            precipitationMm: 0.0,
            rainMm: 0.0,
            weatherCode: 0,
            condition: 'Clear Sky',
            icon: 'clear',
            windSpeedKmh: 8.0,
            isDay: true,
            isRaining: false,
          ),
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

      // Open weather card
      await tester.tap(find.byKey(const Key('weather_toggle_button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('weather_summary_card')), findsOneWidget);
      expect(fetchCount, 1);

      // Tap refresh button
      await tester.tap(find.byKey(const Key('weather_refresh_button')));
      await tester.pumpAndSettle();
      expect(fetchCount, 2);

      // Tap close button
      await tester.tap(find.byKey(const Key('weather_close_button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('weather_summary_card')), findsNothing);
    });

    testWidgets('20. Weather error state shows truthful notice and retry button without breaking navigation', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      ApiService.getWeatherHandler = ({
        required lat,
        required lon,
        locationName,
        forceRefresh = false,
      }) async {
        return WeatherInfo.unavailable(
          message: 'Weather service request timed out.',
          lat: lat,
          lon: lon,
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

      // Open weather card
      await tester.tap(find.byKey(const Key('weather_toggle_button')));
      await tester.pumpAndSettle();

      // Verify truthful error notice and retry button
      expect(find.text('Weather service request timed out.'), findsOneWidget);
      expect(find.byKey(const Key('weather_retry_button')), findsOneWidget);

      // Map and search input remain fully functional
      expect(find.byKey(const Key('smart_route_search_input')), findsOneWidget);
    });

    testWidgets('21. Waterlogging complaint map markers render with distinct water drop styling and detail card shows disclaimer', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      ApiService.lastNearbyComplaints = [
        Complaint(
          id: 'WL-301',
          category: 'Waterlogging / Drainage',
          severity: 'Critical',
          status: 'In Progress',
          location: 'Clock Tower Underpass',
          latitude: 30.3200,
          longitude: 78.0350,
          roadDamageScore: 90,
          distanceToRouteMeters: 15.2,
        ),
      ];

      final mockRoutes = [
        const SmartRoute(
          id: 'route_0',
          name: 'Main Route',
          distanceMeters: 2500.0,
          durationSeconds: 300.0,
          coordinates: [LatLng(30.3165, 78.0322), LatLng(30.3243, 78.0418)],
          steps: [],
          isCivicSmart: true,
          waterloggingIntelligence: RouteWaterloggingIntelligence(
            complaintsCount: 1,
            riskLevel: 'High',
            assessment: '1 waterlogging hazard reported along route.',
            factors: ['Hazard near road'],
            nearbyComplaintIds: ['WL-301'],
          ),
        ),
      ];

      ApiService.getSmartRoutesHandler = ({
        required originLat,
        required originLon,
        required destLat,
        required destLon,
        maxAlternatives = 3,
      }) async {
        return mockRoutes;
      };

      await tester.pumpWidget(
        const MaterialApp(
          home: SmartRouteScreen(
            initialOriginLat: 30.3165,
            initialOriginLon: 78.0322,
            initialDestLat: 30.3243,
            initialDestLon: 78.0418,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Verify waterlogging marker is present by key
      final wlMarker = find.byKey(const Key('complaint_marker_WL-301'));
      expect(wlMarker, findsOneWidget);

      // Tap marker to open detail card
      await tester.tap(wlMarker);
      await tester.pumpAndSettle();

      // Verify detail card contents
      expect(find.text('Waterlogging / Drainage Hazard'), findsOneWidget);
      expect(find.text('Clock Tower Underpass'), findsOneWidget);
      expect(find.text('15m from route'), findsOneWidget);
      expect(find.textContaining('flood sensor gauge'), findsOneWidget);

      // Dismiss detail card
      await tester.tap(find.byKey(const Key('complaint_detail_close_button')));
      await tester.pumpAndSettle();
      expect(find.text('Waterlogging / Drainage Hazard'), findsNothing);
    });

    testWidgets('22. Route comparison bottom sheet presents truthful route-wise waterlogging intelligence', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final mockRoutes = [
        const SmartRoute(
          id: 'route_0',
          name: 'Direct Route',
          distanceMeters: 3000.0,
          durationSeconds: 350.0,
          coordinates: [LatLng(30.3165, 78.0322), LatLng(30.3243, 78.0418)],
          steps: [],
          isFastest: true,
          isCivicSmart: true,
          waterloggingIntelligence: RouteWaterloggingIntelligence(
            complaintsCount: 2,
            riskLevel: 'Moderate',
            assessment: '2 active waterlogging reports detected along route corridor.',
            factors: ['Complaint #WL-1 (High severity) 15m from road'],
            nearbyComplaintIds: ['WL-1', 'WL-2'],
            disclaimer: 'Waterlogging intelligence derived from citizen reports.',
          ),
        ),
      ];

      ApiService.getSmartRoutesHandler = ({
        required originLat,
        required originLon,
        required destLat,
        required destLon,
        maxAlternatives = 3,
      }) async {
        return mockRoutes;
      };

      await tester.pumpWidget(
        const MaterialApp(
          home: SmartRouteScreen(
            initialOriginLat: 30.3165,
            initialOriginLon: 78.0322,
            initialDestLat: 30.3243,
            initialDestLon: 78.0418,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Route card badge shows water droplet and count
      expect(find.byIcon(Icons.water_drop_outlined), findsWidgets);
      expect(find.text('2'), findsWidgets);

      // Bottom sheet contains Phase 4 Weather & Waterlogging Intelligence section
      expect(find.text('Weather & Waterlogging Intelligence'), findsOneWidget);
      expect(find.text('2 waterlogging report(s)'), findsOneWidget);
      expect(find.text('2 active waterlogging reports detected along route corridor.'), findsOneWidget);
      expect(find.textContaining('not certified flood sensors'), findsOneWidget);
    });
  });
}
