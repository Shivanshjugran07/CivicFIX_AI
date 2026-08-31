import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:civicfix_app/api_service.dart';
import 'package:civicfix_app/main.dart';
import 'package:civicfix_app/more_screens.dart';
import 'package:civicfix_app/widgets/civic_button.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Phase 6A: Smart Home Intelligence Dashboard Tests', () {
    test('Complaint model JSON parsing includes latitude, longitude, and roadDamageScore', () {
      final json = {
        'id': 'CF-1001',
        'category': 'Pothole',
        'location': 'Rajpur Road, Dehradun',
        'status': 'Submitted',
        'severity': 'High',
        'latitude': 30.3165,
        'longitude': 78.0322,
        'road_damage_score': 82,
        'created_at': '2026-08-30T10:00:00Z',
      };

      final complaint = Complaint.fromJson(json);
      expect(complaint.id, 'CF-1001');
      expect(complaint.category, 'Pothole');
      expect(complaint.location, 'Rajpur Road, Dehradun');
      expect(complaint.latitude, 30.3165);
      expect(complaint.longitude, 78.0322);
      expect(complaint.roadDamageScore, 82);
    });

    test('Complaint model handles null latitude, longitude, and roadDamageScore defensively', () {
      final json = {
        'id': 'CF-1002',
        'category': 'Garbage Overflow',
        'location': 'Paltan Bazaar',
        'status': 'In Progress',
      };

      final complaint = Complaint.fromJson(json);
      expect(complaint.id, 'CF-1002');
      expect(complaint.latitude, isNull);
      expect(complaint.longitude, isNull);
      expect(complaint.roadDamageScore, isNull);
    });

    testWidgets('HomeDashboardTab renders Live Intelligence, Civic Impact, and Quick Actions',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: HomeDashboardTab(),
          ),
        ),
      );

      await tester.pump(const Duration(milliseconds: 700));

      expect(find.text('Civic Impact'), findsOneWidget);
      expect(find.text('CivicFix AI'), findsOneWidget);
      expect(find.text('Live Intelligence'), findsOneWidget);
      expect(find.text('Quick Actions'), findsOneWidget);
      expect(find.text('Report Issue'), findsOneWidget);
      expect(find.text('Nearby Issues'), findsOneWidget);
      expect(find.text('My Complaints'), findsOneWidget);
      expect(find.text('Rewards'), findsOneWidget);
      expect(find.text('Profile'), findsOneWidget);
    });
  });

  group('Phase 6B: Nearby Civic Issues & MapScreen Tests', () {
    final mockComplaints = [
      Complaint(
        id: 'CF-2001',
        category: 'Pothole',
        location: 'Clock Tower, Dehradun',
        status: 'Submitted',
        severity: 'High',
        latitude: 30.3255,
        longitude: 78.0435,
        createdAt: '2026-08-30T12:00:00Z',
      ),
      Complaint(
        id: 'CF-2002',
        category: 'Garbage Overflow',
        location: 'Gandhi Road',
        status: 'In Progress',
        severity: 'Medium',
        latitude: 30.3200,
        longitude: 78.0380,
        createdAt: '2026-08-30T14:00:00Z',
      ),
      Complaint(
        id: 'CF-2003',
        category: 'Water Leakage',
        location: 'Chakrata Road',
        status: 'Resolved',
        severity: 'Low',
        latitude: 30.3300,
        longitude: 78.0500,
        createdAt: '2026-08-29T09:00:00Z',
      ),
    ];

    testWidgets('NearbyIssuesScreen renders complaints list with distance and status badges',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: NearbyIssuesScreen(
            customLoader: () async => mockComplaints,
            initialLocation: LocationResult(
              latitude: 30.3240,
              longitude: 78.0410,
              address: 'Current Location',
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('Nearby Issues'), findsOneWidget);
      expect(find.text('Pothole'), findsWidgets);
      expect(find.text('Garbage Overflow'), findsWidgets);
      expect(find.text('Water Leakage'), findsWidgets);
      expect(find.text('Clock Tower, Dehradun'), findsOneWidget);
      expect(find.text('Gandhi Road'), findsOneWidget);
      expect(find.text('Submitted'), findsWidgets);
      expect(find.text('In Progress'), findsWidgets);
      expect(find.text('Resolved'), findsWidgets);
    });

    testWidgets('NearbyIssuesScreen filters complaints by Category and Status chips',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: NearbyIssuesScreen(
            customLoader: () async => mockComplaints,
            initialLocation: LocationResult(
              latitude: 30.3240,
              longitude: 78.0410,
              address: 'Current Location',
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      // Tap 'Pothole' category filter chip
      await tester.tap(find.widgetWithText(FilterChip, 'Pothole'));
      await tester.pumpAndSettle();

      expect(find.text('Clock Tower, Dehradun'), findsOneWidget);
      expect(find.text('Gandhi Road'), findsNothing);
      expect(find.text('Chakrata Road'), findsNothing);

      // Tap 'All' to reset category
      await tester.tap(find.widgetWithText(FilterChip, 'All'));
      await tester.pumpAndSettle();

      // Tap 'Resolved' status chip
      await tester.tap(find.widgetWithText(ChoiceChip, 'Resolved'));
      await tester.pumpAndSettle();

      expect(find.text('Chakrata Road'), findsOneWidget);
      expect(find.text('Clock Tower, Dehradun'), findsNothing);
      expect(find.text('Gandhi Road'), findsNothing);
    });

    testWidgets('NearbyIssuesScreen search bar filters complaints by location/category',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: NearbyIssuesScreen(
            customLoader: () async => mockComplaints,
            initialLocation: LocationResult(
              latitude: 30.3240,
              longitude: 78.0410,
              address: 'Current Location',
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'Gandhi');
      await tester.pumpAndSettle();

      expect(find.text('Gandhi Road'), findsOneWidget);
      expect(find.text('Clock Tower, Dehradun'), findsNothing);
    });

    testWidgets('MapScreen renders FlutterMap, issue markers, and filter chips',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(600, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(
        MaterialApp(
          home: MapScreen(
            customComplaintsLoader: () async => mockComplaints,
          ),
        ),
      );

      await tester.pump(const Duration(milliseconds: 700));

      expect(find.text('Civic Issues Map'), findsOneWidget);
      expect(find.byType(FlutterMap), findsOneWidget);
      expect(find.text('3 issues on map'), findsOneWidget);

      // Verify category and status filter chips are present on map
      expect(find.widgetWithText(FilterChip, 'Pothole'), findsOneWidget);
      expect(find.widgetWithText(ChoiceChip, 'Resolved'), findsOneWidget);
    });
  });

  group('Phase 6C: Civic Impact & Statistics Screen Tests', () {
    final mockStats = {
      'total': 10,
      'resolved': 7,
      'in_progress': 2,
      'pending': 1,
    };

    final mockComplaints = [
      Complaint(
        id: 'CF-3001',
        category: 'Pothole',
        location: 'Rajpur Road',
        status: 'Resolved',
        severity: 'High',
        createdAt: '2026-08-30T10:00:00Z',
      ),
      Complaint(
        id: 'CF-3002',
        category: 'Garbage Overflow',
        location: 'Haridwar Road',
        status: 'In Progress',
        severity: 'Medium',
        createdAt: '2026-08-30T11:00:00Z',
      ),
      Complaint(
        id: 'CF-3003',
        category: 'Pothole',
        location: 'Subhash Nagar',
        status: 'Resolved',
        severity: 'High',
        createdAt: '2026-08-30T12:00:00Z',
      ),
    ];

    testWidgets('CivicImpactScreen renders resolution gauge, community metrics, and category breakdown',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: CivicImpactScreen(
            customStatsLoader: () async => mockStats,
            customComplaintsLoader: () async => mockComplaints,
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('Civic Impact & Statistics'), findsOneWidget);
      expect(find.text('70%'), findsOneWidget); // 7 resolved / 10 total = 70%
      expect(find.text('Resolved'), findsWidgets);
      expect(find.text('10'), findsOneWidget); // Total Reports
      expect(find.text('Community Overview'), findsOneWidget);
      expect(find.text('Category Breakdown'), findsOneWidget);
      expect(find.text('View My Submitted Complaints'), findsOneWidget);
    });

    testWidgets('ProfileScreen contains Civic Impact tile navigating to CivicImpactScreen',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: ProfileScreen(),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('Civic Impact & Statistics'), findsOneWidget);
    });
  });

  group('Phase 6D: Civic Engagement / Rewards Screen Tests', () {
    testWidgets('RewardsScreen renders honest Coming Soon program and engagement CTA',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: RewardsScreen(),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('Civic Rewards & Recognition'), findsOneWidget);
      expect(find.text('Coming Soon'), findsOneWidget);
      expect(find.text('Civic Recognition Program'), findsOneWidget);
      expect(find.text('Upcoming Milestone Badges'), findsOneWidget);
      expect(find.text('Civic Contributor'), findsOneWidget);
      expect(find.text('Neighborhood Guardian'), findsOneWidget);
      expect(find.text('Civic Champion'), findsOneWidget);
      expect(find.text('Make a Real Impact Today'), findsOneWidget);
      expect(find.widgetWithText(CivicButton, 'Report an Issue Now'), findsOneWidget);
    });
  });
}
