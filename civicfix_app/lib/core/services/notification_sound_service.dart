import 'dart:async';
import 'dart:io' show Platform;
import 'package:flutter/foundation.dart' show debugPrint, kIsWeb;
import 'package:flutter/services.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import '../../api_service.dart';

/// Service managing custom CivicFix notification sound and FCM notification channels.
class NotificationSoundService {
  static const String channelId = 'civicfix_custom_alerts_v2';
  static const String channelName = 'CivicFix AI Alerts';
  static const String soundResourceName = 'stay_interstellar';
  static const String soundAssetPath = 'sounds/stay_interstellar.wav';
  static const MethodChannel _platformChannel =
      MethodChannel('com.example.civicfix_app/notifications');

  static final Set<String> _processedMessageIds = <String>{};
  static final StreamController<RemoteMessage> _foregroundStreamController =
      StreamController<RemoteMessage>.broadcast();

  static Stream<RemoteMessage> get onForegroundNotification =>
      _foregroundStreamController.stream;

  static bool _initialized = false;
  static AudioPlayer? _audioPlayer;

  /// Visible for testing: inspects tracked message IDs
  static Set<String> get processedMessageIds => Set.unmodifiable(_processedMessageIds);

  /// Visible for testing: resets tracked message IDs
  static void clearProcessedMessageIds() {
    _processedMessageIds.clear();
  }

  /// Initializes native notification channel, FCM permissions, token refresh listener, and foreground listeners.
  static Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;

    // 1. Setup native Android notification channel with custom sound
    await setupNativeChannel();

    // 2. Request FCM permissions if not in test environment
    if (!kIsWeb && Platform.environment.containsKey('FLUTTER_TEST')) {
      return;
    }

    try {
      final messaging = FirebaseMessaging.instance;
      await messaging.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );

      // Disable default system foreground alert sound to prevent dual playback
      await messaging.setForegroundNotificationPresentationOptions(
        alert: false,
        badge: true,
        sound: false,
      );

      // Listen for token refreshes and register if user is currently logged in
      messaging.onTokenRefresh.listen((token) async {
        if (ApiService.isLoggedIn && token.isNotEmpty) {
          await ApiService.registerFcmToken(token);
          debugPrint('[NotificationSoundService] Refreshed FCM token registered.');
        }
      });

      // 3. Listen to foreground FCM messages
      FirebaseMessaging.onMessage.listen((RemoteMessage message) async {
        await handleIncomingForegroundMessage(message);
      });

      // 4. Background notification tap (do NOT replay sound to prevent duplicate playback)
      FirebaseMessaging.onMessageOpenedApp.listen((RemoteMessage message) {
        debugPrint('[NotificationSoundService] App opened from background notification: ${message.notification?.title}');
      });

      // 5. Cold start notification tap (do NOT replay sound)
      final initialMessage = await messaging.getInitialMessage();
      if (initialMessage != null) {
        debugPrint('[NotificationSoundService] App launched from cold notification: ${initialMessage.notification?.title}');
      }
    } catch (e) {
      debugPrint('[NotificationSoundService] FCM init warning: $e');
    }
  }

  /// Handles incoming foreground notification: deduplicates by message ID, plays sound once, and emits to stream.
  static Future<bool> handleIncomingForegroundMessage(RemoteMessage message) async {
    final title = message.notification?.title ?? message.data['title'] ?? 'CivicFix AI Update';
    final id = message.messageId ??
        '${message.sentTime?.millisecondsSinceEpoch ?? DateTime.now().millisecondsSinceEpoch}_$title';

    debugPrint('[NotificationSoundService][Foreground] FCM received. id=$id, title=$title, dataKeys=${message.data.keys.toList()}');

    // Duplicate prevention guard: never play sound more than once for identical message
    if (_processedMessageIds.contains(id)) {
      debugPrint('[NotificationSoundService][Foreground] Duplicate message suppressed: $id');
      return false;
    }
    _processedMessageIds.add(id);

    // Play custom sound for genuine foreground arrival
    await playCustomNotificationSound();

    _foregroundStreamController.add(message);
    return true;
  }

  /// Registers the device FCM token with the backend if an authenticated session exists.
  static Future<void> registerTokenIfLoggedIn() async {
    if (kIsWeb || Platform.environment.containsKey('FLUTTER_TEST')) return;
    if (!ApiService.isLoggedIn) return;
    try {
      final token = await FirebaseMessaging.instance.getToken();
      if (token != null && token.isNotEmpty) {
        await ApiService.registerFcmToken(token);
        debugPrint('[NotificationSoundService] FCM token registered for authenticated session.');
      }
    } catch (e) {
      debugPrint('[NotificationSoundService] FCM token registration failed: $e');
    }
  }

  /// Configures native Android NotificationChannel with stay_interstellar sound.
  static Future<Map<dynamic, dynamic>?> setupNativeChannel({bool force = false}) async {
    if (!force && (kIsWeb || !Platform.isAndroid)) return null;
    try {
      final result = await _platformChannel.invokeMethod<Map<dynamic, dynamic>>('setupNotificationChannel');
      debugPrint('[NotificationSoundService] Native notification channel setup: $result');
      return result;
    } catch (e) {
      debugPrint('[NotificationSoundService] Native channel setup notice: $e');
      return null;
    }
  }

  /// Queries the current native Android notification channel status and parameters.
  static Future<Map<dynamic, dynamic>?> getChannelInfo({bool force = false}) async {
    if (!force && (kIsWeb || !Platform.isAndroid)) return null;
    try {
      return await _platformChannel.invokeMethod<Map<dynamic, dynamic>>('getChannelInfo');
    } catch (e) {
      debugPrint('[NotificationSoundService] getChannelInfo notice: $e');
      return null;
    }
  }

  /// Checks whether Android notification sound is currently allowed by system settings,
  /// notification permissions, channel importance, and silent/vibrate ringer mode.
  static Future<bool> canPlayNotificationSound({bool force = false}) async {
    if (!force && (kIsWeb || !Platform.isAndroid)) return true;
    try {
      final res = await _platformChannel.invokeMethod<dynamic>('canPlaySound');
      if (res is bool) {
        return res;
      } else if (res is Map) {
        final canPlay = res['canPlay'] as bool? ?? true;
        final reason = res['reason'] as String? ?? 'OK';
        if (!canPlay) {
          debugPrint(
            '[NotificationSoundService] Sound suppressed by system policy: reason=$reason '
            '(notificationsEnabled=${res['notificationsEnabled']}, ringerMode=${res['ringerMode']}, '
            'notifVol=${res['notifVolume']}, ringVol=${res['ringVolume']})',
          );
        }
        return canPlay;
      }
      return true;
    } catch (e) {
      debugPrint('[NotificationSoundService] canPlaySound check notice: $e');
      return true;
    }
  }

  /// Plays the custom "stay_interstellar.wav" sound using sonification/notification audio attributes.
  /// Strictly respects Android silent/vibrate mode, DND, channel settings, and notification volume.
  /// Fails safely without interrupting application operations.
  static Future<void> playCustomNotificationSound() async {
    if (!kIsWeb && Platform.environment.containsKey('FLUTTER_TEST')) {
      return;
    }
    try {
      // Respect Android system sound settings, Do Not Disturb, and ringer mode
      final allowed = await canPlayNotificationSound();
      if (!allowed) {
        debugPrint('[NotificationSoundService] Playback skipped due to system sound policy.');
        return;
      }

      debugPrint('[NotificationSoundService] Initiating audio playback of $soundAssetPath');
      _audioPlayer ??= AudioPlayer();
      try {
        await _audioPlayer!.setAudioContext(
          AudioContext(
            android: AudioContextAndroid(
              isSpeakerphoneOn: false,
              stayAwake: false,
              contentType: AndroidContentType.sonification,
              usageType: AndroidUsageType.notification,
              audioFocus: AndroidAudioFocus.gainTransientMayDuck,
            ),
            iOS: AudioContextIOS(
              category: AVAudioSessionCategory.ambient,
              options: {AVAudioSessionOptions.mixWithOthers},
            ),
          ),
        );
      } catch (ctxErr) {
        debugPrint('[NotificationSoundService] AudioContext notice: $ctxErr');
      }
      await _audioPlayer!.stop();
      await _audioPlayer!.play(AssetSource(soundAssetPath)).then((_) {
        debugPrint('[NotificationSoundService] Audio playback started successfully.');
      }).catchError((e) {
        debugPrint('[NotificationSoundService] AudioPlayer play error: $e');
      });
    } catch (e) {
      debugPrint('[NotificationSoundService] Sound playback error: $e');
    }
  }
}
