import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:civicfix_app/officer_portal_screens.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('OfficerLoginScreen Reference Fidelity & Responsiveness', () {
    testWidgets('Renders all approved reference branding and login components without overflow on Motorola Edge 50 Fusion portrait viewport', (tester) async {
      // Motorola Edge 50 Fusion dimensions: 1080x2400 physical, 412x915 logical at 2.625 dpr
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.625;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        const MaterialApp(
          home: OfficerLoginScreen(),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Verify no rendering overflow exceptions occurred
      expect(tester.takeException(), isNull);

      // 2. Verify Official Circular Emblem Image
      final logoFinder = find.byWidgetPredicate(
        (w) => w is Image && w.image is AssetImage && (w.image as AssetImage).assetName == 'assets/images/operational_portal_logo.png',
      );
      expect(logoFinder, findsOneWidget);

      // 3. Verify Background Asset
      final bgFinder = find.byWidgetPredicate(
        (w) => w is Image && w.image is AssetImage && (w.image as AssetImage).assetName == 'assets/images/operational_portal_bg.png',
      );
      expect(bgFinder, findsOneWidget);

      // 4. Verify Wordmark and Subtitle hierarchy
      expect(find.text('CivicFix AI'), findsOneWidget);
      expect(find.text('OPERATIONAL PORTAL'), findsOneWidget);
      expect(find.text('Report • Track • Build Cleaner Communities'), findsOneWidget);

      // 5. Verify Municipal / Reviewer Login Card
      expect(find.text('Municipal / Reviewer Login'), findsOneWidget);
      expect(find.text('Sign in with your registered municipal credentials.'), findsOneWidget);

      // 6. Verify Email & Password input fields
      expect(find.widgetWithText(TextField, 'Official Email'), findsOneWidget);
      expect(find.widgetWithText(TextField, 'Password'), findsOneWidget);
      expect(find.byIcon(Icons.mail_outline_rounded), findsOneWidget);
      expect(find.byIcon(Icons.lock_outline_rounded), findsOneWidget);
      expect(find.byIcon(Icons.visibility_outlined), findsOneWidget);

      // 7. Verify Primary Button
      expect(find.text('Sign In as Officer'), findsOneWidget);
      expect(find.byIcon(Icons.arrow_forward_rounded), findsOneWidget);

      // 8. Verify Bottom Navigation
      expect(find.text('Back to Citizen Login'), findsOneWidget);
      expect(find.byIcon(Icons.arrow_back_rounded), findsOneWidget);
    });

    testWidgets('Password toggle switches visibility icon and obscureText state', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.625;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        const MaterialApp(
          home: OfficerLoginScreen(),
        ),
      );
      await tester.pumpAndSettle();

      final passwordFieldFinder = find.widgetWithText(TextField, 'Password');
      expect(passwordFieldFinder, findsOneWidget);
      TextField pwField = tester.widget<TextField>(passwordFieldFinder);
      expect(pwField.obscureText, isTrue);

      // Tap toggle
      await tester.tap(find.byIcon(Icons.visibility_outlined));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.visibility_off_outlined), findsOneWidget);
      pwField = tester.widget<TextField>(passwordFieldFinder);
      expect(pwField.obscureText, isFalse);
    });

    testWidgets('Animated tricolour waves and flying birds render in IgnorePointer layers without blocking controls', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.625;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        const MaterialApp(
          home: OfficerLoginScreen(),
        ),
      );
      await tester.pumpAndSettle();

      // Verify custom painters are in the widget tree
      final wavesFinder = find.byWidgetPredicate(
        (w) => w is CustomPaint && w.painter is OfficerTricolourWavesPainter,
      );
      expect(wavesFinder, findsOneWidget);

      final birdsFinder = find.byWidgetPredicate(
        (w) => w is CustomPaint && w.painter is OfficerFlyingBirdsPainter,
      );
      expect(birdsFinder, findsOneWidget);

      // Verify input and button interactions are completely unblocked
      await tester.enterText(
        find.widgetWithText(TextField, 'Official Email'),
        'officer@civicfix.test',
      );
      await tester.pumpAndSettle();
      expect(find.text('officer@civicfix.test'), findsOneWidget);

      // Tap Sign In button (validation error should show, confirming button tap was received)
      await tester.tap(find.text('Sign In as Officer'));
      await tester.pumpAndSettle();
      expect(find.text('Please enter your officer email and password.'), findsOneWidget);
    });
  });
}
