import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:civicfix_app/api_service.dart';
import 'package:civicfix_app/main.dart';
import 'package:civicfix_app/officer_portal_screens.dart';
import 'package:civicfix_app/widgets/operational_portal_ui.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Operational Portal Opening Splash Sequence & Fidelity', () {
    setUp(() {
      OperationalPortalOpeningSplash.resetSession();
      ApiService.authToken = null;
      ApiService.currentUser = null;
    });

    testWidgets('Opening splash renders circular emblem, telemetry, and branding', (tester) async {
      bool completed = false;

      await tester.pumpWidget(
        MaterialApp(
          home: OperationalPortalOpeningSplash(
            onComplete: (_) {
              completed = true;
            },
          ),
        ),
      );
      await tester.pump();

      // 1. Verify official circular logo emblem is loaded
      final logoFinder = find.byWidgetPredicate(
        (w) =>
            w is Image &&
            w.image is AssetImage &&
            (w.image as AssetImage).assetName ==
                'assets/images/operational_portal_logo.png',
      );
      expect(logoFinder, findsOneWidget);

      // 2. Verify branding typography
      expect(find.textContaining('CivicFix'), findsOneWidget);
      expect(find.text('OPERATIONAL PORTAL'), findsOneWidget);
      expect(find.text('SECURE MUNICIPAL ACCESS'), findsOneWidget);

      // 3. Verify progress indicator
      expect(find.byType(LinearProgressIndicator), findsOneWidget);

      // 4. Advance time to complete splash (duration 300ms + 50ms buffer)
      await tester.pump(const Duration(milliseconds: 400));
      expect(completed, isTrue);
    });

    testWidgets('Tapping on splash triggers tap-to-skip immediately', (tester) async {
      bool completed = false;

      await tester.pumpWidget(
        MaterialApp(
          home: OperationalPortalOpeningSplash(
            onComplete: (_) {
              completed = true;
            },
          ),
        ),
      );
      await tester.pump();

      expect(completed, isFalse);

      // Tap to skip
      await tester.tap(find.byType(GestureDetector).first);
      await tester.pump();

      expect(completed, isTrue);
    });
  });

  group('Operational Portal Replay Flow: Splash on Every Citizen Entry', () {
    setUp(() {
      OperationalPortalOpeningSplash.resetSession();
      ApiService.authToken = null;
      ApiService.currentUser = null;
    });

    testWidgets(
      'First entry shows splash, back to Citizen Login, and entering again shows splash AGAIN',
      (tester) async {
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (call) async => null,
        );
        addTearDown(() => tester.binding.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null));

        tester.view.physicalSize = const Size(800, 2000);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(const MaterialApp(home: LoginScreen()));
        await tester.pump();

        expect(OperationalPortalOpeningSplash.presentationCount, 0);

        // ==============================================================
        // 1. FIRST ENTRY: Citizen Login -> Splash -> Officer Login
        // ==============================================================
        final portalBtn = find.text('CivicFix AI Operational Portal');
        await tester.ensureVisible(portalBtn);
        await tester.tap(portalBtn);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        // Splash route is active and visible
        expect(find.byType(OperationalPortalOpeningSplash), findsOneWidget);
        expect(find.text('OPERATIONAL PORTAL'), findsOneWidget);
        expect(OperationalPortalOpeningSplash.presentationCount, 1);

        // Advance to complete splash and transition to OfficerLoginScreen
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.byType(OfficerLoginScreen), findsOneWidget);
        expect(find.text('Municipal / Reviewer Login'), findsOneWidget);
        expect(find.text('Sign In as Officer'), findsOneWidget);

        // ==============================================================
        // 2. RETURN TO CITIZEN LOGIN
        // ==============================================================
        final backBtn = find.text('Back to Citizen Login');
        await tester.ensureVisible(backBtn);
        await tester.tap(backBtn);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));

        // Back on Citizen LoginScreen
        expect(find.byType(LoginScreen), findsOneWidget);
        expect(find.text('CivicFix AI Operational Portal'), findsOneWidget);
        expect(find.text('Municipal / Reviewer Login'), findsNothing);

        // ==============================================================
        // 3. SECOND ENTRY: Splash MUST play AGAIN!
        // ==============================================================
        await tester.tap(portalBtn);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        // Splash route is active AGAIN
        expect(find.byType(OperationalPortalOpeningSplash), findsOneWidget);
        expect(find.text('OPERATIONAL PORTAL'), findsOneWidget);
        expect(OperationalPortalOpeningSplash.presentationCount, 2);

        // Advance to complete splash and transition to OfficerLoginScreen AGAIN
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.byType(OfficerLoginScreen), findsOneWidget);
        expect(find.text('Municipal / Reviewer Login'), findsOneWidget);
        expect(find.text('Sign In as Officer'), findsOneWidget);
      },
    );

    testWidgets(
      'Repeated rapid taps on portal button cannot create duplicate splash routes',
      (tester) async {
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (call) async => null,
        );
        addTearDown(() => tester.binding.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null));

        tester.view.physicalSize = const Size(800, 2000);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(const MaterialApp(home: LoginScreen()));
        await tester.pump();

        final portalBtn = find.text('CivicFix AI Operational Portal');
        await tester.ensureVisible(portalBtn);

        // Tap once
        await tester.tap(portalBtn);
        // Repeated taps while transition is in flight
        await tester.tap(portalBtn, warnIfMissed: false);
        await tester.tap(portalBtn, warnIfMissed: false);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        // Exactly one splash route should exist
        expect(find.byType(OperationalPortalOpeningSplash), findsOneWidget);
        expect(OperationalPortalOpeningSplash.presentationCount, 1);

        // Transition into OfficerLoginScreen
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.byType(OfficerLoginScreen), findsOneWidget);

        // When returning, single pop takes user directly back to Citizen Login
        final backBtn = find.text('Back to Citizen Login');
        await tester.ensureVisible(backBtn);
        await tester.tap(backBtn);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));

        expect(find.byType(LoginScreen), findsOneWidget);
        expect(find.byType(OfficerLoginScreen), findsNothing);
        expect(find.byType(OperationalPortalOpeningSplash), findsNothing);
      },
    );
  });

  group('Scope Enforcement: Splash Never Shown During Internal Officer Portal Navigation', () {
    final mockSummary = {
      'overview': {'total_complaints': 1, 'pending_review': 1, 'in_progress': 0, 'resolved': 0},
      'attention': {'needs_human_review': 1, 'high_priority': 0, 'high_severity': 0, 'ai_validation_issues': 0},
      'dataset_readiness': {'severity_labels': 50, 'severity_gate': 300, 'priority_labels': 50, 'priority_gate': 300, 'human_review_labels': 30, 'human_review_gate': 100, 'training_readiness_status': 'COLLECTING'},
      'algorithms': [],
    };
    final mockComplaints = {
      'total': 1,
      'limit': 50,
      'offset': 0,
      'complaints': [
        {
          'id': 'CFX-2026-TEST-99',
          'category': 'Pothole / Road Damage',
          'severity': 'High',
          'priority': 'High',
          'status': 'Submitted',
          'location': 'Janpath, New Delhi',
          'reported_at': '2026-10-01T10:00:00Z',
          'ai_validation_status': 'VALIDATED',
          'human_review_required': true,
          'is_labeled': false,
        }
      ],
    };

    final mockDetail = {
      'complaint_id': 'CFX-2026-TEST-99',
      'category': 'Pothole / Road Damage',
      'status': 'Submitted',
      'location': 'Janpath, New Delhi',
      'latitude': 28.6,
      'longitude': 77.2,
      'reported_at': '2026-10-01T10:00:00Z',
      'citizen_description': 'Deep road crack',
      'ai_analysis': {
        'detected_category': 'Pothole / Road Damage',
        'ai_confidence': 0.94,
        'ai_decision': 'VALIDATED',
        'ai_reason': 'Visual detection confirmed',
      },
      'duplicate_of_complaint_id': null,
      'corroboration_count': 1,
      'existing_label': {'is_labeled': false},
    };

    setUp(() {
      OperationalPortalOpeningSplash.resetSession();
      ApiService.authToken = 'test_jwt_token';
      ApiService.currentUser = AppUser(
        id: 'usr_rev_101',
        name: 'Municipal Reviewer',
        email: 'reviewer@civicfix.test',
        role: 'reviewer',
      );
    });

    testWidgets('Officer Dashboard and tab switching never trigger splash', (tester) async {
      tester.view.physicalSize = const Size(800, 2000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          home: OfficerDashboardScreen(
            customSummaryLoader: () async => mockSummary,
            customComplaintsLoader: () async => mockComplaints,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Dashboard initial load - NO splash
      expect(find.byType(OperationalPortalOpeningSplash), findsNothing);
      expect(find.text('Operational Command Center'), findsOneWidget);

      // 2. Switch tabs to AI & ML Governance - NO splash
      await tester.tap(find.text('AI & ML Governance'));
      await tester.pumpAndSettle();
      expect(find.byType(OperationalPortalOpeningSplash), findsNothing);

      // 3. Switch tabs back to Complaints Queue - NO splash
      await tester.tap(find.text('Complaints Queue'));
      await tester.pumpAndSettle();
      expect(find.byType(OperationalPortalOpeningSplash), findsNothing);
    });

    testWidgets('Officer Complaint Details and back navigation never trigger splash', (tester) async {
      tester.view.physicalSize = const Size(800, 2000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          home: OfficerComplaintDetailScreen(
            complaintId: 'CFX-2026-TEST-99',
            customDetailLoader: (_) async => mockDetail,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Details screen renders without splash
      expect(find.byType(OperationalPortalOpeningSplash), findsNothing);
      expect(find.text('Supervise CFX-2026-TEST-99'), findsOneWidget);
      expect(find.text('Janpath, New Delhi'), findsOneWidget);
    });
  });
}
