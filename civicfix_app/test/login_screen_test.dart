import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:civicfix_app/main.dart';
import 'package:civicfix_app/widgets/civic_button.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('LoginScreen Widget Tests', () {
    testWidgets('LoginScreen renders realistic background, branding, vision, and login form',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: LoginScreen(),
        ),
      );

      // Verify background image and logo image assets are present
      expect(find.byType(Image), findsNWidgets(2));

      // Verify subtle ambient painter is present
      expect(find.byType(CustomPaint), findsWidgets);

      // Verify brand text & AI badge
      expect(find.textContaining('CIVIC'), findsOneWidget);
      expect(find.textContaining('FIX'), findsOneWidget);
      expect(find.text('AI'), findsOneWidget);

      // Verify CivicFix AI Vision concept (Report -> Detect -> Resolve)
      expect(find.text('Report'), findsOneWidget);
      expect(find.text('Detect'), findsOneWidget);
      expect(find.text('Resolve'), findsOneWidget);
      expect(find.text('Report. Detect. Resolve.'), findsOneWidget);
      expect(find.text('Building cleaner, safer and smarter cities.'), findsOneWidget);

      // Verify form titles
      expect(find.text('Welcome Back!'), findsOneWidget);
      expect(find.text('Login to continue'), findsOneWidget);

      // Verify input fields
      expect(find.widgetWithText(TextField, 'Email'), findsOneWidget);
      expect(find.widgetWithText(TextField, 'Password'), findsOneWidget);

      // Verify action buttons
      expect(find.text('Forgot Password?'), findsOneWidget);
      expect(find.widgetWithText(CivicButton, 'Login'), findsOneWidget);
      expect(find.widgetWithText(TextButton, "Don't have an account? Register"), findsOneWidget);
      expect(find.widgetWithText(TextButton, 'Continue as Guest'), findsOneWidget);
    });

    testWidgets('Toggling register mode reveals Full Name field and changes CTA to Register',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: LoginScreen(),
        ),
      );

      // Initially no Full Name field
      expect(find.widgetWithText(TextField, 'Full Name'), findsNothing);

      // Tap Register mode toggle
      final registerToggle = find.widgetWithText(TextButton, "Don't have an account? Register");
      await tester.tap(registerToggle);
      await tester.pump();

      // Should now show Create Account and Full Name field
      expect(find.text('Create Account'), findsOneWidget);
      expect(find.text('Sign up to start reporting issues'), findsOneWidget);
      expect(find.widgetWithText(TextField, 'Full Name'), findsOneWidget);
      expect(find.widgetWithText(CivicButton, 'Register'), findsOneWidget);
      expect(find.widgetWithText(TextButton, 'Already have an account? Login'), findsOneWidget);

      // Toggle back to login
      final loginToggle = find.widgetWithText(TextButton, 'Already have an account? Login');
      await tester.tap(loginToggle);
      await tester.pump();

      expect(find.text('Welcome Back!'), findsOneWidget);
      expect(find.widgetWithText(TextField, 'Full Name'), findsNothing);
      expect(find.widgetWithText(CivicButton, 'Login'), findsOneWidget);
    });

    testWidgets('Password visibility toggle changes obscureText state',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: LoginScreen(),
        ),
      );

      // Find password field
      final passwordFieldFinder = find.widgetWithText(TextField, 'Password');
      expect(passwordFieldFinder, findsOneWidget);

      TextField passwordField = tester.widget(passwordFieldFinder);
      expect(passwordField.obscureText, isTrue);

      // Tap visibility toggle icon
      final visibilityIcon = find.byIcon(Icons.visibility_outlined);
      expect(visibilityIcon, findsOneWidget);
      await tester.tap(visibilityIcon);
      await tester.pump();

      passwordField = tester.widget(passwordFieldFinder);
      expect(passwordField.obscureText, isFalse);
      expect(find.byIcon(Icons.visibility_off_outlined), findsOneWidget);
    });

    testWidgets('Ambient animations loop continuously beyond 20 seconds without errors',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: LoginScreen(),
        ),
      );

      // Test at 5s
      await tester.pump(const Duration(seconds: 5));
      expect(tester.takeException(), isNull);

      // Test at 10s
      await tester.pump(const Duration(seconds: 5));
      expect(tester.takeException(), isNull);

      // Test at 15s
      await tester.pump(const Duration(seconds: 5));
      expect(tester.takeException(), isNull);

      // Test at 20s
      await tester.pump(const Duration(seconds: 5));
      expect(tester.takeException(), isNull);

      // Test at 30s
      await tester.pump(const Duration(seconds: 10));
      expect(tester.takeException(), isNull);

      // Test at 60s full cycle wrap
      await tester.pump(const Duration(seconds: 30));
      expect(tester.takeException(), isNull);
    });

    testWidgets('Reduced motion disables ambient looping animation cleanly',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        const MediaQuery(
          data: MediaQueryData(disableAnimations: true),
          child: MaterialApp(
            home: LoginScreen(),
          ),
        ),
      );

      await tester.pump();

      // UI should be immediately fully visible and functional
      expect(find.text('Welcome Back!'), findsOneWidget);
      expect(find.widgetWithText(CivicButton, 'Login'), findsOneWidget);
    });

    testWidgets('CivicSubtleLeavesPainter paints subtle leaves and updates correctly',
        (WidgetTester tester) async {
      final painter1 = CivicSubtleLeavesPainter(
        progress: 0.25,
      );
      final painter2 = CivicSubtleLeavesPainter(
        progress: 0.50,
      );

      // Verify shouldRepaint logic
      expect(painter1.shouldRepaint(painter1), isFalse);
      expect(painter1.shouldRepaint(painter2), isTrue);

      // Verify direct canvas painting without exception
      final recorder = PictureRecorder();
      final canvas = Canvas(recorder);
      expect(() => painter1.paint(canvas, const Size(400, 800)), returnsNormally);
      final picture = recorder.endRecording();
      picture.dispose();
    });
  });
}

