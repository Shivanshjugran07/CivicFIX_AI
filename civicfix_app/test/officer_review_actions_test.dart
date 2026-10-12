import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:civicfix_app/api_service.dart';
import 'package:civicfix_app/officer_portal_screens.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final mockDetail = {
    'complaint_id': 'CFX-2026-TEST-99',
    'review_id': 'REV-2026-TEST-01',
    'category': 'Pothole / Road Damage',
    'status': 'Submitted',
    'location': 'Janpath, New Delhi',
    'latitude': 28.6139,
    'longitude': 77.2090,
    'reported_at': '2026-10-01T10:00:00Z',
    'citizen_description': 'Major asphalt pothole causing traffic obstruction',
    'image_url': 'https://example.test/pothole.jpg',
    'ai_analysis': {
      'detected_category': 'Pothole / Road Damage',
      'ai_confidence': 0.885,
      'ai_decision': 'VALIDATED',
      'ai_reason': 'Candidate1 YOLO visual defect match',
      'ai_severity': 'High',
    },
    'duplicate_of_complaint_id': null,
    'corroboration_count': 3,
    'existing_label': {
      'is_labeled': false,
    },
  };

  final mockSummary = {
    'overview': {
      'total_complaints': 20,
      'pending_review': 8,
      'in_progress': 5,
      'resolved': 7,
    },
    'attention': {
      'needs_human_review': 4,
      'high_priority': 3,
      'high_severity': 3,
      'ai_validation_issues': 2,
    },
    'dataset_readiness': {
      'severity_labels': 50,
      'severity_gate': 300,
      'priority_labels': 50,
      'priority_gate': 300,
      'human_review_labels': 30,
      'human_review_gate': 100,
      'training_readiness_status': 'COLLECTING VERIFIED LABELS',
    },
    'algorithms': [],
  };

  final mockComplaints = {
    'total': 1,
    'limit': 50,
    'offset': 0,
    'complaints': [
      {
        'id': 'CFX-2026-TEST-99',
        'category': 'Pothole / Road Damage',
        'severity': 'High',
        'priority': 'High',
        'status': 'Submitted',
        'location': 'Janpath, New Delhi',
        'reported_at': '2026-10-01T10:00:00Z',
        'ai_validation_status': 'VALIDATED',
        'human_review_required': true,
        'is_labeled': false,
      }
    ],
  };

  setUp(() {
    ApiService.authToken = 'mock_jwt_reviewer';
    ApiService.currentUser = AppUser(
      id: 'usr_officer_01',
      name: 'Officer Rajesh',
      email: 'rajesh@civicfix.gov.in',
      role: 'reviewer',
    );
  });

  tearDown(() {
    ApiService.authToken = null;
    ApiService.currentUser = null;
  });

  group('Operational Portal Review Actions & Migration Tests', () {
    testWidgets('Benchmark Review section renders side-by-side comparison, AI confidence, and ticket status', (tester) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          home: OfficerComplaintDetailScreen(
            complaintId: 'CFX-2026-TEST-99',
            customDetailLoader: (id) async => mockDetail,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('BENCHMARK REVIEW & AI GOVERNANCE'), findsOneWidget);
      expect(find.text('CITIZEN REPORTED'), findsOneWidget);
      expect(find.text('AI PREDICTED (YOLO)'), findsOneWidget);
      expect(find.textContaining('AI Confidence: 88.5%'), findsOneWidget);
      expect(find.textContaining('Candidate1 YOLO visual defect match'), findsNWidgets(2));
      expect(find.text('OFFICER DECISION ACTIONS'), findsOneWidget);
      expect(find.text('Confirm Detection'), findsOneWidget);
      expect(find.text('Correct Category'), findsOneWidget);
      expect(find.text('Reject FP'), findsOneWidget);
      expect(find.text('On-Site Survey'), findsOneWidget);
      expect(find.text('Assign Department / Officer'), findsOneWidget);
    });

    testWidgets('Confirm Detection action opens dialog and submits resolution', (tester) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      bool resolveCalled = false;
      final client = MockClient((request) async {
        if (request.url.path.contains('/reviews/REV-2026-TEST-01/resolve')) {
          resolveCalled = true;
          final body = jsonDecode(request.body);
          expect(body['is_valid'], isTrue);
          expect(body['final_decision'], equals('CONFIRMED'));
          expect(body['final_category'], equals('Pothole / Road Damage'));
          return http.Response(
            jsonEncode({'id': 'REV-2026-TEST-01', 'status': 'RESOLVED'}),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response('{"error": "not found"}', 404);
      });

      await http.runWithClient(() async {
        await tester.pumpWidget(
          MaterialApp(
            home: OfficerComplaintDetailScreen(
              complaintId: 'CFX-2026-TEST-99',
              customDetailLoader: (id) async => mockDetail,
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Confirm Detection'));
        await tester.pumpAndSettle();

        expect(find.text('Confirm AI Detection'), findsOneWidget);
        expect(find.text('Confirm & Validate'), findsOneWidget);

        await tester.tap(find.text('Confirm & Validate'));
        await tester.pumpAndSettle();
      }, () => client);

      expect(resolveCalled, isTrue);
    });

    testWidgets('Correct Category action presents canonical categories and submits correction', (tester) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      bool resolveCalled = false;
      final client = MockClient((request) async {
        if (request.url.path.contains('/reviews/REV-2026-TEST-01/resolve')) {
          resolveCalled = true;
          final body = jsonDecode(request.body);
          expect(body['is_valid'], isTrue);
          expect(body['final_decision'], equals('CATEGORY_CORRECTED'));
          return http.Response(
            jsonEncode({'id': 'REV-2026-TEST-01', 'status': 'RESOLVED'}),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response('{"error": "not found"}', 404);
      });

      await http.runWithClient(() async {
        await tester.pumpWidget(
          MaterialApp(
            home: OfficerComplaintDetailScreen(
              complaintId: 'CFX-2026-TEST-99',
              customDetailLoader: (id) async => mockDetail,
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Correct Category'));
        await tester.pumpAndSettle();

        expect(find.text('Correct Civic Category'), findsOneWidget);
        expect(find.text('Apply Correction'), findsOneWidget);

        await tester.tap(find.text('Apply Correction'));
        await tester.pumpAndSettle();
      }, () => client);

      expect(resolveCalled, isTrue);
    });

    test('toCanonicalOfficerCategory normalizes aliases and canonical categories correctly', () {
      expect(toCanonicalOfficerCategory('Traffic Light Malfunction'), equals('Traffic Light / Signal'));
      expect(toCanonicalOfficerCategory('Traffic Light / Signal'), equals('Traffic Light / Signal'));
      expect(toCanonicalOfficerCategory('Garbage / Waste Dump'), equals('Garbage / Waste'));
      expect(toCanonicalOfficerCategory('Streetlight Outage / Dark Spot'), equals('Street Light'));
      expect(toCanonicalOfficerCategory('Water Supply / Leakage'), equals('Water Leakage'));
      expect(toCanonicalOfficerCategory('Drainage / Sewage Overflow'), equals('Waterlogging / Drainage'));
      expect(toCanonicalOfficerCategory('Other Civic Issue'), equals('Other Civic Issue'));
      expect(kOfficerCanonicalCategories, contains('Traffic Light / Signal'));
      expect(kOfficerCanonicalCategories.length, equals(7));
    });

    testWidgets('Correct Category action allows selecting Traffic Light / Signal and submits canonical category', (tester) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      String? submittedCategory;
      final client = MockClient((request) async {
        if (request.url.path.contains('/reviews/REV-2026-TEST-01/resolve')) {
          final body = jsonDecode(request.body);
          submittedCategory = body['final_category'];
          return http.Response(
            jsonEncode({'id': 'REV-2026-TEST-01', 'status': 'RESOLVED'}),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response('{"error": "not found"}', 404);
      });

      await http.runWithClient(() async {
        await tester.pumpWidget(
          MaterialApp(
            home: OfficerComplaintDetailScreen(
              complaintId: 'CFX-2026-TEST-99',
              customDetailLoader: (id) async => {
                ...mockDetail,
                'category': 'Waterlogging / Drainage',
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Correct Category'));
        await tester.pumpAndSettle();

        // Tap dropdown and select 'Traffic Light / Signal'
        await tester.tap(find.text('Waterlogging / Drainage').last);
        await tester.pumpAndSettle();

        await tester.tap(find.text('Traffic Light / Signal').last);
        await tester.pumpAndSettle();

        await tester.tap(find.text('Apply Correction'));
        await tester.pumpAndSettle();
      }, () => client);

      expect(submittedCategory, equals('Traffic Light / Signal'));
    });

    testWidgets('Reject False Positive action opens dialog and submits invalid decision with reason', (tester) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      bool resolveCalled = false;
      final client = MockClient((request) async {
        if (request.url.path.contains('/reviews/REV-2026-TEST-01/resolve')) {
          resolveCalled = true;
          final body = jsonDecode(request.body);
          expect(body['is_valid'], isFalse);
          expect(body['final_decision'], equals('INVALID'));
          expect(body['reason'], isNotEmpty);
          return http.Response(
            jsonEncode({'id': 'REV-2026-TEST-01', 'status': 'REJECTED'}),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response('{"error": "not found"}', 404);
      });

      await http.runWithClient(() async {
        await tester.pumpWidget(
          MaterialApp(
            home: OfficerComplaintDetailScreen(
              complaintId: 'CFX-2026-TEST-99',
              customDetailLoader: (id) async => mockDetail,
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Reject FP'));
        await tester.pumpAndSettle();

        expect(find.text('Reject False Positive'), findsOneWidget);
        expect(find.text('Reject Complaint'), findsOneWidget);

        await tester.tap(find.text('Reject Complaint'));
        await tester.pumpAndSettle();
      }, () => client);

      expect(resolveCalled, isTrue);
    });

    testWidgets('Uncertain / On-Site Survey action submits escalation', (tester) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      bool escalateCalled = false;
      final client = MockClient((request) async {
        if (request.url.path.contains('/reviews/REV-2026-TEST-01/escalate')) {
          escalateCalled = true;
          final body = jsonDecode(request.body);
          expect(body['reason'], contains('On-Site Survey Required'));
          return http.Response(
            jsonEncode({'id': 'REV-2026-TEST-01', 'status': 'ESCALATED'}),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response('{"error": "not found"}', 404);
      });

      await http.runWithClient(() async {
        await tester.pumpWidget(
          MaterialApp(
            home: OfficerComplaintDetailScreen(
              complaintId: 'CFX-2026-TEST-99',
              customDetailLoader: (id) async => mockDetail,
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('On-Site Survey'));
        await tester.pumpAndSettle();

        expect(find.text('Mark Uncertain / On-Site Survey'), findsOneWidget);
        expect(find.text('Dispatch On-Site Survey'), findsOneWidget);

        await tester.tap(find.text('Dispatch On-Site Survey'));
        await tester.pumpAndSettle();
      }, () => client);

      expect(escalateCalled, isTrue);
    });

    testWidgets('Tapping image preview opens InteractiveViewer zoom dialog', (tester) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          home: OfficerComplaintDetailScreen(
            complaintId: 'CFX-2026-TEST-99',
            customDetailLoader: (id) async => mockDetail,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Pinch to Zoom'), findsOneWidget);

      await tester.tap(find.text('Pinch to Zoom'));
      await tester.pumpAndSettle();

      expect(find.byType(InteractiveViewer), findsOneWidget);
      expect(find.text('Pinch to zoom • Drag to inspect evidence'), findsOneWidget);
    });

    testWidgets('Complaints Queue includes Pending Municipal Review and Verified filter chips', (tester) async {
      tester.view.physicalSize = const Size(800, 1600);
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

      expect(find.text('Pending Municipal Review'), findsOneWidget);
      expect(find.text('Verified'), findsOneWidget);
    });

    testWidgets('Export Verified ML Dataset opens dialog with verified metrics and copy action', (tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final client = MockClient((request) async {
        if (request.url.path.contains('/reviews/export/ml-dataset')) {
          return http.Response(
            jsonEncode({
              'total_verified_records': 3,
              'records': [
                {'final_severity': 'Low', 'final_priority': 'Low'},
                {'final_severity': 'Medium', 'final_priority': 'Medium'},
                {'final_severity': 'High', 'final_priority': 'High'},
              ],
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response('{"error": "not found"}', 404);
      });

      await http.runWithClient(() async {
        await tester.pumpWidget(
          MaterialApp(
            home: OfficerDashboardScreen(
              customSummaryLoader: () async => mockSummary,
              customComplaintsLoader: () async => mockComplaints,
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('AI & ML Governance'));
        await tester.pumpAndSettle();

        expect(find.text('Export Verified ML Dataset'), findsOneWidget);

        await tester.tap(find.text('Export Verified ML Dataset'));
        await tester.pumpAndSettle();

        expect(find.text('Supervised ML Dataset Export'), findsOneWidget);
        expect(find.text('3 Verified Ground-Truth Records'), findsOneWidget);
        expect(find.text('Copy JSON'), findsOneWidget);
      }, () => client);
    });

    testWidgets('Evidence Integrity: when citizen image is unavailable, displays informative diagnostic card and keeps review actions functional', (tester) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final mockDetailNoImage = {
        'complaint_id': 'CFX-2026-54BD32',
        'review_id': 'REV-2026-TEST-LIGHT',
        'category': 'Street Light',
        'status': 'Pending',
        'location': 'Sector 14 Main Road',
        'latitude': 28.6139,
        'longitude': 77.2090,
        'reported_at': '2026-10-12T13:52:35Z',
        'citizen_description': 'Non-functional street light fixture',
        'image_url': null,
        'image_storage_path': null,
        'ai_analysis': {
          'detected_category': 'Street Light',
          'ai_confidence': 0.35,
          'ai_decision': 'NEEDS_REVIEW',
          'ai_reason': 'Candidate1 YOLO low confidence',
          'ai_severity': 'Medium',
        },
        'existing_label': {'is_labeled': false},
      };

      await tester.pumpWidget(
        MaterialApp(
          home: OfficerComplaintDetailScreen(
            complaintId: 'CFX-2026-54BD32',
            customDetailLoader: (id) async => mockDetailNoImage,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Evidence Integrity: Image unavailability is explicitly stated with reason
      expect(find.text('Original citizen image unavailable'), findsOneWidget);
      expect(find.textContaining('image_storage_path is null'), findsOneWidget);
      expect(find.textContaining('Evidence Integrity: Unrelated benchmark photos are never displayed'), findsOneWidget);

      // 2. Complaint metadata and AI reasoning remain fully intact
      expect(find.text('Street Light'), findsWidgets);
      expect(find.text('Sector 14 Main Road'), findsOneWidget);
      expect(find.text('Non-functional street light fixture'), findsOneWidget);

      // 3. Officer decision actions remain fully operational
      expect(find.text('Confirm Detection'), findsOneWidget);
      expect(find.text('Correct Category'), findsOneWidget);
      expect(find.text('Reject FP'), findsOneWidget);
      expect(find.text('On-Site Survey'), findsOneWidget);
    });

    test('ApiService.fetchComplaintImageBytes handles 200, 404, and network failure predictably', () async {
      // 1. Successful 200 image retrieval
      final fakeBytes = [0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10];
      final successClient = MockClient((request) async {
        if (request.url.path.contains('/complaints/CFX-2026-OK/image')) {
          expect(request.headers['Authorization'], equals('Bearer mock_jwt_reviewer'));
          return http.Response.bytes(fakeBytes, 200, headers: {'content-type': 'image/jpeg'});
        }
        return http.Response('{"detail": "Original citizen image unavailable: image_storage_path is null"}', 404);
      });

      await http.runWithClient(() async {
        final bytes = await ApiService.fetchComplaintImageBytes('CFX-2026-OK');
        expect(bytes, equals(fakeBytes));
      }, () => successClient);

      // 2. 404 Image unavailable throws ComplaintImageNotFoundException with diagnostic
      final notFoundClient = MockClient((request) async {
        return http.Response('{"detail": "Original citizen image unavailable: image_storage_path is null"}', 404);
      });

      await http.runWithClient(() async {
        try {
          await ApiService.fetchComplaintImageBytes('CFX-2026-54BD32');
          fail('Should have thrown ComplaintImageNotFoundException');
        } catch (e) {
          expect(e, isA<ComplaintImageNotFoundException>());
          final notFound = e as ComplaintImageNotFoundException;
          expect(notFound.diagnostic, contains('image_storage_path is null'));
        }
      }, () => notFoundClient);
      // 3. External storage URL returning HTTP 400 falls back to local backend image endpoint
      final fallbackClient = MockClient((request) async {
        if (request.url.host.contains('supabase.co')) {
          return http.Response('{"statusCode":"404","error":"Bucket not found"}', 400);
        }
        if (request.url.path.contains('/complaints/CFX-2026-A330AD/image')) {
          return http.Response.bytes(fakeBytes, 200, headers: {'content-type': 'image/png'});
        }
        return http.Response('Not found', 404);
      });

      await http.runWithClient(() async {
        final bytes = await ApiService.fetchComplaintImageBytes(
          'CFX-2026-A330AD',
          rawImageUrl: 'https://cihkjknfvosudpcyazyd.supabase.co/storage/v1/object/public/complaint-images/complaints/2026/10/12/f9a9df5e.png',
        );
        expect(bytes, equals(fakeBytes));
      }, () => fallbackClient);
    });
  });
}
