import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:civicfix_app/officer_portal_screens.dart';

void main() {
  group('Add Officer — User & Role Management Tests', () {
    final mockSummary = <String, dynamic>{
      'overview': {
        'total_complaints': 5,
        'resolved_count': 2,
        'in_progress_count': 2,
        'pending_count': 1,
        'unverified_count': 1,
        'high_severity_count': 1,
        'high_priority_count': 1,
      },
      'attention': {
        'needs_review_count': 1,
        'high_priority_unresolved': 1,
        'oldest_pending_id': 'CFX-01',
        'oldest_pending_days': 1,
        'categories_needing_attention': ['Pothole / Road Damage'],
      },
      'algorithms': [],
      'dataset_readiness': {'total_records': 50},
    };

    final mockComplaints = <String, dynamic>{
      'complaints': [],
      'total': 0,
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
    ];

    final mockDepartments = <Map<String, dynamic>>[
      {'id': 'dept_roads', 'name': 'Roads & Infrastructure'},
      {'id': 'dept_san', 'name': 'Sanitation & Waste'},
    ];

    testWidgets('1. "+ Add Officer" button is visibly displayed in Officers section', (tester) async {
      tester.view.physicalSize = const Size(1200, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final initialOfficers = <Map<String, dynamic>>[
        {
          'id': 'off_01',
          'name': 'Officer Rajesh (Roads)',
          'email': 'rajesh@civicfix.gov',
          'phone': '9876543210',
          'department_id': 'dept_roads',
          'department_name': 'Roads & Infrastructure',
          'role': 'municipality',
          'is_active': true,
          'assigned_categories': ['Pothole / Road Damage'],
        },
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: OfficerDashboardScreen(
            customSummaryLoader: () async => mockSummary,
            customComplaintsLoader: () async => mockComplaints,
            customUsersLoader: () async => mockUsers,
            customOfficersLoader: () async => initialOfficers,
            customDepartmentsLoader: () async => mockDepartments,
            customAuditLogsLoader: () async => [],
          ),
        ),
      );

      await tester.pumpAndSettle();

      // Navigate to Tab 4: User & Role Management
      final userMgmtTabFinder = find.text('User & Role Management');
      expect(userMgmtTabFinder, findsOneWidget);
      await tester.tap(userMgmtTabFinder);
      await tester.pumpAndSettle();

      // Switch to Subtab 1: Officers
      final officersPillFinder = find.textContaining('Officers');
      expect(officersPillFinder, findsOneWidget);
      await tester.tap(officersPillFinder);
      await tester.pumpAndSettle();

      // Verify "+ Add Officer" button exists
      final addOfficerBtnFinder = find.byKey(const Key('add_officer_button'));
      expect(addOfficerBtnFinder, findsOneWidget);
      expect(find.text('+ Add Officer'), findsOneWidget);

      // Verify officer card displays officer name, department, and email
      expect(find.text('Officer Rajesh (Roads)'), findsOneWidget);
      expect(find.text('rajesh@civicfix.gov'), findsOneWidget);
      expect(find.text('Dept: Roads & Infrastructure'), findsOneWidget);
    });

    testWidgets('2. Tapping "+ Add Officer" opens responsive dialog with all required fields', (tester) async {
      tester.view.physicalSize = const Size(1200, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(
        MaterialApp(
          home: OfficerDashboardScreen(
            customSummaryLoader: () async => mockSummary,
            customComplaintsLoader: () async => mockComplaints,
            customUsersLoader: () async => mockUsers,
            customOfficersLoader: () async => [],
            customDepartmentsLoader: () async => mockDepartments,
            customAuditLogsLoader: () async => [],
          ),
        ),
      );

      await tester.pumpAndSettle();

      // Navigate to Tab 4 -> Officers
      await tester.tap(find.text('User & Role Management'));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Officers'));
      await tester.pumpAndSettle();

      // Open Add Officer dialog
      await tester.tap(find.byKey(const Key('add_officer_button')));
      await tester.pumpAndSettle();

      // Verify Dialog header
      expect(find.text('Add Municipal Officer'), findsOneWidget);
      expect(find.text('Provision officer account and permissions'), findsOneWidget);

      // Verify Input Fields
      expect(find.byKey(const Key('officer_name_input')), findsOneWidget);
      expect(find.byKey(const Key('officer_email_input')), findsOneWidget);
      expect(find.byKey(const Key('officer_phone_input')), findsOneWidget);
      expect(find.byKey(const Key('officer_department_dropdown')), findsOneWidget);

      // Verify Category Chips include Other Civic Issue
      expect(find.text('Pothole / Road Damage'), findsWidgets);
      expect(find.text('Other Civic Issue'), findsWidgets);

      // Verify Action Buttons
      expect(find.text('Cancel'), findsOneWidget);
      expect(find.byKey(const Key('submit_add_officer_button')), findsOneWidget);

      // Close dialog via Cancel
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('Add Municipal Officer'), findsNothing);
    });

    testWidgets('3. Form validation rejects empty name and invalid email', (tester) async {
      tester.view.physicalSize = const Size(1200, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(
        MaterialApp(
          home: OfficerDashboardScreen(
            customSummaryLoader: () async => mockSummary,
            customComplaintsLoader: () async => mockComplaints,
            customUsersLoader: () async => mockUsers,
            customOfficersLoader: () async => [],
            customDepartmentsLoader: () async => mockDepartments,
            customAuditLogsLoader: () async => [],
          ),
        ),
      );

      await tester.pumpAndSettle();

      await tester.tap(find.text('User & Role Management'));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Officers'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('add_officer_button')));
      await tester.pumpAndSettle();

      // Attempt submit without filling
      await tester.tap(find.byKey(const Key('submit_add_officer_button')));
      await tester.pumpAndSettle();

      expect(find.text('Full Name is required'), findsOneWidget);
      expect(find.text('Email Address is required'), findsOneWidget);

      // Fill name but invalid email
      await tester.enterText(find.byKey(const Key('officer_name_input')), 'Priya Sharma');
      await tester.enterText(find.byKey(const Key('officer_email_input')), 'invalid-email');
      await tester.tap(find.byKey(const Key('submit_add_officer_button')));
      await tester.pumpAndSettle();

      expect(find.text('Full Name is required'), findsNothing);
      expect(find.text('Enter a valid email address'), findsOneWidget);
    });

    testWidgets('4. Successful officer creation calls backend, closes dialog, and displays new officer', (tester) async {
      tester.view.physicalSize = const Size(1200, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final officerList = <Map<String, dynamic>>[];
      bool creatorCalled = false;

      await tester.pumpWidget(
        MaterialApp(
          home: OfficerDashboardScreen(
            customSummaryLoader: () async => mockSummary,
            customComplaintsLoader: () async => mockComplaints,
            customUsersLoader: () async => mockUsers,
            customOfficersLoader: () async => List.from(officerList),
            customDepartmentsLoader: () async => mockDepartments,
            customAuditLogsLoader: () async => [],
            customOfficerCreator: ({
              required name,
              required email,
              required departmentId,
              phone,
              assignedCategories,
              bool isActive = true,
            }) async {
              creatorCalled = true;
              final newOfficer = {
                'id': 'off_new_99',
                'name': name,
                'email': email,
                'phone': phone,
                'department_id': departmentId,
                'department_name': 'Roads & Infrastructure',
                'role': 'municipality',
                'is_active': isActive,
                'assigned_categories': assignedCategories ?? [],
              };
              officerList.add(newOfficer);
              return newOfficer;
            },
          ),
        ),
      );

      await tester.pumpAndSettle();

      await tester.tap(find.text('User & Role Management'));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Officers'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('add_officer_button')));
      await tester.pumpAndSettle();

      // Enter valid fields
      await tester.enterText(find.byKey(const Key('officer_name_input')), 'Officer Priya Sharma');
      await tester.enterText(find.byKey(const Key('officer_email_input')), 'priya.sharma@civicfix.gov');
      await tester.enterText(find.byKey(const Key('officer_phone_input')), '9812345678');

      // Tap Add Officer
      await tester.tap(find.byKey(const Key('submit_add_officer_button')));
      await tester.pumpAndSettle();

      // Verify creator was called
      expect(creatorCalled, isTrue);

      // Verify Dialog closed and SnackBar appeared
      expect(find.text('Add Municipal Officer'), findsNothing);
      expect(find.text('Officer "Officer Priya Sharma" added successfully.'), findsOneWidget);

      // Verify new officer appears in the list
      expect(find.text('Officer Priya Sharma'), findsOneWidget);
      expect(find.text('priya.sharma@civicfix.gov'), findsOneWidget);
    });

    testWidgets('5. Duplicate email backend error displays error banner in dialog without closing', (tester) async {
      tester.view.physicalSize = const Size(1200, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(
        MaterialApp(
          home: OfficerDashboardScreen(
            customSummaryLoader: () async => mockSummary,
            customComplaintsLoader: () async => mockComplaints,
            customUsersLoader: () async => mockUsers,
            customOfficersLoader: () async => [],
            customDepartmentsLoader: () async => mockDepartments,
            customAuditLogsLoader: () async => [],
            customOfficerCreator: ({
              required name,
              required email,
              required departmentId,
              phone,
              assignedCategories,
              bool isActive = true,
            }) async {
              throw Exception('An account with this email is already registered.');
            },
          ),
        ),
      );

      await tester.pumpAndSettle();

      await tester.tap(find.text('User & Role Management'));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Officers'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('add_officer_button')));
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const Key('officer_name_input')), 'Duplicate Officer');
      await tester.enterText(find.byKey(const Key('officer_email_input')), 'duplicate@civicfix.gov');

      await tester.tap(find.byKey(const Key('submit_add_officer_button')));
      await tester.pumpAndSettle();

      // Dialog should remain open
      expect(find.text('Add Municipal Officer'), findsOneWidget);

      // Error message banner should be visible
      expect(find.text('An account with this email is already registered.'), findsOneWidget);
    });
  });
}
