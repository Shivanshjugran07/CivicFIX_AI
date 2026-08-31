import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:civicfix_app/api_service.dart';
import 'package:civicfix_app/more_screens.dart';
import 'package:civicfix_app/report_flow.dart';
import 'package:civicfix_app/core/theme/theme_controller.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final mockComplaints = [
    Complaint(
      id: 'CFX-2024-001',
      category: 'Pothole',
      severity: 'High',
      status: 'Submitted',
      location: '123 MG Road, Sector 15',
      createdAt: '2026-08-31T09:30:00Z',
      assignedDepartmentName: 'Roads & Infrastructure',
      assignedOfficerName: 'Ramesh Kumar',
    ),
    Complaint(
      id: 'CFX-2024-002',
      category: 'Garbage Overflow',
      severity: 'Medium',
      status: 'In Progress',
      location: 'Park Street, Block B',
      createdAt: '2026-08-30T14:15:00Z',
      assignedDepartmentName: 'Sanitation Dept',
    ),
    Complaint(
      id: 'CFX-2024-003',
      category: 'Broken Street Light',
      severity: 'Low',
      status: 'Resolved',
      location: 'Sector 22 Market',
      createdAt: '2026-08-28T18:00:00Z',
    ),
    Complaint(
      id: 'CFX-2024-004',
      category: 'Water Leakage',
      severity: 'High',
      status: 'Pending',
      location: 'Ring Road Junction',
      createdAt: '2026-08-29T11:00:00Z',
    ),
  ];

  setUp(() {
    CivicThemeController.setThemeMode(ThemeMode.light);
  });

  group('MyComplaintsScreen - Header & Data Rendering', () {
    testWidgets('Renders screen header, subtitle, and all complaint cards in Light Mode',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.light(),
          home: MyComplaintsScreen(
            customLoader: () async => mockComplaints,
          ),
        ),
      );

      await tester.pumpAndSettle();

      // Header & Subtitle
      expect(find.text('My Complaints'), findsOneWidget);
      expect(find.text("Track the issues you've reported."), findsOneWidget);

      // Category titles
      expect(find.text('Pothole'), findsOneWidget);
      expect(find.text('Garbage Overflow'), findsOneWidget);
      expect(find.text('Broken Street Light'), findsOneWidget);
      expect(find.text('Water Leakage'), findsOneWidget);

      // IDs
      expect(find.text('#CFX-2024-001'), findsOneWidget);
      expect(find.text('#CFX-2024-002'), findsOneWidget);
      expect(find.text('#CFX-2024-003'), findsOneWidget);
      expect(find.text('#CFX-2024-004'), findsOneWidget);

      // Locations
      expect(find.text('123 MG Road, Sector 15'), findsOneWidget);
      expect(find.text('Park Street, Block B'), findsOneWidget);
    });

    testWidgets('Calculates and displays dynamic summary counters correctly',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.light(),
          home: MyComplaintsScreen(
            customLoader: () async => mockComplaints,
          ),
        ),
      );

      await tester.pumpAndSettle();

      // Total: 4, Active: 2 (Submitted + Pending), In Progress: 1, Resolved: 1
      expect(find.text('Total'), findsWidgets);
      expect(find.text('4'), findsWidgets); // Total counter
      expect(find.text('Active'), findsWidgets);
      expect(find.text('2'), findsWidgets); // Active counter
      expect(find.text('In Progress'), findsWidgets);
      expect(find.text('1'), findsWidgets); // In Progress / Resolved
      expect(find.text('Resolved'), findsWidgets);
    });
  });

  group('MyComplaintsScreen - Status Badges & Department Info', () {
    testWidgets('Displays accurate status badges and assignment metadata',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.light(),
          home: MyComplaintsScreen(
            customLoader: () async => mockComplaints,
          ),
        ),
      );

      await tester.pumpAndSettle();

      // Status badges
      expect(find.text('Submitted'), findsOneWidget);
      expect(find.text('In Progress'), findsWidgets); // Summary tile + Card badge + Filter chip
      expect(find.text('Resolved'), findsWidgets);
      expect(find.text('Pending'), findsOneWidget);

      // Assignment info
      expect(find.text('Dept: Roads & Infrastructure'), findsOneWidget);
      expect(find.text('Dept: Sanitation Dept'), findsOneWidget);
    });
  });

  group('MyComplaintsScreen - Filters & Search Interaction', () {
    testWidgets('Filtering by In Progress only displays In Progress complaints',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.light(),
          home: MyComplaintsScreen(
            customLoader: () async => mockComplaints,
          ),
        ),
      );

      await tester.pumpAndSettle();

      // Tap 'In Progress' filter chip
      final inProgressFilter = find.widgetWithText(ChoiceChip, 'In Progress (1)');
      await tester.tap(inProgressFilter);
      await tester.pumpAndSettle();

      expect(find.text('Garbage Overflow'), findsOneWidget);
      expect(find.text('Pothole'), findsNothing);
      expect(find.text('Broken Street Light'), findsNothing);
      expect(find.text('Water Leakage'), findsNothing);
    });

    testWidgets('Filtering by Resolved only displays Resolved complaints',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.light(),
          home: MyComplaintsScreen(
            customLoader: () async => mockComplaints,
          ),
        ),
      );

      await tester.pumpAndSettle();

      // Tap 'Resolved' filter chip
      final resolvedFilter = find.widgetWithText(ChoiceChip, 'Resolved (1)');
      await tester.tap(resolvedFilter);
      await tester.pumpAndSettle();

      expect(find.text('Broken Street Light'), findsOneWidget);
      expect(find.text('Pothole'), findsNothing);
      expect(find.text('Garbage Overflow'), findsNothing);
    });

    testWidgets('Tapping Summary KPI tile updates active filter',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.light(),
          home: MyComplaintsScreen(
            customLoader: () async => mockComplaints,
          ),
        ),
      );

      await tester.pumpAndSettle();

      // Tap 'Active' metric tile in summary strip
      final activeMetricTile = find.text('Active');
      await tester.tap(activeMetricTile);
      await tester.pumpAndSettle();

      // Active includes Submitted (Pothole) and Pending (Water Leakage)
      expect(find.text('Pothole'), findsOneWidget);
      expect(find.text('Water Leakage'), findsOneWidget);
      expect(find.text('Garbage Overflow'), findsNothing);
      expect(find.text('Broken Street Light'), findsNothing);
    });

    testWidgets('Local search matches complaint ID, category, and location',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.light(),
          home: MyComplaintsScreen(
            customLoader: () async => mockComplaints,
          ),
        ),
      );

      await tester.pumpAndSettle();

      // Search by partial ID '003'
      final searchField = find.byType(TextField);
      await tester.enterText(searchField, '003');
      await tester.pumpAndSettle();

      expect(find.text('Broken Street Light'), findsOneWidget);
      expect(find.text('Pothole'), findsNothing);

      // Search by location 'Park Street'
      await tester.enterText(searchField, 'Park Street');
      await tester.pumpAndSettle();

      expect(find.text('Garbage Overflow'), findsOneWidget);
      expect(find.text('Broken Street Light'), findsNothing);

      // Clear search via clear button
      final clearBtn = find.byIcon(Icons.close_rounded);
      await tester.tap(clearBtn);
      await tester.pumpAndSettle();

      expect(find.text('Pothole'), findsOneWidget);
      expect(find.text('Garbage Overflow'), findsOneWidget);
      expect(find.text('Broken Street Light'), findsOneWidget);
      expect(find.text('Water Leakage'), findsOneWidget);
    });

    testWidgets('Displays No Matching Complaints and reset button when search finds nothing',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.light(),
          home: MyComplaintsScreen(
            customLoader: () async => mockComplaints,
          ),
        ),
      );

      await tester.pumpAndSettle();

      final searchField = find.byType(TextField);
      await tester.enterText(searchField, 'NonExistentIssueXYZ');
      await tester.pumpAndSettle();

      expect(find.text('No matching complaints'), findsOneWidget);
      expect(find.text('Reset Filters'), findsOneWidget);

      // Tap Reset Filters
      await tester.tap(find.text('Reset Filters'));
      await tester.pumpAndSettle();

      expect(find.text('Pothole'), findsOneWidget);
      expect(find.text('Garbage Overflow'), findsOneWidget);
    });
  });

  group('MyComplaintsScreen - Empty, Loading, and Error States', () {
    testWidgets('Empty state renders correctly when no complaints exist',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.light(),
          home: MyComplaintsScreen(
            customLoader: () async => <Complaint>[],
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('No complaints yet'), findsOneWidget);
      expect(find.text('Report an issue and help improve your city.'), findsOneWidget);
      expect(find.text('Report an Issue'), findsOneWidget);
    });

    testWidgets('Loading skeleton is shown while complaints request is pending',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final completer = Completer<List<Complaint>>();

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.light(),
          home: MyComplaintsScreen(
            customLoader: () => completer.future,
          ),
        ),
      );

      // Frame 1: Still waiting
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      // Resolve future
      completer.complete(mockComplaints);
      await tester.pumpAndSettle();

      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('Pothole'), findsOneWidget);
    });

    testWidgets('Error state renders with Try Again button and retries fetch',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      int fetchCount = 0;

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.light(),
          home: MyComplaintsScreen(
            customLoader: () async {
              fetchCount++;
              if (fetchCount == 1) {
                throw Exception('Connection timed out');
              }
              return mockComplaints;
            },
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text("Couldn't load your complaints."), findsOneWidget);
      expect(find.text('Try Again'), findsOneWidget);

      // Tap Try Again
      await tester.tap(find.text('Try Again'));
      await tester.pumpAndSettle();

      expect(fetchCount, 2);
      expect(find.text('Pothole'), findsOneWidget);
    });
  });

  group('MyComplaintsScreen - Navigation to Detail/Timeline', () {
    testWidgets('Tapping complaint card navigates to TimelineScreen with complaint ID',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.light(),
          home: MyComplaintsScreen(
            customLoader: () async => [
              Complaint(
                id: 'CFX-9999',
                category: 'Pothole',
                severity: 'High',
                status: 'Submitted',
                location: 'Main Street',
              ),
            ],
          ),
        ),
      );

      await tester.pumpAndSettle();

      // Tap complaint card
      final card = find.text('Pothole');
      await tester.tap(card);
      await tester.pumpAndSettle();

      // TimelineScreen pushed
      expect(find.byType(TimelineScreen), findsOneWidget);
      expect(find.text('ID: CFX-9999'), findsOneWidget);
    });
  });

  group('MyComplaintsScreen - Dark Mode Fidelity & Theme Sync', () {
    testWidgets('Renders properly with Dark Mode theme styling',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      CivicThemeController.setThemeMode(ThemeMode.dark);

      await tester.pumpWidget(
        ValueListenableBuilder<ThemeMode>(
          valueListenable: CivicThemeController.modeNotifier,
          builder: (context, mode, child) {
            return MaterialApp(
              theme: ThemeData.light(),
              darkTheme: ThemeData.dark(),
              themeMode: mode,
              home: MyComplaintsScreen(
                customLoader: () async => mockComplaints,
              ),
            );
          },
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('My Complaints'), findsOneWidget);
      expect(find.text('Pothole'), findsOneWidget);
      expect(find.text('#CFX-2024-001'), findsOneWidget);

      // Reset to light mode
      CivicThemeController.setThemeMode(ThemeMode.light);
      await tester.pumpAndSettle();
    });
  });
}
