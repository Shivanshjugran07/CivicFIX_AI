import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:civicfix_app/core/services/notification_sound_service.dart';
import 'package:civicfix_app/api_service.dart';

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
      expect(NotificationSoundService.channelId, equals('civicfix_custom_alerts_v2'));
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
            'channelId': 'civicfix_custom_alerts_v2',
            'sound': 'stay_interstellar',
            'configured': true,
          };
        }
        return null;
      });

      final res = await NotificationSoundService.setupNativeChannel(force: true);
      expect(channelSetupCalled, isTrue);
      expect(res?['channelId'], equals('civicfix_custom_alerts_v2'));

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    test('4. ApiService notification and success sound triggers safely in test environment', () async {
      // In test environment, audio playback must fail gracefully / return without exceptions
      await expectLater(ApiService.playNotificationSound(), completes);
      await expectLater(ApiService.playSuccessSound(), completes);
      await expectLater(NotificationSoundService.playCustomNotificationSound(), completes);
    });

    test('5. AndroidManifest.xml contains default notification channel v2 and sound meta-data', () {
      final manifestFile = File('android/app/src/main/AndroidManifest.xml');
      expect(manifestFile.existsSync(), isTrue);
      final content = manifestFile.readAsStringSync();

      expect(content.contains('com.google.firebase.messaging.default_notification_channel_id'), isTrue);
      expect(content.contains('civicfix_custom_alerts_v2'), isTrue);
      expect(content.contains('com.google.firebase.messaging.default_notification_sound'), isTrue);
      expect(content.contains('stay_interstellar'), isTrue);
    });

    test('6. MainActivity.kt configures civicfix_custom_alerts_v2 channel with stay_interstellar and canPlaySound', () {
      final activityFile = File('android/app/src/main/kotlin/com/example/civicfix_app/MainActivity.kt');
      expect(activityFile.existsSync(), isTrue);
      final content = activityFile.readAsStringSync();

      expect(content.contains('civicfix_custom_alerts_v2'), isTrue);
      expect(content.contains('stay_interstellar'), isTrue);
      expect(content.contains('NotificationChannel'), isTrue);
      expect(content.contains('AudioAttributes'), isTrue);
      expect(content.contains('USAGE_NOTIFICATION'), isTrue);
      expect(content.contains('canPlaySound'), isTrue);
      expect(content.contains('deleteNotificationChannel("civicfix_custom_alerts_v1")'), isTrue);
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
            'channelId': 'civicfix_custom_alerts_v2',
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
      expect(channelInfo?['channelId'], equals('civicfix_custom_alerts_v2'));
      expect(channelInfo?['existsOnDevice'], isTrue);

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    test('9. Backend main.py sends FCM with channel_id civicfix_custom_alerts_v2 and sound stay_interstellar', () {
      final backendMain = File('../backend/main.py');
      expect(backendMain.existsSync(), isTrue);
      final content = backendMain.readAsStringSync();

      expect(content.contains('channel_id="civicfix_custom_alerts_v2"'), isTrue);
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

    test('11. Dynamic Dashboard Notification Lifecycle: Seeding, Genuinely New Arrival, Rebuild, and Bursts', () async {
      NotificationSoundService.clearProcessedMessageIds();

      // SCENARIO A: Dashboard initially loads historical notifications (e.g. 2 unread records)
      final historicalList = [
        AppNotification(
          id: 'notif_hist_001',
          complaintId: 'CFX-001',
          message: 'Street Light In Progress',
          isRead: false,
          createdAt: '2026-10-26T10:00:00Z',
        ),
        AppNotification(
          id: 'notif_hist_002',
          complaintId: 'CFX-001',
          message: 'Street Light Resolved',
          isRead: false,
          createdAt: '2026-10-27T10:00:00Z',
        ),
      ];

      // Initial load: seeds records without playing sound
      final newCountInitial = await NotificationSoundService.syncNewNotifications(historicalList);
      expect(newCountInitial, equals(0), reason: 'Historical notifications must not trigger sound');
      expect(NotificationSoundService.knownNotificationIds.length, equals(2));

      // SCENARIO C & D: Dashboard rebuilds / unread count polling returns same records
      final rebuildCount = await NotificationSoundService.syncNewNotifications(historicalList);
      expect(rebuildCount, equals(0), reason: 'Rebuilds or polling existing records must not trigger sound');

      // SCENARIO B: A genuinely NEW notification arrives while dashboard is visible
      final updatedListWithOneNew = [
        ...historicalList,
        AppNotification(
          id: 'notif_new_003',
          complaintId: 'CFX-002',
          message: 'Pothole Assigned to Roads Dept',
          isRead: false,
          createdAt: '2026-10-27T12:00:00Z',
        ),
      ];

      final newCountArrival = await NotificationSoundService.syncNewNotifications(updatedListWithOneNew);
      expect(newCountArrival, equals(1), reason: 'Genuinely new notification must trigger exactly one sound');
      expect(NotificationSoundService.knownNotificationIds.contains('notif_new_003'), isTrue);

      // SCENARIO F: Same notification ID delivered twice
      final repeatedDelivery = await NotificationSoundService.processGenuinelyNewNotification(
        id: 'notif_new_003',
        title: 'CivicFix AI Update',
      );
      expect(repeatedDelivery, isFalse, reason: 'Duplicate notification ID must be suppressed');

      // SCENARIO G: Distinct new notification arrives via FCM
      final distinctNewFCM = await NotificationSoundService.processGenuinelyNewNotification(
        id: 'notif_new_004',
        title: 'Traffic Signal Fixed',
      );
      expect(distinctNewFCM, isTrue, reason: 'Distinct new notification must trigger sound');

      // SCENARIO H: Burst of 5 distinct new notifications arrives
      final burstList = List.generate(
        5,
        (i) => AppNotification(
          id: 'notif_burst_${i + 1}',
          complaintId: 'CFX-BURST-${i + 1}',
          message: 'Burst alert #${i + 1}',
          isRead: false,
          createdAt: '2026-10-27T14:00:00Z',
        ),
      );

      final burstDiscovered = await NotificationSoundService.syncNewNotifications([
        ...updatedListWithOneNew,
        ...burstList,
      ]);
      expect(burstDiscovered, equals(5), reason: 'All 5 distinct burst notifications must be detected and processed');

      // Immediately repeated sync of burst list
      final burstRecheck = await NotificationSoundService.syncNewNotifications([
        ...updatedListWithOneNew,
        ...burstList,
      ]);
      expect(burstRecheck, equals(0), reason: 'Subsequent sync of burst notifications must not replay sound');

      NotificationSoundService.clearProcessedMessageIds();
    });
  });
}
