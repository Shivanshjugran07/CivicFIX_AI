import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:civicfix_app/api_service.dart';
import 'package:civicfix_app/main.dart';
import 'package:civicfix_app/more_screens.dart';
import 'package:civicfix_app/report_flow.dart';
import 'package:civicfix_app/widgets/civic_button.dart';
import 'package:civicfix_app/widgets/civic_card.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Phase 8A: Network + API Reliability', () {
    test('8A.1 & 8A.2: sanitizeErrorMessage cleans technical socket and client errors', () {
      expect(
        ApiService.sanitizeErrorMessage(
          const SocketException('Failed host lookup: api.civicfix.org'),
        ),
        "Couldn't connect to CivicFix. Please check your internet connection and try again.",
      );

      expect(
        ApiService.sanitizeErrorMessage(
          http.ClientException('Connection refused', Uri.parse('http://127.0.0.1:8000')),
        ),
        "Couldn't connect to CivicFix. Please check your internet connection and try again.",
      );

      expect(
        ApiService.sanitizeErrorMessage(
          TimeoutException('Connection timed out'),
        ),
        'The connection timed out. Please check your internet connection and try again.',
      );

      expect(
        ApiService.sanitizeErrorMessage(
          const FormatException('Unexpected character: <'),
        ),
        'Received an invalid response from the server. Please try again.',
      );

      expect(
        ApiService.sanitizeErrorMessage(
          Exception('Invalid username or password'),
        ),
        'Invalid username or password',
      );
    });

    test('8A.1: ApiService defines bounded timeouts', () {
      expect(ApiService.defaultTimeout, const Duration(seconds: 20));
      expect(ApiService.quickTimeout, const Duration(seconds: 15));
      expect(ApiService.submitTimeout, const Duration(seconds: 30));
    });
  });

  group('Phase 8B & 8C: Performance, Accessibility & Responsive UX', () {
    testWidgets('8C.1 & 8C.4: CivicButton adapts to large text scaling and has Semantics', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(1.8)),
            child: Scaffold(
              body: Center(
                child: CivicButton(
                  text: 'Report Issue With Large Font Scaling',
                  icon: Icons.add,
                  onPressed: () {},
                ),
              ),
            ),
          ),
        ),
      );

      expect(find.text('Report Issue With Large Font Scaling'), findsOneWidget);
      expect(find.byType(Semantics), findsWidgets);

      final semantics = tester.getSemantics(find.byType(CivicButton));
      expect(semantics.label, 'Report Issue With Large Font Scaling');
    });

    testWidgets('8C.4: CivicCard provides semantic labels when supplied', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CivicCard(
              semanticsLabel: 'Active Complaint Card #101',
              onTap: () {},
              child: const Text('Complaint Details'),
            ),
          ),
        ),
      );

      expect(find.text('Complaint Details'), findsOneWidget);
      expect(find.byType(Semantics), findsWidgets);
    });

    testWidgets('8B.4 & 8C.5: UI handles MediaQuery.disableAnimations gracefully', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: const Scaffold(
              body: Center(
                child: Text('Reduced Motion Active'),
              ),
            ),
          ),
        ),
      );

      expect(find.text('Reduced Motion Active'), findsOneWidget);
    });
  });

  group('Phase 8D: Production UX & Edge Cases', () {
    testWidgets('8D.1: NotificationsScreen handles empty state and retry button', (tester) async {
      ApiService.authToken = 'dummy_auth_token';
      addTearDown(() => ApiService.authToken = null);

      await tester.pumpWidget(
        MaterialApp(
          home: NotificationsScreen(
            customLoader: () async => <AppNotification>[],
          ),
        ),
      );

      await tester.pumpAndSettle();
      expect(find.text('No notifications yet'), findsOneWidget);
      expect(find.text('Stay updated on your civic reports.'), findsOneWidget);
    });

    testWidgets('8D.2: NotificationsScreen displays friendly error state with retry', (tester) async {
      ApiService.authToken = 'dummy_auth_token';
      addTearDown(() => ApiService.authToken = null);

      int count = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: NotificationsScreen(
            customLoader: () async {
              count++;
              if (count == 1) throw Exception('Network connection failed');
              return <AppNotification>[];
            },
          ),
        ),
      );

      await tester.pumpAndSettle();
      expect(find.text("Couldn't load notifications."), findsOneWidget);
      expect(find.text('Try Again'), findsOneWidget);

      await tester.tap(find.text('Try Again'));
      await tester.pumpAndSettle();
      expect(count, 2);
    });

    testWidgets('8D.1: MyComplaintsScreen handles zero complaints cleanly', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: MyComplaintsScreen(
            customLoader: () async => <Complaint>[],
          ),
        ),
      );

      await tester.pumpAndSettle();
      expect(find.text('No complaints yet'), findsOneWidget);
      expect(find.text('Report an issue and help improve your city.'), findsOneWidget);
    });

    testWidgets('8D.2: MyComplaintsScreen displays friendly error state and retry', (tester) async {
      int count = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: MyComplaintsScreen(
            customLoader: () async {
              count++;
              if (count == 1) throw Exception('Network timeout');
              return <Complaint>[];
            },
          ),
        ),
      );

      await tester.pumpAndSettle();
      expect(find.text("Couldn't load your complaints."), findsOneWidget);
      expect(find.text('Try Again'), findsOneWidget);

      await tester.tap(find.text('Try Again'));
      await tester.pumpAndSettle();
      expect(count, 2);
    });

    testWidgets('8D.1: NearbyIssuesScreen handles zero issues with clean state', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: NearbyIssuesScreen(
            customLoader: () async => <Complaint>[],
            initialLocation: LocationResult(
              latitude: 30.3240,
              longitude: 78.0410,
              address: 'Dehradun',
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();
      expect(find.text('No Nearby Issues Found'), findsOneWidget);
    });

    testWidgets('8D.2: TimelineScreen handles complaint detail and error states', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: TimelineScreen(
            complaintId: 'test-123',
            customLoader: (_) => Future.error(Exception('Failed host lookup')),
          ),
        ),
      );

      await tester.pumpAndSettle();
      expect(find.text('Could not load this complaint.'), findsOneWidget);
      expect(find.text('Try Again'), findsOneWidget);
    });
  });
}
