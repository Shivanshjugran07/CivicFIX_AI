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

  // Valid 1x1 PNG bytes for widget test image previews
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
  final sampleFile = XFile.fromData(validPngBytes, name: 'test_ambiguous.png');
  final garbageCategory = kCivicCategories.firstWhere((c) => c.id == 'garbage');
  final potholeCategory = kCivicCategories.firstWhere((c) => c.id == 'pothole');

  setUp(() {
    CivicThemeController.setThemeMode(ThemeMode.light);
    ApiService.getNearbyRoadsOverride = null;
    ApiService.checkNearbyDuplicateOverride = null;
    ApiService.checkAndCreateComplaintOverride = null;
  });

  tearDown(() {
    ApiService.getNearbyRoadsOverride = null;
    ApiService.checkNearbyDuplicateOverride = null;
    ApiService.checkAndCreateComplaintOverride = null;
  });

  group('Pending Municipal Review Flow Specificity Tests', () {
    testWidgets(
        '1. Pending Municipal Review skips "What is the issue?" subcategory screen and navigates directly to Additional Details',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      ApiService.getNearbyRoadsOverride = ({
        required double latitude,
        required double longitude,
      }) async {
        return NearbyRoadsResult(
          roads: [
            NearbyRoad(
              name: 'Rajpur Road',
              roadType: 'secondary',
              distanceMeters: 4.5,
              latitude: latitude,
              longitude: longitude,
            ),
          ],
          places: [],
        );
      };

      final widget = createExactLocationStepScreenForTesting(
        imageFile: sampleFile,
        category: garbageCategory,
        isNeedsReview: true,
        confidence: 0.35,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: widget,
        ),
      );
      await tester.pumpAndSettle();

      // Verify Exact Location Screen has loaded road
      expect(find.text('Rajpur Road'), findsOneWidget);
      expect(find.text('Continue'), findsOneWidget);

      // Tap Continue on Exact Location
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();

      // VERIFY: "What is the issue?" category-specific subcategory screen is NOT displayed!
      expect(find.text('What is the issue?'), findsNothing);
      expect(find.text('Select the most accurate issue type'), findsNothing);
      expect(find.text('Garbage pile / heap'), findsNothing);
      expect(find.text('Overflowing bin'), findsNothing);
      expect(find.text('Illegal dumping'), findsNothing);
      expect(find.text('Scattered waste'), findsNothing);

      // VERIFY: Directly lands on "Additional Details"
      expect(find.text('Additional Details'), findsOneWidget);
      expect(find.text('Optional details to assist municipal authorities'), findsOneWidget);
      expect(find.text('Pending Municipal Review'), findsOneWidget); // AppBar title
      expect(
        find.text('Category classification will be finalized by a municipal officer during review.'),
        findsOneWidget,
      );
      expect(find.text('Continue to Review'), findsOneWidget);
    });

    testWidgets(
        '2. Entering additional details and continuing to Review shows Citizen Selected Category without subcategory',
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

      String? submittedDescription;
      String? submittedCategory;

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
        submittedCategory = category;
        submittedDescription = userDescription;
        return {
          'duplicate': false,
          'message': 'Complaint submitted for municipal review.',
          'complaint': {
            'id': 'CFX-2026-NEEDSREV-01',
            'status': 'Pending',
            'category': category,
          },
        };
      };

      final detailsWidget = createDetailsStepScreenForTesting(
        imageFile: sampleFile,
        category: garbageCategory,
        isNeedsReview: true,
        confidence: 0.35,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: detailsWidget,
        ),
      );
      await tester.pumpAndSettle();

      // Enter optional details
      await tester.enterText(
        find.byType(TextField),
        'Garbage or road obstruction observed near canal crossing.',
      );
      await tester.pumpAndSettle();

      // Continue to Review
      await tester.tap(find.text('Continue to Review'));
      await tester.pumpAndSettle();

      // VERIFY Review screen fields
      expect(find.text('Review Your Complaint'), findsOneWidget);
      expect(find.text('Citizen Selected Category'), findsOneWidget);
      expect(find.text('Garbage / Waste'), findsWidgets);
      expect(find.text('AI Status'), findsOneWidget);
      expect(find.text('Pending Municipal Review'), findsOneWidget);
      expect(find.text('AI Confidence'), findsOneWidget);
      expect(find.text('35%'), findsOneWidget);

      // Verify category-specific subcategory Issue Type is NOT shown
      expect(find.text('Issue Type'), findsNothing);
      expect(find.text('Garbage pile / heap'), findsNothing);

      // Submit complaint
      await tester.tap(find.text('Submit Complaint'));
      await tester.pumpAndSettle();

      // Verify submission contract
      expect(submittedCategory, equals('Garbage / Waste'));
      expect(
        submittedDescription,
        equals('Garbage or road obstruction observed near canal crossing.'),
      );

      // Verify Success Screen
      expect(find.text('CFX-2026-NEEDSREV-01'), findsOneWidget);
      expect(find.text('Submitted for Review'), findsOneWidget);
      expect(find.text('Complaint Submitted for Review'), findsOneWidget);
      expect(find.text('Citizen Selected Category'), findsOneWidget);
      expect(find.text('Track Complaint'), findsOneWidget);
      expect(find.text('Back to Home'), findsOneWidget);
      expect(find.text('Verify ML Data'), findsNothing);
    });

    testWidgets(
        '3. Normal Verified Flow retains category-specific "What is the issue?" subcategory step and normal review',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      ApiService.getNearbyRoadsOverride = ({
        required double latitude,
        required double longitude,
      }) async {
        return NearbyRoadsResult(
          roads: [
            NearbyRoad(
              name: 'Clock Tower Road',
              roadType: 'primary',
              distanceMeters: 2.0,
              latitude: latitude,
              longitude: longitude,
            ),
          ],
          places: [],
        );
      };

      final widget = createExactLocationStepScreenForTesting(
        imageFile: sampleFile,
        category: potholeCategory,
        isNeedsReview: false, // Normal Verified Flow
        confidence: 0.92,
        severity: 'High',
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: widget,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Clock Tower Road'), findsOneWidget);

      // Tap Continue on Exact Location
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();

      // VERIFY: Normal verified flow MUST display "What is the issue?"
      expect(find.text('What is the issue?'), findsOneWidget);
      expect(find.text('Select the most accurate issue type'), findsOneWidget);
      expect(find.text('Damaged road surface'), findsOneWidget);
      expect(find.text('Road cracks'), findsOneWidget);

      // Select a subcategory
      await tester.tap(find.text('Damaged road surface'));
      await tester.pumpAndSettle();

      // Continue to Additional Details
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();

      expect(find.text('Additional Details'), findsOneWidget);
      // In normal verified flow, AppBar shows category title and NO review disclaimer banner
      expect(find.text('Pothole / Road Damage'), findsWidgets);
      expect(
        find.text('Category classification will be finalized by a municipal officer during review.'),
        findsNothing,
      );

      // Continue to Review
      await tester.tap(find.text('Continue to Review'));
      await tester.pumpAndSettle();

      // VERIFY normal review shows Category and Issue Type
      expect(find.text('Category'), findsOneWidget);
      expect(find.text('Issue Type'), findsOneWidget);
      expect(find.text('Damaged road surface'), findsOneWidget);
      expect(find.text('Severity'), findsOneWidget);
      expect(find.text('High'), findsOneWidget);
      expect(find.text('AI Confidence'), findsOneWidget);
      expect(find.text('92%'), findsOneWidget);
    });

    testWidgets(
        '4. Back navigation: Pressing back from Additional Details returns to Exact Location in Pending Review flow',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      ApiService.getNearbyRoadsOverride = ({
        required double latitude,
        required double longitude,
      }) async {
        return NearbyRoadsResult(
          roads: [
            NearbyRoad(
              name: 'Subhash Road',
              roadType: 'secondary',
              distanceMeters: 3.0,
              latitude: latitude,
              longitude: longitude,
            ),
          ],
          places: [],
        );
      };

      final widget = createExactLocationStepScreenForTesting(
        imageFile: sampleFile,
        category: garbageCategory,
        isNeedsReview: true,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: widget,
        ),
      );
      await tester.pumpAndSettle();

      // Forward to Additional Details
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(find.text('Additional Details'), findsOneWidget);

      // Tap back button
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();

      // Should be back at Exact Location step
      expect(find.text('Subhash Road'), findsOneWidget);
      expect(find.text('Continue'), findsOneWidget);
      expect(find.text('Additional Details'), findsNothing);
    });
  });
}
