import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:civicfix_app/api_service.dart';
import 'package:civicfix_app/officer_annotation_screen.dart';

// 1x1 test PNG bytes
final Uint8List kTestPngBytes = Uint8List.fromList([
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D,
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
  0x0A, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49,
  0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
]);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    ApiService.authToken = 'mock_jwt_token';
    ApiService.currentUser = AppUser(
      id: 'usr_reviewer_01',
      name: 'Municipal Review Officer',
      email: 'reviewer@civicfix.test',
      role: 'reviewer',
    );
  });

  tearDown(() {
    ApiService.authToken = null;
    ApiService.currentUser = null;
  });

  group('Screen 3: Human Image Annotation Interface Tests', () {
    test('1. Canonical class IDs (0..6) are strictly invariant and not sorted alphabetically', () {
      expect(kCanonicalDefectClassNames[0], equals('pothole'));
      expect(kCanonicalDefectClassNames[1], equals('road_crack'));
      expect(kCanonicalDefectClassNames[2], equals('garbage_waste'));
      expect(kCanonicalDefectClassNames[3], equals('street_light'));
      expect(kCanonicalDefectClassNames[4], equals('water_leak'));
      expect(kCanonicalDefectClassNames[5], equals('waterlog'));
      expect(kCanonicalDefectClassNames[6], equals('traffic_light'));

      expect(kCanonicalDefectClassLabels[0], equals('Pothole'));
      expect(kCanonicalDefectClassLabels[6], equals('Traffic Light / Signal'));
    });

    testWidgets('2. Renders annotation studio with mode toggle, class chips, canvas, and action buttons', (tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final sampleAnnotations = [
        {
          'class_id': 0,
          'class_name': 'pothole',
          'bbox': [0.1, 0.2, 0.5, 0.6],
        },
      ];

      final samplePredictions = [
        {
          'class_name': 'Candidate 1 Pred',
          'confidence': 0.88,
          'bbox': [0.12, 0.22, 0.52, 0.62],
        },
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: OfficerImageAnnotationScreen(
            complaintId: 'CFX-2026-TEST-01',
            category: 'Pothole / Road Damage',
            initialImageBytes: kTestPngBytes,
            initialAnnotations: sampleAnnotations,
            initialPredictions: samplePredictions,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('AI ANNOTATION STUDIO'), findsOneWidget);
      expect(find.textContaining('Complaint #CFX-2026-TEST-01'), findsOneWidget);
      expect(find.text('Draw'), findsOneWidget);
      expect(find.text('Pan/Zoom'), findsOneWidget);
      expect(find.text('Cancel'), findsOneWidget);
      expect(find.textContaining('Save Ground Truth'), findsOneWidget);
      expect(find.text('0: Pothole'), findsWidgets);
      expect(find.text('6: Traffic Light / Signal'), findsWidgets);
    });

    testWidgets('3. Distinguishes Candidate 1 AI predictions from human-confirmed annotations', (tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final sampleAnnotations = [
        {
          'class_id': 0,
          'class_name': 'pothole',
          'bbox': [0.1, 0.1, 0.4, 0.4],
        },
      ];

      final samplePredictions = [
        {
          'class_name': 'pothole',
          'confidence': 0.942,
          'bbox': [0.15, 0.15, 0.45, 0.45],
        },
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: OfficerImageAnnotationScreen(
            complaintId: 'CFX-2026-TEST-02',
            category: 'Pothole / Road Damage',
            initialImageBytes: kTestPngBytes,
            initialAnnotations: sampleAnnotations,
            initialPredictions: samplePredictions,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Top counters
      expect(find.text('1 Human Boxes'), findsOneWidget);
      expect(find.text('(1 AI Hints)'), findsOneWidget);
      expect(find.text('Ground-Truth Bounding Boxes (1)'), findsOneWidget);
    });

    testWidgets('4. Deleting an annotation removes it from human ground truth', (tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final sampleAnnotations = [
        {
          'class_id': 2,
          'class_name': 'garbage_waste',
          'bbox': [0.2, 0.2, 0.6, 0.6],
        },
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: OfficerImageAnnotationScreen(
            complaintId: 'CFX-2026-TEST-03',
            category: 'Garbage / Waste',
            initialImageBytes: kTestPngBytes,
            initialAnnotations: sampleAnnotations,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('1 Human Boxes'), findsOneWidget);
      final deleteBtn = find.byIcon(Icons.delete_outline_rounded);
      expect(deleteBtn, findsOneWidget);

      await tester.tap(deleteBtn);
      await tester.pumpAndSettle();

      expect(find.text('0 Human Boxes'), findsOneWidget);
      expect(find.text('No bounding boxes added yet'), findsOneWidget);
    });

    testWidgets('5. Citizen role is blocked from saving annotations (RBAC)', (tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      // Set citizen role
      ApiService.currentUser = AppUser(
        id: 'usr_citizen_01',
        name: 'Citizen Jane',
        email: 'citizen@example.com',
        role: 'citizen',
      );

      final sampleAnnotations = [
        {
          'class_id': 0,
          'class_name': 'pothole',
          'bbox': [0.1, 0.1, 0.5, 0.5],
        },
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: OfficerImageAnnotationScreen(
            complaintId: 'CFX-2026-TEST-04',
            category: 'Pothole',
            initialImageBytes: kTestPngBytes,
            initialAnnotations: sampleAnnotations,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final saveBtn = find.textContaining('Save Ground Truth');
      expect(saveBtn, findsOneWidget);

      await tester.tap(saveBtn);
      await tester.pump();

      expect(find.textContaining('Access denied: Citizen accounts cannot save annotations'), findsOneWidget);
    });

    testWidgets('6. Saving annotations invokes authorized saver and returns success', (tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      bool saveCalled = false;
      List<Map<String, dynamic>>? savedPayload;

      final sampleAnnotations = [
        {
          'class_id': 1,
          'class_name': 'road_crack',
          'bbox': [0.1, 0.15, 0.45, 0.55],
        },
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: OfficerImageAnnotationScreen(
            complaintId: 'CFX-2026-TEST-05',
            category: 'Road Crack',
            initialImageBytes: kTestPngBytes,
            initialAnnotations: sampleAnnotations,
            customAnnotationsSaver: (id, list, notes) async {
              saveCalled = true;
              savedPayload = list;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      final saveBtn = find.textContaining('Save Ground Truth');
      await tester.tap(saveBtn);
      await tester.pumpAndSettle();

      expect(saveCalled, isTrue);
      expect(savedPayload, isNotNull);
      expect(savedPayload!.length, equals(1));
      expect(savedPayload![0]['class_id'], equals(1));
      expect(savedPayload![0]['class_name'], equals('road_crack'));
    });

    testWidgets('7. Failed save displays error banner visibly and prevents screen dismissal', (tester) async {
      tester.view.physicalSize = const Size(800, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final sampleAnnotations = [
        {
          'class_id': 0,
          'class_name': 'pothole',
          'bbox': [0.1, 0.1, 0.4, 0.4],
        },
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: OfficerImageAnnotationScreen(
            complaintId: 'CFX-2026-TEST-FAIL',
            category: 'Pothole',
            initialImageBytes: kTestPngBytes,
            initialAnnotations: sampleAnnotations,
            customAnnotationsSaver: (id, list, notes) async {
              throw Exception('Endpoint not found on server (HTTP 404)');
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      final saveBtn = find.textContaining('Save Ground Truth');
      await tester.tap(saveBtn);
      await tester.pumpAndSettle();

      // Screen remains mounted, error banner is displayed
      expect(find.textContaining('Failed to persist annotations: Exception: Endpoint not found on server'), findsOneWidget);
      // Save button is re-enabled, not stuck in loading
      expect(find.textContaining('Save Ground Truth'), findsOneWidget);
    });
  });

  group('Non-Square Coordinate Normalization & Letterbox/Pillarbox Invariance Tests', () {
    test('8. Landscape 4:3 image correctly insets coordinate space with letterboxing', () {
      const container = Size(400, 400);
      const imageSize = Size(800, 600); // 4:3
      final rect = getDisplayedImageRect(containerSize: container, imageSize: imageSize);

      expect(rect.left, equals(0.0));
      expect(rect.top, equals(50.0));
      expect(rect.width, equals(400.0));
      expect(rect.height, equals(300.0));

      // Coordinate mapping verification
      final local = normalizedBoxToLocalRect([0.1, 0.2, 0.9, 0.8], rect);
      expect(local.left, equals(40.0)); // 0 + 0.1 * 400
      expect(local.top, equals(110.0)); // 50 + 0.2 * 300
      expect(local.width, equals(320.0)); // 0.8 * 400
      expect(local.height, equals(180.0)); // 0.6 * 300
    });

    test('9. Landscape 16:9 image correctly insets coordinate space with letterboxing', () {
      const container = Size(400, 400);
      const imageSize = Size(1920, 1080); // 16:9
      final rect = getDisplayedImageRect(containerSize: container, imageSize: imageSize);

      expect(rect.left, equals(0.0));
      expect(rect.top, equals(87.5));
      expect(rect.width, equals(400.0));
      expect(rect.height, equals(225.0));

      // Full-frame bounding box maps to displayed image bounds, not outer container
      final fullFrame = normalizedBoxToLocalRect([0.0, 0.0, 1.0, 1.0], rect);
      expect(fullFrame, equals(const Rect.fromLTWH(0.0, 87.5, 400.0, 225.0)));
    });

    test('10. Portrait image correctly insets coordinate space with pillarboxing', () {
      const container = Size(400, 400);
      const imageSize = Size(600, 800); // 3:4 portrait
      final rect = getDisplayedImageRect(containerSize: container, imageSize: imageSize);

      expect(rect.left, equals(50.0));
      expect(rect.top, equals(0.0));
      expect(rect.width, equals(300.0));
      expect(rect.height, equals(400.0));

      final fullFrame = normalizedBoxToLocalRect([0.0, 0.0, 1.0, 1.0], rect);
      expect(fullFrame, equals(const Rect.fromLTWH(50.0, 0.0, 300.0, 400.0)));
    });

    test('11. Touch points in letterbox and pillarbox areas are detected and ignored', () {
      // 16:9 image in 400x400 container: letterbox is top 0..87.5 and bottom 312.5..400
      const rect169 = Rect.fromLTWH(0.0, 87.5, 400.0, 225.0);
      expect(isPointInsideImage(const Offset(200.0, 30.0), rect169), isFalse); // Top letterbox
      expect(isPointInsideImage(const Offset(200.0, 350.0), rect169), isFalse); // Bottom letterbox
      expect(isPointInsideImage(const Offset(200.0, 200.0), rect169), isTrue); // Inside image

      // Portrait 3:4 image in 400x400 container: pillarbox is left 0..50 and right 350..400
      const rectPortrait = Rect.fromLTWH(50.0, 0.0, 300.0, 400.0);
      expect(isPointInsideImage(const Offset(20.0, 200.0), rectPortrait), isFalse); // Left pillarbox
      expect(isPointInsideImage(const Offset(370.0, 200.0), rectPortrait), isFalse); // Right pillarbox
      expect(isPointInsideImage(const Offset(200.0, 200.0), rectPortrait), isTrue); // Inside image
    });

    test('12. Bounding boxes near each image edge clamp strictly to [0.0, 1.0]', () {
      const rect = Rect.fromLTWH(0.0, 50.0, 400.0, 300.0);

      // Box exceeding left boundary
      final bLeft = normalizedBoxToLocalRect([-0.1, 0.2, 0.3, 0.5], rect);
      expect(bLeft.left, equals(0.0));
      expect(bLeft.width, equals(120.0));

      // Box exceeding top boundary
      final bTop = normalizedBoxToLocalRect([0.2, -0.2, 0.5, 0.4], rect);
      expect(bTop.top, equals(50.0));
      expect(bTop.height, equals(120.0));

      // Box exceeding right boundary
      final bRight = normalizedBoxToLocalRect([0.7, 0.2, 1.2, 0.6], rect);
      expect(bRight.right, equals(400.0));

      // Box exceeding bottom boundary
      final bBottom = normalizedBoxToLocalRect([0.3, 0.8, 0.6, 1.3], rect);
      expect(bBottom.bottom, equals(350.0));
    });

    testWidgets('13. Widget test: Drawing and moving a box uses image-relative coordinate space', (tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          home: OfficerImageAnnotationScreen(
            complaintId: 'CFX-2026-TEST-DRAW',
            category: 'Pothole',
            initialImageBytes: kTestPngBytes,
            initialAnnotations: const [],
            naturalImageSize: const Size(800, 600), // 4:3
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('0 Human Boxes'), findsOneWidget);

      final imageFinder = find.byType(Image);
      expect(imageFinder, findsOneWidget);
      final imgCenter = tester.getCenter(imageFinder);

      // 13a: Attempt draw in top letterbox area (350px above center) -> ignored
      final letterboxTouch = Offset(imgCenter.dx, imgCenter.dy - 350);
      final lbGesture = await tester.startGesture(letterboxTouch);
      await tester.pump(const Duration(milliseconds: 50));
      await lbGesture.moveBy(const Offset(60, 40));
      await tester.pump(const Duration(milliseconds: 50));
      await lbGesture.up();
      await tester.pumpAndSettle();
      expect(find.text('0 Human Boxes'), findsOneWidget); // Still 0 boxes!

      // 13b: Touch inside the displayed image area -> creates human box
      final startInside = Offset(imgCenter.dx - 100, imgCenter.dy - 50);
      final gesture = await tester.startGesture(startInside);
      await tester.pump(const Duration(milliseconds: 50));
      await gesture.moveBy(const Offset(100, 80));
      await tester.pump(const Duration(milliseconds: 50));
      await gesture.moveBy(const Offset(100, 70));
      await tester.pump(const Duration(milliseconds: 50));
      await gesture.up();
      await tester.pumpAndSettle();

      // Human box created!
      expect(find.text('1 Human Boxes'), findsOneWidget);
      expect(find.textContaining('[Human]'), findsOneWidget);

      // 13c: Drag inside the existing box to move it
      final moveStart = Offset(imgCenter.dx - 20, imgCenter.dy + 20);
      final moveGesture = await tester.startGesture(moveStart);
      await tester.pump(const Duration(milliseconds: 50));
      await moveGesture.moveBy(const Offset(30, 20));
      await tester.pump(const Duration(milliseconds: 50));
      await moveGesture.up();
      await tester.pumpAndSettle();

      expect(find.text('1 Human Boxes'), findsOneWidget);
    });

    test('14. Normalized coordinates round-trip to original image space with precision', () {
      // 4K UHD 16:9
      const k4kSize = Size(3840, 2160);
      const pixelRect1 = Rect.fromLTRB(384.0, 432.0, 1920.0, 1296.0);
      final norm1 = pixelRectToNormalizedBox(pixelRect1, k4kSize);
      expect(norm1, equals([0.1, 0.2, 0.5, 0.6]));

      final roundTripPixel1 = normalizedBoxToPixelRect(norm1, k4kSize);
      expect(roundTripPixel1, equals(pixelRect1));

      // 12MP 4:3
      const k12mpSize = Size(4000, 3000);
      final norm2 = [0.05, 0.1, 0.95, 0.85];
      final pixelRect2 = normalizedBoxToPixelRect(norm2, k12mpSize);
      expect(pixelRect2, equals(const Rect.fromLTRB(200.0, 300.0, 3800.0, 2550.0)));

      final roundTripNorm2 = pixelRectToNormalizedBox(pixelRect2, k12mpSize);
      expect(roundTripNorm2, equals(norm2));

      // Portrait 9:16
      const kPortraitSize = Size(1080, 1920);
      final norm3 = [0.15, 0.25, 0.85, 0.75];
      final pixelRect3 = normalizedBoxToPixelRect(norm3, kPortraitSize);
      expect(pixelRect3, equals(const Rect.fromLTRB(162.0, 480.0, 918.0, 1440.0)));

      final roundTripNorm3 = pixelRectToNormalizedBox(pixelRect3, kPortraitSize);
      expect(roundTripNorm3, equals(norm3));
    });

    test('15. AI detection overlay and human annotation align to identical image coordinate space', () {
      const imageRect = Rect.fromLTWH(0.0, 87.5, 400.0, 225.0); // 16:9 in 400x400
      final defectBox = [0.2, 0.3, 0.6, 0.7];

      final aiScreenRect = normalizedBoxToLocalRect(defectBox, imageRect);
      final humanScreenRect = normalizedBoxToLocalRect(defectBox, imageRect);

      // Strict equivalence: zero spatial discrepancy
      expect(aiScreenRect, equals(humanScreenRect));
      expect(aiScreenRect.left, equals(80.0)); // 0 + 0.2 * 400
      expect(aiScreenRect.top, equals(155.0)); // 87.5 + 0.3 * 225
      expect(aiScreenRect.width, equals(160.0)); // 0.4 * 400
      expect(aiScreenRect.height, equals(90.0)); // 0.4 * 225
    });
  });
}
