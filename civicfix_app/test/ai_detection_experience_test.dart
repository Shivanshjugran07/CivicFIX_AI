import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:civicfix_app/core/theme/theme_controller.dart';
import 'package:civicfix_app/core/theme/app_theme.dart';
import 'package:civicfix_app/report_flow.dart';

class _MockPotholeDetector implements CategoryDetector {
  @override
  final String categoryId = 'pothole';
  @override
  final String categoryTitle = 'Pothole / Road Damage';
  @override
  final bool hasTrainedModel = true;

  @override
  Future<DetectionOutput?> detect(XFile imageFile, {Uint8List? preOptimizedBytes}) async {
    return const DetectionOutput(
      categoryId: 'pothole',
      categoryTitle: 'Pothole / Road Damage',
      detected: true,
      confidence: 0.95,
      severity: 'High',
      roadDamageScore: 88,
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final potholeCategory = kCivicCategories.firstWhere((c) => c.id == 'pothole');
  final garbageCategory = kCivicCategories.firstWhere((c) => c.id == 'garbage');
  final testFile = XFile('test_photo.jpg');

  setUp(() {
    CivicThemeController.setThemeMode(ThemeMode.light);
    CategoryValidator.resetDetectors();
  });

  tearDown(() {
    CivicThemeController.setThemeMode(ThemeMode.light);
    CategoryValidator.resetDetectors();
  });

  group('Phase 4B: Premium AI Detection Experience Widget Tests', () {
    // ------------------------------------------------------------------------
    // 1. Photo Screen Rendering & AI Indicator
    // ------------------------------------------------------------------------
    testWidgets('PhotoStep screen renders title, Add Photo, AI indicator banner, and source buttons',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: ReportIssueScreen(),
        ),
      );
      await tester.pumpAndSettle();

      // Tap Pothole category
      await tester.tap(find.text('Pothole / Road Damage'));
      await tester.pumpAndSettle();

      // Verify Screen Header
      expect(find.text('Add Photo'), findsOneWidget);
      expect(find.text('Upload a clear photo of the pothole / road damage issue'), findsOneWidget);

      // Verify CivicFix AI Indicator Banner
      expect(find.text('CivicFix AI'), findsOneWidget);
      expect(find.text('AI-assisted verification'), findsOneWidget);
      expect(find.text('Upload a clear photo for computer vision validation & municipal routing.'), findsOneWidget);

      // Verify Actions
      expect(find.text('Camera'), findsOneWidget);
      expect(find.text('Gallery'), findsOneWidget);
      expect(find.text('Continue'), findsOneWidget);
    });

    // ------------------------------------------------------------------------
    // 2. Category Validation & Timing Diagnostics Unit Tests
    // ------------------------------------------------------------------------
    test('CategoryValidator logs timing and outputs real YOLO metrics for Pothole', () async {
      CategoryValidator.categoryValidatorOverride = ({
        required XFile imageFile,
        required String selectedCategory,
      }) async {
        return {
          'matched': true,
          'detected_category': 'Pothole / Road Damage',
          'confidence': 0.96,
          'reason': 'Road damage verified.',
        };
      };

      CategoryValidator.registerDetector(_MockPotholeDetector());

      List<String> progressStages = [];
      final result = await CategoryValidator.validate(
        selectedCategory: potholeCategory,
        imageFile: testFile,
        onProgress: (status) => progressStages.add(status),
      );

      expect(result.isValid, isTrue);
      expect(result.severity, equals('High'));
      // Candidate1 validation is authoritative for confidence; /detect still
      // supplies the pothole severity and road damage score.
      expect(result.confidence, equals(0.96));
      expect(result.roadDamageScore, equals(88));

      // Verify progressive stages were called
      expect(progressStages, contains('Preparing image...'));
      expect(progressStages, contains('Connecting to AI...'));
      expect(progressStages, contains('Validating category & analyzing road damage...'));
      expect(progressStages, contains('Finalizing detection...'));
    });

    test('CategoryValidator preserves Candidate1 confidence for Garbage', () async {
      CategoryValidator.categoryValidatorOverride = ({
        required XFile imageFile,
        required String selectedCategory,
      }) async {
        return {
          'matched': true,
          'detected_category': 'Garbage / Waste',
          'confidence': 0.97,
          'reason': 'Litter and waste dump verified.',
        };
      };

      List<String> progressStages = [];
      final result = await CategoryValidator.validate(
        selectedCategory: garbageCategory,
        imageFile: testFile,
        onProgress: (status) => progressStages.add(status),
      );

      expect(result.isValid, isTrue);
      expect(result.severity, isNull);
      expect(result.confidence, equals(0.97));
      expect(result.roadDamageScore, isNull);

      expect(progressStages, contains('Preparing image...'));
      expect(progressStages, contains('Connecting to AI...'));
      expect(progressStages, contains('Validating Garbage / Waste...'));
      expect(progressStages, contains('Finalizing verification...'));
    });

    // ------------------------------------------------------------------------
    // 3. Category Mismatch Validation
    // ------------------------------------------------------------------------
    test('Category mismatch rejects invalid category and returns detected category info', () async {
      CategoryValidator.categoryValidatorOverride = ({
        required XFile imageFile,
        required String selectedCategory,
      }) async {
        return {
          'matched': false,
          'detected_category': 'Garbage / Waste',
          'confidence': 0.94,
          'reason': 'Image shows waste bags on the side of the road.',
        };
      };

      final result = await CategoryValidator.validate(
        selectedCategory: potholeCategory,
        imageFile: testFile,
      );

      expect(result.isValid, isFalse);
      expect(result.detectedCategoryTitle, equals('Garbage / Waste'));
      expect(result.message, contains('Image shows waste bags'));
    });

    // ------------------------------------------------------------------------
    // 4. Dark Mode Conformance
    // ------------------------------------------------------------------------
    testWidgets('Photo step renders cleanly in Dark Mode with dark theme styles',
        (WidgetTester tester) async {
      CivicThemeController.setThemeMode(ThemeMode.dark);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: ThemeMode.dark,
          home: const ReportIssueScreen(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Garbage / Waste'));
      await tester.pumpAndSettle();

      expect(find.text('Add Photo'), findsOneWidget);
      expect(find.text('CivicFix AI'), findsOneWidget);
      expect(find.text('AI-assisted verification'), findsOneWidget);
    });
  });
}
