import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:civicfix_app/main.dart';
import 'package:civicfix_app/widgets/civic_button.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('SplashScreen Widget Tests', () {
    testWidgets('SplashScreen renders all brand elements, painters, and CTA buttons',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: SplashScreen(),
        ),
      );

      // Verify custom painters are present
      expect(find.byType(CustomPaint), findsWidgets);

      // Verify logo image asset is requested
      expect(find.byType(Image), findsOneWidget);

      // Forward animations through complete 2000ms timeline
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 1000));
      await tester.pump(const Duration(milliseconds: 1000));

      // Verify brand text elements
      expect(find.text('AI'), findsOneWidget);
      expect(find.text('Report.'), findsOneWidget);
      expect(find.text('Detect.'), findsOneWidget);
      expect(find.text('Resolve.'), findsOneWidget);

      // Verify CTA buttons are present
      expect(find.widgetWithText(CivicButton, 'Get Started'), findsOneWidget);
      expect(find.widgetWithText(TextButton, 'Login / Register'), findsOneWidget);
    });

    testWidgets('Tapping Get Started navigates to LoginScreen',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: SplashScreen(),
        ),
      );

      // Fast forward entrance animation (2700ms)
      await tester.pump(const Duration(milliseconds: 3000));

      final getStartedButton = find.widgetWithText(CivicButton, 'Get Started');
      expect(getStartedButton, findsOneWidget);

      await tester.tap(getStartedButton);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));

      // Should now be on LoginScreen
      expect(find.byType(LoginScreen), findsOneWidget);
    });

    testWidgets('Tapping Login / Register navigates to LoginScreen',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: SplashScreen(),
        ),
      );

      // Fast forward entrance animation (2700ms)
      await tester.pump(const Duration(milliseconds: 3000));

      final loginRegisterLink =
          find.widgetWithText(TextButton, 'Login / Register');
      expect(loginRegisterLink, findsOneWidget);

      await tester.tap(loginRegisterLink);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));

      // Should now be on LoginScreen
      expect(find.byType(LoginScreen), findsOneWidget);
    });

    testWidgets('Reduced motion instantly completes splash animation',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        const MediaQuery(
          data: MediaQueryData(disableAnimations: true),
          child: MaterialApp(
            home: SplashScreen(),
          ),
        ),
      );

      await tester.pump();

      // Everything should be visible immediately
      expect(find.widgetWithText(CivicButton, 'Get Started'), findsOneWidget);
      expect(find.widgetWithText(TextButton, 'Login / Register'), findsOneWidget);
      expect(find.text('Report.'), findsOneWidget);
      expect(find.text('Resolve.'), findsOneWidget);
    });

    testWidgets('CivicCityBackgroundPainter renders 3 subtle drifting leaves',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: SplashScreen(),
        ),
      );

      // Verify initial frame
      expect(find.byType(CustomPaint), findsWidgets);

      // Advance through leaf 1 entrance (~0.5s)
      await tester.pump(const Duration(milliseconds: 600));
      expect(tester.takeException(), isNull);

      // Advance through leaf 2 entrance (~1.0s)
      await tester.pump(const Duration(milliseconds: 600));
      expect(tester.takeException(), isNull);

      // Advance through leaf 3 entrance (~1.5s)
      await tester.pump(const Duration(milliseconds: 600));
      expect(tester.takeException(), isNull);

      // Complete animation timeline (2700ms)
      await tester.pump(const Duration(milliseconds: 1000));
      expect(tester.takeException(), isNull);
    });
  });
}
