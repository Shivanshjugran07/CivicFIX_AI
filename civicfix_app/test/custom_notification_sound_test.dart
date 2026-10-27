import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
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

      // Verify file size is valid (> 50KB, ~649KB for 1.84s stereo PCM)
      expect(resRawFile.lengthSync(), greaterThan(50000));
      expect(assetsFile.lengthSync(), greaterThan(50000));
      expect(resRawFile.lengthSync(), equals(assetsFile.lengthSync()));
    });

    test('2. Channel ID and sound resource constants conform to Android specifications', () {
      expect(NotificationSoundService.channelId, equals('civicfix_custom_alerts_v1'));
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
            'channelId': 'civicfix_custom_alerts_v1',
            'sound': 'stay_interstellar',
            'configured': true,
          };
        }
        return null;
      });

      await NotificationSoundService.setupNativeChannel(force: true);
      expect(channelSetupCalled, isTrue);

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    test('4. ApiService notification and success sound triggers safely in test environment', () async {
      // In test environment, audio playback must fail gracefully / return without exceptions
      await expectLater(ApiService.playNotificationSound(), completes);
      await expectLater(ApiService.playSuccessSound(), completes);
      await expectLater(NotificationSoundService.playCustomNotificationSound(), completes);
    });

    test('5. AndroidManifest.xml contains default notification channel and sound meta-data', () {
      final manifestFile = File('android/app/src/main/AndroidManifest.xml');
      expect(manifestFile.existsSync(), isTrue);
      final content = manifestFile.readAsStringSync();

      expect(content.contains('com.google.firebase.messaging.default_notification_channel_id'), isTrue);
      expect(content.contains('civicfix_custom_alerts_v1'), isTrue);
      expect(content.contains('com.google.firebase.messaging.default_notification_sound'), isTrue);
      expect(content.contains('stay_interstellar'), isTrue);
    });

    test('6. MainActivity.kt configures civicfix_custom_alerts_v1 channel with stay_interstellar', () {
      final activityFile = File('android/app/src/main/kotlin/com/example/civicfix_app/MainActivity.kt');
      expect(activityFile.existsSync(), isTrue);
      final content = activityFile.readAsStringSync();

      expect(content.contains('civicfix_custom_alerts_v1'), isTrue);
      expect(content.contains('stay_interstellar'), isTrue);
      expect(content.contains('NotificationChannel'), isTrue);
      expect(content.contains('AudioAttributes'), isTrue);
      expect(content.contains('USAGE_NOTIFICATION'), isTrue);
    });
  });
}
