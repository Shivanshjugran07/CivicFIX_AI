import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:civicfix_app/report_flow.dart';
import 'package:civicfix_app/widgets/in_app_notification_banner.dart';
import 'package:civicfix_app/core/services/notification_sound_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final testNotification = RemoteMessage(
    messageId: 'msg_cf_success_001',
    notification: const RemoteNotification(
      title: 'CivicFix AI Update',
      body: 'Your complaint #CF-2026-9021 has been submitted successfully.',
    ),
    data: {
      'title': 'CivicFix AI Update',
      'body': 'Your complaint #CF-2026-9021 has been submitted successfully.',
    },
  );

  setUp(() {
    InAppNotificationOverlay.dismiss();
    NotificationSoundService.clearProcessedMessageIds();
  });

  tearDown(() {
    InAppNotificationOverlay.dismiss();
    NotificationSoundService.clearProcessedMessageIds();
  });

  group('Complaint Success Screen Notification Overlay Tests', () {
    testWidgets(
        '1. In-app notification appears at the top within SafeArea and does NOT overlap Track Complaint button',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final widget = MaterialApp(
        home: createComplaintSuccessScreenForTesting(
          complaintId: 'CF-2026-9021',
          initialNotification: testNotification,
        ),
      );

      await tester.pumpWidget(widget);
      await tester.pumpAndSettle();

      // Find the notification banner and the Track Complaint button
      final bannerFinder = find.byKey(const Key('in_app_notification_card'));
      final trackButtonFinder = find.text('Track Complaint');

      expect(bannerFinder, findsOneWidget);
      expect(trackButtonFinder, findsOneWidget);
      expect(find.text('CivicFix AI Update'), findsOneWidget);

      // Measure coordinates
      final Rect bannerRect = tester.getRect(bannerFinder);
      final Rect trackButtonRect = tester.getRect(trackButtonFinder);

      // Verify the banner is positioned near the top of the screen
      expect(bannerRect.top, lessThan(120.0),
          reason: 'Notification banner must be anchored near top within SafeArea');

      // Verify the Track Complaint button is positioned near the bottom of the screen
      expect(trackButtonRect.top, greaterThan(600.0),
          reason: 'Track Complaint button must remain at the bottom of the screen');

      // STRICT NON-OVERLAP ASSERTION: Banner bottom is strictly above the Track Complaint button top
      expect(bannerRect.bottom, lessThan(trackButtonRect.top),
          reason: 'Notification banner must NEVER overlap Track Complaint button');

      // Substantial separation between the two
      final double verticalSeparation = trackButtonRect.top - bannerRect.bottom;
      expect(verticalSeparation, greaterThan(400.0),
          reason: 'Ample vertical clearance between top notification and bottom action button');
    });

    testWidgets('2. Track Complaint button is fully visible, unobstructed, and tappable',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final widget = MaterialApp(
        home: createComplaintSuccessScreenForTesting(
          complaintId: 'CF-2026-9021',
          initialNotification: testNotification,
        ),
      );

      await tester.pumpWidget(widget);
      await tester.pumpAndSettle();

      final trackButtonFinder = find.text('Track Complaint');
      expect(trackButtonFinder, findsOneWidget);

      // Tapping Track Complaint succeeds without hitting the notification banner
      await tester.tap(trackButtonFinder);
      await tester.pump();
      // Navigation action executed (TimelineScreen pushed)
      expect(tester.takeException(), isNull);
    });

    testWidgets('3. Notification banner close button dismisses the banner',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final widget = MaterialApp(
        home: createComplaintSuccessScreenForTesting(
          complaintId: 'CF-2026-9021',
          initialNotification: testNotification,
        ),
      );

      await tester.pumpWidget(widget);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('in_app_notification_card')), findsOneWidget);

      // Tap close button (X)
      final closeButtonFinder =
          find.byKey(const Key('in_app_notification_close_button'));
      expect(closeButtonFinder, findsOneWidget);

      await tester.tap(closeButtonFinder);
      await tester.pumpAndSettle();

      // Banner should be removed
      expect(find.byKey(const Key('in_app_notification_card')), findsNothing);
      expect(find.text('CivicFix AI Update'), findsNothing);

      // Track Complaint remains visible
      expect(find.text('Track Complaint'), findsOneWidget);
    });

    testWidgets('4. Swiping up on notification banner dismisses it',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final widget = MaterialApp(
        home: createComplaintSuccessScreenForTesting(
          complaintId: 'CF-2026-9021',
          initialNotification: testNotification,
        ),
      );

      await tester.pumpWidget(widget);
      await tester.pumpAndSettle();

      final dismissibleFinder =
          find.byKey(const Key('in_app_notification_dismissible'));
      expect(dismissibleFinder, findsOneWidget);

      // Swipe up
      await tester.drag(dismissibleFinder, const Offset(0, -250));
      await tester.pumpAndSettle();

      // Banner is dismissed
      expect(find.byKey(const Key('in_app_notification_card')), findsNothing);
      expect(find.text('CivicFix AI Update'), findsNothing);
    });

    testWidgets('5. Responsive layout: Small mobile screen (360x640) has zero overlap',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final widget = MaterialApp(
        home: createComplaintSuccessScreenForTesting(
          complaintId: 'CF-2026-9021',
          initialNotification: testNotification,
        ),
      );

      await tester.pumpWidget(widget);
      await tester.pumpAndSettle();

      final bannerFinder = find.byKey(const Key('in_app_notification_card'));
      final trackButtonFinder = find.text('Track Complaint');

      expect(bannerFinder, findsOneWidget);
      expect(trackButtonFinder, findsOneWidget);

      final Rect bannerRect = tester.getRect(bannerFinder);
      final Rect trackButtonRect = tester.getRect(trackButtonFinder);

      // Verify no overlap even on compact 360x640 display
      expect(bannerRect.bottom, lessThan(trackButtonRect.top),
          reason: 'No overlap even on 360x640 small screen');
      expect(tester.takeException(), isNull);
    });

    testWidgets('6. Foreground notification received while on screen renders banner at top and auto-dismisses',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final widget = MaterialApp(
        home: createComplaintSuccessScreenForTesting(
          complaintId: 'CF-2026-9021',
        ),
      );

      await tester.pumpWidget(widget);
      await tester.pumpAndSettle();

      // Initially no notification banner
      expect(find.byKey(const Key('in_app_notification_card')), findsNothing);

      // Deliver a foreground push notification via NotificationSoundService
      await NotificationSoundService.handleIncomingForegroundMessage(RemoteMessage(
        messageId: 'msg_foreground_live_88',
        notification: const RemoteNotification(
          title: 'CivicFix AI Update',
          body: 'Technician dispatched to Rajpur Road',
        ),
      ));

      await tester.pumpAndSettle();

      // Banner is now visible at the top
      expect(find.byKey(const Key('in_app_notification_card')), findsOneWidget);
      expect(find.text('CivicFix AI Update'), findsOneWidget);
      expect(find.text('Technician dispatched to Rajpur Road'), findsOneWidget);

      // Advance clock past the 5-second auto-dismiss timer
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();

      // Banner automatically disappears
      expect(find.byKey(const Key('in_app_notification_card')), findsNothing);
    });

    testWidgets('7. InAppNotificationOverlay prevents duplicate banners and clears on dismiss',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      late BuildContext testContext;

      final testApp = MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (ctx) {
              testContext = ctx;
              return const Center(child: Text('Underlying Content'));
            },
          ),
        ),
      );

      await tester.pumpWidget(testApp);
      await tester.pumpAndSettle();

      expect(InAppNotificationOverlay.isShowing, isFalse);

      // Show first notification
      InAppNotificationOverlay.show(
        context: testContext,
        title: 'CivicFix AI Update',
        body: 'First Alert',
      );
      await tester.pump();

      expect(InAppNotificationOverlay.isShowing, isTrue);
      expect(find.text('First Alert'), findsOneWidget);

      // Show second notification immediately (simulating burst / rapid FCM messages)
      InAppNotificationOverlay.show(
        context: testContext,
        title: 'CivicFix AI Update',
        body: 'Second Alert',
      );
      await tester.pump();

      // Must NOT create duplicate overlay entries; first one was cleanly replaced
      expect(find.text('First Alert'), findsNothing);
      expect(find.text('Second Alert'), findsOneWidget);
      expect(find.byKey(const Key('in_app_notification_card')), findsOneWidget);

      // Dismiss overlay
      InAppNotificationOverlay.dismiss();
      await tester.pumpAndSettle();

      expect(InAppNotificationOverlay.isShowing, isFalse);
      expect(find.byKey(const Key('in_app_notification_card')), findsNothing);
    });
  });
}
