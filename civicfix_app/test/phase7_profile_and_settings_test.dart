import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:civicfix_app/api_service.dart';
import 'package:civicfix_app/core/theme/app_theme.dart';
import 'package:civicfix_app/core/theme/theme_controller.dart';
import 'package:civicfix_app/main.dart';
import 'package:civicfix_app/more_screens.dart';
import 'package:civicfix_app/report_flow.dart';
import 'package:civicfix_app/widgets/civic_button.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Phase 7A: Profile Premium Experience Tests', () {
    setUp(() {
      ApiService.currentUser = AppUser(
        id: 'usr-100',
        name: 'Shivansh Jugran',
        email: 'shivansh@example.com',
      );
      ApiService.authToken = 'test-token-777';
      CivicThemeController.setThemeMode(ThemeMode.light);
    });

    tearDown(() {
      ApiService.currentUser = null;
      ApiService.authToken = null;
      CivicThemeController.setThemeMode(ThemeMode.light);
    });

    testWidgets('ProfileScreen renders header with real user name, email, avatar monogram, and verified status',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: ProfileScreen(
            customLoader: () async => [],
          ),
        ),
      );

      await tester.pumpAndSettle();

      // 1. Header greeting with real name
      expect(find.text('Welcome back, Shivansh Jugran'), findsOneWidget);
      expect(find.text('shivansh@example.com'), findsWidgets);
      // Monogram initials for Shivansh Jugran is 'SJ'
      expect(find.text('SJ'), findsOneWidget);
      expect(find.text('Verified Citizen'), findsOneWidget);
    });

    testWidgets('ProfileScreen handles Guest / Unauthenticated session gracefully',
        (WidgetTester tester) async {
      ApiService.currentUser = null;
      ApiService.authToken = null;

      await tester.pumpWidget(
        MaterialApp(
          home: ProfileScreen(
            customLoader: () async => [],
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('Guest'), findsWidgets);
      expect(find.text('Not logged in'), findsWidgets);
      expect(find.text('Guest Account'), findsOneWidget);
      expect(find.text('Continue to Login'), findsOneWidget);
    });

    testWidgets('Account Details card renders real citizen credentials',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(600, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        MaterialApp(
          home: ProfileScreen(
            customLoader: () async => [],
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('Account Details'), findsOneWidget);
      expect(find.text('Citizen Name'), findsOneWidget);
      expect(find.text('Shivansh Jugran'), findsWidgets);
      expect(find.text('Registered Email'), findsOneWidget);
      expect(find.text('shivansh@example.com'), findsWidgets);
      expect(find.text('Account Status'), findsOneWidget);
      expect(find.text('Active & Verified'), findsOneWidget);
      expect(find.text('Authentication'), findsOneWidget);
      expect(find.text('Email OTP Secured'), findsOneWidget);
    });

    testWidgets('Civic Activity card computes and renders real personal metrics',
        (WidgetTester tester) async {
      final mockComplaints = [
        Complaint(
          id: 'CF-1',
          category: 'Pothole',
          severity: 'High',
          status: 'Submitted',
          location: 'Rajpur Road',
        ),
        Complaint(
          id: 'CF-2',
          category: 'Garbage',
          severity: 'Medium',
          status: 'In Progress',
          location: 'Clock Tower',
        ),
        Complaint(
          id: 'CF-3',
          category: 'Street Light',
          severity: 'Low',
          status: 'Resolved',
          location: 'Paltan Bazaar',
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: ProfileScreen(
            customLoader: () async => mockComplaints,
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('Civic Activity'), findsOneWidget);
      expect(find.text('Reports'), findsOneWidget);
      expect(find.text('3'), findsOneWidget); // Total: 3
      expect(find.text('Active'), findsOneWidget);
      expect(find.text('2'), findsOneWidget); // Active (Submitted + In Progress): 2
      expect(find.text('Resolved'), findsOneWidget);
      expect(find.text('1'), findsOneWidget); // Resolved: 1
    });

    testWidgets('Quick Actions shortcuts navigate to correct destinations',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(600, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        MaterialApp(
          home: ProfileScreen(
            customLoader: () async => [],
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('Quick Actions'), findsOneWidget);
      expect(find.text('My Complaints'), findsWidgets);
      expect(find.text('Notifications'), findsWidgets);
      expect(find.text('Report Issue'), findsOneWidget);
      expect(find.text('Civic Impact'), findsWidgets);

      // Tap 'Report Issue' shortcut
      await tester.tap(find.text('Report Issue'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.byType(ReportIssueScreen), findsOneWidget);
    });
  });

  group('Phase 7B: Settings Center & Personalization Tests', () {
    setUp(() {
      ApiService.currentUser = AppUser(
        id: 'usr-100',
        name: 'Shivansh Jugran',
        email: 'shivansh@example.com',
      );
      ApiService.authToken = 'test-token-777';
      CivicThemeController.setThemeMode(ThemeMode.light);
    });

    tearDown(() {
      CivicThemeController.setThemeMode(ThemeMode.light);
    });

    testWidgets('Theme Mode switch toggles and synchronizes theme controller',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        ValueListenableBuilder<ThemeMode>(
          valueListenable: CivicThemeController.modeNotifier,
          builder: (context, mode, _) {
            return MaterialApp(
              theme: AppTheme.lightTheme,
              darkTheme: AppTheme.darkTheme,
              themeMode: mode,
              home: ProfileScreen(
                customLoader: () async => [],
              ),
            );
          },
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('Theme Mode'), findsOneWidget);
      expect(find.text('Light (Nature)'), findsOneWidget);

      // Tap Switch
      final switchFinder = find.byType(Switch);
      expect(switchFinder, findsOneWidget);
      await tester.tap(switchFinder);
      await tester.pumpAndSettle();

      expect(CivicThemeController.currentMode, ThemeMode.dark);
      expect(find.text('Dark (Night City)'), findsOneWidget);
    });

    testWidgets('Notification Settings tile opens honest FCM and Coming Soon modal',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(600, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        MaterialApp(
          home: ProfileScreen(
            customLoader: () async => [],
          ),
        ),
      );

      await tester.pumpAndSettle();

      final notifTile = find.text('Notification Settings');
      expect(notifTile, findsOneWidget);
      await tester.ensureVisible(notifTile);
      await tester.tap(notifTile);
      await tester.pumpAndSettle();

      expect(find.text('Firebase Cloud Messaging (FCM)'), findsOneWidget);
      expect(find.textContaining('Push notifications are active on this device'), findsOneWidget);
      expect(find.text('Granular Preferences (Coming Soon)'), findsOneWidget);
      expect(find.widgetWithText(CivicButton, 'Done'), findsOneWidget);

      // Tap Done
      await tester.tap(find.widgetWithText(CivicButton, 'Done'));
      await tester.pumpAndSettle();
      expect(find.text('Firebase Cloud Messaging (FCM)'), findsNothing);
    });

    testWidgets('Location Settings tile displays real GPS status sheet',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(600, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        MaterialApp(
          home: ProfileScreen(
            customLoader: () async => [],
          ),
        ),
      );

      await tester.pumpAndSettle();

      final locTile = find.text('Location & GPS Settings');
      expect(locTile, findsOneWidget);
      await tester.ensureVisible(locTile);
      await tester.tap(locTile);
      await tester.pumpAndSettle();

      expect(find.text('Location & GPS Settings'), findsWidgets);
      expect(find.text('Hardware GPS & app permissions'), findsOneWidget);
      expect(find.textContaining('GPS is only requested during civic issue reporting'), findsOneWidget);
      expect(find.text('App Settings'), findsOneWidget);
      expect(find.widgetWithText(CivicButton, 'Done'), findsOneWidget);

      await tester.tap(find.widgetWithText(CivicButton, 'Done'));
      await tester.pumpAndSettle();
    });

    testWidgets('About CivicFix AI tile opens app architecture modal with v1.0.0+1',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(600, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        MaterialApp(
          home: ProfileScreen(
            customLoader: () async => [],
          ),
        ),
      );

      await tester.pumpAndSettle();

      final aboutTile = find.text('About CivicFix AI');
      expect(aboutTile, findsOneWidget);
      await tester.ensureVisible(aboutTile);
      await tester.tap(aboutTile);
      await tester.pumpAndSettle();

      expect(find.text('CivicFix AI'), findsWidgets);
      expect(find.text('Version 1.0.0+1'), findsOneWidget);
      expect(find.text('Core AI & Platform Stack'), findsOneWidget);
      expect(find.text('AI-assisted civic issue reporting & urban infrastructure intelligence.'), findsOneWidget);
      expect(find.widgetWithText(CivicButton, 'Close'), findsOneWidget);

      await tester.tap(find.widgetWithText(CivicButton, 'Close'));
      await tester.pumpAndSettle();
    });
  });

  group('Phase 7C: Account & Data Actions Tests', () {
    setUp(() {
      ApiService.currentUser = AppUser(
        id: 'usr-100',
        name: 'Shivansh Jugran',
        email: 'shivansh@example.com',
      );
      ApiService.authToken = 'test-token-777';
      CivicThemeController.setThemeMode(ThemeMode.light);
    });

    tearDown(() {
      ApiService.currentUser = null;
      ApiService.authToken = null;
    });

    testWidgets('Edit Profile tile shows citizen profile information dialog',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(600, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        MaterialApp(
          home: ProfileScreen(
            customLoader: () async => [],
          ),
        ),
      );

      await tester.pumpAndSettle();

      final editTile = find.text('Edit Profile');
      expect(editTile, findsOneWidget);
      await tester.ensureVisible(editTile);
      await tester.tap(editTile);
      await tester.pumpAndSettle();

      expect(find.text('Citizen Profile'), findsOneWidget);
      expect(find.textContaining('Your profile is securely linked to your registered email address'), findsOneWidget);
      expect(find.widgetWithText(CivicButton, 'Got It'), findsOneWidget);

      await tester.tap(find.widgetWithText(CivicButton, 'Got It'));
      await tester.pumpAndSettle();
    });

    testWidgets('Logout opens confirmation dialog and Cancel retains session',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(600, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        MaterialApp(
          home: ProfileScreen(
            customLoader: () async => [],
          ),
        ),
      );

      await tester.pumpAndSettle();

      final logoutTile = find.text('Log Out');
      expect(logoutTile, findsOneWidget);
      await tester.ensureVisible(logoutTile);
      await tester.tap(logoutTile);
      await tester.pumpAndSettle();

      // Dialog is displayed
      expect(find.text('Log Out?'), findsOneWidget);
      expect(find.text('Are you sure you want to log out of your CivicFix account?'), findsOneWidget);
      expect(find.text('Cancel'), findsOneWidget);

      // Tap Cancel
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      // Session is preserved
      expect(ApiService.isLoggedIn, isTrue);
      expect(ApiService.currentUser?.name, 'Shivansh Jugran');
    });

    testWidgets('Logout confirmation execution logs out user and navigates to LoginScreen',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(600, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        MaterialApp(
          home: ProfileScreen(
            customLoader: () async => [],
          ),
        ),
      );

      await tester.pumpAndSettle();

      final logoutTile = find.text('Log Out');
      expect(logoutTile, findsOneWidget);
      await tester.ensureVisible(logoutTile);
      await tester.tap(logoutTile);
      await tester.pumpAndSettle();

      // Tap the confirm 'Log Out' button in the dialog
      final dialogLogoutBtn = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Log Out'),
      );
      expect(dialogLogoutBtn, findsOneWidget);
      await tester.tap(dialogLogoutBtn);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      // Session cleared and LoginScreen displayed
      expect(ApiService.isLoggedIn, isFalse);
      expect(ApiService.currentUser, isNull);
      expect(find.byType(LoginScreen), findsOneWidget);
    });
  });

  group('Phase 7D: Design System & Polish Tests', () {
    setUp(() {
      ApiService.currentUser = AppUser(
        id: 'usr-100',
        name: 'Shivansh Jugran',
        email: 'shivansh@example.com',
      );
      ApiService.authToken = 'test-token-777';
    });

    testWidgets('ProfileScreen renders cleanly in Dark Mode with dark theme styles',
        (WidgetTester tester) async {
      CivicThemeController.setThemeMode(ThemeMode.dark);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: ThemeMode.dark,
          home: ProfileScreen(
            customLoader: () async => [],
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('Welcome back, Shivansh Jugran'), findsOneWidget);
      expect(find.text('Dark (Night City)'), findsOneWidget);
      expect(find.text('Civic Activity'), findsOneWidget);
      expect(find.text('Account Details'), findsOneWidget);
    });

    testWidgets('ProfileScreen respects reduced motion / disableAnimations',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: MaterialApp(
            home: ProfileScreen(
              customLoader: () async => [],
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('Welcome back, Shivansh Jugran'), findsOneWidget);
      expect(find.text('Civic Activity'), findsOneWidget);
    });
  });
}
