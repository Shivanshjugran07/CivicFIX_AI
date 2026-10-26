import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:civicfix_app/api_service.dart';
import 'package:civicfix_app/ml_verification_screen.dart';
import 'package:civicfix_app/officer_portal_screens.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Phase 2-5: Human Annotation and ML Verification Workflow Tests', () {
    tearDown(() {
      ApiService.currentUser = null;
      ApiService.authToken = null;
    });

    testWidgets('MlVerificationScreen renders annotation lifecycle section and legend', (tester) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      ApiService.currentUser = AppUser(
        id: 'rev_01',
        name: 'Reviewer Sarah',
        email: 'sarah@municipality.gov',
        role: 'reviewer',
      );

      await tester.pumpWidget(
        const MaterialApp(
          home: MlVerificationScreen(
            complaintId: 'CFX-2026-TEST-ANN01',
            category: 'Pothole / Road Damage',
            location: 'Main Street, Block A',
            description: 'Large surface crater',
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Verify Section Header
      expect(find.text('HUMAN ANNOTATION VERIFICATION'), findsOneWidget);

      // Verify Legend
      expect(find.text('AI Prediction'), findsOneWidget);
      expect(find.text('Human Annotation'), findsOneWidget);
      expect(find.text('Selected Box'), findsOneWidget);

      // Verify Filter Chips
      expect(find.text('All Boxes'), findsOneWidget);
      expect(find.text('AI (Blue)'), findsOneWidget);
      expect(find.text('Human (Red)'), findsOneWidget);
      expect(find.text('Hide'), findsOneWidget);

      // Verify Reviewer Actions are visible for reviewer
      expect(find.text('Approve'), findsOneWidget);
      expect(find.text('Reject'), findsOneWidget);
      expect(find.text('Edit in Annotation Studio'), findsOneWidget);

      // Verify Audit & Eligibility sections
      expect(find.text('AUDIT TRAIL & VERIFICATION DETAILS'), findsOneWidget);
      expect(find.text('DATASET RETRAINING ELIGIBILITY'), findsOneWidget);
    });

    testWidgets('Citizen role sees read-only notice and cannot approve or reject annotations', (tester) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      ApiService.currentUser = AppUser(
        id: 'cit_01',
        name: 'Citizen Bob',
        email: 'bob@citizen.org',
        role: 'citizen',
      );

      await tester.pumpWidget(
        const MaterialApp(
          home: MlVerificationScreen(
            complaintId: 'CFX-2026-TEST-CITIZEN',
            category: 'Garbage / Waste',
            location: 'Central Park',
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Citizen notice must be displayed
      expect(
        find.text('Citizen accounts have read-only access. Approval and rejection are restricted to municipal reviewers.'),
        findsOneWidget,
      );

      // Action buttons must NOT be present
      expect(find.text('Approve'), findsNothing);
      expect(find.text('Reject'), findsNothing);
    });

    testWidgets('Rejecting annotations requires non-empty rejection reason dialog', (tester) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      ApiService.currentUser = AppUser(
        id: 'rev_02',
        name: 'Admin Alice',
        email: 'alice@admin.gov',
        role: 'admin',
      );

      await tester.pumpWidget(
        const MaterialApp(
          home: MlVerificationScreen(
            complaintId: 'CFX-2026-TEST-REJECT',
            category: 'Water Leakage',
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Tap Reject button
      final rejectBtn = find.text('Reject');
      await tester.tap(rejectBtn);
      await tester.pumpAndSettle();

      // Dialog must appear
      expect(find.text('Confirm Rejection'), findsOneWidget);
      expect(find.text('Rejection Reason *'), findsOneWidget);

      // Attempt to submit without entering reason -> validation error
      await tester.tap(find.text('Confirm Rejection'));
      await tester.pumpAndSettle();

      expect(find.text('Please provide a non-empty rejection reason.'), findsOneWidget);

      // Enter valid rejection reason
      await tester.enterText(find.byType(TextFormField), 'Bounding box coordinates do not encompass the full puddle.');
      await tester.pumpAndSettle();

      expect(find.text('Bounding box coordinates do not encompass the full puddle.'), findsOneWidget);
    });

    testWidgets('OfficerComplaintDetailScreen renders ML Data Status Summary card', (tester) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      ApiService.currentUser = AppUser(
        id: 'rev_03',
        name: 'Officer Dan',
        email: 'dan@civic.gov',
        role: 'municipality',
      );

      // Mock detail loader providing ml_data_summary
      final mockData = {
        'id': 'CFX-2026-DETAIL-TEST',
        'status': 'In Progress',
        'category': 'Pothole / Road Damage',
        'citizen_description': 'Major pothole near signal',
        'location': 'MG Road, Sector 5',
        'image_url': '/complaints/CFX-2026-DETAIL-TEST/image',
        'ml_data_summary': {
          'status': 'EXPORT ELIGIBLE',
          'human_annotation_count': 3,
          'verified_annotation_count': 3,
          'pending_annotation_count': 0,
          'rejected_annotation_count': 0,
          'dataset_eligibility_status': 'ELIGIBLE',
          'last_annotated_at': '2026-10-26T18:00:00Z',
          'last_annotated_by': 'officer@civicfix.test',
          'last_verified_at': '2026-10-26T18:30:00Z',
          'last_verifier': 'reviewer@civicfix.test',
        },
      };

      await tester.pumpWidget(
        MaterialApp(
          home: OfficerComplaintDetailScreen(
            complaintId: 'CFX-2026-DETAIL-TEST',
            customDetailLoader: (_) async => mockData,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Check ML Data Status Summary Card
      expect(find.text('ML DATA STATUS SUMMARY'), findsOneWidget);
      expect(find.text('EXPORT ELIGIBLE'), findsOneWidget);

      // Metric counts
      expect(find.text('Human Boxes'), findsOneWidget);
      expect(find.text('3'), findsWidgets); // 3 human boxes, 3 verified
      expect(find.text('Verified'), findsOneWidget);
      expect(find.text('Pending'), findsOneWidget);
      expect(find.text('Rejected'), findsOneWidget);

      // Dataset Eligibility & Lifecycle Separation Notice
      expect(find.text('ELIGIBLE'), findsOneWidget);
      expect(
        find.text('Separation Notice: Annotation and dataset eligibility operate independently of civic ticket status.'),
        findsOneWidget,
      );

      // Distinguishes Complaint status (In Progress) from Annotation status (EXPORT ELIGIBLE)
      expect(find.text('In Progress'), findsOneWidget);
    });
  });
}
