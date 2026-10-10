import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:civicfix_app/api_service.dart';
import 'package:civicfix_app/benchmark_review_screen.dart';

// Minimal valid 1x1 PNG bytes for testing image decoding and rendering
final Uint8List kTest1x1Png = Uint8List.fromList([
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D,
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
  0x0A, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49,
  0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
]);

Map<String, dynamic> _buildSampleCase({
  String caseId = 'case_001',
  int priority = 1,
  String imageFilename = 'pipe_leak_test.jpg',
  String? predClass = 'water_leak',
  int? predClassId = 4,
  double predConf = 0.6215,
  List<double>? predBbox = const [0.0599, 0.9374, 0.4327, 0.9989],
  String? gtClass,
  int? gtClassId,
  List<double>? gtBbox,
  String reason = 'High confidence prediction without ground truth annotation.',
  String recommendedAction = 'ADD_ANNOTATION',
  String rationale = 'Strong candidate for unannotated defect addition',
}) {
  return {
    'case_id': caseId,
    'priority': priority,
    'category_group': 'High-Confidence FP / Suspected Missing GT',
    'image_filename': imageFilename,
    'image_path': 'D:\\CivicFix\\datasets\\phase6_clean7\\images\\test\\$imageFilename',
    'predicted_class': predClass,
    'predicted_class_id': predClassId,
    'predicted_confidence': predConf,
    'predicted_bbox': predBbox,
    'ground_truth_class': gtClass,
    'ground_truth_class_id': gtClassId,
    'ground_truth_bbox': gtBbox,
    'max_gt_iou': 0.0,
    'reason_for_review': reason,
    'candidate_evidence': 'Candidate 1 proposal requires human verification.',
    'recommended_action': recommendedAction,
    'recommendation_rationale': rationale,
  };
}

void main() {
  setUp(() {
    ApiService.authToken = 'mock-test-token-jwt';
    ApiService.currentUser = AppUser(
      id: 'usr_reviewer_01',
      name: 'Municipal Lead Reviewer',
      email: 'reviewer@civicfix.gov',
      role: 'reviewer',
    );
  });

  tearDown(() {
    ApiService.authToken = null;
    ApiService.currentUser = null;
  });

  group('BenchmarkReviewScreen — Access Control & Role Enforcement', () {
    testWidgets('Blocks citizen users and displays Access Restricted message', (tester) async {
      ApiService.currentUser = AppUser(
        id: 'usr_citizen_01',
        name: 'John Citizen',
        email: 'citizen@example.com',
        role: 'citizen',
      );

      await tester.pumpWidget(
        const MaterialApp(
          home: BenchmarkReviewScreen(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Access Restricted'), findsOneWidget);
      expect(
        find.textContaining('restricted to verified municipal reviewers'),
        findsOneWidget,
      );
      expect(find.text('Return to Portal'), findsOneWidget);
    });

    testWidgets('Allows authorized reviewer and municipality roles', (tester) async {
      tester.view.physicalSize = const Size(1200, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      ApiService.currentUser = AppUser(
        id: 'usr_mun_01',
        name: 'Officer Sharma',
        email: 'officer@civicfix.gov',
        role: 'municipality',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: BenchmarkReviewScreen(
            customCasesLoader: ({action, category, limit = 100, offset = 0, priority}) async {
              return {
                'total': 1,
                'cases': [_buildSampleCase()],
              };
            },
            customImageBytesLoader: (caseId) async => kTest1x1Png,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('BENCHMARK REVIEW'), findsOneWidget);
      expect(find.text('LOCAL PROPOSALS'), findsOneWidget);
      expect(find.text('case_001'), findsOneWidget);
    });
  });

  group('BenchmarkReviewScreen — Rendering States & Metadata', () {
    testWidgets('Renders case progress, ID, priority badge, and discrepancy details', (tester) async {
      tester.view.physicalSize = const Size(1200, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final sample = _buildSampleCase(
        caseId: 'case_048',
        priority: 2,
        predClass: 'road_crack',
        predConf: 0.4954,
        gtClass: 'pothole',
        gtClassId: 0,
        gtBbox: const [0.2444, 0.7292, 1.0, 0.9417],
        recommendedAction: 'CORRECT_CATEGORY',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: BenchmarkReviewScreen(
            customCasesLoader: ({action, category, limit = 100, offset = 0, priority}) async {
              return {
                'total': 83,
                'cases': [sample],
              };
            },
            customImageBytesLoader: (caseId) async => kTest1x1Png,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('case_048'), findsOneWidget);
      expect(find.text('P2 DUAL/CONF'), findsOneWidget);
      expect(find.text('Case 1 of 1 (Total 83)'), findsOneWidget);
      expect(find.text('GROUND TRUTH'), findsOneWidget);
      expect(find.text('pothole'), findsOneWidget);
      expect(find.text('CANDIDATE 1 YOLOV8N'), findsOneWidget);
      expect(find.text('road_crack (49.5%)'), findsOneWidget);
    });

    testWidgets('Shows error view with retry button on loading failure', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: BenchmarkReviewScreen(
            customCasesLoader: ({action, category, limit = 100, offset = 0, priority}) async {
              throw Exception('Network unreachable or server offline');
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Failed to Load Benchmark Queue'), findsOneWidget);
      expect(find.text('Network unreachable or server offline'), findsOneWidget);
      expect(find.text('Try Again'), findsOneWidget);
    });

    testWidgets('Shows empty view when no cases match filters', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: BenchmarkReviewScreen(
            customCasesLoader: ({action, category, limit = 100, offset = 0, priority}) async {
              return {'total': 0, 'cases': []};
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('No Discrepancy Cases Found'), findsOneWidget);
      expect(find.text('Reset Filters'), findsOneWidget);
    });
  });

  group('BenchmarkReviewScreen — Action Selection & Canonical Class Validation', () {
    testWidgets('Selects all 7 decision actions and updates UI controls', (tester) async {
      tester.view.physicalSize = const Size(1200, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final sample = _buildSampleCase();

      await tester.pumpWidget(
        MaterialApp(
          home: BenchmarkReviewScreen(
            customCasesLoader: ({action, category, limit = 100, offset = 0, priority}) async {
              return {'total': 1, 'cases': [sample]};
            },
            customImageBytesLoader: (caseId) async => kTest1x1Png,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Action 1: Confirm Detection
      await tester.tap(find.text('Confirm Detection'));
      await tester.pumpAndSettle();
      expect(find.text('Submit Confirm Detection'), findsOneWidget);

      // Action 2: Add Unannotated Defect
      await tester.tap(find.text('Add Unannotated Defect'));
      await tester.pumpAndSettle();
      expect(find.text('Submit Add Unannotated Defect'), findsOneWidget);
      expect(find.text('CANONICAL CIVICFIX CLASS (SELECT ONE)'), findsOneWidget);

      // Action 3: Correct Category
      await tester.tap(find.text('Correct Category'));
      await tester.pumpAndSettle();
      expect(find.text('Submit Correct Category'), findsOneWidget);
      expect(find.text('CANONICAL CIVICFIX CLASS (SELECT ONE)'), findsOneWidget);

      // Action 4: Refine Bounding Box
      await tester.tap(find.text('Refine Bounding Box'));
      await tester.pumpAndSettle();
      expect(find.text('Submit Refine Bounding Box'), findsOneWidget);
      expect(find.text('COORDINATE FINE-TUNING (NORMALIZED [0.0 - 1.0])'), findsOneWidget);

      // Action 5: Confirm Dual Defect
      await tester.tap(find.text('Confirm Dual Defect'));
      await tester.pumpAndSettle();
      expect(find.text('Submit Confirm Dual Defect'), findsOneWidget);

      // Action 6: Reject Prediction (FP)
      await tester.tap(find.text('Reject Prediction (FP)'));
      await tester.pumpAndSettle();
      expect(find.text('Submit Reject Prediction (FP)'), findsOneWidget);

      // Action 7: Uncertain / On-Site Survey
      await tester.tap(find.text('Uncertain / On-Site Survey'));
      await tester.pumpAndSettle();
      expect(find.text('Submit Uncertain / On-Site Survey'), findsOneWidget);
    });

    testWidgets('Validates required canonical class for Correct Category', (tester) async {
      tester.view.physicalSize = const Size(1200, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final sample = _buildSampleCase(
        gtClassId: null,
        predClassId: null,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: BenchmarkReviewScreen(
            customCasesLoader: ({action, category, limit = 100, offset = 0, priority}) async {
              return {'total': 1, 'cases': [sample]};
            },
            customImageBytesLoader: (caseId) async => kTest1x1Png,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Correct Category'));
      await tester.pumpAndSettle();

      // Submit without selecting class
      await tester.tap(find.text('Submit Correct Category'));
      await tester.pumpAndSettle();

      // Should show validation error message
      expect(find.text('Please select a canonical corrected class.'), findsOneWidget);
    });
  });

  group('BenchmarkReviewScreen — Review Submission & Ledger Recording', () {
    testWidgets('Submits decision with notes and marks case as SAVED without auto-advancing', (tester) async {
      tester.view.physicalSize = const Size(1200, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final sample = _buildSampleCase(caseId: 'case_002');
      String? submittedCaseId;
      String? submittedAction;
      String? submittedNotes;

      await tester.pumpWidget(
        MaterialApp(
          home: BenchmarkReviewScreen(
            customCasesLoader: ({action, category, limit = 100, offset = 0, priority}) async {
              return {'total': 1, 'cases': [sample]};
            },
            customImageBytesLoader: (caseId) async => kTest1x1Png,
            customSubmitHandler: ({
              required String caseId,
              required String action,
              int? correctedClassId,
              String? correctedClassName,
              List<List<double>>? proposedBboxes,
              String? notes,
            }) async {
              submittedCaseId = caseId;
              submittedAction = action;
              submittedNotes = notes;
              return {
                'status': 'success',
                'audit_record': {'audit_id': 'aud_test_9988'},
              };
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Select Confirm Detection
      await tester.tap(find.text('Confirm Detection'));
      await tester.pumpAndSettle();

      // Enter notes
      await tester.enterText(
        find.byType(TextField),
        'Verified asphalt depression corresponds to genuine defect.',
      );

      // Submit
      await tester.tap(find.text('Submit Confirm Detection'));
      await tester.pump(); // Start submission

      expect(submittedCaseId, equals('case_002'));
      expect(submittedAction, equals('CONFIRM'));
      expect(submittedNotes, equals('Verified asphalt depression corresponds to genuine defect.'));

      await tester.pumpAndSettle(); // Complete submission

      // Verify success message and saved badge
      expect(find.text('SAVED'), findsOneWidget);
      expect(
        find.text('Decision successfully saved in audit ledger (aud_test_9988).'),
        findsOneWidget,
      );
      // Case ID remains on case_002 (no unexpected auto-advance)
      expect(find.text('case_002'), findsOneWidget);
    });

    testWidgets('Displays server-side error message on failure without clearing user inputs', (tester) async {
      tester.view.physicalSize = const Size(1200, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final sample = _buildSampleCase(
        caseId: 'case_003',
        recommendedAction: 'CONFIRM',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: BenchmarkReviewScreen(
            customCasesLoader: ({action, category, limit = 100, offset = 0, priority}) async {
              return {'total': 1, 'cases': [sample]};
            },
            customImageBytesLoader: (caseId) async => kTest1x1Png,
            customSubmitHandler: ({
              required String caseId,
              required String action,
              int? correctedClassId,
              String? correctedClassName,
              List<List<double>>? proposedBboxes,
              String? notes,
            }) async {
              throw Exception('Database/filesystem lock conflict on audit ledger.');
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'Test notes to retain');
      await tester.tap(find.text('Submit Confirm Detection'));
      await tester.pumpAndSettle();

      expect(
        find.text('Database/filesystem lock conflict on audit ledger.'),
        findsOneWidget,
      );
      // Notes are preserved
      expect(find.text('Test notes to retain'), findsOneWidget);
    });
  });

  group('BenchmarkReviewScreen — Navigation & Bounding Box Coordinates', () {
    testWidgets('Navigates between multiple cases and updates boundary states', (tester) async {
      tester.view.physicalSize = const Size(1200, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final case1 = _buildSampleCase(caseId: 'case_001');
      final case2 = _buildSampleCase(caseId: 'case_002');

      await tester.pumpWidget(
        MaterialApp(
          home: BenchmarkReviewScreen(
            customCasesLoader: ({action, category, limit = 100, offset = 0, priority}) async {
              return {'total': 2, 'cases': [case1, case2]};
            },
            customImageBytesLoader: (caseId) async => kTest1x1Png,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('case_001'), findsOneWidget);
      expect(find.text('1 / 2'), findsOneWidget);

      // Forward navigation
      await tester.tap(find.byTooltip('Next Case'));
      await tester.pumpAndSettle();

      expect(find.text('case_002'), findsOneWidget);
      expect(find.text('2 / 2'), findsOneWidget);

      // Backward navigation
      await tester.tap(find.byTooltip('Previous Case'));
      await tester.pumpAndSettle();

      expect(find.text('case_001'), findsOneWidget);
      expect(find.text('1 / 2'), findsOneWidget);
    });

    testWidgets('Adjusts coordinate fine-tuning sliders for Refine Bounding Box', (tester) async {
      tester.view.physicalSize = const Size(1200, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final sample = _buildSampleCase(
        predBbox: [0.1, 0.2, 0.8, 0.9],
        recommendedAction: 'CORRECT_BOX',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: BenchmarkReviewScreen(
            customCasesLoader: ({action, category, limit = 100, offset = 0, priority}) async {
              return {'total': 1, 'cases': [sample]};
            },
            customImageBytesLoader: (caseId) async => kTest1x1Png,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('COORDINATE FINE-TUNING (NORMALIZED [0.0 - 1.0])'), findsOneWidget);
      expect(find.text('X1 (Left)'), findsOneWidget);
      expect(find.text('Y1 (Top)'), findsOneWidget);
      expect(find.text('X2 (Right)'), findsOneWidget);
      expect(find.text('Y2 (Bottom)'), findsOneWidget);
      expect(find.byType(Slider), findsNWidgets(4));
    });
  });

  group('BenchmarkReviewScreen — Responsive Header Layout & Zero-Overflow', () {
    for (final width in [320.0, 360.0, 390.0, 412.0, 768.0, 1200.0]) {
      testWidgets('Renders header and controls with zero overflow at width ${width.toInt()}px', (tester) async {
        tester.view.physicalSize = Size(width, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final sample = _buildSampleCase(
          caseId: 'case_001',
          priority: 2,
          recommendedAction: 'CORRECT_BOX',
        );

        await tester.pumpWidget(
          MaterialApp(
            home: BenchmarkReviewScreen(
              customCasesLoader: ({action, category, limit = 100, offset = 0, priority}) async {
                return {'total': 1, 'cases': [sample]};
              },
              customImageBytesLoader: (caseId) async => kTest1x1Png,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('BENCHMARK REVIEW'), findsOneWidget);
        expect(find.text('LOCAL PROPOSALS'), findsOneWidget);
        expect(find.text('case_001'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('Renders header with zero overflow under 1.4x text scaling at width 320px', (tester) async {
      tester.view.physicalSize = const Size(320.0, 800.0);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final sample = _buildSampleCase(
        caseId: 'case_001',
        priority: 1,
        recommendedAction: 'CONFIRM',
      );

      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: const TextScaler.linear(1.4),
            ),
            child: child!,
          ),
          home: BenchmarkReviewScreen(
            customCasesLoader: ({action, category, limit = 100, offset = 0, priority}) async {
              return {'total': 1, 'cases': [sample]};
            },
            customImageBytesLoader: (caseId) async => kTest1x1Png,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('BENCHMARK REVIEW'), findsOneWidget);
      expect(find.text('LOCAL PROPOSALS'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}


