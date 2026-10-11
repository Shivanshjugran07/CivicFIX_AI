import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:civicfix_app/widgets/operational_portal_ui.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final mockComplaints = [
    {
      'id': 'CMP-1001',
      'category': 'pothole',
      'priority': 'high',
      'severity': 'high',
      'status': 'submitted',
      'location': 'Rajpur Road, Near Clock Tower',
      'latitude': 30.3255,
      'longitude': 78.0436,
      'citizen_description': 'Deep hazardous pothole obstructing traffic flow.',
      'reported_at': '2026-10-09T10:00:00Z',
    },
    {
      'id': 'CMP-1002',
      'category': 'garbage',
      'priority': 'medium',
      'severity': 'medium',
      'status': 'in_progress',
      'location': 'Paltan Bazaar Market Entrance',
      'latitude': 30.3210,
      'longitude': 78.0380,
      'citizen_description': 'Overflowing municipal dumpster blocking alley.',
      'reported_at': '2026-10-09T08:30:00Z',
    },
    {
      'id': 'CMP-1003',
      'category': 'street_light',
      'priority': 'low',
      'severity': 'low',
      'status': 'resolved',
      'location': 'Subhash Nagar Lane 3',
      'latitude': 30.2980,
      'longitude': 78.0120,
      'citizen_description': 'Faulty pole light fixture flickers at night.',
      'reported_at': '2026-10-08T18:00:00Z',
    },
    {
      'id': 'CMP-1004',
      'category': 'pothole',
      'priority': 'high',
      'severity': 'high',
      'status': 'submitted',
      'location': 'Rajpur Road, Near Clock Tower', // Coincident coordinate test
      'latitude': 30.3255,
      'longitude': 78.0436,
      'citizen_description': 'Second crater next to the primary trench.',
      'reported_at': '2026-10-09T11:00:00Z',
    },
  ];

  group('Category Icon & Marker Badges Tests', () {
    testWidgets('Renders emoji and priority border accurately for pothole',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: OperationalCategoryMarkerBadge(
                complaint: mockComplaints[0],
                size: 40,
              ),
            ),
          ),
        ),
      );

      expect(find.text('🕳️'), findsOneWidget);
    });

    testWidgets('Renders emoji for garbage and street light', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                OperationalCategoryMarkerBadge(complaint: mockComplaints[1]),
                OperationalCategoryMarkerBadge(complaint: mockComplaints[2]),
              ],
            ),
          ),
        ),
      );

      expect(find.text('🗑️'), findsOneWidget);
      expect(find.text('💡'), findsOneWidget);
    });

    test('CivicCategoryInfo resolves canonical metadata', () {
      final pothole = CivicCategoryInfo.forCategory('pothole');
      expect(pothole.emoji, '🕳️');

      final waste = CivicCategoryInfo.forCategory('solid waste');
      expect(waste.emoji, '🗑️');

      final highColor = CivicCategoryInfo.priorityColor('high');
      expect(highColor, opHighRed);

      final medColor = CivicCategoryInfo.priorityColor('medium');
      expect(medColor, opMedAmber);

      final lowColor = CivicCategoryInfo.priorityColor('low');
      expect(lowColor, opBrandGreen);
    });
  });

group('InteractiveOperationalMap Dashboard Preview Tests', () {
    testWidgets('Renders preview map with Full Map button and fires callback',
        (tester) async {
      bool fullMapTapped = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: InteractiveOperationalMap(
              complaints: mockComplaints,
              activeFilter: 'all',
              onComplaintSelected: (_) {},
              height: 330,
              onOpenFullScreenMap: () {
                fullMapTapped = true;
              },
            ),
          ),
        ),
      );

      // Verify map header shows incident count and Full Map button
      expect(find.textContaining('INCIDENTS'), findsOneWidget);
      expect(find.text('Full Map'), findsOneWidget);

      await tester.tap(find.text('Full Map'));
      await tester.pumpAndSettle();

      expect(fullMapTapped, isTrue);
    });
  });

  group('GisCommandCenterMapScreen Dedicated Command Center Tests', () {
    testWidgets('Renders header, floating controls, and incident markers',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: GisCommandCenterMapScreen(
            complaints: mockComplaints,
          ),
        ),
      );

      await tester.pumpAndSettle();

      // Top bar header
      expect(find.text('GIS'), findsOneWidget);
      expect(find.text('INCIDENT COMMAND'), findsOneWidget);
      expect(find.textContaining('Geo-located'), findsOneWidget);

      // Floating control buttons (Zoom In, Zoom Out, Fit All, Hotspots, Legend)
      expect(find.byIcon(Icons.add_rounded), findsOneWidget);
      expect(find.byIcon(Icons.remove_rounded), findsOneWidget);
      expect(find.byIcon(Icons.crop_free_rounded), findsOneWidget);
      expect(find.byIcon(Icons.local_fire_department_rounded), findsOneWidget);
      expect(find.byIcon(Icons.info_outline_rounded), findsOneWidget);
    });

    testWidgets('Shows incident dossier card when initialSelectedId is provided',
        (tester) async {
      String? navigatedId;

      await tester.pumpWidget(
        MaterialApp(
          home: GisCommandCenterMapScreen(
            complaints: mockComplaints,
            initialSelectedId: 'CMP-1001',
            onNavigateToDetail: (_, id) {
              navigatedId = id;
            },
          ),
        ),
      );

      await tester.pumpAndSettle();

      // Dossier card is rendered
      expect(find.text('ID: CMP-1001'), findsOneWidget);
      expect(find.text('HIGH'), findsOneWidget);
      expect(find.text('SUBMITTED'), findsOneWidget);
      expect(find.textContaining('Rajpur Road'), findsOneWidget);
      expect(find.text('VIEW COMPLAINT DOSSIER'), findsOneWidget);

      // Tap View Complaint Dossier button
      await tester.tap(find.text('VIEW COMPLAINT DOSSIER'));
      await tester.pumpAndSettle();

      expect(navigatedId, 'CMP-1001');
    });

    testWidgets('Opens filter bottom sheet and applies category filter',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: GisCommandCenterMapScreen(
            complaints: mockComplaints,
          ),
        ),
      );

      await tester.pumpAndSettle();

      // Tap filter icon in top bar
      await tester.tap(find.byIcon(Icons.tune_rounded));
      await tester.pumpAndSettle();

      expect(find.text('FILTER GIS INCIDENTS'), findsOneWidget);
      expect(find.text('INCIDENT CATEGORY'), findsOneWidget);
      expect(find.text('URGENCY / PRIORITY'), findsOneWidget);
      expect(find.text('RESOLUTION STATUS'), findsOneWidget);

      // Tap Apply Filters button
      expect(find.textContaining('APPLY FILTERS'), findsOneWidget);
      await tester.tap(find.textContaining('APPLY FILTERS'));
      await tester.pumpAndSettle();

      // Filter sheet closed
      expect(find.text('FILTER GIS INCIDENTS'), findsNothing);
    });

    testWidgets('Opens map layers modal showing OSM, Tactical Grid, and Satellite disabled',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: GisCommandCenterMapScreen(
            complaints: mockComplaints,
          ),
        ),
      );

      await tester.pumpAndSettle();

      // Tap layers icon in top bar
      await tester.tap(find.byIcon(Icons.layers_rounded));
      await tester.pumpAndSettle();

      expect(find.text('MAP LAYERS & DISPLAY OPTIONS'), findsOneWidget);
      expect(find.text('Standard OpenStreetMap (Live)'), findsOneWidget);
      expect(find.text('Tactical Municipal Grid'), findsOneWidget);
      expect(find.text('Satellite Imagery'), findsOneWidget);
      expect(
        find.text('Unavailable — No satellite tile provider configured'),
        findsOneWidget,
      );

      // Switch to Tactical Municipal Grid
      await tester.tap(find.text('Tactical Municipal Grid'));
      await tester.pumpAndSettle();
    });

    testWidgets('Toggles mini legend and opens comprehensive legend guide',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: GisCommandCenterMapScreen(
            complaints: mockComplaints,
          ),
        ),
      );

      await tester.pumpAndSettle();

      // Tap info icon to show mini legend
      await tester.tap(find.byIcon(Icons.info_outline_rounded));
      await tester.pumpAndSettle();

      expect(find.text('INCIDENT LEGEND'), findsOneWidget);
      expect(find.text('BORDER = URGENCY'), findsOneWidget);
      expect(find.text('More'), findsOneWidget);

      // Tap More to open comprehensive modal
      await tester.tap(find.text('More'));
      await tester.pumpAndSettle();

      expect(find.text('CIVICFIX DUAL-ENCODING MAP GUIDE'), findsOneWidget);
      expect(find.text('1. CATEGORY ICON (WHAT THE ISSUE IS)'), findsOneWidget);
      expect(find.text('2. BORDER RING COLOR (URGENCY / PRIORITY)'), findsOneWidget);
    });

    testWidgets('Toggles hotspot detection overlay', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: GisCommandCenterMapScreen(
            complaints: mockComplaints,
          ),
        ),
      );

      await tester.pumpAndSettle();

      // Tap hotspot fire icon
      await tester.tap(find.byIcon(Icons.local_fire_department_rounded));
      await tester.pumpAndSettle();

      // CMP-1001 and CMP-1004 share the exact same coordinates (30.3255, 78.0436),
      // forming a hotspot cluster of 2!
      expect(find.text('2'), findsOneWidget);
    });
  });
}
