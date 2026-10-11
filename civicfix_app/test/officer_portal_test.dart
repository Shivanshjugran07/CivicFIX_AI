import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:civicfix_app/api_service.dart';
import 'package:civicfix_app/main.dart';
import 'package:civicfix_app/officer_portal_screens.dart';
import 'package:civicfix_app/widgets/operational_portal_ui.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final mockSummary = {
    'overview': {
      'total_complaints': 15,
      'pending_review': 5,
      'in_progress': 4,
      'resolved': 6,
    },
    'attention': {
      'needs_human_review': 3,
      'high_priority': 2,
      'high_severity': 2,
      'ai_validation_issues': 1,
    },
    'dataset_readiness': {
      'severity_labels': 45,
      'severity_gate': 300,
      'priority_labels': 40,
      'priority_gate': 300,
      'human_review_labels': 25,
      'human_review_gate': 100,
      'training_readiness_status': 'COLLECTING VERIFIED LABELS',
    },
    'algorithms': [
      {
        'id': 'candidate1_yolo',
        'name': 'Candidate1 YOLOv8n',
        'role': 'Detection and civic category validation',
        'target': 'Detection and civic category validation',
        'output': 'Defect Bounding Boxes, Canonical Category',
        'status': 'ACTIVE / PRODUCTION',
        'is_active': true,
        'readiness_text': 'Production Active (100% Invariant MD5)',
        'progress_percent': 100.0,
      },
      {
        'id': 'random_forest',
        'name': 'Random Forest',
        'role': 'Final Severity (Low / Medium / High)',
        'target': 'Final Severity',
        'output': 'Severity: Low / Medium / High',
        'status': 'TRAINING GATED',
        'is_active': false,
        'readiness_text': '45 / 300 verified labels',
        'progress_percent': 15.0,
      },
      {
        'id': 'xgboost',
        'name': 'XGBoost',
        'role': 'Municipal Priority (Low / Medium / High, Risk score 0–100)',
        'target': 'Municipal Priority & Continuous Risk (0–100)',
        'output': 'Priority: Low / Medium / High | Risk: 0–100',
        'status': 'TRAINING GATED',
        'is_active': false,
        'readiness_text': '40 / 300 verified labels',
        'progress_percent': 13.3,
      },
      {
        'id': 'logistic_regression',
        'name': 'Logistic Regression',
        'role': 'Human Review Required (Yes / No, calibrated probability)',
        'target': 'Human Review Required',
        'output': 'Human Review: Yes / No (Calibrated Prob)',
        'status': 'TRAINING GATED',
        'is_active': false,
        'readiness_text': '25 / 100 verified labels',
        'progress_percent': 25.0,
      },
    ],
  };

  final mockComplaints = {
    'total': 1,
    'limit': 50,
    'offset': 0,
    'complaints': [
      {
        'id': 'CFX-2026-TEST-01',
        'category': 'Pothole / Road Damage',
        'severity': 'High',
        'priority': 'High',
        'status': 'Submitted',
        'location': 'Connaught Place, New Delhi',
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
    'location': '123 Main Street',
    'latitude': 28.6,
    'longitude': 77.2,
    'reported_at': '2026-10-01T10:00:00Z',
    'citizen_description': 'Deep road crack',
    'ai_analysis': {
      'detected_category': 'Pothole / Road Damage',
      'ai_confidence': 0.94,
      'ai_decision': 'VALIDATED',
      'ai_reason': 'YOLO visual detection confirmed',
    },
    'duplicate_of_complaint_id': null,
    'corroboration_count': 2,
    'existing_label': {
      'is_labeled': false,
    },
  };

  group('Authorized Municipal Officer Portal Tests', () {
    setUp(() {
      ApiService.authToken = null;
      ApiService.currentUser = null;
      OperationalPortalOpeningSplash.resetSession();
    });

    test('officer API request sends only the Firebase ID token', () async {
      final firebaseIdToken = 'firebase-test-id-token';
      http.Request? capturedRequest;
      final client = MockClient((request) async {
        capturedRequest = request;
        return http.Response(
          jsonEncode({
            'access_token': 'civicfix-test-jwt',
            'token_type': 'bearer',
            'user': {
              'id': 'usr_reviewer_01',
              'name': 'Reviewer',
              'email': 'reviewer@civicfix.test',
              'role': 'reviewer',
            },
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      final user = await http.runWithClient(
        () => ApiService.officerLogin(idToken: firebaseIdToken),
        () => client,
      );

      expect(capturedRequest, isNotNull);
      expect(capturedRequest!.method, 'POST');
      expect(capturedRequest!.url.path, '/auth/officer-login');
      expect(jsonDecode(capturedRequest!.body), {'id_token': firebaseIdToken});
      expect(ApiService.authToken, 'civicfix-test-jwt');
      expect(user.role, 'reviewer');
    });

    test('officer login uses a dedicated 60-second timeout', () {
      expect(ApiService.officerLoginTimeout, const Duration(seconds: 60));
      expect(ApiService.defaultTimeout, const Duration(seconds: 20));
    });

    test('officer login reports backend 503 as temporarily unavailable', () async {
      final client = MockClient((_) async => http.Response(
            '{"detail":"temporarily unavailable"}',
            503,
            headers: {'content-type': 'application/json'},
          ));

      await expectLater(
        http.runWithClient(
          () => ApiService.officerLogin(idToken: 'firebase-test-id-token'),
          () => client,
        ),
        throwsA(isA<Exception>().having(
          (error) => error.toString(),
          'message',
          contains('temporarily unavailable'),
        )),
      );
    });

    testWidgets('LoginScreen displays Authorized Officer section below citizen flow', (tester) async {
      tester.view.physicalSize = const Size(800, 2000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(const MaterialApp(home: LoginScreen()));
      await tester.pump();

      // Verify citizen login components are preserved
      expect(find.text("Don't have an account? Register"), findsOneWidget);
      expect(find.text('Continue as Guest'), findsOneWidget);

      // Verify dedicated Authorized Officer section is present
      expect(find.text('Authorized Officer'), findsOneWidget);
      expect(find.text('CivicFix AI Operational Portal'), findsOneWidget);
      expect(find.byIcon(Icons.shield_outlined), findsOneWidget);
    });

    testWidgets('Tapping CivicFix AI Operational Portal navigates to OfficerLoginScreen', (tester) async {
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

      final target = find.text('CivicFix AI Operational Portal');
      await tester.ensureVisible(target);
      await tester.tap(target);
      await tester.pumpAndSettle();

      expect(find.text('CivicFix AI'), findsOneWidget);
      expect(find.text('OPERATIONAL PORTAL'), findsOneWidget);
      expect(find.text('Report • Track • Build Cleaner Communities'), findsOneWidget);
      expect(find.text('Sign In as Officer'), findsOneWidget);
      expect(find.text('Back to Citizen Login'), findsOneWidget);
    });

    testWidgets('OfficerLoginScreen shows validation error when fields are empty', (tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(const MaterialApp(home: OfficerLoginScreen()));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Sign In as Officer'));
      await tester.pumpAndSettle();

      expect(find.text('Please enter your officer email and password.'), findsOneWidget);
    });

    testWidgets('OfficerDashboardScreen renders header, role badge, overview, attention, and queue', (tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      ApiService.authToken = 'test_reviewer_jwt_token';
      ApiService.currentUser = AppUser(
        id: 'usr_rev_101',
        name: 'Municipal Quality Officer',
        email: 'officer@civicfix.test',
        role: 'municipality',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: OfficerDashboardScreen(
            customSummaryLoader: () async => mockSummary,
            customComplaintsLoader: () async => mockComplaints,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Header verification
      expect(find.text('Operational Command Center'), findsOneWidget);
      expect(find.text('Municipal Quality Reviewer • MUNICIPALITY'), findsOneWidget);
      expect(find.textContaining('MUNICIPALITY'), findsOneWidget);

      // Tabs verification
      expect(find.text('Complaints Queue'), findsOneWidget);
      expect(find.text('AI & ML Governance'), findsOneWidget);

      // System Overview section
      expect(find.text('SYSTEM OVERVIEW'), findsOneWidget);
      expect(find.text('Total'), findsOneWidget);
      expect(find.text('Pending'), findsWidgets);
      expect(find.text('In Progress'), findsWidgets);
      expect(find.text('Resolved'), findsWidgets);

      // Attention Required section
      expect(find.text('ATTENTION REQUIRED'), findsOneWidget);
      expect(find.text('Human Review'), findsOneWidget);
      expect(find.text('High Priority'), findsWidgets);
      expect(find.text('High Severity'), findsWidgets);
      expect(find.text('AI Issues'), findsOneWidget);

      // Queue selector
      expect(find.text('All Complaints'), findsOneWidget);
      expect(find.text('ML Review Queue'), findsOneWidget);

      // Verify real complaint item from mock loader
      expect(find.text('CFX-2026-TEST-01'), findsOneWidget);
      expect(find.text('Connaught Place, New Delhi'), findsOneWidget);
    });

    testWidgets('AI & ML Governance tab renders 4 algorithms and dataset readiness gates', (tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      ApiService.authToken = 'test_jwt_token';
      ApiService.currentUser = AppUser(
        id: 'usr_rev_102',
        name: 'Lead AI Reviewer',
        email: 'lead@civicfix.test',
        role: 'reviewer',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: OfficerDashboardScreen(
            customSummaryLoader: () async => mockSummary,
            customComplaintsLoader: () async => mockComplaints,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Switch to AI & ML Governance tab
      await tester.tap(find.text('AI & ML Governance'));
      await tester.pumpAndSettle();

      // Check 4-Algorithm Supervision Matrix
      expect(find.text('4-ALGORITHM SUPERVISION MATRIX'), findsOneWidget);
      expect(find.text('Candidate1 YOLOv8n'), findsOneWidget);
      expect(find.text('Random Forest'), findsOneWidget);
      expect(find.text('XGBoost'), findsOneWidget);
      expect(find.text('Logistic Regression'), findsOneWidget);

      // Check Dataset Readiness Gates
      expect(find.text('DATASET READINESS GATES'), findsOneWidget);
      expect(find.textContaining('Severity Labels'), findsOneWidget);
      expect(find.textContaining('Random Forest'), findsWidgets);
      expect(find.textContaining('Priority Labels'), findsOneWidget);
      expect(find.textContaining('XGBoost'), findsWidgets);
      expect(find.textContaining('Human Review Labels'), findsOneWidget);
      expect(find.textContaining('Logistic Regression'), findsWidgets);
    });

    testWidgets('OfficerComplaintDetailScreen renders complaint info, AI analysis, and Verify ML Data button', (tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      ApiService.authToken = 'test_jwt_token';
      ApiService.currentUser = AppUser(
        id: 'usr_rev_103',
        name: 'Supervisor',
        email: 'supervisor@civicfix.test',
        role: 'admin',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: OfficerComplaintDetailScreen(
            complaintId: 'CFX-2026-TEST-99',
            customDetailLoader: (id) async => mockDetail,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Supervise CFX-2026-TEST-99'), findsOneWidget);
      expect(find.text('Verify ML Data'), findsOneWidget);
      expect(find.text('CURRENT STATUS'), findsOneWidget);
      expect(find.text('COMPLAINT INFORMATION'), findsOneWidget);
      expect(find.text('AI ANALYSIS'), findsOneWidget);
      expect(find.text('DUPLICATE / CORROBORATION INFORMATION'), findsOneWidget);
      expect(find.text('ML GROUND-TRUTH RECORD'), findsOneWidget);
    });
  });
}
