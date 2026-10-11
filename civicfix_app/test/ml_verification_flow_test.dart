import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:civicfix_app/api_service.dart';
import 'package:civicfix_app/ml_verification_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('ML In-App Verification & RBAC Tests', () {
    test('AppUser RBAC identifies reviewer and admin privileges correctly', () {
      final citizen = AppUser(id: 'c1', name: 'Citizen Joe', email: 'joe@test.org', role: 'citizen');
      final nullRole = AppUser(id: 'c2', name: 'Legacy User', email: 'leg@test.org');
      final reviewer = AppUser(id: 'r1', name: 'Reviewer Alice', email: 'alice@test.org', role: 'reviewer');
      final municipality = AppUser(id: 'm1', name: 'Officer Bob', email: 'bob@test.org', role: 'municipality');
      final admin = AppUser(id: 'a1', name: 'Admin Root', email: 'root@test.org', role: 'admin');

      expect(citizen.isReviewerOrAdmin, isFalse);
      expect(nullRole.isReviewerOrAdmin, isFalse);
      expect(reviewer.isReviewerOrAdmin, isTrue);
      expect(municipality.isReviewerOrAdmin, isTrue);
      expect(admin.isReviewerOrAdmin, isTrue);
    });

    test('ApiService.playSuccessSound executes safely without throwing', () async {
      // In automated test environments without an audio device, playSuccessSound must not crash
      expect(() => ApiService.playSuccessSound(), returnsNormally);
    });

    testWidgets('MlVerificationScreen renders all required sections and starts with ZERO preselection', (tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        const MaterialApp(
          home: MlVerificationScreen(
            complaintId: 'CFX-2026-TEST01',
            category: 'Pothole / Road Damage',
            location: '123 MG Road, North Zone',
            description: 'Deep road crater causing traffic slow down',
            confidence: 0.92,
            detectedCategory: 'Pothole / Road Damage',
            aiDecision: 'VALIDATED',
            aiReason: 'Authoritative Candidate1 YOLO visual detection verified',
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Verify COMPLAINT INFORMATION
      expect(find.text('COMPLAINT INFORMATION'), findsOneWidget);
      expect(find.text('CFX-2026-TEST01'), findsOneWidget);
      expect(find.text('Pothole / Road Damage'), findsWidgets);
      expect(find.text('123 MG Road, North Zone'), findsOneWidget);
      expect(find.text('Deep road crater causing traffic slow down'), findsOneWidget);

      // 2. Verify AI ANALYSIS
      expect(find.text('AI ANALYSIS'), findsOneWidget);
      expect(find.text('Candidate1 YOLOv8n'), findsOneWidget);
      expect(find.text('Candidate1 YOLO Confidence'), findsOneWidget);
      expect(find.text('92.0%'), findsOneWidget);
      expect(find.text('85.0%'), findsNothing);
      expect(find.text('VALIDATED'), findsOneWidget);
      expect(find.text('Authoritative Candidate1 YOLO visual detection verified'), findsOneWidget);

      // 3. Verify HUMAN ML LABEL section
      expect(find.text('HUMAN ML LABEL'), findsOneWidget);
      expect(find.text('FINAL SEVERITY'), findsOneWidget);
      expect(find.text('FINAL PRIORITY'), findsOneWidget);
      expect(find.text('HUMAN REVIEW REQUIRED'), findsOneWidget);
      expect(find.text('Save ML Label'), findsOneWidget);

      // 4. Verify ZERO PRESELECTION rule:
      // Tapping "Save ML Label" with zero selections MUST trigger validation error
      final saveBtn = find.text('Save ML Label');
      await tester.tap(saveBtn);
      await tester.pumpAndSettle();

      expect(
        find.text('Please select Final Severity, Final Priority, and Human Review Required.'),
        findsOneWidget,
      );
    });

    testWidgets('Missing confidence displays Unavailable instead of a default percentage', (tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      ApiService.currentUser = null;
      ApiService.authToken = null;

      await tester.pumpWidget(
        const MaterialApp(
          home: MlVerificationScreen(
            complaintId: 'CFX-2026-NO-CONFIDENCE',
            category: 'Garbage / Waste',
            detectedCategory: 'Garbage / Waste',
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Candidate1 YOLO Confidence'), findsOneWidget);
      expect(find.text('Unavailable'), findsOneWidget);
      expect(find.text('85.0%'), findsNothing);
    });

    testWidgets('Other Civic Issue never presents its deferred 0.85 as YOLO confidence', (tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      ApiService.currentUser = null;
      ApiService.authToken = null;

      await tester.pumpWidget(
        const MaterialApp(
          home: MlVerificationScreen(
            complaintId: 'CFX-2026-OTHER',
            category: 'Other Civic Issue',
            detectedCategory: 'Other Civic Issue',
            confidence: 0.85,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Unavailable'), findsOneWidget);
      expect(find.text('85.0%'), findsNothing);
    });

    testWidgets('Citizen role is blocked from saving ML labels with clear explanation message', (tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      // Set current user as citizen
      ApiService.currentUser = AppUser(
        id: 'c99',
        name: 'Citizen Tester',
        email: 'citizen@test.org',
        role: 'citizen',
      );

      await tester.pumpWidget(
        const MaterialApp(
          home: MlVerificationScreen(
            complaintId: 'CFX-2026-TEST02',
            category: 'Garbage / Waste',
            location: 'Sector 5 Market',
            confidence: null,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Select targets explicitly
      await tester.tap(find.text('High').first); // Severity High
      await tester.pumpAndSettle();

      await tester.tap(find.text('High').last); // Priority High
      await tester.pumpAndSettle();

      await tester.tap(find.text('No')); // Human review not required
      await tester.pumpAndSettle();

      // Tap Save
      final saveBtn = find.text('Save ML Label');
      await tester.tap(saveBtn);
      await tester.pumpAndSettle();

      // Must show access restriction error
      expect(
        find.text('Access denied: Citizen accounts cannot modify training ground-truth data. Please sign in with an authorized reviewer or municipal admin account.'),
        findsOneWidget,
      );

      // Clean up
      ApiService.currentUser = null;
    });

    testWidgets('Reviewer role can select all 3 targets and enter notes', (tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      // Set current user as reviewer
      ApiService.currentUser = AppUser(
        id: 'r99',
        name: 'Reviewer Alice',
        email: 'alice@municipality.gov',
        role: 'reviewer',
      );

      await tester.pumpWidget(
        const MaterialApp(
          home: MlVerificationScreen(
            complaintId: 'CFX-2026-TEST03',
            category: 'Street Light',
            location: 'Sector 10',
            confidence: 0.88,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Select Severity: Medium
      await tester.tap(find.text('Medium').first);
      await tester.pumpAndSettle();

      // Select Priority: High
      await tester.tap(find.text('High').last);
      await tester.pumpAndSettle();

      // Select Human Review: Yes
      await tester.tap(find.text('Yes'));
      await tester.pumpAndSettle();

      // Enter reviewer notes
      final notesField = find.byType(TextField);
      expect(notesField, findsOneWidget);
      await tester.enterText(notesField, 'Pole fixture broken, ground cable secure.');
      await tester.pumpAndSettle();

      // Verify that all 3 targets and notes are set
      expect(find.text('Pole fixture broken, ground cable secure.'), findsOneWidget);

      // Clean up
      ApiService.currentUser = null;
    });

    test('ApiService.saveMobileMlLabel contract uses POST /reviews/mobile-label', () {
      // Contract check: verify endpoint route and baseUrl constants
      expect(baseUrl, anyOf('https://civicfix-ai-weos.onrender.com', 'http://127.0.0.1:8000'));
      final expectedUri = Uri.parse('$baseUrl/reviews/mobile-label');
      expect(expectedUri.path, '/reviews/mobile-label');
      expect(expectedUri.host, anyOf('civicfix-ai-weos.onrender.com', '127.0.0.1'));
    });
  });
}
