import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:civicfix_app/api_service.dart';
import 'package:civicfix_app/core/services/notification_sound_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    await ApiService.clearLocalCache();
    ApiService.authToken = null;
    ApiService.currentUser = null;
    ApiService.invalidateCache();
    NotificationSoundService.resetStartupState();
    NotificationSoundService.clearProcessedMessageIds();
  });

  tearDown(() async {
    await ApiService.clearLocalCache();
    ApiService.authToken = null;
    ApiService.currentUser = null;
    ApiService.invalidateCache();
    NotificationSoundService.resetStartupState();
    NotificationSoundService.clearProcessedMessageIds();
  });

  group('Phase 2: SWR Caching & Data Freshness', () {
    test('Memory cache getters return null when empty', () {
      expect(ApiService.cachedComplaints, isNull);
      expect(ApiService.cachedStats, isNull);
      expect(ApiService.isComplaintsStale, isFalse);
      expect(ApiService.isStatsStale, isFalse);
      expect(ApiService.isFeedStaleNotifier.value, isFalse);
    });

    test('Local cache can save and restore complaints without server call', () async {
      final sampleComplaintsJson = [
        {
          'id': 'test_c1',
          'category': 'pothole',
          'severity': 'High',
          'status': 'pending',
          'location': 'Main St, Bangalore',
          'reported_at': '2026-10-28T10:00:00Z',
        }
      ];

      // Save complaints to local cache as JSON string
      await ApiService.saveLocalCache('complaints_public', jsonEncode(sampleComplaintsJson));

      // Read back from local cache
      final rawRestored = await ApiService.readLocalCache('complaints_public');
      expect(rawRestored, isNotNull);
      final restoredList = jsonDecode(rawRestored!) as List<dynamic>;
      expect(restoredList.length, 1);
      expect(restoredList[0]['id'], 'test_c1');
      expect(restoredList[0]['category'], 'pothole');
    });

    test('Local cache can save and restore stats dictionary', () async {
      final sampleStats = {
        'total': 42,
        'pending': 12,
        'in_progress': 10,
        'resolved': 20,
      };

      await ApiService.saveLocalCache('stats_public', jsonEncode(sampleStats));
      final rawRestored = await ApiService.readLocalCache('stats_public');
      expect(rawRestored, isNotNull);
      final restoredMap = jsonDecode(rawRestored!) as Map<String, dynamic>;
      expect(restoredMap['total'], 42);
      expect(restoredMap['resolved'], 20);
    });

    test('Network failure retains cached data and activates stale notifier', () async {
      await ApiService.saveLocalCache('complaints_public', jsonEncode([
        {
          'id': 'retained_c1',
          'category': 'pothole',
          'severity': 'High',
          'status': 'pending',
          'location': 'Bridge Road',
        }
      ]));

      // Get complaints loads from disk cache immediately
      final complaints = await ApiService.getComplaints();
      expect(complaints.length, 1);
      expect(complaints[0].id, 'retained_c1');

      // Stale state is active during background revalidation
      expect(ApiService.isComplaintsStale, isTrue);
      expect(ApiService.isFeedStaleNotifier.value, isTrue);

      // Invalidation clears cache and turns off stale notifier
      ApiService.invalidateCache();
      expect(ApiService.isComplaintsStale, isFalse);
      expect(ApiService.isFeedStaleNotifier.value, isFalse);
    });
  });

  group('Phase 2: Visible Stale-Data Indicator UI Widget', () {
    testWidgets('Stale data renders subtle "Offline • Showing cached data" indicator', (tester) async {
      ApiService.isFeedStaleNotifier.value = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ValueListenableBuilder<bool>(
              valueListenable: ApiService.isFeedStaleNotifier,
              builder: (context, isStale, _) {
                if (!isStale) return const SizedBox.shrink();
                return Container(
                  key: const ValueKey('stale_indicator_container'),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.cloud_off_rounded, size: 14),
                      SizedBox(width: 6),
                      Text('Offline • Showing cached data'),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      );

      // 1. Initially fresh: indicator is NOT visible
      expect(find.text('Offline • Showing cached data'), findsNothing);

      // 2. Stale data arrives or offline fetch uses cache: indicator appears reactively
      ApiService.isFeedStaleNotifier.value = true;
      await tester.pump();
      expect(find.text('Offline • Showing cached data'), findsOneWidget);
      expect(find.byIcon(Icons.cloud_off_rounded), findsOneWidget);

      // 3. Successful background refresh: indicator is removed reactively
      ApiService.isFeedStaleNotifier.value = false;
      await tester.pump();
      expect(find.text('Offline • Showing cached data'), findsNothing);
    });
  });

  group('Phase 2: Cache Safety & Account Isolation on Logout', () {
    test('Logout clears local cache, memory cache, and sound notification state', () async {
      // 1. Simulate logged-in state with populated cache and notification state
      ApiService.authToken = 'test_token_abc123';
      ApiService.currentUser = AppUser(
        id: 'user_phase2_01',
        email: 'citizen@civicfix.test',
        name: 'Test Citizen',
      );

      await ApiService.saveLocalCache('complaints_public', jsonEncode([
        {'id': 'confidential_complaint_01', 'category': 'pothole'}
      ]));
      await ApiService.saveLocalCache('stats_public', jsonEncode({'total': 99}));

      // 2. Perform logout
      ApiService.logout();

      // 3. Verify user and token cleared
      expect(ApiService.isLoggedIn, isFalse);
      expect(ApiService.authToken, isNull);
      expect(ApiService.currentUser, isNull);

      // 4. Verify in-memory cache cleared
      expect(ApiService.cachedComplaints, isNull);
      expect(ApiService.cachedStats, isNull);
      expect(ApiService.isFeedStaleNotifier.value, isFalse);

      // 5. Verify local disk cache cleared (no leftover data for next user)
      final restoredComplaints = await ApiService.readLocalCache('complaints_public');
      expect(restoredComplaints, isNull);
      final restoredStats = await ApiService.readLocalCache('stats_public');
      expect(restoredStats, isNull);

      // 6. Verify notification deduplication & startup state reset
      expect(NotificationSoundService.startupCheckCompleted, isFalse);
      expect(NotificationSoundService.processedMessageIds.isEmpty, isTrue);
    });
  });

  group('Phase 2: Idempotency & Sound Invariants', () {
    test('stay_interstellar.wav single-playback invariant preserved', () async {
      expect(NotificationSoundService.soundResourceName, 'stay_interstellar');
      expect(NotificationSoundService.soundAssetPath, 'sounds/stay_interstellar.wav');
      expect(NotificationSoundService.soundMessage, 'Check Your Notification Sound');

      // Startup check with 0 unread does not play sound
      final playedZero = await NotificationSoundService.checkStartupPendingNotifications(
        notifications: [],
        unreadCount: 0,
      );
      expect(playedZero, isFalse);
      expect(NotificationSoundService.startupCheckCompleted, isTrue);

      // Second call during same session does not re-play even if unread > 0
      final playedSecond = await NotificationSoundService.checkStartupPendingNotifications(
        notifications: [
          AppNotification(
            id: 'notif_01',
            complaintId: 'c_01',
            message: 'Status changed',
            isRead: false,
            createdAt: '2026-10-28T10:00:00Z',
          ),
        ],
        unreadCount: 1,
      );
      expect(playedSecond, isFalse);
    });
  });
}
