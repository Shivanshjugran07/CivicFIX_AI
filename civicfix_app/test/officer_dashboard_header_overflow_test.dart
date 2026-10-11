import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:civicfix_app/api_service.dart';
import 'package:civicfix_app/officer_portal_screens.dart';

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
    'algorithms': [],
  };

  final mockComplaints = {
    'total': 0,
    'limit': 50,
    'offset': 0,
    'complaints': [],
  };

  setUp(() {
    ApiService.authToken = 'test_token';
    ApiService.currentUser = AppUser(
      id: 'usr_rev_101',
      name: 'Municipal Quality Officer',
      email: 'officer@civicfix.test',
      role: 'municipality',
    );
  });

  for (final width in [320.0, 360.0, 375.0, 390.0, 412.0, 600.0, 768.0, 1024.0]) {
    testWidgets('Header does not overflow RenderFlex at width $width', (tester) async {
      tester.view.physicalSize = Size(width, 800);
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

      // Check for RenderFlex overflow exception
      expect(tester.takeException(), isNull, reason: 'RenderFlex overflow occurred at width $width');

      // Verify the badge text is present
      expect(find.text('SYSTEM OPERATIONAL'), findsOneWidget);
      expect(find.text('CIVICFIX AI'), findsOneWidget);
    });
  }

  testWidgets('Header does not overflow with 1.3x text scaling at narrow mobile width 360.0', (tester) async {
    tester.view.physicalSize = const Size(360.0, 800.0);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(useMaterial3: true),
        builder: (context, child) {
          return MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: const TextScaler.linear(1.3),
            ),
            child: child!,
          );
        },
        home: OfficerDashboardScreen(
          customSummaryLoader: () async => mockSummary,
          customComplaintsLoader: () async => mockComplaints,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull, reason: 'RenderFlex overflow occurred at 1.3x text scale');
    expect(find.text('SYSTEM OPERATIONAL'), findsOneWidget);
    expect(find.text('CIVICFIX AI'), findsOneWidget);
  });
}
