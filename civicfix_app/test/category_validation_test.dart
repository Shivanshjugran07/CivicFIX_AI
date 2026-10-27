import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:civicfix_app/report_flow.dart';
import 'package:civicfix_app/api_service.dart';

/// Mock detector for testing YOLO pothole detection behaviors.
class MockPotholeDetector implements CategoryDetector {
  @override
  final String categoryId;
  @override
  final String categoryTitle;
  @override
  final bool hasTrainedModel;
  final bool shouldDetect;
  final double detectionConfidence;
  final String detectionSeverity;
  final int detectionScore;

  MockPotholeDetector({
    this.categoryId = 'pothole',
    this.categoryTitle = 'Pothole / Road Damage',
    this.hasTrainedModel = true,
    this.shouldDetect = true,
    this.detectionConfidence = 0.94,
    this.detectionSeverity = 'High',
    this.detectionScore = 88,
  });

  @override
  Future<DetectionOutput?> detect(XFile imageFile, {Uint8List? preOptimizedBytes}) async {
    return DetectionOutput(
      categoryId: categoryId,
      categoryTitle: categoryTitle,
      detected: shouldDetect,
      confidence: shouldDetect ? detectionConfidence : 0.0,
      severity: shouldDetect ? detectionSeverity : 'Low',
      roadDamageScore: shouldDetect ? detectionScore : 0,
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final dummyFile = XFile('test_photo.jpg');

  final potholeCategory = kCivicCategories.firstWhere((c) => c.id == 'pothole');
  final garbageCategory = kCivicCategories.firstWhere((c) => c.id == 'garbage');
  final streetLightCategory = kCivicCategories.firstWhere((c) => c.id == 'street_light');
  final waterLeakageCategory = kCivicCategories.firstWhere((c) => c.id == 'water_leakage');
  final waterloggingCategory = kCivicCategories.firstWhere((c) => c.id == 'waterlogging');
  final trafficSignalCategory = kCivicCategories.firstWhere((c) => c.id == 'traffic_signal');
  final otherCategory = kCivicCategories.firstWhere((c) => c.id == 'other');

  setUp(() {
    CategoryValidator.resetDetectors();
  });

  tearDown(() {
    CategoryValidator.resetDetectors();
  });

  group('7-Category Image Validation Tests (Local AI Free Tier & YOLO Integration)', () {
    // ------------------------------------------------------------
    // 1. Pothole + pothole image → accepted (Local AI + YOLO agree)
    // ------------------------------------------------------------
    test('1. Pothole category + pothole image -> Accepted with YOLO metrics', () async {
      CategoryValidator.categoryValidatorOverride = ({
        required XFile imageFile,
        required String selectedCategory,
      }) async {
        return {
          'matched': true,
          'detected_category': 'Pothole / Road Damage',
          'confidence': 0.96,
          'reason': 'Visible deep pothole and asphalt breakdown on road surface.',
        };
      };

      CategoryValidator.registerDetector(
        MockPotholeDetector(
          shouldDetect: true,
          detectionConfidence: 0.94,
          detectionSeverity: 'High',
          detectionScore: 88,
        ),
      );

      final result = await CategoryValidator.validate(
        selectedCategory: potholeCategory,
        imageFile: dummyFile,
      );

      expect(result.isValid, isTrue);
      expect(result.severity, equals('High'));
      // Candidate1 validation confidence wins over the separate /detect value.
      expect(result.confidence, equals(0.96));
      expect(result.roadDamageScore, equals(88));
      expect(result.detectedCategoryTitle, equals('Pothole / Road Damage'));
      expect(result.decision, equals('VALIDATED'));
    });

    // ------------------------------------------------------------
    // 2. Pothole + garbage image → mismatch (Local AI detects Garbage / Waste)
    // ------------------------------------------------------------
    test('2. Pothole category + garbage image -> Mismatch (Garbage / Waste detected)', () async {
      CategoryValidator.categoryValidatorOverride = ({
        required XFile imageFile,
        required String selectedCategory,
      }) async {
        return {
          'matched': false,
          'detected_category': 'Garbage / Waste',
          'confidence': 0.95,
          'reason': 'Visible pile of garbage and dumped domestic waste.',
        };
      };

      final result = await CategoryValidator.validate(
        selectedCategory: potholeCategory,
        imageFile: dummyFile,
      );

      expect(result.isValid, isFalse);
      expect(result.detectedCategoryTitle, equals('Garbage / Waste'));
      expect(result.confidence, equals(0.95));
      expect(result.decision, equals('CATEGORY_MISMATCH'));
      expect(
        result.message,
        equals('Visible pile of garbage and dumped domestic waste.'),
      );
    });

    // ------------------------------------------------------------
    // 3. Garbage + garbage image → accepted
    // ------------------------------------------------------------
    test('3. Garbage category preserves Candidate1 confidence', () async {
      CategoryValidator.categoryValidatorOverride = ({
        required XFile imageFile,
        required String selectedCategory,
      }) async {
        return {
          'matched': true,
          'detected_category': 'Garbage / Waste',
          'confidence': 0.97,
          'reason': 'Overflowing roadside garbage dumpster.',
        };
      };

      final result = await CategoryValidator.validate(
        selectedCategory: garbageCategory,
        imageFile: dummyFile,
      );

      expect(result.isValid, isTrue);
      expect(result.severity, isNull);
      expect(result.confidence, equals(0.97));
      expect(result.roadDamageScore, isNull);
      expect(result.detectedCategoryTitle, equals('Garbage / Waste'));
      expect(result.message, equals('Overflowing roadside garbage dumpster.'));
      expect(result.decision, equals('VALIDATED'));
    });

    // ------------------------------------------------------------
    // 4. Garbage + pothole image → mismatch
    // ------------------------------------------------------------
    test('4. Garbage category + pothole image -> Mismatch (Pothole / Road Damage detected)', () async {
      CategoryValidator.categoryValidatorOverride = ({
        required XFile imageFile,
        required String selectedCategory,
      }) async {
        return {
          'matched': false,
          'detected_category': 'Pothole / Road Damage',
          'confidence': 0.93,
          'reason': 'Damaged road surface with large crater pothole.',
        };
      };

      final result = await CategoryValidator.validate(
        selectedCategory: garbageCategory,
        imageFile: dummyFile,
      );

      expect(result.isValid, isFalse);
      expect(result.detectedCategoryTitle, equals('Pothole / Road Damage'));
    });

    // ------------------------------------------------------------
    // 5. Garbage + traffic signal image → mismatch
    // ------------------------------------------------------------
    test('5. Garbage category + traffic signal image -> Mismatch (Traffic Light / Signal detected)', () async {
      CategoryValidator.categoryValidatorOverride = ({
        required XFile imageFile,
        required String selectedCategory,
      }) async {
        return {
          'matched': false,
          'detected_category': 'Traffic Light / Signal',
          'confidence': 0.94,
          'reason': 'Traffic signal post at road crossing.',
        };
      };

      final result = await CategoryValidator.validate(
        selectedCategory: garbageCategory,
        imageFile: dummyFile,
      );

      expect(result.isValid, isFalse);
      expect(result.detectedCategoryTitle, equals('Traffic Light / Signal'));
    });

    // ------------------------------------------------------------
    // 6. Street Light + street light image → accepted
    // ------------------------------------------------------------
    test('6. Street Light category + street light image -> Accepted without fake YOLO metrics', () async {
      CategoryValidator.categoryValidatorOverride = ({
        required XFile imageFile,
        required String selectedCategory,
      }) async {
        return {
          'matched': true,
          'detected_category': 'Street Light',
          'confidence': 0.95,
          'reason': 'Damaged municipal street lamp post.',
        };
      };

      final result = await CategoryValidator.validate(
        selectedCategory: streetLightCategory,
        imageFile: dummyFile,
      );

      expect(result.isValid, isTrue);
      expect(result.severity, isNull);
      expect(result.confidence, equals(0.95));
      expect(result.roadDamageScore, isNull);
    });

    // ------------------------------------------------------------
    // 7. Street Light + garbage image → mismatch
    // ------------------------------------------------------------
    test('7. Street Light category + garbage image -> Mismatch (Garbage / Waste detected)', () async {
      CategoryValidator.categoryValidatorOverride = ({
        required XFile imageFile,
        required String selectedCategory,
      }) async {
        return {
          'matched': false,
          'detected_category': 'Garbage / Waste',
          'confidence': 0.92,
          'reason': 'Discarded rubbish bags on pavement.',
        };
      };

      final result = await CategoryValidator.validate(
        selectedCategory: streetLightCategory,
        imageFile: dummyFile,
      );

      expect(result.isValid, isFalse);
      expect(result.detectedCategoryTitle, equals('Garbage / Waste'));
    });

    // ------------------------------------------------------------
    // 8. Water Leakage + water leakage image → accepted
    // ------------------------------------------------------------
    test('8. Water Leakage category + water leakage image -> Accepted without fake metrics', () async {
      CategoryValidator.categoryValidatorOverride = ({
        required XFile imageFile,
        required String selectedCategory,
      }) async {
        return {
          'matched': true,
          'detected_category': 'Water Leakage',
          'confidence': 0.93,
          'reason': 'Burst water pipe leaking water onto sidewalk.',
        };
      };

      final result = await CategoryValidator.validate(
        selectedCategory: waterLeakageCategory,
        imageFile: dummyFile,
      );

      expect(result.isValid, isTrue);
      expect(result.severity, isNull);
      expect(result.confidence, equals(0.93));
      expect(result.roadDamageScore, isNull);
    });

    // ------------------------------------------------------------
    // 9. Water Leakage + garbage image → mismatch
    // ------------------------------------------------------------
    test('9. Water Leakage category + garbage image -> Mismatch (Garbage / Waste detected)', () async {
      CategoryValidator.categoryValidatorOverride = ({
        required XFile imageFile,
        required String selectedCategory,
      }) async {
        return {
          'matched': false,
          'detected_category': 'Garbage / Waste',
          'confidence': 0.91,
          'reason': 'Scattered plastic waste.',
        };
      };

      final result = await CategoryValidator.validate(
        selectedCategory: waterLeakageCategory,
        imageFile: dummyFile,
      );

      expect(result.isValid, isFalse);
      expect(result.detectedCategoryTitle, equals('Garbage / Waste'));
    });

    // ------------------------------------------------------------
    // 10. Waterlogging + waterlogged road image → accepted
    // ------------------------------------------------------------
    test('10. Waterlogging category + waterlogged road image -> Accepted', () async {
      CategoryValidator.categoryValidatorOverride = ({
        required XFile imageFile,
        required String selectedCategory,
      }) async {
        return {
          'matched': true,
          'detected_category': 'Waterlogging / Drainage',
          'confidence': 0.94,
          'reason': 'Flooded road due to blocked storm drainage.',
        };
      };

      final result = await CategoryValidator.validate(
        selectedCategory: waterloggingCategory,
        imageFile: dummyFile,
      );

      expect(result.isValid, isTrue);
      expect(result.severity, isNull);
      expect(result.confidence, equals(0.94));
      expect(result.roadDamageScore, isNull);
    });

    // ------------------------------------------------------------
    // 11. Waterlogging + garbage image → mismatch
    // ------------------------------------------------------------
    test('11. Waterlogging category + garbage image -> Mismatch', () async {
      CategoryValidator.categoryValidatorOverride = ({
        required XFile imageFile,
        required String selectedCategory,
      }) async {
        return {
          'matched': false,
          'detected_category': 'Garbage / Waste',
          'confidence': 0.90,
          'reason': 'Garbage dump.',
        };
      };

      final result = await CategoryValidator.validate(
        selectedCategory: waterloggingCategory,
        imageFile: dummyFile,
      );

      expect(result.isValid, isFalse);
      expect(result.detectedCategoryTitle, equals('Garbage / Waste'));
    });

    // ------------------------------------------------------------
    // 12. Traffic Light + traffic signal image → accepted
    // ------------------------------------------------------------
    test('12. Traffic Light category + traffic signal image -> Accepted', () async {
      CategoryValidator.categoryValidatorOverride = ({
        required XFile imageFile,
        required String selectedCategory,
      }) async {
        return {
          'matched': true,
          'detected_category': 'Traffic Light / Signal',
          'confidence': 0.96,
          'reason': 'Traffic light pole at road junction.',
        };
      };

      final result = await CategoryValidator.validate(
        selectedCategory: trafficSignalCategory,
        imageFile: dummyFile,
      );

      expect(result.isValid, isTrue);
      expect(result.severity, isNull);
      expect(result.confidence, equals(0.96));
      expect(result.roadDamageScore, isNull);
      expect(result.detectedCategoryTitle, equals('Traffic Light / Signal'));
    });

    // ------------------------------------------------------------
    // 13. Traffic Light + garbage image → mismatch
    // ------------------------------------------------------------
    test('13. Traffic Light category + garbage image -> Mismatch', () async {
      CategoryValidator.categoryValidatorOverride = ({
        required XFile imageFile,
        required String selectedCategory,
      }) async {
        return {
          'matched': false,
          'detected_category': 'Garbage / Waste',
          'confidence': 0.93,
          'reason': 'Litter pile.',
        };
      };

      final result = await CategoryValidator.validate(
        selectedCategory: trafficSignalCategory,
        imageFile: dummyFile,
      );

      expect(result.isValid, isFalse);
      expect(result.detectedCategoryTitle, equals('Garbage / Waste'));
    });

    // ------------------------------------------------------------
    // 14. Other Civic Issue → flexible validation
    // ------------------------------------------------------------
    test('14. Other Civic Issue category -> Flexible validation without fake metrics', () async {
      CategoryValidator.categoryValidatorOverride = ({
        required XFile imageFile,
        required String selectedCategory,
      }) async {
        return {
          'matched': true,
          'detected_category': 'Other Civic Issue',
          'confidence': 0.88,
          'reason': 'Fallen tree branch blocking roadway.',
        };
      };

      final result = await CategoryValidator.validate(
        selectedCategory: otherCategory,
        imageFile: dummyFile,
      );

      expect(result.isValid, isTrue);
      expect(result.severity, isNull);
      expect(result.confidence, isNull);
      expect(result.roadDamageScore, isNull);
      expect(result.detectedCategoryTitle, equals('Other Civic Issue'));
      expect(result.decision, equals('DEFERRED'));
    });

    // ------------------------------------------------------------
    // 15. Mismatch result (isValid=false, canSubmit=false) is never treated as
    //     a successful validation — CategoryValidationResult.mismatch() contract.
    // 16. Mismatch is distinct from NEEDS_REVIEW — not silently routed to
    //     Pending Municipal Review (different validationStatus values).
    // 17. No third positive outcome: only Issue Detected (MATCH) and
    //     Pending Municipal Review (NEEDS_REVIEW) are user-facing successes;
    //     mismatch stays rejected and never becomes a canSubmit=true result.
    // ------------------------------------------------------------
    test('15. Mismatch result is never isValid and never canSubmit', () async {
      CategoryValidator.categoryValidatorOverride = ({
        required XFile imageFile,
        required String selectedCategory,
      }) async {
        return {
          'matched': false,
          'detected_category': 'Pothole / Road Damage',
          'confidence': 0.95,
          'reason': 'This image appears to show Pothole / Road Damage, not Garbage / Waste.',
          'can_submit': false,
          'validation_status': 'MISMATCH',
        };
      };

      final result = await CategoryValidator.validate(
        selectedCategory: garbageCategory,
        imageFile: dummyFile,
      );

      expect(result.isValid, isFalse,
          reason: 'Mismatch must not be treated as a valid detection');
      expect(result.canSubmit, isFalse,
          reason: 'Mismatch must block complaint submission');
      expect(result.validationStatus, equals('MISMATCH'));
      expect(result.isNeedsReview, isFalse,
          reason: 'Mismatch must not be routed to Pending Municipal Review');
      expect(result.detectedCategoryTitle, equals('Pothole / Road Damage'));
    });

    test('16. Mismatch is distinct from NEEDS_REVIEW — different validationStatus values', () async {
      CategoryValidator.categoryValidatorOverride = ({
        required XFile imageFile,
        required String selectedCategory,
      }) async {
        return {
          'matched': false,
          'detected_category': 'Garbage / Waste',
          'confidence': 0.93,
          'reason': 'Litter pile detected.',
          'can_submit': false,
          'validation_status': 'MISMATCH',
        };
      };
      final mismatch = await CategoryValidator.validate(
        selectedCategory: trafficSignalCategory,
        imageFile: dummyFile,
      );

      CategoryValidator.categoryValidatorOverride = ({
        required XFile imageFile,
        required String selectedCategory,
      }) async {
        return {
          'matched': false,
          'detected_category': 'Unclear / Unsupported',
          'confidence': 0.22,
          'reason': 'Low confidence. Routing for municipal review.',
          'can_submit': true,
          'validation_status': 'NEEDS_REVIEW',
        };
      };
      final needsReview = await CategoryValidator.validate(
        selectedCategory: trafficSignalCategory,
        imageFile: dummyFile,
      );

      expect(mismatch.validationStatus, equals('MISMATCH'));
      expect(mismatch.isValid, isFalse);
      expect(mismatch.canSubmit, isFalse);
      expect(mismatch.isNeedsReview, isFalse);

      expect(needsReview.validationStatus, equals('NEEDS_REVIEW'));
      expect(needsReview.isValid, isTrue);
      expect(needsReview.canSubmit, isTrue);
      expect(needsReview.isNeedsReview, isTrue);
    });

    test('17. Only two positive outcomes: MATCH and NEEDS_REVIEW; mismatch stays rejected', () async {
      // Outcome 1: Issue Detected (MATCH)
      CategoryValidator.categoryValidatorOverride = ({
        required XFile imageFile,
        required String selectedCategory,
      }) async {
        return {
          'matched': true,
          'detected_category': 'Garbage / Waste',
          'confidence': 0.97,
          'reason': 'Overflowing garbage bin confirmed.',
        };
      };
      final matchResult = await CategoryValidator.validate(
        selectedCategory: garbageCategory,
        imageFile: dummyFile,
      );
      expect(matchResult.isValid, isTrue);
      expect(matchResult.validationStatus, equals('MATCH'));

      // Outcome 2: Pending Municipal Review (NEEDS_REVIEW)
      CategoryValidator.categoryValidatorOverride = ({
        required XFile imageFile,
        required String selectedCategory,
      }) async {
        return {
          'matched': false,
          'detected_category': 'Unclear / Unsupported',
          'confidence': 0.0,
          'can_submit': true,
          'validation_status': 'NEEDS_REVIEW',
          'reason': 'Could not confirm automatically.',
        };
      };
      final reviewResult = await CategoryValidator.validate(
        selectedCategory: garbageCategory,
        imageFile: dummyFile,
      );
      expect(reviewResult.isValid, isTrue);
      expect(reviewResult.isNeedsReview, isTrue);

      // Mismatch: stays rejected — NOT a third positive outcome
      CategoryValidator.categoryValidatorOverride = ({
        required XFile imageFile,
        required String selectedCategory,
      }) async {
        return {
          'matched': false,
          'detected_category': 'Pothole / Road Damage',
          'confidence': 0.91,
          'can_submit': false,
          'validation_status': 'MISMATCH',
          'reason': 'Wrong category detected.',
        };
      };
      final mismatchResult = await CategoryValidator.validate(
        selectedCategory: garbageCategory,
        imageFile: dummyFile,
      );
      expect(mismatchResult.isValid, isFalse,
          reason: 'Mismatch is not a positive user-facing outcome');
      expect(mismatchResult.canSubmit, isFalse,
          reason: 'Mismatch must never allow complaint submission');
    });
    // ------------------------------------------------------------
    // 18. State preservation & category structure
    // ------------------------------------------------------------
    test('18. Predefined categories are properly structured for state flow', () {
      final categoryTitles = kCivicCategories.map((c) => c.title).toList();
      expect(kCivicCategories.length, equals(7));
      expect(categoryTitles, contains('Pothole / Road Damage'));
      expect(categoryTitles, contains('Garbage / Waste'));
      expect(categoryTitles, contains('Street Light'));
      expect(categoryTitles, contains('Water Leakage'));
      expect(categoryTitles, contains('Waterlogging / Drainage'));
      expect(categoryTitles, contains('Traffic Light / Signal'));
      expect(categoryTitles, contains('Other Civic Issue'));
    });

    // ------------------------------------------------------------
    // 19. Local AI API failure does not create a successful validation
    // ------------------------------------------------------------
    test('19. Local AI API failure throws CategoryValidationException and does not fabricate a match', () async {
      CategoryValidator.categoryValidatorOverride = ({
        required XFile imageFile,
        required String selectedCategory,
      }) async {
        throw CategoryValidationException('AI category validation service is temporarily unavailable.');
      };

      expect(
        () async => await CategoryValidator.validate(
          selectedCategory: garbageCategory,
          imageFile: dummyFile,
        ),
        throwsA(isA<CategoryValidationException>()),
      );
    });

    // ------------------------------------------------------------
    // 20. Local AI malformed JSON does not create a successful validation
    // ------------------------------------------------------------
    test('20. Local AI malformed JSON response throws error and does not create a successful validation', () async {
      CategoryValidator.categoryValidatorOverride = ({
        required XFile imageFile,
        required String selectedCategory,
      }) async {
        throw CategoryValidationException('The category validation server sent an unreadable response.');
      };

      expect(
        () async => await CategoryValidator.validate(
          selectedCategory: potholeCategory,
          imageFile: dummyFile,
        ),
        throwsA(isA<CategoryValidationException>()),
      );
    });

    // ------------------------------------------------------------
    // 21. Phase 1: Local AI NEEDS_REVIEW allows submission with review status
    // ------------------------------------------------------------
    test('21. Local AI NEEDS_REVIEW outcome returns valid result with needsReview status', () async {
      CategoryValidator.categoryValidatorOverride = ({
        required XFile imageFile,
        required String selectedCategory,
      }) async {
        return {
          'matched': false,
          'detected_category': 'Unclear / Unsupported',
          'confidence': 0.0,
          'reason': 'No civic defects or relevant infrastructure objects detected in the image.',
          'can_submit': true,
          'validation_status': 'NEEDS_REVIEW',
        };
      };

      final result = await CategoryValidator.validate(
        selectedCategory: garbageCategory,
        imageFile: dummyFile,
      );

      expect(result.isValid, isTrue);
      expect(result.validationStatus, equals('NEEDS_REVIEW'));
      expect(result.canSubmit, isTrue);
      expect(result.detectedCategoryTitle, equals('Garbage / Waste'));
      expect(result.message, contains('No civic defects'));
    });

    // ------------------------------------------------------------
    // 22. Phase 1: Pothole category with NEEDS_REVIEW outcome
    // ------------------------------------------------------------
    test('22. Pothole category with NEEDS_REVIEW outcome returns valid result for municipal review', () async {
      CategoryValidator.categoryValidatorOverride = ({
        required XFile imageFile,
        required String selectedCategory,
      }) async {
        return {
          'matched': false,
          'detected_category': 'Unclear / Unsupported',
          'confidence': 0.22,
          'reason': 'Low confidence detection below validation threshold.',
          'can_submit': true,
          'validation_status': 'NEEDS_REVIEW',
        };
      };

      final result = await CategoryValidator.validate(
        selectedCategory: potholeCategory,
        imageFile: dummyFile,
      );

      expect(result.isValid, isTrue);
      expect(result.validationStatus, equals('NEEDS_REVIEW'));
      expect(result.canSubmit, isTrue);
    });

    // ------------------------------------------------------------
    // 23. Phase 1: Local AI MISMATCH outcome returns mismatch result
    // ------------------------------------------------------------
    test('23. Local AI MISMATCH outcome returns invalid result with mismatch details', () async {
      CategoryValidator.categoryValidatorOverride = ({
        required XFile imageFile,
        required String selectedCategory,
      }) async {
        return {
          'matched': false,
          'detected_category': 'Pothole / Road Damage',
          'confidence': 0.85,
          'reason': 'Conflicting category detected.',
          'can_submit': false,
          'validation_status': 'MISMATCH',
        };
      };

      final result = await CategoryValidator.validate(
        selectedCategory: garbageCategory,
        imageFile: dummyFile,
      );

      expect(result.isValid, isFalse);
      expect(result.canSubmit, isFalse);
      expect(result.validationStatus, equals('MISMATCH'));
      expect(result.detectedCategoryTitle, equals('Pothole / Road Damage'));
      expect(result.confidence, equals(0.85));
    });

    // ------------------------------------------------------------
    // 24. Phase 1: Local AI INVALID outcome returns invalid result
    // ------------------------------------------------------------
    test('24. Local AI INVALID outcome returns invalid result with canSubmit false', () async {
      CategoryValidator.categoryValidatorOverride = ({
        required XFile imageFile,
        required String selectedCategory,
      }) async {
        return {
          'matched': false,
          'detected_category': 'Unclear / Unsupported',
          'confidence': 0.0,
          'reason': 'Corrupted or undecodable image file.',
          'can_submit': false,
          'validation_status': 'INVALID',
        };
      };

      final result = await CategoryValidator.validate(
        selectedCategory: waterLeakageCategory,
        imageFile: dummyFile,
      );

      expect(result.isValid, isFalse);
      expect(result.canSubmit, isFalse);
      expect(result.validationStatus, equals('INVALID'));
    });

    // ------------------------------------------------------------
    // 25. Legacy 4-field subthreshold matching garbage response -> NEEDS_REVIEW
    // ------------------------------------------------------------
    test('25. Legacy 4-field subthreshold matching garbage detection returns NEEDS_REVIEW', () async {
      CategoryValidator.categoryValidatorOverride = ({
        required XFile imageFile,
        required String selectedCategory,
      }) async {
        return {
          'matched': false,
          'detected_category': 'Unclear / Unsupported',
          'confidence': 0.18,
          'reason': 'AI confidence (0.18) below required threshold (0.40). Detected: garbage_waste (0.18).',
        };
      };

      final result = await CategoryValidator.validate(
        selectedCategory: garbageCategory,
        imageFile: dummyFile,
      );

      expect(result.isValid, isTrue);
      expect(result.canSubmit, isTrue);
      expect(result.validationStatus, equals('NEEDS_REVIEW'));
      expect(result.detectedCategoryTitle, equals('Garbage / Waste'));
      expect(result.confidence, equals(0.18));
      expect(result.decision, equals('NEEDS_REVIEW'));
    });

    // ------------------------------------------------------------
    // 26. Legacy 4-field subthreshold mismatching response -> MISMATCH
    // ------------------------------------------------------------
    test('26. Legacy 4-field subthreshold mismatching detection returns MISMATCH', () async {
      CategoryValidator.categoryValidatorOverride = ({
        required XFile imageFile,
        required String selectedCategory,
      }) async {
        return {
          'matched': false,
          'detected_category': 'Unclear / Unsupported',
          'confidence': 0.18,
          'reason': 'AI confidence (0.18) below required threshold (0.40). Detected: street_light (0.18).',
        };
      };

      final result = await CategoryValidator.validate(
        selectedCategory: garbageCategory,
        imageFile: dummyFile,
      );

      expect(result.isValid, isFalse);
      expect(result.canSubmit, isFalse);
      expect(result.validationStatus, equals('MISMATCH'));
    });

    // ------------------------------------------------------------
    // 27. Updated backend subthreshold matching response -> NEEDS_REVIEW
    // ------------------------------------------------------------
    test('27. Updated backend subthreshold matching garbage returns NEEDS_REVIEW and canSubmit true', () async {
      CategoryValidator.categoryValidatorOverride = ({
        required XFile imageFile,
        required String selectedCategory,
      }) async {
        return {
          'matched': false,
          'detected_category': 'Garbage / Waste',
          'confidence': 0.178,
          'validation_status': 'NEEDS_REVIEW',
          'can_submit': true,
          'severity': 'Low',
          'road_damage_score': 20,
          'reason': 'AI confidence (0.18) below threshold (0.40). Preserving detected Garbage / Waste for municipal review.',
        };
      };

      final result = await CategoryValidator.validate(
        selectedCategory: garbageCategory,
        imageFile: dummyFile,
      );

      expect(result.isValid, isTrue);
      expect(result.canSubmit, isTrue);
      expect(result.isNeedsReview, isTrue);
      expect(result.validationStatus, equals('NEEDS_REVIEW'));
      expect(result.detectedCategoryTitle, equals('Garbage / Waste'));
      expect(result.confidence, closeTo(0.178, 0.001));
      expect(result.decision, equals('NEEDS_REVIEW'));
    });

    // ------------------------------------------------------------
    // 28. Phase 1: Zero detections outcome returns NEEDS_REVIEW with canSubmit true
    // ------------------------------------------------------------
    test('28. Zero detections returns NEEDS_REVIEW with canSubmit true and isNeedsReview true', () async {
      CategoryValidator.categoryValidatorOverride = ({
        required XFile imageFile,
        required String selectedCategory,
      }) async {
        return {
          'matched': false,
          'detected_category': 'Unclear / Unsupported',
          'confidence': 0.0,
          'validation_status': 'NEEDS_REVIEW',
          'can_submit': true,
          'severity': 'Low',
          'road_damage_score': 20,
          'reason': 'Visual verification could not confirm defect with automatic confidence (threshold 0.40). Flagged for municipal officer review.',
        };
      };

      final result = await CategoryValidator.validate(
        selectedCategory: streetLightCategory,
        imageFile: dummyFile,
      );

      expect(result.isValid, isTrue);
      expect(result.canSubmit, isTrue);
      expect(result.isNeedsReview, isTrue);
      expect(result.validationStatus, equals('NEEDS_REVIEW'));
      expect(result.detectedCategoryTitle, equals('Street Light'));
    });

    // ------------------------------------------------------------
    // 29. Phase 1: Ambiguous road condition (waterlogging for pothole) returns NEEDS_REVIEW
    // ------------------------------------------------------------
    test('29. Ambiguous road condition (waterlog for pothole) returns NEEDS_REVIEW with canSubmit true', () async {
      CategoryValidator.categoryValidatorOverride = ({
        required XFile imageFile,
        required String selectedCategory,
      }) async {
        return {
          'matched': false,
          'detected_category': 'Waterlogging / Drainage',
          'confidence': 0.32,
          'validation_status': 'NEEDS_REVIEW',
          'can_submit': true,
          'severity': 'Low',
          'road_damage_score': 20,
          'reason': 'Ambiguous road condition: Selected Pothole / Road Damage, but image visual evidence indicates waterlog (0.32). Standing water may conceal road surface defects; routed to municipal review.',
        };
      };

      final result = await CategoryValidator.validate(
        selectedCategory: potholeCategory,
        imageFile: dummyFile,
      );

      expect(result.isValid, isTrue);
      expect(result.canSubmit, isTrue);
      expect(result.isNeedsReview, isTrue);
      expect(result.validationStatus, equals('NEEDS_REVIEW'));
      expect(result.detectedCategoryTitle, equals('Pothole / Road Damage'));
    });

    // ------------------------------------------------------------
    // 30. Non-pothole categories (Garbage / Waste) must NEVER assign or emit roadDamageScore
    // ------------------------------------------------------------
    test('30. Garbage category with server road_damage_score ignores roadDamageScore', () async {
      CategoryValidator.categoryValidatorOverride = ({
        required XFile imageFile,
        required String selectedCategory,
      }) async {
        return {
          'matched': true,
          'detected_category': 'Garbage / Waste',
          'confidence': 0.72,
          'validation_status': 'MATCH',
          'can_submit': true,
          'severity': 'Medium',
          'road_damage_score': 72,
          'reason': 'Visible garbage pile.',
        };
      };

      final result = await CategoryValidator.validate(
        selectedCategory: garbageCategory,
        imageFile: dummyFile,
      );

      expect(result.isValid, isTrue);
      expect(result.detectedCategoryTitle, equals('Garbage / Waste'));
      expect(result.confidence, equals(0.72));
      expect(result.roadDamageScore, isNull,
          reason: 'Non-pothole categories must never set roadDamageScore');
    });

    // ------------------------------------------------------------
    // 31. ReviewStepScreen widget test: Road Damage row never displayed for Garbage
    // ------------------------------------------------------------
    testWidgets('31. ReviewStepScreen never renders Road Damage for Garbage category', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: createReviewStepScreenForTesting(
            imageFile: dummyFile,
            category: garbageCategory,
            confidence: 0.72,
            severity: 'Medium',
            roadDamageScore: 72, // Even if draft has a score, UI must suppress it for non-potholes
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Category'), findsOneWidget);
      expect(find.text('Garbage / Waste'), findsWidgets);
      expect(find.text('Road Damage'), findsNothing);
      expect(find.text('72 / 100'), findsNothing);
    });

    // ------------------------------------------------------------
    // 32. ReviewStepScreen widget test: Road Damage row DOES render for Pothole
    // ------------------------------------------------------------
    testWidgets('32. ReviewStepScreen renders Road Damage for Pothole category', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: createReviewStepScreenForTesting(
            imageFile: dummyFile,
            category: potholeCategory,
            confidence: 0.88,
            severity: 'High',
            roadDamageScore: 88,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Category'), findsOneWidget);
      expect(find.text('Pothole / Road Damage'), findsWidgets);
      expect(find.text('Road Damage'), findsOneWidget);
      expect(find.text('88 / 100'), findsOneWidget);
    });
  });
}


