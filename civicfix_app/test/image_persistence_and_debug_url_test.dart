import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:civicfix_app/api_service.dart';
import 'package:civicfix_app/officer_portal_screens.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    ApiService.authToken = 'test_mock_officer_jwt_token';
  });

  tearDown(() {
    ApiService.authToken = null;
  });

  group('Phase 2 Flutter: Image Persistence & Debug Safeguards', () {
    test('Debug mode never silently falls back to production', () {
      // In debug mode, default activeBaseUrl must target local host and not production
      if (kDebugMode) {
        expect(ApiService.baseUrl, contains('127.0.0.1:8000'));
        expect(ApiService.baseUrl, isNot(contains('onrender.com')));
      }

      // Silent fallback must be disabled
      expect(
        ApiService.baseUrl,
        isNot(equals('https://civicfix-ai-weos.onrender.com')),
      );
    });

    test('fetchComplaintImageBytes attaches Bearer authorization header', () async {
      bool authHeaderReceived = false;
      final mockClient = MockClient((request) async {
        if (request.url.path.contains('/complaints/CFX-TEST-AUTH/image')) {
          if (request.headers['Authorization'] == 'Bearer test_mock_officer_jwt_token') {
            authHeaderReceived = true;
          }
          return http.Response(
            'IMAGE_BYTES',
            200,
            headers: {'content-type': 'image/jpeg'},
          );
        }
        return http.Response('Not found', 404);
      });

      await http.runWithClient(() async {
        final bytes = await ApiService.fetchComplaintImageBytes('CFX-TEST-AUTH');
        expect(bytes, isNotEmpty);
      }, () => mockClient);

      expect(authHeaderReceived, isTrue);
    });

    test('fetchComplaintImageBytes cleanly parses 404 diagnostic for null image references', () async {
      final mockClient = MockClient((request) async {
        return http.Response(
          jsonEncode({
            'detail': 'Original citizen image unavailable: Complaint CFX-2026-5F2AFD has no persisted image file (image_storage_path is null)'
          }),
          404,
          headers: {'content-type': 'application/json'},
        );
      });

      await http.runWithClient(() async {
        try {
          await ApiService.fetchComplaintImageBytes('CFX-2026-5F2AFD');
          fail('Should throw ComplaintImageNotFoundException');
        } catch (e) {
          expect(e, isA<ComplaintImageNotFoundException>());
          final notFound = e as ComplaintImageNotFoundException;
          expect(notFound.diagnostic, contains('image_storage_path is null'));
        }
      }, () => mockClient);
    });

    testWidgets('Officer portal preserves "Original citizen image unavailable" diagnostic card', (tester) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final unimagedDetail = {
        'complaint_id': 'CFX-2026-5F2AFD',
        'review_id': 'REV-2026-98E9BCBA',
        'category': 'Waterlogging / Drainage',
        'status': 'Rejected',
        'location': 'Unnamed road',
        'latitude': 30.292581,
        'longitude': 78.106545,
        'reported_at': '2026-10-12T17:26:22Z',
        'citizen_description': 'Water stagnation near road corner',
        'image_url': null,
        'image_storage_path': null,
        'ai_analysis': {
          'detected_category': 'Waterlogging / Drainage',
          'ai_confidence': 0.172,
          'ai_decision': 'AMBIGUOUS_VISION',
          'ai_reason': 'Uncertain visual score below autonomous threshold',
          'ai_severity': 'Low',
        },
        'duplicate_of_complaint_id': null,
        'corroboration_count': 0,
        'existing_label': {
          'is_labeled': true,
        },
      };

      await tester.pumpWidget(
        MaterialApp(
          home: OfficerComplaintDetailScreen(
            complaintId: 'CFX-2026-5F2AFD',
            customDetailLoader: (id) async => unimagedDetail,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Verify the amber diagnostic warning card is displayed
      expect(find.text('Original citizen image unavailable'), findsOneWidget);
      expect(find.textContaining('image_storage_path is null'), findsOneWidget);
      expect(
        find.textContaining('Unrelated benchmark photos are never displayed'),
        findsOneWidget,
      );
    });

    testWidgets('Preserves citizen reported category and AI prediction separately during review', (tester) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final reviewDetail = {
        'complaint_id': 'CFX-2026-DIFF-01',
        'review_id': 'REV-2026-DIFF-01',
        'category': 'Traffic Light / Signal', // Citizen category
        'status': 'Pending',
        'location': 'MG Road Crossing',
        'latitude': 28.7041,
        'longitude': 77.1025,
        'reported_at': '2026-10-12T10:00:00Z',
        'citizen_description': 'Signal lamp broken',
        'image_url': '/complaints/CFX-2026-DIFF-01/image',
        'ai_analysis': {
          'detected_category': 'Street Light', // AI prediction
          'ai_confidence': 0.725,
          'ai_decision': 'AMBIGUOUS_VISION',
          'ai_reason': 'Visual ambiguity between street light and traffic signal',
          'ai_severity': 'Low',
        },
        'duplicate_of_complaint_id': null,
        'corroboration_count': 0,
        'existing_label': {
          'is_labeled': false,
        },
      };

      await tester.pumpWidget(
        MaterialApp(
          home: OfficerComplaintDetailScreen(
            complaintId: 'CFX-2026-DIFF-01',
            customDetailLoader: (id) async => reviewDetail,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Citizen category and AI predicted category must both be rendered distinctly
      expect(find.text('CITIZEN REPORTED'), findsOneWidget);
      expect(find.text('Traffic Light / Signal'), findsWidgets);
      expect(find.text('AI PREDICTED (YOLO)'), findsOneWidget);
      expect(find.text('Street Light'), findsWidgets);
      expect(find.textContaining('AI Confidence: 72.5%'), findsOneWidget);
    });
  });
}
