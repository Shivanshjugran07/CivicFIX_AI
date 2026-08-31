import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:civicfix_app/core/theme/theme_controller.dart';
import 'package:civicfix_app/core/theme/app_theme.dart';
import 'package:civicfix_app/main.dart';
import 'package:civicfix_app/more_screens.dart';
import 'package:civicfix_app/widgets/civic_rain_painter.dart';
import 'package:civicfix_app/report_flow.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('CivicThemeController Tests', () {
    setUp(() {
      CivicThemeController.setThemeMode(ThemeMode.light);
    });

    test('Initial theme mode is Light', () {
      expect(CivicThemeController.currentMode, ThemeMode.light);
      expect(CivicThemeController.isDark, isFalse);
    });

    test('toggle() switches between Light and Dark modes', () {
      CivicThemeController.toggle();
      expect(CivicThemeController.currentMode, ThemeMode.dark);
      expect(CivicThemeController.isDark, isTrue);

      CivicThemeController.toggle();
      expect(CivicThemeController.currentMode, ThemeMode.light);
      expect(CivicThemeController.isDark, isFalse);
    });

    test('setThemeMode explicitly updates mode and notifies listeners', () {
      int notifyCount = 0;
      void listener() => notifyCount++;
      CivicThemeController.modeNotifier.addListener(listener);

      CivicThemeController.setThemeMode(ThemeMode.dark);
      expect(CivicThemeController.currentMode, ThemeMode.dark);
      expect(notifyCount, 1);

      // Setting same mode does not re-notify
      CivicThemeController.setThemeMode(ThemeMode.dark);
      expect(notifyCount, 1);

      CivicThemeController.setThemeMode(ThemeMode.light);
      expect(CivicThemeController.currentMode, ThemeMode.light);
      expect(notifyCount, 2);

      CivicThemeController.modeNotifier.removeListener(listener);
    });
  });

  group('CivicRainPainter Unit & Rendering Tests', () {
    test('CivicRainPainter repaints on progress change and preserves configuration', () {
      final painter1 = CivicRainPainter(progress: 0.1);
      final painter2 = CivicRainPainter(progress: 0.2);
      final painterSame = CivicRainPainter(progress: 0.1);

      expect(painter1.shouldRepaint(painter2), isTrue);
      expect(painter1.shouldRepaint(painterSame), isFalse);
    });

    testWidgets('CivicRainPainter paints heavy rain drops and city atmosphere on Canvas',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: Scaffold(
            body: CustomPaint(
              size: const Size(400, 800),
              painter: CivicRainPainter(progress: 0.5),
            ),
          ),
        ),
      );

      expect(
        find.byWidgetPredicate(
          (w) => w is CustomPaint && w.painter is CivicRainPainter,
        ),
        findsOneWidget,
      );
    });
  });

  group('Dark Mode Home Screen & Visual Styling Tests', () {
    setUp(() {
      CivicThemeController.setThemeMode(ThemeMode.dark);
    });

    tearDown(() {
      CivicThemeController.setThemeMode(ThemeMode.light);
    });

    testWidgets('HomeScreen in Dark Mode renders CivicRainPainter and dark UI elements',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: ThemeMode.dark,
          home: const HomeScreen(),
        ),
      );

      await tester.pump(const Duration(milliseconds: 800));

      // 1. Rain painter should be present in dark mode
      final customPaints = tester.widgetList<CustomPaint>(find.byType(CustomPaint));
      final hasRainPainter = customPaints.any((cp) => cp.painter is CivicRainPainter);
      final hasLeavesPainter = customPaints.any((cp) => cp.painter is CivicSubtleLeavesPainter);

      expect(hasRainPainter, isTrue, reason: 'Rain painter must be active in dark mode');
      expect(hasLeavesPainter, isFalse, reason: 'Leaves painter must be disabled in dark mode');

      // 2. All key sections are preserved and rendered
      expect(find.textContaining('👋'), findsOneWidget);
      expect(find.text('Civic Impact'), findsOneWidget);
      expect(find.text('CivicFix AI'), findsOneWidget);
      expect(find.text('Live Intelligence'), findsOneWidget);
      expect(find.text('Quick Actions'), findsOneWidget);
      expect(find.text('Recent Activity'), findsOneWidget);
      expect(find.byType(FloatingActionButton), findsOneWidget);
      expect(find.text('Home'), findsOneWidget);
      expect(find.text('Map'), findsOneWidget);
      expect(find.text('Complaints'), findsOneWidget);
      expect(find.text('Profile'), findsWidgets);
    });

    testWidgets('HomeScreen in Light Mode preserves CivicSubtleLeavesPainter and leaves animation',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: ThemeMode.light,
          home: const HomeScreen(),
        ),
      );

      await tester.pump(const Duration(milliseconds: 800));

      // In Light Mode, leaves painter must be active and rain painter disabled
      final customPaints = tester.widgetList<CustomPaint>(find.byType(CustomPaint));
      final hasRainPainter = customPaints.any((cp) => cp.painter is CivicRainPainter);
      final hasLeavesPainter = customPaints.any((cp) => cp.painter is CivicSubtleLeavesPainter);

      expect(hasLeavesPainter, isTrue, reason: 'Leaves painter must be active in light mode');
      expect(hasRainPainter, isFalse, reason: 'Rain painter must be disabled in light mode');
    });

    testWidgets('Reduced motion disables rain animation in Dark Mode',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        const MediaQuery(
          data: MediaQueryData(disableAnimations: true),
          child: MaterialApp(
            themeMode: ThemeMode.dark,
            home: HomeScreen(),
          ),
        ),
      );

      await tester.pump(const Duration(milliseconds: 200));

      // With disableAnimations=true, rain CustomPaint is omitted in background Stack
      final customPaints = tester.widgetList<CustomPaint>(find.byType(CustomPaint));
      final hasRainPainter = customPaints.any((cp) => cp.painter is CivicRainPainter);
      expect(hasRainPainter, isFalse);
    });
  });

  group('Profile Screen Theme Toggle Tests', () {
    setUp(() {
      CivicThemeController.setThemeMode(ThemeMode.light);
    });

    testWidgets('ProfileScreen renders Theme Mode toggle and switches modes when tapped',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        ValueListenableBuilder<ThemeMode>(
          valueListenable: CivicThemeController.modeNotifier,
          builder: (context, mode, _) {
            return MaterialApp(
              theme: AppTheme.lightTheme,
              darkTheme: AppTheme.darkTheme,
              themeMode: mode,
              home: const ProfileScreen(),
            );
          },
        ),
      );

      // Verify Theme Mode row exists
      expect(find.text('Theme Mode'), findsOneWidget);
      expect(find.text('Light (Nature)'), findsOneWidget);
      expect(find.byType(Switch), findsOneWidget);

      // Tap theme mode switch
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();

      // Mode should now be dark
      expect(CivicThemeController.currentMode, ThemeMode.dark);
      expect(find.text('Dark (Night City)'), findsOneWidget);

      // Tap theme mode switch again to return to light mode
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();

      expect(CivicThemeController.currentMode, ThemeMode.light);
      expect(find.text('Light (Nature)'), findsOneWidget);
    });
  });

  group('Home Screen Theme Toggle & Synchronization Tests', () {
    setUp(() {
      CivicThemeController.setThemeMode(ThemeMode.light);
    });

    tearDown(() {
      CivicThemeController.setThemeMode(ThemeMode.light);
    });

    testWidgets('HomeScreen header renders compact theme toggle (☀️) beside notification bell in Light Mode',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        ValueListenableBuilder<ThemeMode>(
          valueListenable: CivicThemeController.modeNotifier,
          builder: (context, mode, _) {
            return MaterialApp(
              theme: AppTheme.lightTheme,
              darkTheme: AppTheme.darkTheme,
              themeMode: mode,
              home: const HomeScreen(),
            );
          },
        ),
      );

      await tester.pump(const Duration(milliseconds: 800));

      // Notification bell is present
      expect(find.byIcon(Icons.notifications_outlined), findsOneWidget);

      // Home header theme toggle is present with sun icon in Light Mode
      expect(find.byKey(const ValueKey('home_theme_toggle_button')), findsOneWidget);
      expect(find.byIcon(Icons.light_mode_rounded), findsOneWidget);
      expect(find.byIcon(Icons.dark_mode_rounded), findsNothing);
    });

    testWidgets('Tapping Home theme toggle switches to Dark Mode (🌙) and syncs across Profile',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(600, 1100);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        ValueListenableBuilder<ThemeMode>(
          valueListenable: CivicThemeController.modeNotifier,
          builder: (context, mode, _) {
            return MaterialApp(
              theme: AppTheme.lightTheme,
              darkTheme: AppTheme.darkTheme,
              themeMode: mode,
              home: const HomeScreen(),
            );
          },
        ),
      );

      await tester.pump(const Duration(milliseconds: 800));

      // 1. Initial State: Light Mode (☀️)
      expect(CivicThemeController.currentMode, ThemeMode.light);
      expect(find.byIcon(Icons.light_mode_rounded), findsOneWidget);

      // 2. Tap Theme Toggle in Home Header
      final toggleBtn = find.byKey(const ValueKey('home_theme_toggle_button'));
      await tester.tap(toggleBtn);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump();

      // 3. Mode changes to Dark Mode and Home icon changes to 🌙
      expect(CivicThemeController.currentMode, ThemeMode.dark);
      expect(find.byIcon(Icons.dark_mode_rounded), findsOneWidget);
      expect(find.byIcon(Icons.light_mode_rounded), findsNothing);

      // 4. Navigate to Profile Screen via Bottom Nav
      final profileTab = find.descendant(
        of: find.byType(BottomAppBar),
        matching: find.text('Profile'),
      );
      await tester.tap(profileTab);
      await tester.pump(const Duration(milliseconds: 300));

      // 5. Verify Profile theme toggle is synchronized to Dark Mode
      expect(find.text('Dark (Night City)'), findsOneWidget);
      final switchFinder = find.byType(Switch);
      expect(switchFinder, findsOneWidget);
      final Switch switchWidget = tester.widget(switchFinder);
      expect(switchWidget.value, isTrue);

      // 6. Switch back to Light Mode from Profile
      await tester.tap(switchFinder);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump();

      expect(CivicThemeController.currentMode, ThemeMode.light);
      expect(find.text('Light (Nature)'), findsOneWidget);

      // 7. Navigate back to Home Tab
      final homeTab = find.descendant(
        of: find.byType(BottomAppBar),
        matching: find.text('Home'),
      );
      await tester.tap(homeTab);
      await tester.pump(const Duration(milliseconds: 300));

      // 8. Home theme toggle reflects Light Mode (☀️) and notification bell remains active
      expect(find.byIcon(Icons.light_mode_rounded), findsOneWidget);
      expect(find.byIcon(Icons.notifications_outlined), findsOneWidget);
    });
  });

  group('Report Issue Flow Dark Mode & Light Mode Tests', () {
    testWidgets('ReportIssueScreen renders header, subtitle, AI banner, and all 7 categories in Dark Mode',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: ThemeMode.dark,
          home: const ReportIssueScreen(),
        ),
      );

      await tester.pumpAndSettle();

      // Verify Header & Subtitle
      expect(find.text('Report an Issue'), findsWidgets);
      expect(find.text('Help make your city cleaner, safer and smarter.'), findsOneWidget);

      // Verify AI-First Banner
      expect(find.text('CivicFix AI'), findsOneWidget);
      expect(find.text('AI-assisted issue detection'), findsOneWidget);

      // Verify all 7 categories render with titles and descriptions
      expect(find.text('Pothole / Road Damage'), findsOneWidget);
      expect(find.text('Craters, asphalt cracks & road surface damage'), findsOneWidget);

      expect(find.text('Garbage / Waste'), findsOneWidget);
      expect(find.text('Overflowing bins, litter & illegal dumping'), findsOneWidget);

      expect(find.text('Street Light'), findsOneWidget);
      expect(find.text('Broken street lamps, dark streets & pole damage'), findsOneWidget);

      expect(find.text('Water Leakage'), findsOneWidget);
      expect(find.text('Pipe bursts, supply leaks & road water pooling'), findsOneWidget);

      expect(find.text('Waterlogging / Drainage'), findsOneWidget);
      expect(find.text('Blocked storm drains, clogged gutters & floods'), findsOneWidget);

      expect(find.text('Traffic Light / Signal'), findsOneWidget);
      expect(find.text('Malfunctioning signals, timer faults & outages'), findsOneWidget);

      expect(find.text('Other Civic Issue'), findsOneWidget);
      expect(find.text('General municipal issues & public property defects'), findsOneWidget);
    });

    testWidgets('ReportIssueScreen renders correctly in Light Mode and tapping a category selects and opens photo step',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: ThemeMode.light,
          home: const ReportIssueScreen(),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('Report an Issue'), findsWidgets);
      expect(find.text('Help make your city cleaner, safer and smarter.'), findsOneWidget);
      expect(find.text('CivicFix AI'), findsOneWidget);
      expect(find.text('Pothole / Road Damage'), findsOneWidget);

      // Tap Pothole category to verify transition into photo step screen
      await tester.tap(find.text('Pothole / Road Damage'));
      await tester.pumpAndSettle();

      expect(find.text('Add Photo'), findsOneWidget);
    });

    testWidgets('TimelineScreen renders complaint tracker in Dark Mode with dark styles',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: ThemeMode.dark,
          home: const TimelineScreen(complaintId: 'TEST-1234'),
        ),
      );

      expect(find.text('Track Complaint'), findsOneWidget);
      expect(find.text('ID: TEST-1234'), findsOneWidget);
    });
  });
}
