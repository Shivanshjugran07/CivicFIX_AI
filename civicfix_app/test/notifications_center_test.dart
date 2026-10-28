import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:civicfix_app/api_service.dart';
import 'package:civicfix_app/main.dart';
import 'package:civicfix_app/report_flow.dart';
import 'package:civicfix_app/core/theme/theme_controller.dart';
import 'package:civicfix_app/core/theme/app_theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final nowIso = DateTime.now().toIso8601String();
  final yesterdayIso = DateTime.now().subtract(const Duration(days: 1)).toIso8601String();
  final earlierIso = DateTime.now().subtract(const Duration(days: 5)).toIso8601String();

  final sampleNotifications = [
    AppNotification(
      id: 'NOTIF-1',
      complaintId: 'CFX-2024-001',
      message: "Your complaint CFX-2024-001 (Pothole) is now 'In Progress'.",
      isRead: false,
      createdAt: nowIso,
    ),
    AppNotification(
      id: 'NOTIF-2',
      complaintId: 'CFX-2024-002',
      message: "Your complaint CFX-2024-002 (Broken Street Light) has been assigned to Electricity Dept.",
      isRead: false,
      createdAt: yesterdayIso,
    ),
    AppNotification(
      id: 'NOTIF-3',
      complaintId: 'CFX-2024-003',
      message: "Your complaint CFX-2024-003 (Garbage Overflow) has been marked Resolved.",
      isRead: true,
      createdAt: earlierIso,
    ),
  ];

  setUp(() {
    CivicThemeController.setThemeMode(ThemeMode.light);
    ApiService.authToken = 'dummy_auth_token';
  });

  tearDown(() {
    ApiService.authToken = null;
  });

  group('NotificationsScreen - Header & Unread Summary', () {
    testWidgets('Renders screen header, subtitle, and dynamic unread banner',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: NotificationsScreen(
            customLoader: () async => sampleNotifications,
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('Notifications'), findsOneWidget);
      expect(find.text('Stay updated on your civic reports.'), findsOneWidget);
      expect(find.text('2 unread updates'), findsOneWidget);
      expect(find.text('Mark all read'), findsOneWidget);
      expect(find.text('Check Your Notification Sound'), findsOneWidget);
    });

    testWidgets('Displays You are all caught up when zero unread notifications exist',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final allReadNotifications = sampleNotifications
          .map((n) => AppNotification(
                id: n.id,
                complaintId: n.complaintId,
                message: n.message,
                isRead: true,
                createdAt: n.createdAt,
              ))
          .toList();

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: NotificationsScreen(
            customLoader: () async => allReadNotifications,
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text("You're all caught up"), findsOneWidget);
      expect(find.text('All civic updates have been reviewed'), findsOneWidget);
    });
  });

  group('NotificationsScreen - Date Grouping & Card Content', () {
    testWidgets('Renders Today, Yesterday, and Earlier date section headers',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: NotificationsScreen(
            customLoader: () async => sampleNotifications,
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('Today'), findsOneWidget);
      expect(find.text('Yesterday'), findsOneWidget);
      expect(find.text('Earlier'), findsOneWidget);

      expect(find.text('#CFX-2024-001'), findsOneWidget);
      expect(find.text('#CFX-2024-002'), findsOneWidget);
      expect(find.text('#CFX-2024-003'), findsOneWidget);
    });

    testWidgets('Applies semantic category titles based on notification message',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: NotificationsScreen(
            customLoader: () async => sampleNotifications,
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('In Progress Update'), findsOneWidget);
      expect(find.text('Department Assigned'), findsOneWidget);
      expect(find.text('Complaint Resolved'), findsOneWidget);
    });
  });

  group('NotificationsScreen - Filter Chips & Mark All Read', () {
    testWidgets('Filtering by Unread and Read updates displayed cards correctly',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: NotificationsScreen(
            customLoader: () async => sampleNotifications,
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('All (3)'), findsOneWidget);
      expect(find.text('Unread (2)'), findsOneWidget);
      expect(find.text('Read (1)'), findsOneWidget);

      // Filter Unread
      await tester.tap(find.text('Unread (2)'));
      await tester.pumpAndSettle();

      expect(find.text('#CFX-2024-001'), findsOneWidget);
      expect(find.text('#CFX-2024-002'), findsOneWidget);
      expect(find.text('#CFX-2024-003'), findsNothing);

      // Filter Read
      await tester.tap(find.text('Read (1)'));
      await tester.pumpAndSettle();

      expect(find.text('#CFX-2024-001'), findsNothing);
      expect(find.text('#CFX-2024-002'), findsNothing);
      expect(find.text('#CFX-2024-003'), findsOneWidget);
    });

    testWidgets('Tapping Mark all read marks all notifications as read',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      bool markReadCalled = false;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: NotificationsScreen(
            customLoader: () async => sampleNotifications,
            customMarkRead: () async {
              markReadCalled = true;
            },
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('2 unread updates'), findsOneWidget);

      await tester.tap(find.text('Mark all read'));
      await tester.pumpAndSettle();

      expect(markReadCalled, isTrue);
      expect(find.text("You're all caught up"), findsOneWidget);
      expect(find.text('Unread (0)'), findsOneWidget);
      expect(find.text('Read (3)'), findsOneWidget);
    });
  });

  group('NotificationsScreen - Detail Navigation & Empty/Error States', () {
    testWidgets('Tapping notification card navigates to TimelineScreen with complaint ID',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: NotificationsScreen(
            customLoader: () async => sampleNotifications,
          ),
        ),
      );

      await tester.pumpAndSettle();

      await tester.tap(find.text('#CFX-2024-001'));
      await tester.pumpAndSettle();

      expect(find.byType(TimelineScreen), findsOneWidget);
      expect(find.text('Track Complaint'), findsOneWidget);
      expect(find.text('ID: CFX-2024-001'), findsOneWidget);
    });

    testWidgets('Renders zero notifications empty state correctly',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: NotificationsScreen(
            customLoader: () async => [],
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('No notifications yet'), findsOneWidget);
      expect(find.text('Updates about your civic reports will appear here.'), findsOneWidget);
    });

    testWidgets('Renders loading skeleton while fetching notifications',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final completer = Completer<List<AppNotification>>();

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: NotificationsScreen(
            customLoader: () => completer.future,
          ),
        ),
      );

      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      completer.complete(sampleNotifications);
      await tester.pumpAndSettle();

      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('Notifications'), findsOneWidget);
    });

    testWidgets('Renders error state with Try Again button and retries successfully',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      int fetchCount = 0;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: NotificationsScreen(
            customLoader: () async {
              fetchCount++;
              if (fetchCount == 1) {
                throw Exception('Connection failed');
              }
              return sampleNotifications;
            },
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text("Couldn't load notifications."), findsOneWidget);
      expect(find.text('Try Again'), findsOneWidget);

      await tester.tap(find.text('Try Again'));
      await tester.pumpAndSettle();

      expect(fetchCount, 2);
      expect(find.text('Notifications'), findsOneWidget);
      expect(find.text('In Progress Update'), findsOneWidget);
    });

    testWidgets('Renders Sign In to View Notifications when not logged in',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      ApiService.authToken = null;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: NotificationsScreen(
            customLoader: () async {
              throw Exception('401 Unauthorized');
            },
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('Sign In to View Notifications'), findsOneWidget);
      expect(find.text('Log In'), findsOneWidget);
    });
  });

  group('NotificationsScreen - Dark Mode Fidelity', () {
    testWidgets('Renders properly with Dark Mode theme styling',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      CivicThemeController.setThemeMode(ThemeMode.dark);

      await tester.pumpWidget(
        ValueListenableBuilder<ThemeMode>(
          valueListenable: CivicThemeController.modeNotifier,
          builder: (context, mode, child) {
            return MaterialApp(
              theme: AppTheme.lightTheme,
              darkTheme: AppTheme.darkTheme,
              themeMode: mode,
              home: NotificationsScreen(
                customLoader: () async => sampleNotifications,
              ),
            );
          },
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('Notifications'), findsOneWidget);
      expect(find.text('In Progress Update'), findsOneWidget);
      expect(find.text('2 unread updates'), findsOneWidget);

      CivicThemeController.setThemeMode(ThemeMode.light);
      await tester.pumpAndSettle();
    });
  });
}
