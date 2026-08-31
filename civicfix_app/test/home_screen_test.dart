import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:civicfix_app/main.dart';
import 'package:civicfix_app/more_screens.dart';
import 'package:civicfix_app/report_flow.dart';
import 'package:civicfix_app/widgets/civic_entry_transition.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('HomeScreen & HomeDashboardTab Widget Tests', () {
    testWidgets('HomeScreen renders all modern sections, bottom nav, and FAB',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: HomeScreen(),
        ),
      );

      // Fast forward entrance controller (700ms)
      await tester.pump(const Duration(milliseconds: 700));

      // 1. Header / Greeting
      expect(find.textContaining('👋'), findsOneWidget);
      expect(find.text("Let's make our city better together."), findsOneWidget);
      expect(find.byIcon(Icons.light_mode_rounded), findsOneWidget);
      expect(find.byIcon(Icons.notifications_outlined), findsOneWidget);

      // 2. Civic Impact Card
      expect(find.text('Civic Impact'), findsOneWidget);
      expect(find.text('Active'), findsOneWidget);
      expect(find.text('In Progress'), findsOneWidget);
      expect(find.text('Resolved'), findsOneWidget);

      // 3. CivicFix AI Insight Card
      expect(find.text('CivicFix AI'), findsOneWidget);
      expect(find.text('Live Intelligence'), findsOneWidget);

      // 4. Quick Actions Grid
      expect(find.text('Quick Actions'), findsOneWidget);
      expect(find.text('Report Issue'), findsOneWidget);
      expect(find.text('Nearby Issues'), findsOneWidget);
      expect(find.text('My Complaints'), findsOneWidget);
      expect(find.text('Smart Route'), findsOneWidget);
      expect(find.text('Soon'), findsOneWidget);
      expect(find.text('Rewards'), findsOneWidget);
      expect(find.text('Profile'), findsWidgets); // Quick action + Bottom Nav

      // 5. Recent Activity
      expect(find.text('Recent Activity'), findsOneWidget);

      // 6. Bottom Navigation Bar & Center FAB
      expect(find.text('Home'), findsOneWidget);
      expect(find.text('Map'), findsOneWidget);
      expect(find.text('Complaints'), findsOneWidget);
      expect(find.byType(FloatingActionButton), findsOneWidget);
      expect(find.byIcon(Icons.add_rounded), findsOneWidget);
    });

    testWidgets('Bottom navigation tabs and FAB switch pages smoothly',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(600, 1100);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        const MaterialApp(
          home: HomeScreen(),
        ),
      );
      await tester.pump(const Duration(milliseconds: 800));

      // Tap Map Tab (index 1) in BottomAppBar
      final mapTab = find.descendant(
        of: find.byType(BottomAppBar),
        matching: find.text('Map'),
      );
      await tester.tap(mapTab);
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(MapScreen), findsOneWidget);

      // Tap Complaints Tab (index 3) in BottomAppBar
      final complaintsTab = find.descendant(
        of: find.byType(BottomAppBar),
        matching: find.text('Complaints'),
      );
      await tester.tap(complaintsTab);
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(MyComplaintsScreen), findsOneWidget);

      // Tap Profile Tab (index 4) in BottomAppBar
      final profileTab = find.descendant(
        of: find.byType(BottomAppBar),
        matching: find.text('Profile'),
      );
      await tester.tap(profileTab);
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(ProfileScreen), findsOneWidget);

      // Tap Center FAB -> Report Issue (index 2)
      final fab = find.byType(FloatingActionButton);
      await tester.tap(fab);
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(ReportIssueScreen), findsOneWidget);

      // Tap Home Tab (index 0) in BottomAppBar
      final homeTab = find.descendant(
        of: find.byType(BottomAppBar),
        matching: find.text('Home'),
      );
      await tester.tap(homeTab);
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(HomeDashboardTab), findsOneWidget);
    });
  });

  group('CivicFixEntryTransition Widget Tests', () {
    testWidgets('CivicFixEntryTransition plays sequential letters, AI badge, and logo reveal',
        (WidgetTester tester) async {
      bool completed = false;

      await tester.pumpWidget(
        MaterialApp(
          home: CivicFixEntryTransition(
            onCompleted: () => completed = true,
            duration: const Duration(milliseconds: 2800),
            child: const Scaffold(
              body: Center(child: Text('Home Loaded')),
            ),
          ),
        ),
      );

      // Initial frame: Letter sequence starts
      expect(find.byType(CustomPaint), findsWidgets); // Drifting leaves
      expect(find.text('C'), findsWidgets);

      // Advance through letter stagger (1000ms)
      await tester.pump(const Duration(milliseconds: 1000));
      expect(tester.takeException(), isNull);

      // Advance through AI badge reveal (1500ms)
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('CIVIC INTELLIGENCE'), findsOneWidget);

      // Advance to final logo reveal (2200ms)
      await tester.pump(const Duration(milliseconds: 700));
      expect(find.byType(Image), findsOneWidget);
      expect(find.text('Report • Detect • Resolve'), findsOneWidget);

      // Advance to completion (2800ms)
      await tester.pump(const Duration(milliseconds: 800));
      expect(completed, isTrue);
      expect(find.text('Home Loaded'), findsOneWidget);
    });

    testWidgets('Reduced motion instantly resolves CivicFixEntryTransition',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        const MediaQuery(
          data: MediaQueryData(disableAnimations: true),
          child: MaterialApp(
            home: CivicFixEntryTransition(
              child: Scaffold(
                body: Center(child: Text('Home Instant')),
              ),
            ),
          ),
        ),
      );

      await tester.pump();

      // Should immediately show the child content
      expect(find.text('Home Instant'), findsOneWidget);
    });

    testWidgets('Tapping transition triggers skip to child content',
        (WidgetTester tester) async {
      bool completed = false;

      await tester.pumpWidget(
        MaterialApp(
          home: CivicFixEntryTransition(
            onCompleted: () => completed = true,
            duration: const Duration(milliseconds: 2800),
            child: const Scaffold(
              body: Center(child: Text('Home After Skip')),
            ),
          ),
        ),
      );

      await tester.pump(const Duration(milliseconds: 200));

      // Tap to skip
      final transitionArea = find.byType(GestureDetector).first;
      await tester.tap(transitionArea);
      await tester.pump();

      expect(completed, isTrue);
      expect(find.text('Home After Skip'), findsOneWidget);
    });
  });
}
