import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:civicfix_app/officer_portal_screens.dart';

void main() {
  group('Officer Dashboard User & Role Management Tests', () {
    final mockSummary = <String, dynamic>{
      'overview': {
        'total_complaints': 10,
        'resolved_count': 4,
        'in_progress_count': 3,
        'pending_count': 3,
        'unverified_count': 2,
        'high_severity_count': 2,
        'high_priority_count': 2,
      },
      'attention': {
        'needs_review_count': 2,
        'high_priority_unresolved': 1,
        'oldest_pending_id': 'CFX-01',
        'oldest_pending_days': 2,
        'categories_needing_attention': ['Pothole / Road Damage'],
      },
      'algorithms': [],
      'dataset_readiness': {'total_records': 100},
    };

    final mockComplaints = <String, dynamic>{
      'complaints': [
        {
          'id': 'CFX-2026-TEST-01',
          'category': 'Pothole / Road Damage',
          'severity': 'High',
          'priority': 'High',
          'status': 'Submitted',
          'location': 'Connaught Place',
          'latitude': 28.6315,
          'longitude': 77.2167,
          'road_damage_score': 85,
          'assigned_officer_name': null,
          'assigned_department_name': 'Roads & Infrastructure',
        },
      ],
      'total': 1,
    };

    final mockUsers = <Map<String, dynamic>>[
      {
        'id': 'usr_admin_01',
        'name': 'Chief Administrator',
        'email': 'admin@civicfix.gov',
        'role': 'admin',
        'department_name': 'Executive',
        'is_active': true,
      },
      {
        'id': 'usr_off_01',
        'name': 'Field Officer Rajesh',
        'email': 'rajesh@civicfix.gov',
        'role': 'municipality',
        'department_name': 'Roads & Infrastructure',
        'is_active': true,
      },
      {
        'id': 'usr_rev_01',
        'name': 'Data Analyst Alice',
        'email': 'alice@civicfix.gov',
        'role': 'reviewer',
        'department_name': 'Analytics & AI',
        'is_active': true,
      },
      {
        'id': 'usr_cit_01',
        'name': 'John Citizen',
        'email': 'john@citizen.org',
        'role': 'citizen',
        'department_name': null,
        'is_active': true,
      },
    ];

    final mockOfficers = <Map<String, dynamic>>[
      {
        'id': 'off_01',
        'name': 'Officer Rajesh (Roads)',
        'phone': '9876543210',
        'department_id': 'dept_roads',
        'department_name': 'Roads & Infrastructure',
        'role': 'municipality',
        'is_active': true,
        'assigned_categories': ['Pothole / Road Damage', 'Road Crack'],
      },
      {
        'id': 'off_02',
        'name': 'Officer Suresh (Sanitation)',
        'phone': '9876543211',
        'department_id': 'dept_san',
        'department_name': 'Sanitation & Waste',
        'role': 'municipality',
        'is_active': true,
        'assigned_categories': ['Garbage / Waste'],
      },
    ];

    final mockAuditLogs = <Map<String, dynamic>>[
      {
        'id': 'log_01',
        'action': 'COMPLAINT_ASSIGNMENT',
        'actor_email': 'admin@civicfix.gov',
        'target_id': 'CFX-2026-TEST-01',
        'target_type': 'COMPLAINT',
        'details': '{"previous_officer_id": null, "new_officer_id": "off_01"}',
        'created_at': '2026-10-26T12:00:00Z',
      },
      {
        'id': 'log_02',
        'action': 'CATEGORY_PERMISSION_UPDATE',
        'actor_email': 'admin@civicfix.gov',
        'target_id': 'off_01',
        'target_type': 'OFFICER',
        'details': '{"updated": ["Pothole / Road Damage", "Road Crack"]}',
        'created_at': '2026-10-26T11:30:00Z',
      },
    ];

    Widget createTestWidget() {
      return MaterialApp(
        home: OfficerDashboardScreen(
          customSummaryLoader: () async => mockSummary,
          customComplaintsLoader: () async => mockComplaints,
          customUsersLoader: () async => mockUsers,
          customOfficersLoader: () async => mockOfficers,
          customAuditLogsLoader: () async => mockAuditLogs,
        ),
      );
    }

    void setLargeViewport(WidgetTester tester) {
      tester.view.physicalSize = const Size(1200, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
    }

    testWidgets('Dashboard renders 4 tabs including User & Role Management', (tester) async {
      setLargeViewport(tester);
      await tester.pumpWidget(createTestWidget());
      await tester.pumpAndSettle();

      expect(find.text('Complaints Queue'), findsOneWidget);
      expect(find.text('Statistical Analytics'), findsOneWidget);
      expect(find.text('AI & ML Governance'), findsOneWidget);
      expect(find.text('User & Role Management'), findsOneWidget);
    });

    testWidgets('User & Role Management tab displays all users and sub-navigation pills', (tester) async {
      setLargeViewport(tester);
      await tester.pumpWidget(createTestWidget());
      await tester.pumpAndSettle();

      // Tap 4th tab
      await tester.tap(find.text('User & Role Management'));
      await tester.pumpAndSettle();

      // Verify subnavigation pills
      expect(find.text('All Users (4)'), findsOneWidget);
      expect(find.text('Officers (2)'), findsOneWidget);
      expect(find.text('Category Permissions'), findsOneWidget);
      expect(find.text('Role Matrix'), findsOneWidget);
      expect(find.text('Audit Logs (2)'), findsOneWidget);

      // Verify user cards in Subtab 0
      expect(find.text('Chief Administrator'), findsOneWidget);
      expect(find.text('Field Officer Rajesh'), findsOneWidget);
      expect(find.text('Data Analyst Alice'), findsOneWidget);
      expect(find.text('John Citizen'), findsOneWidget);
      expect(find.text('Admin'), findsOneWidget);
      expect(find.text('Citizen'), findsOneWidget);
    });

    testWidgets('Officers subview displays officer details and category permissions chips', (tester) async {
      setLargeViewport(tester);
      await tester.pumpWidget(createTestWidget());
      await tester.pumpAndSettle();

      await tester.tap(find.text('User & Role Management'));
      await tester.pumpAndSettle();

      // Switch to Officers subtab
      await tester.tap(find.text('Officers (2)'));
      await tester.pumpAndSettle();

      expect(find.text('Officer Rajesh (Roads)'), findsOneWidget);
      expect(find.text('Officer Suresh (Sanitation)'), findsOneWidget);
      expect(find.text('Pothole / Road Damage'), findsWidgets);
      expect(find.text('Garbage / Waste'), findsWidgets);
    });

    testWidgets('Category Permissions subview displays 7 canonical defect categories', (tester) async {
      setLargeViewport(tester);
      await tester.pumpWidget(createTestWidget());
      await tester.pumpAndSettle();

      await tester.tap(find.text('User & Role Management'));
      await tester.pumpAndSettle();

      // Switch to Category Permissions subtab
      await tester.tap(find.text('Category Permissions'));
      await tester.pumpAndSettle();

      expect(find.text('Configure Officer Category Permissions'), findsOneWidget);
      expect(find.text('Pothole / Road Damage'), findsWidgets);
      expect(find.text('Road Crack'), findsWidgets);
      expect(find.text('Garbage / Waste'), findsWidgets);
      expect(find.text('Street Light'), findsWidgets);
      expect(find.text('Water Leakage'), findsWidgets);
      expect(find.text('Waterlogging / Drainage'), findsWidgets);
      expect(find.text('Traffic Light / Signal'), findsWidgets);

      expect(find.text('Save Category Permissions'), findsOneWidget);
    });

    testWidgets('Role Matrix subview displays all 4 roles and capabilities', (tester) async {
      setLargeViewport(tester);
      await tester.pumpWidget(createTestWidget());
      await tester.pumpAndSettle();

      await tester.tap(find.text('User & Role Management'));
      await tester.pumpAndSettle();

      // Switch to Role Matrix subtab
      await tester.tap(find.text('Role Matrix'));
      await tester.pumpAndSettle();

      expect(find.text('Administrator'), findsOneWidget);
      expect(find.text('Field Officer / Supervisor'), findsOneWidget);
      expect(find.text('Data Analyst / ML Reviewer'), findsOneWidget);
      expect(find.text('Citizen Reporter'), findsOneWidget);
    });

    testWidgets('Audit Logs subview displays administrative events and actor details', (tester) async {
      setLargeViewport(tester);
      await tester.pumpWidget(createTestWidget());
      await tester.pumpAndSettle();

      await tester.tap(find.text('User & Role Management'));
      await tester.pumpAndSettle();

      // Switch to Audit Logs subtab
      await tester.tap(find.text('Audit Logs (2)'));
      await tester.pumpAndSettle();

      expect(find.text('COMPLAINT_ASSIGNMENT'), findsOneWidget);
      expect(find.text('CATEGORY_PERMISSION_UPDATE'), findsOneWidget);
      expect(find.text('Actor: admin@civicfix.gov'), findsWidgets);
    });
  });
}
