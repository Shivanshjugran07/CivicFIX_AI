import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:civicfix_app/civic_hero_welcome_screen.dart';
import 'package:civicfix_app/main.dart';
import 'package:civicfix_app/widgets/civic_button.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('SplashScreen Widget Tests', () {
    testWidgets(
      'SplashScreen renders all brand elements, painters, and only Get Started CTA',
      (WidgetTester tester) async {
        await tester.pumpWidget(const MaterialApp(home: SplashScreen()));

        // Verify custom painters are present
        expect(find.byType(CustomPaint), findsWidgets);

        // Verify logo image asset is requested
        expect(find.byType(Image), findsOneWidget);

        // Forward animations through complete entrance timeline
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump(const Duration(milliseconds: 1000));
        await tester.pump(const Duration(milliseconds: 1500));

        // Verify brand text elements
        expect(find.textContaining('CIVIC'), findsOneWidget);
        expect(find.textContaining('FIX'), findsOneWidget);
        expect(find.text('AI'), findsOneWidget);
        expect(find.text('Report.'), findsOneWidget);
        expect(find.text('Detect.'), findsOneWidget);
        expect(find.text('Resolve.'), findsOneWidget);

        // Verify ONLY Get Started button is present (no Login / Register button)
        expect(find.widgetWithText(CivicButton, 'Get Started'), findsOneWidget);
        expect(find.text('Login / Register'), findsNothing);
      },
    );

    testWidgets('Tapping Get Started navigates to CivicHeroWelcomeScreen', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(const MaterialApp(home: SplashScreen()));

      // Fast forward entrance animation (2700ms)
      await tester.pump(const Duration(milliseconds: 3000));

      final getStartedButton = find.widgetWithText(CivicButton, 'Get Started');
      expect(getStartedButton, findsOneWidget);

      await tester.tap(getStartedButton);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));

      // Should now be on CivicHeroWelcomeScreen
      expect(find.byType(CivicHeroWelcomeScreen), findsOneWidget);
    });

    testWidgets('Reduced motion instantly completes splash animation', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        const MediaQuery(
          data: MediaQueryData(disableAnimations: true),
          child: MaterialApp(home: SplashScreen()),
        ),
      );

      await tester.pump();

      // Everything should be visible immediately
      expect(find.widgetWithText(CivicButton, 'Get Started'), findsOneWidget);
      expect(find.text('Login / Register'), findsNothing);
      expect(find.text('Report.'), findsOneWidget);
      expect(find.text('Detect.'), findsOneWidget);
      expect(find.text('Resolve.'), findsOneWidget);
    });

    testWidgets(
      'Renders without overflow on Motorola Edge 50 Fusion portrait viewport',
      (WidgetTester tester) async {
        // Motorola Edge 50 Fusion dimensions: 1080x2400 physical, 412x915 logical at 2.625 dpr
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 2.625;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(const MaterialApp(home: SplashScreen()));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.byType(SplashScreen), findsOneWidget);

        final btnFinder = find.byKey(const ValueKey('splash_get_started_btn'));
        expect(btnFinder, findsOneWidget);

        // Verify button position is comfortably elevated above bottom edge
        final btnBox = tester.getRect(btnFinder);
        // Logical height is ~914.3 dp. Button bottom should be comfortably above bottom edge.
        expect(btnBox.bottom, lessThan(914.3 - 20.0));
      },
    );

    testWidgets(
      'Renders without overflow on compact Android viewport (360x640)',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(360, 640);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(const MaterialApp(home: SplashScreen()));
        await tester.pumpAndSettle();

        final exception = tester.takeException();
        expect(exception, isNull);
        expect(find.byType(SplashScreen), findsOneWidget);
        expect(
          find.byKey(const ValueKey('splash_get_started_btn')),
          findsOneWidget,
        );
      },
    );

    testWidgets('Renders without overflow on landscape viewport (800x480)', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(800, 480);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(const MaterialApp(home: SplashScreen()));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byType(SplashScreen), findsOneWidget);
      expect(
        find.byKey(const ValueKey('splash_get_started_btn')),
        findsOneWidget,
      );
    });

    testWidgets(
      'CivicCityBackgroundPainter renders background and drifting leaves without errors',
      (WidgetTester tester) async {
        await tester.pumpWidget(const MaterialApp(home: SplashScreen()));

        // Verify initial frame
        expect(find.byType(CustomPaint), findsWidgets);

        // Advance through entrance phases
        await tester.pump(const Duration(milliseconds: 600));
        expect(tester.takeException(), isNull);

        await tester.pump(const Duration(milliseconds: 600));
        expect(tester.takeException(), isNull);

        await tester.pump(const Duration(milliseconds: 600));
        expect(tester.takeException(), isNull);

        await tester.pump(const Duration(milliseconds: 1000));
        expect(tester.takeException(), isNull);
      },
    );
  });
}
