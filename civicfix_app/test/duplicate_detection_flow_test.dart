import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:civicfix_app/api_service.dart';
import 'package:civicfix_app/report_flow.dart';
import 'package:civicfix_app/core/theme/theme_controller.dart';
import 'package:civicfix_app/core/theme/app_theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // 1x1 valid PNG bytes for in-memory image rendering in widget tests
  final validPngBytes = Uint8List.fromList([
    0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
    0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
    0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
    0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
    0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41,
    0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
    0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00,
    0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
    0x42, 0x60, 0x82,
  ]);
  final sampleFile = XFile.fromData(validPngBytes, name: 'test_pothole.png');
  final potholeCategory = kCivicCategories.firstWhere((c) => c.id == 'pothole');
  final garbageCategory = kCivicCategories.firstWhere((c) => c.id == 'garbage');

  setUp(() {
    CivicThemeController.setThemeMode(ThemeMode.light);
    ApiService.checkNearbyDuplicateOverride = null;
    ApiService.checkAndCreateComplaintOverride = null;
  });

  tearDown(() {
    ApiService.checkNearbyDuplicateOverride = null;
    ApiService.checkAndCreateComplaintOverride = null;
  });

  group('Phase 2: Duplicate Complaint Detection Flow Tests', () {
    testWidgets('1. Active duplicate shows warning sheet with ID, category, distance, and status',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      ApiService.checkNearbyDuplicateOverride = ({
        required XFile imageFile,
        required String category,
        required double latitude,
        required double longitude,
        Uint8List? preOptimizedBytes,
      }) async {
        return {
          'has_duplicate': true,
          'is_potential_duplicate': true,
          'is_resolved': false,
          'message': 'A similar pothole issue has already been reported 18m away.',
          'existing_complaint': {
            'id': 'CFX-2026-DUP999',
            'category': 'Pothole / Road Damage',
            'status': 'In Progress',
            'distance_meters': 18.2,
          },
        };
      };

      final widget = createReviewStepScreenForTesting(
        imageFile: sampleFile,
        category: potholeCategory,
        severity: 'High',
        roadDamageScore: 82,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: widget,
        ),
      );
      await tester.pumpAndSettle();

      // Tap submit button to trigger pre-submission check
      await tester.tap(find.text('Submit Complaint'));
      await tester.pumpAndSettle();

      // Verify bottom sheet appeared with all required details
      expect(find.byKey(const Key('duplicate_warning_sheet')), findsOneWidget);
      expect(find.text('Similar Issue Reported Nearby'), findsOneWidget);
      expect(find.text('CFX-2026-DUP999'), findsOneWidget);
      expect(find.text('Pothole / Road Damage'), findsWidgets);
      expect(find.text('18 m away'), findsOneWidget);
      expect(find.text('In Progress'), findsWidgets);

      // Verify both action choices are present
      expect(find.byKey(const Key('track_existing_complaint_button')), findsOneWidget);
      expect(find.byKey(const Key('continue_different_issue_button')), findsOneWidget);
    });

    testWidgets('2. Choice B (Continue as Different Issue) submits with confirmDifferentIssue=true and succeeds',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      bool confirmedDifferentIssueSent = false;

      ApiService.checkNearbyDuplicateOverride = ({
        required XFile imageFile,
        required String category,
        required double latitude,
        required double longitude,
        Uint8List? preOptimizedBytes,
      }) async {
        return {
          'has_duplicate': true,
          'is_potential_duplicate': true,
          'is_resolved': false,
          'existing_complaint': {
            'id': 'CFX-2026-DUP888',
            'category': 'Pothole / Road Damage',
            'status': 'Submitted',
            'distance_meters': 25.0,
          },
        };
      };

      ApiService.checkAndCreateComplaintOverride = ({
        required XFile imageFile,
        required String category,
        String? severity,
        int? roadDamageScore,
        required double latitude,
        required double longitude,
        required String location,
        String? userDescription,
        Uint8List? preOptimizedBytes,
        bool confirmDifferentIssue = false,
      }) async {
        confirmedDifferentIssueSent = confirmDifferentIssue;
        return {
          'duplicate': false,
          'message': 'Complaint created.',
          'complaint': {
            'id': 'CFX-2026-NEW777',
            'status': 'Submitted',
            'category': category,
          },
        };
      };

      final widget = createReviewStepScreenForTesting(
        imageFile: sampleFile,
        category: potholeCategory,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: widget,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Submit Complaint'));
      await tester.pumpAndSettle();

      // Tap Choice B: Continue as a Different Issue
      final continueButton = find.byKey(const Key('continue_different_issue_button'));
      expect(continueButton, findsOneWidget);
      await tester.tap(continueButton);
      await tester.pumpAndSettle();

      // Verify confirmDifferentIssue flag was passed to API
      expect(confirmedDifferentIssueSent, isTrue);

      // Verify successful navigation to success screen with new ID
      expect(find.text('CFX-2026-NEW777'), findsOneWidget);
      expect(find.text('Complaint Submitted'), findsOneWidget);
    });

    testWidgets('3. Choice A (View / Track Existing Complaint) navigates to TimelineScreen',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      ApiService.checkNearbyDuplicateOverride = ({
        required XFile imageFile,
        required String category,
        required double latitude,
        required double longitude,
        Uint8List? preOptimizedBytes,
      }) async {
        return {
          'has_duplicate': true,
          'is_potential_duplicate': true,
          'is_resolved': false,
          'existing_complaint': {
            'id': 'CFX-2026-EXISTING101',
            'category': 'Pothole / Road Damage',
            'status': 'In Progress',
            'distance_meters': 12.0,
          },
        };
      };

      final widget = createReviewStepScreenForTesting(
        imageFile: sampleFile,
        category: potholeCategory,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: widget,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Submit Complaint'));
      await tester.pumpAndSettle();

      // Tap Choice A: Track Existing Complaint
      final trackButton = find.byKey(const Key('track_existing_complaint_button'));
      expect(trackButton, findsOneWidget);
      await tester.tap(trackButton);
      await tester.pumpAndSettle();

      // Verify navigation to TimelineScreen with existing ID
      expect(find.byType(TimelineScreen), findsOneWidget);
      expect(find.text('Track Complaint'), findsOneWidget);
      expect(find.text('ID: CFX-2026-EXISTING101'), findsOneWidget);
    });

    testWidgets('4. Resolved historical issue displays recurring issue messaging',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      ApiService.checkNearbyDuplicateOverride = ({
        required XFile imageFile,
        required String category,
        required double latitude,
        required double longitude,
        Uint8List? preOptimizedBytes,
      }) async {
        return {
          'has_duplicate': true,
          'is_potential_duplicate': false,
          'is_resolved': true,
          'message': 'A similar issue was previously resolved.',
          'existing_complaint': {
            'id': 'CFX-2026-RES404',
            'category': 'Garbage / Waste',
            'status': 'Resolved',
            'distance_meters': 30.0,
          },
        };
      };

      final widget = createReviewStepScreenForTesting(
        imageFile: sampleFile,
        category: garbageCategory,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: widget,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Submit Complaint'));
      await tester.pumpAndSettle();

      // Verify recurring issue warning modal
      expect(find.text('Previously Resolved Issue Found'), findsOneWidget);
      expect(find.text('CFX-2026-RES404'), findsOneWidget);
      expect(find.text('Resolved'), findsWidgets);
      expect(find.text('View Previous Resolution'), findsOneWidget);
      expect(find.text('Report as Recurring Issue'), findsOneWidget);
    });

    testWidgets('5. Clean report with no duplicate submits directly without warning sheet',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      ApiService.checkNearbyDuplicateOverride = ({
        required XFile imageFile,
        required String category,
        required double latitude,
        required double longitude,
        Uint8List? preOptimizedBytes,
      }) async {
        return {
          'has_duplicate': false,
          'is_potential_duplicate': false,
          'is_resolved': false,
          'existing_complaint': null,
        };
      };

      ApiService.checkAndCreateComplaintOverride = ({
        required XFile imageFile,
        required String category,
        String? severity,
        int? roadDamageScore,
        required double latitude,
        required double longitude,
        required String location,
        String? userDescription,
        Uint8List? preOptimizedBytes,
        bool confirmDifferentIssue = false,
      }) async {
        return {
          'duplicate': false,
          'message': 'Complaint created.',
          'complaint': {
            'id': 'CFX-2026-DIRECT01',
            'status': 'Submitted',
            'category': category,
          },
        };
      };

      final widget = createReviewStepScreenForTesting(
        imageFile: sampleFile,
        category: potholeCategory,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: widget,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Submit Complaint'));
      await tester.pumpAndSettle();

      // Warning sheet was NOT shown
      expect(find.byKey(const Key('duplicate_warning_sheet')), findsNothing);

      // Direct success screen rendered
      expect(find.text('CFX-2026-DIRECT01'), findsOneWidget);
      expect(find.text('Complaint Submitted'), findsOneWidget);
    });
  });
}
