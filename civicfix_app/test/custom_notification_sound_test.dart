import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:civicfix_app/core/services/notification_sound_service.dart';
import 'package:civicfix_app/api_service.dart';
import 'package:civicfix_app/main.dart';
import 'package:civicfix_app/core/theme/app_theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Custom Notification Sound (stay_interstellar) Architecture Tests', () {
    test('1. Notification sound files exist in res/raw and assets/sounds', () {
      final resRawFile = File('android/app/src/main/res/raw/stay_interstellar.wav');
      final assetsFile = File('assets/sounds/stay_interstellar.wav');

      expect(resRawFile.existsSync(), isTrue,
          reason: 'stay_interstellar.wav must exist in android native res/raw');
      expect(assetsFile.existsSync(), isTrue,
          reason: 'stay_interstellar.wav must exist in assets/sounds');

      // Verify file size is valid (> 50KB, ~649KB for 3.68s stereo PCM)
      expect(resRawFile.lengthSync(), greaterThan(50000));
      expect(assetsFile.lengthSync(), greaterThan(50000));
      expect(resRawFile.lengthSync(), equals(assetsFile.lengthSync()));
    });

    test('2. Channel ID and sound resource constants conform to Android specifications', () {
      expect(NotificationSoundService.channelId, equals('civicfix_custom_alerts_v3'));
      expect(NotificationSoundService.channelName, equals('CivicFix AI Alerts'));
      expect(NotificationSoundService.soundResourceName, equals('stay_interstellar'));
      expect(NotificationSoundService.soundAssetPath, equals('sounds/stay_interstellar.wav'));
    });

    test('3. Native MethodChannel handles channel setup calls', () async {
      bool channelSetupCalled = false;
      const channel = MethodChannel('com.example.civicfix_app/notifications');

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (MethodCall methodCall) async {
        if (methodCall.method == 'setupNotificationChannel') {
          channelSetupCalled = true;
          return {
            'channelId': 'civicfix_custom_alerts_v3',
            'sound': 'stay_interstellar',
            'configured': true,
          };
        }
        return null;
      });

      final res = await NotificationSoundService.setupNativeChannel(force: true);
      expect(channelSetupCalled, isTrue);
      expect(res?['channelId'], equals('civicfix_custom_alerts_v3'));

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    test('4. ApiService notification and success sound triggers safely in test environment', () async {
      // In test environment, audio playback must fail gracefully / return without exceptions
      await expectLater(ApiService.playNotificationSound(), completes);
      await expectLater(ApiService.playSuccessSound(), completes);
      await expectLater(NotificationSoundService.playCustomNotificationSound(), completes);
    });

    test('5. AndroidManifest.xml contains default notification channel v3 and sound meta-data', () {
      final manifestFile = File('android/app/src/main/AndroidManifest.xml');
      expect(manifestFile.existsSync(), isTrue);
      final content = manifestFile.readAsStringSync();

      expect(content.contains('com.google.firebase.messaging.default_notification_channel_id'), isTrue);
      expect(content.contains('civicfix_custom_alerts_v3'), isTrue);
      expect(content.contains('com.google.firebase.messaging.default_notification_sound'), isTrue);
      expect(content.contains('stay_interstellar'), isTrue);
    });

    test('6. MainActivity.kt configures civicfix_custom_alerts_v3 channel with stay_interstellar and canPlaySound', () {
      final activityFile = File('android/app/src/main/kotlin/com/example/civicfix_app/MainActivity.kt');
      expect(activityFile.existsSync(), isTrue);
      final content = activityFile.readAsStringSync();

      expect(content.contains('civicfix_custom_alerts_v3'), isTrue);
      expect(content.contains('stay_interstellar'), isTrue);
      expect(content.contains('NotificationChannel'), isTrue);
      expect(content.contains('AudioAttributes'), isTrue);
      expect(content.contains('USAGE_NOTIFICATION'), isTrue);
      expect(content.contains('canPlaySound'), isTrue);
      expect(content.contains('deleteNotificationChannel("civicfix_custom_alerts_v1")'), isTrue);
      expect(content.contains('deleteNotificationChannel("civicfix_custom_alerts_v2")'), isTrue);
    });

    test('7. Foreground notification triggers sound handling and deduplicates repeated message IDs', () async {
      NotificationSoundService.clearProcessedMessageIds();

      final message1 = RemoteMessage(
        messageId: 'msg_test_001',
        notification: const RemoteNotification(
          title: 'Urgent Pothole Repair',
          body: 'Road repair scheduled near Rajpur Road',
        ),
      );

      // First delivery: successfully processed and tracked
      final handled1 = await NotificationSoundService.handleIncomingForegroundMessage(message1);
      expect(handled1, isTrue);
      expect(NotificationSoundService.processedMessageIds.contains('msg_test_001'), isTrue);

      // Duplicate delivery of same message ID: ignored (no second sound playback)
      final handledDuplicate = await NotificationSoundService.handleIncomingForegroundMessage(message1);
      expect(handledDuplicate, isFalse);

      // Second unique message: handled properly
      final message2 = RemoteMessage(
        messageId: 'msg_test_002',
        notification: const RemoteNotification(
          title: 'Street Light Fixed',
          body: 'Light restored at Clock Tower',
        ),
      );
      final handled2 = await NotificationSoundService.handleIncomingForegroundMessage(message2);
      expect(handled2, isTrue);
      expect(NotificationSoundService.processedMessageIds.length, equals(2));

      NotificationSoundService.clearProcessedMessageIds();
    });

    test('8. canPlayNotificationSound handles map response with reason and ringer status', () async {
      const channel = MethodChannel('com.example.civicfix_app/notifications');

      // Simulate device in silent mode (canPlaySound returns detailed map)
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (MethodCall methodCall) async {
        if (methodCall.method == 'canPlaySound') {
          return {
            'canPlay': false,
            'reason': 'RINGER_MODE_SILENT',
            'notificationsEnabled': true,
            'channelImportance': 4,
            'ringerMode': 0,
            'notifVolume': 0,
            'ringVolume': 0,
          };
        }
        if (methodCall.method == 'getChannelInfo') {
          return {
            'channelId': 'civicfix_custom_alerts_v3',
            'channelName': 'CivicFix AI Alerts',
            'sound': 'stay_interstellar',
            'existsOnDevice': true,
            'channelSoundUri': 'android.resource://com.example.civicfix_app/2131820544',
            'channelImportance': 4,
            'notificationsEnabled': true,
            'packageName': 'com.example.civicfix_app',
          };
        }
        return null;
      });

      // Verification does not throw and correctly evaluates false
      final canPlay = await NotificationSoundService.canPlayNotificationSound(force: true);
      expect(canPlay, isFalse);

      final channelInfo = await NotificationSoundService.getChannelInfo(force: true);
      expect(channelInfo?['channelId'], equals('civicfix_custom_alerts_v3'));
      expect(channelInfo?['existsOnDevice'], isTrue);

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    test('9. Backend main.py sends FCM with channel_id civicfix_custom_alerts_v3 and sound stay_interstellar', () {
      final backendMain = File('../backend/main.py');
      expect(backendMain.existsSync(), isTrue);
      final content = backendMain.readAsStringSync();

      expect(content.contains('channel_id="civicfix_custom_alerts_v3"'), isTrue);
      expect(content.contains('sound="stay_interstellar"'), isTrue);
      expect(content.contains('default_sound=False'), isTrue);
      expect(content.contains('FCM push notification sent successfully: message_id='), isTrue);
    });

    test('10. Foreground notification with null messageId deduplicates safely without crash', () async {
      NotificationSoundService.clearProcessedMessageIds();

      final nullIdMessage = RemoteMessage(
        sentTime: DateTime.fromMillisecondsSinceEpoch(1700000000000),
        data: const {'title': 'Fallback Title', 'body': 'Fallback Body'},
      );

      final handled1 = await NotificationSoundService.handleIncomingForegroundMessage(nullIdMessage);
      expect(handled1, isTrue);

      // Same null ID message should be deduplicated based on timestamp and fallback title
      final handled2 = await NotificationSoundService.handleIncomingForegroundMessage(nullIdMessage);
      expect(handled2, isFalse);

      NotificationSoundService.clearProcessedMessageIds();
    });

    test('11. Requirement A: Zero unread notifications -> No startup sound', () async {
      NotificationSoundService.clearProcessedMessageIds();

      final emptyList = <AppNotification>[];
      final played = await NotificationSoundService.checkStartupPendingNotifications(
        notifications: emptyList,
        unreadCount: 0,
      );

      expect(played, isFalse, reason: 'Zero unread notifications must not trigger startup sound');
      expect(NotificationSoundService.startupPlaybackCount, equals(0));
      expect(NotificationSoundService.playbackCount, equals(0));

      NotificationSoundService.clearProcessedMessageIds();
    });

    test('12. Requirement B: One unread notification -> Exactly one startup playback', () async {
      NotificationSoundService.clearProcessedMessageIds();

      final listWithOne = [
        AppNotification(
          id: 'notif_single_1',
          complaintId: 'CFX-101',
          message: 'Water pipeline maintenance scheduled',
          isRead: false,
          createdAt: '2026-10-28T10:00:00Z',
        ),
      ];

      final played = await NotificationSoundService.checkStartupPendingNotifications(
        notifications: listWithOne,
        unreadCount: 1,
      );

      expect(played, isTrue);
      expect(NotificationSoundService.startupPlaybackCount, equals(1));
      expect(NotificationSoundService.playbackCount, equals(1));

      NotificationSoundService.clearProcessedMessageIds();
    });

    test('13. Requirement C: Three unread notifications -> Exactly one startup playback', () async {
      NotificationSoundService.clearProcessedMessageIds();

      final listWithThree = [
        AppNotification(
          id: 'notif_three_1',
          complaintId: 'CFX-201',
          message: 'Pothole inspection completed',
          isRead: false,
          createdAt: '2026-10-28T09:00:00Z',
        ),
        AppNotification(
          id: 'notif_three_2',
          complaintId: 'CFX-202',
          message: 'Drainage clearing ongoing',
          isRead: false,
          createdAt: '2026-10-28T09:15:00Z',
        ),
        AppNotification(
          id: 'notif_three_3',
          complaintId: 'CFX-203',
          message: 'Streetlight repair scheduled',
          isRead: false,
          createdAt: '2026-10-28T09:30:00Z',
        ),
      ];

      final played = await NotificationSoundService.checkStartupPendingNotifications(
        notifications: listWithThree,
        unreadCount: 3,
      );

      expect(played, isTrue);
      expect(NotificationSoundService.startupPlaybackCount, equals(1),
          reason: 'Startup sound must play exactly once for 3 unread notifications');
      expect(NotificationSoundService.playbackCount, equals(1));

      NotificationSoundService.clearProcessedMessageIds();
    });

    test('14. Requirement D: Ten and one hundred unread notifications -> Exactly one startup playback', () async {
      // 10 unread notifications
      NotificationSoundService.clearProcessedMessageIds();
      final listTen = List.generate(
        10,
        (i) => AppNotification(
          id: 'notif_ten_$i',
          complaintId: 'CFX-TEN-$i',
          message: 'Alert #$i',
          isRead: false,
          createdAt: '2026-10-28T08:00:00Z',
        ),
      );

      final playedTen = await NotificationSoundService.checkStartupPendingNotifications(
        notifications: listTen,
        unreadCount: 10,
      );
      expect(playedTen, isTrue);
      expect(NotificationSoundService.startupPlaybackCount, equals(1));
      expect(NotificationSoundService.playbackCount, equals(1));

      // 100 unread notifications
      NotificationSoundService.clearProcessedMessageIds();
      final listHundred = List.generate(
        100,
        (i) => AppNotification(
          id: 'notif_hundred_$i',
          complaintId: 'CFX-HUNDRED-$i',
          message: 'Alert #$i',
          isRead: false,
          createdAt: '2026-10-28T08:00:00Z',
        ),
      );

      final playedHundred = await NotificationSoundService.checkStartupPendingNotifications(
        notifications: listHundred,
        unreadCount: 100,
      );
      expect(playedHundred, isTrue);
      expect(NotificationSoundService.startupPlaybackCount, equals(1));
      expect(NotificationSoundService.playbackCount, equals(1));

      NotificationSoundService.clearProcessedMessageIds();
    });

    test('15. Requirement E, F, G: Dashboard refresh, widget rebuild, and tab switching -> No additional startup playback', () async {
      NotificationSoundService.clearProcessedMessageIds();

      final initialList = [
        AppNotification(
          id: 'notif_init_1',
          complaintId: 'CFX-301',
          message: 'Assigned to Sanitation Dept',
          isRead: false,
          createdAt: '2026-10-28T07:00:00Z',
        ),
      ];

      // App Open: Startup check
      final startupPlayed = await NotificationSoundService.checkStartupPendingNotifications(
        notifications: initialList,
        unreadCount: 1,
      );
      expect(startupPlayed, isTrue);
      expect(NotificationSoundService.startupPlaybackCount, equals(1));
      expect(NotificationSoundService.playbackCount, equals(1));

      // E. Dashboard Refresh: pull-to-refresh or force reload
      final refreshPlayed = await NotificationSoundService.checkStartupPendingNotifications(
        notifications: initialList,
        unreadCount: 1,
      );
      expect(refreshPlayed, isFalse, reason: 'Dashboard refresh must not trigger additional startup playback');
      expect(NotificationSoundService.startupPlaybackCount, equals(1));
      expect(NotificationSoundService.playbackCount, equals(1));

      // F. Widget Rebuild: repeated sync with same records
      final syncAfterRebuild = await NotificationSoundService.syncNewNotifications(initialList);
      expect(syncAfterRebuild, equals(0), reason: 'Rebuild sync must find 0 new notifications');
      expect(NotificationSoundService.startupPlaybackCount, equals(1));
      expect(NotificationSoundService.playbackCount, equals(1));

      // G. Tab Switching / Reopening Dashboard in same app session
      final tabSwitchPlayed = await NotificationSoundService.checkStartupPendingNotifications(
        notifications: initialList,
        unreadCount: 1,
      );
      expect(tabSwitchPlayed, isFalse, reason: 'Tab switching in same session must not replay sound');
      expect(NotificationSoundService.startupPlaybackCount, equals(1));
      expect(NotificationSoundService.playbackCount, equals(1));

      NotificationSoundService.clearProcessedMessageIds();
    });

    test('16. Requirement H: Duplicate FCM and REST notification -> No duplicate playback', () async {
      NotificationSoundService.clearProcessedMessageIds();

      // Seed historical state (no unread at startup)
      await NotificationSoundService.checkStartupPendingNotifications(
        notifications: [],
        unreadCount: 0,
      );
      expect(NotificationSoundService.playbackCount, equals(0));

      const testNotifId = 'notif_cross_channel_99';
      final restNotif = AppNotification(
        id: testNotifId,
        complaintId: 'CFX-999',
        message: 'Hazard marked resolved',
        isRead: false,
        createdAt: '2026-10-28T10:30:00Z',
      );

      // Event arrives via FCM first
      final fcmMessage = RemoteMessage(
        messageId: 'fcm_msg_99',
        data: {'notification_id': testNotifId, 'title': 'Hazard Update'},
        notification: const RemoteNotification(title: 'Hazard Update', body: 'Hazard marked resolved'),
      );
      final fcmHandled = await NotificationSoundService.handleIncomingForegroundMessage(fcmMessage);
      expect(fcmHandled, isTrue);
      expect(NotificationSoundService.playbackCount, equals(1));

      // Same event subsequently polled via REST API: must be suppressed
      final restCount = await NotificationSoundService.syncNewNotifications([restNotif]);
      expect(restCount, equals(0), reason: 'REST sync must deduplicate against previously received FCM notification');
      expect(NotificationSoundService.playbackCount, equals(1), reason: 'Playback count must remain 1');

      // Duplicate FCM delivery: also suppressed
      final fcmDuplicate = await NotificationSoundService.handleIncomingForegroundMessage(fcmMessage);
      expect(fcmDuplicate, isFalse);
      expect(NotificationSoundService.playbackCount, equals(1));

      NotificationSoundService.clearProcessedMessageIds();
    });

    test('17. Requirement I: Genuinely new notification while app is open -> One playback for that notification event', () async {
      NotificationSoundService.clearProcessedMessageIds();

      // Startup with 0 unread
      await NotificationSoundService.checkStartupPendingNotifications(
        notifications: [],
        unreadCount: 0,
      );
      expect(NotificationSoundService.playbackCount, equals(0));

      // Genuinely new notification arrives while app is open
      final newNotif = AppNotification(
        id: 'notif_open_arrival_1',
        complaintId: 'CFX-401',
        message: 'Officer dispatched to your location',
        isRead: false,
        createdAt: '2026-10-28T10:45:00Z',
      );

      final countArrival = await NotificationSoundService.syncNewNotifications([newNotif]);
      expect(countArrival, equals(1));
      expect(NotificationSoundService.playbackCount, equals(1), reason: 'Exactly one playback for new notification event');

      // Second sync of same list: 0 additional playback
      final countSubsequent = await NotificationSoundService.syncNewNotifications([newNotif]);
      expect(countSubsequent, equals(0));
      expect(NotificationSoundService.playbackCount, equals(1));

      // Burst of 2 distinct new notifications arrives simultaneously
      final burstNotifications = [
        newNotif,
        AppNotification(
          id: 'notif_burst_a',
          complaintId: 'CFX-402',
          message: 'Burst Alert A',
          isRead: false,
          createdAt: '2026-10-28T10:46:00Z',
        ),
        AppNotification(
          id: 'notif_burst_b',
          complaintId: 'CFX-403',
          message: 'Burst Alert B',
          isRead: false,
          createdAt: '2026-10-28T10:46:01Z',
        ),
      ];

      final burstDiscovered = await NotificationSoundService.syncNewNotifications(burstNotifications);
      expect(burstDiscovered, equals(2));
      // Audio playback must be triggered once for the arrival batch (preventing queued loops)
      expect(NotificationSoundService.playbackCount, equals(2));

      NotificationSoundService.clearProcessedMessageIds();
    });

    test('18. Requirement J: Sound message "Check Your Notification Sound" is defined and causes no extra playback', () {
      NotificationSoundService.clearProcessedMessageIds();

      // Verify constant definition
      expect(NotificationSoundService.soundMessage, equals('Check Your Notification Sound'));

      // Displaying or querying the constant does not increment playback count
      final message = NotificationSoundService.soundMessage;
      expect(message, contains('Check Your Notification Sound'));
      expect(NotificationSoundService.playbackCount, equals(0));
      expect(NotificationSoundService.startupPlaybackCount, equals(0));
    });

    testWidgets('19. Requirement J (Widget UI): "Check Your Notification Sound" banner renders without audio playback', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      NotificationSoundService.clearProcessedMessageIds();
      final initialPlayback = NotificationSoundService.playbackCount;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: NotificationsScreen(
            customLoader: () async => [
              AppNotification(
                id: 'notif_ui_1',
                complaintId: 'CFX-UI-1',
                message: 'Road maintenance completed',
                isRead: false,
                createdAt: DateTime.now().toIso8601String(),
              ),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Check Your Notification Sound'), findsOneWidget);
      expect(find.text('stay_interstellar.wav active for civic alerts'), findsOneWidget);
      expect(NotificationSoundService.playbackCount, equals(initialPlayback),
          reason: 'Displaying "Check Your Notification Sound" message must not cause additional sound playback');

      NotificationSoundService.clearProcessedMessageIds();
    });
  });
}
