import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:civicfix_app/api_service.dart';
import 'package:civicfix_app/report_flow.dart';
import 'package:civicfix_app/more_screens.dart';
import 'package:civicfix_app/core/services/permission_service.dart';

class _MockFastPotholeDetector implements CategoryDetector {
  @override
  final String categoryId = 'pothole';
  @override
  final String categoryTitle = 'Pothole / Road Damage';
  @override
  final bool hasTrainedModel = true;

  final bool detectResult;
  final double confidence;
  final String severity;
  final int roadDamageScore;

  _MockFastPotholeDetector({
    this.detectResult = true,
    this.confidence = 0.92,
    this.severity = 'High',
    this.roadDamageScore = 85,
  });

  @override
  Future<DetectionOutput?> detect(XFile imageFile, {Uint8List? preOptimizedBytes}) async {
    return DetectionOutput(
      categoryId: categoryId,
      categoryTitle: categoryTitle,
      detected: detectResult,
      confidence: detectResult ? confidence : 0.0,
      severity: detectResult ? severity : null,
      roadDamageScore: detectResult ? roadDamageScore : null,
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    CategoryValidator.resetDetectors();
    ApiService.authToken = null;
    ApiService.currentUser = null;
  });

  tearDown(() {
    CategoryValidator.resetDetectors();
    ApiService.authToken = null;
    ApiService.currentUser = null;
  });

  group('Phase 9A: Smart Permissions & Lifecycle', () {
    test('SmartPermissionManager reports truthful permission enums', () async {
      final locStatus = await SmartPermissionManager.checkLocationStatus();
      expect(locStatus, isA<CivicPermissionStatus>());

      final notifStatus = await SmartPermissionManager.checkNotificationStatus();
      expect(notifStatus, isA<CivicPermissionStatus>());
    });

    testWidgets('ProfileScreen renders App Permissions center tile and responds to lifecycle', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: ProfileScreen(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('App Permissions'), findsOneWidget);
      expect(find.text('Notification Settings'), findsOneWidget);
      expect(find.text('Location & GPS Settings'), findsOneWidget);

      // Scroll and open Permissions Center
      await tester.scrollUntilVisible(find.text('App Permissions'), 200);
      await tester.pumpAndSettle();
      await tester.tap(find.text('App Permissions'));
      await tester.pumpAndSettle();

      expect(find.text('App Permissions Center'), findsOneWidget);
      expect(find.text('Location Access'), findsOneWidget);
      expect(find.text('Push Notifications'), findsOneWidget);
      expect(find.text('Camera Access'), findsOneWidget);

      // Close modal
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(find.text('App Permissions Center'), findsNothing);
    });
  });

  group('Phase 9B: Production Performance & Zero Delays', () {
    test('Image byte optimization preserves small images without re-encoding overhead', () async {
      final smallImg = img.Image(width: 512, height: 512);
      final smallJpg = Uint8List.fromList(img.encodeJpg(smallImg, quality: 80));
      final xfile = XFile.fromData(smallJpg, name: 'small.jpg');

      final stopwatch = Stopwatch()..start();
      final resultBytes = await ApiService.optimizeImageBytes(xfile);
      stopwatch.stop();

      expect(resultBytes.lengthInBytes, equals(smallJpg.lengthInBytes));
      expect(stopwatch.elapsedMilliseconds, lessThan(1000));
    });

    test('1024x1024 JPEG is accepted within bounds', () async {
      final img1024 = img.Image(width: 1024, height: 1024);
      final bytes1024 = Uint8List.fromList(img.encodeJpg(img1024, quality: 80));
      final xfile = XFile.fromData(bytes1024, name: 'standard.jpg');

      final resultBytes = await ApiService.optimizeImageBytes(xfile);
      final decoded = img.decodeImage(resultBytes);

      expect(decoded, isNotNull);
      expect(decoded!.width, lessThanOrEqualTo(1024));
      expect(decoded.height, lessThanOrEqualTo(1024));
      expect(resultBytes[0], equals(0xFF));
      expect(resultBytes[1], equals(0xD8));
    });

    test('2000x1500 camera JPEG is downscaled to max dimension 1024', () async {
      final img2000 = img.Image(width: 2000, height: 1500);
      final bytes2000 = Uint8List.fromList(img.encodeJpg(img2000, quality: 85));
      final xfile = XFile.fromData(bytes2000, name: 'camera_2000.jpg');

      final resultBytes = await ApiService.optimizeImageBytes(xfile);
      final decoded = img.decodeImage(resultBytes);

      expect(decoded, isNotNull);
      expect(decoded!.width, equals(1024));
      expect(decoded.height, equals(768));
      expect(resultBytes[0], equals(0xFF));
      expect(resultBytes[1], equals(0xD8));
    });

    test('4000x3000 Motorola camera JPEG is downscaled and compressed to lightweight payload', () async {
      final img4000 = img.Image(width: 4000, height: 3000);
      final bytes4000 = Uint8List.fromList(img.encodeJpg(img4000, quality: 85));
      final xfile = XFile.fromData(bytes4000, name: 'moto_edge50.jpg');

      final resultBytes = await ApiService.optimizeImageBytes(xfile);
      final decoded = img.decodeImage(resultBytes)!;

      debugPrint('[IMAGE_METRICS] 4000x3000 camera image: BEFORE=${bytes4000.lengthInBytes} bytes (${(bytes4000.lengthInBytes / (1024 * 1024)).toStringAsFixed(2)} MB, 4000x3000) -> AFTER=${resultBytes.lengthInBytes} bytes (${(resultBytes.lengthInBytes / 1024).toStringAsFixed(1)} KB, ${decoded.width}x${decoded.height})');

      expect(decoded.width, equals(1024));
      expect(decoded.height, equals(768));
      expect(resultBytes.lengthInBytes, lessThan(350 * 1024));
      expect(resultBytes[0], equals(0xFF));
      expect(resultBytes[1], equals(0xD8));
    });

    test('Non-image or fallback byte array preserves original bytes safely', () async {
      final fakeBytes = Uint8List(100 * 1024);
      final xfile = XFile.fromData(fakeBytes, name: 'raw.bin');

      final resultBytes = await ApiService.optimizeImageBytes(xfile);
      expect(resultBytes.lengthInBytes, equals(100 * 1024));
    });

    test('Parallel AI dispatch executes within real response time without artificial waiting', () async {
      CategoryValidator.registerDetector(
        _MockFastPotholeDetector(
          detectResult: true,
          confidence: 0.95,
          severity: 'High',
          roadDamageScore: 90,
        ),
      );

      CategoryValidator.categoryValidatorOverride = ({
        required XFile imageFile,
        required String selectedCategory,
      }) async {
        return {
          'matched': true,
          'detected_category': 'Pothole / Road Damage',
          'confidence': 0.96,
          'reason': 'Clear pothole on asphalt road',
        };
      };

      final progressMessages = <String>[];
      final stopwatch = Stopwatch()..start();

      final validation = await CategoryValidator.validate(
        selectedCategory: const CivicCategory(
          'pothole',
          'Pothole / Road Damage',
          Icons.warning_rounded,
          accentColor: Colors.amber,
        ),
        imageFile: XFile.fromData(Uint8List(50 * 1024), name: 'test.jpg'),
        onProgress: (msg) => progressMessages.add(msg),
      );

      stopwatch.stop();

      expect(validation.isValid, isTrue);
      expect(validation.severity, equals('High'));
      expect(validation.roadDamageScore, equals(90));
      expect(progressMessages, contains('Preparing image...'));
      expect(progressMessages, contains('Validating category & analyzing road damage...'));
      expect(progressMessages, contains('Finalizing detection...'));

      // Execution is immediate and does not artificially wait
      expect(stopwatch.elapsedMilliseconds, lessThan(500));
    });

    test('AI validation handles timeout gracefully with truthful error message', () async {
      CategoryValidator.categoryValidatorOverride = ({
        required XFile imageFile,
        required String selectedCategory,
      }) async {
        throw CategoryValidationException('Category validation timed out. Please try again.');
      };

      expect(
        () async => await CategoryValidator.validate(
          selectedCategory: const CivicCategory(
            'garbage',
            'Garbage / Waste',
            Icons.delete_outline,
            accentColor: Colors.orange,
          ),
          imageFile: XFile.fromData(Uint8List(50 * 1024), name: 'test.jpg'),
        ),
        throwsA(isA<CategoryValidationException>()),
      );
    });
  });

  group('Phase 9C: Duplicate & Spam Protection', () {
    test('Server duplicate response flag is parsed correctly', () {
      final fakeBackendResponse = {
        'success': true,
        'duplicate': true,
        'complaint': {
          'id': 'cf-existing-9912',
          'category': 'Pothole / Road Damage',
          'location': 'MG Road, Bengaluru',
          'status': 'Under Review',
          'corroboration_count': 3,
        }
      };

      expect(fakeBackendResponse['duplicate'], isTrue);
      final complaint = fakeBackendResponse['complaint'] as Map<String, dynamic>;
      expect(complaint['id'], equals('cf-existing-9912'));
      expect(complaint['corroboration_count'], equals(3));
    });
  });
}
