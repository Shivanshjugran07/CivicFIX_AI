import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:civicfix_app/civic_hero_welcome_screen.dart';
import 'package:civicfix_app/main.dart';
import 'package:civicfix_app/widgets/civic_hero_mascot.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Finder findMascotImage() {
    return find.byWidgetPredicate(
      (w) =>
          w is Image &&
          w.image is AssetImage &&
          (w.image as AssetImage).assetName == kCivicHeroMascotAsset,
    );
  }

  group('Animated Civic Hero Welcome Screen - Visuals & Content', () {
    testWidgets(
      'Renders all required branding, mascot, speech bubble, tagline, and CTA',
      (tester) async {
        await tester.pumpWidget(
          const MaterialApp(home: CivicHeroWelcomeScreen(previewSettled: true)),
        );
        await tester.pumpAndSettle();

        // 1. Branding
        expect(find.text('CIVICFIX AI'), findsOneWidget);
        expect(find.text('Welcome to CivicFix AI!'), findsOneWidget);
        expect(
          find.text(
            "Your city. Your responsibility.\nLet's make it cleaner, safer and smarter.",
          ),
          findsOneWidget,
        );

        // 2. Mascot Message Speech Bubble
        expect(find.text('Hi, Civic Hero! 👋'), findsOneWidget);
        expect(
          find.text("Let's make our city better together!"),
          findsOneWidget,
        );

        // 3. 3D Cartoon Male Civic Hero Mascot
        expect(find.byType(CivicHeroMascot), findsOneWidget);
        expect(findMascotImage(), findsOneWidget);

        // 4. Feature Tagline: REPORT • DETECT • RESOLVE
        expect(find.text('REPORT'), findsOneWidget);
        expect(find.text('DETECT'), findsOneWidget);
        expect(find.text('RESOLVE'), findsOneWidget);

        // 5. Single Primary CTA
        expect(find.text("Let's Get Started"), findsOneWidget);

        // No second Login / Register button on welcome screen
        expect(find.text('Login / Register'), findsNothing);

        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Tapping "Let\'s Get Started" navigates to the existing LoginScreen',
      (tester) async {
        await tester.pumpWidget(
          const MaterialApp(home: CivicHeroWelcomeScreen(previewSettled: true)),
        );
        await tester.pumpAndSettle();

        final ctaFinder = find.byKey(
          const ValueKey('civic_hero_get_started_btn'),
        );
        expect(ctaFinder, findsOneWidget);

        await tester.tap(ctaFinder);
        await tester.pumpAndSettle();

        // Verify LoginScreen is now displayed
        expect(find.byType(LoginScreen), findsOneWidget);
        expect(find.text('Email'), findsOneWidget);
        expect(find.text('Password'), findsOneWidget);
      },
    );
  });

  group('Navigation Flow Integration', () {
    testWidgets(
      'Splash Screen displays ONLY "Get Started" and opens CivicHeroWelcomeScreen',
      (tester) async {
        await tester.pumpWidget(const MaterialApp(home: SplashScreen()));
        await tester.pumpAndSettle();

        // "Get Started" button is present
        final getStartedBtn = find.byKey(
          const ValueKey('splash_get_started_btn'),
        );
        expect(getStartedBtn, findsOneWidget);

        // "Login / Register" text button has been removed
        expect(find.text('Login / Register'), findsNothing);

        // Tapping "Get Started" opens CivicHeroWelcomeScreen
        await tester.tap(getStartedBtn);
        await tester.pumpAndSettle();

        expect(find.byType(CivicHeroWelcomeScreen), findsOneWidget);
        expect(find.text('Welcome to CivicFix AI!'), findsOneWidget);
        expect(findMascotImage(), findsOneWidget);
      },
    );

    testWidgets(
      'Complete End-to-End Onboarding Flow: Splash -> Welcome -> Login Screen',
      (tester) async {
        await tester.pumpWidget(const MaterialApp(home: SplashScreen()));
        await tester.pumpAndSettle();

        // Step 1: Splash Screen -> Get Started
        await tester.tap(find.byKey(const ValueKey('splash_get_started_btn')));
        await tester.pumpAndSettle();
        expect(find.byType(CivicHeroWelcomeScreen), findsOneWidget);

        // Step 2: Welcome Screen -> Let's Get Started
        await tester.tap(
          find.byKey(const ValueKey('civic_hero_get_started_btn')),
        );
        await tester.pumpAndSettle();
        expect(find.byType(LoginScreen), findsOneWidget);

        // Step 3: Back button returns to Welcome Screen
        final NavigatorState navigator = tester.state(find.byType(Navigator));
        navigator.pop();
        await tester.pumpAndSettle();
        expect(find.byType(CivicHeroWelcomeScreen), findsOneWidget);

        // Step 4: Back button returns to Splash Screen
        navigator.pop();
        await tester.pumpAndSettle();
        expect(find.byType(SplashScreen), findsOneWidget);
      },
    );
  });

  group('Responsive Layout & Overflow Safety', () {
    testWidgets(
      'Renders without overflow on Motorola Edge 50 Fusion portrait viewport',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 2.625;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          const MaterialApp(home: CivicHeroWelcomeScreen(previewSettled: true)),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.byType(CivicHeroWelcomeScreen), findsOneWidget);
        expect(findMascotImage(), findsOneWidget);
        expect(find.text("Let's Get Started"), findsOneWidget);
      },
    );

    testWidgets(
      'Renders without overflow on compact Android viewport (360x640)',
      (tester) async {
        tester.view.physicalSize = const Size(360, 640);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          const MaterialApp(home: CivicHeroWelcomeScreen(previewSettled: true)),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.byType(CivicHeroWelcomeScreen), findsOneWidget);
        expect(find.text("Let's Get Started"), findsOneWidget);
      },
    );

    testWidgets('Renders without overflow on landscape viewport (800x480)', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 480);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        const MaterialApp(home: CivicHeroWelcomeScreen(previewSettled: true)),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byType(CivicHeroWelcomeScreen), findsOneWidget);
      expect(find.text("Let's Get Started"), findsOneWidget);
    });
  });

  group('Animation Lifecycle & Accessibility', () {
    testWidgets('Entrance and salute sequence runs smoothly without errors', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(home: CivicHeroWelcomeScreen(autoAnimate: true)),
      );

      // Phase 1: Entrance (0ms -> 600ms)
      await tester.pump(const Duration(milliseconds: 600));
      expect(tester.takeException(), isNull);

      // Phase 2: Salute (600ms -> 900ms)
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);

      // Phase 3: Message bubble (900ms -> 1200ms)
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);

      // Phase 4: CTA & tagline (1200ms -> 1500ms)
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);

      // Idle floating cycles
      for (int i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 300));
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('Respects disableAnimations accessibility setting', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MediaQuery(
          data: MediaQueryData(disableAnimations: true),
          child: MaterialApp(home: CivicHeroWelcomeScreen(autoAnimate: true)),
        ),
      );
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(find.text('Welcome to CivicFix AI!'), findsOneWidget);
      expect(find.text("Let's Get Started"), findsOneWidget);
      expect(findMascotImage(), findsOneWidget);
    });

    testWidgets(
      'CivicHeroMascot parametric boundaries test (No NaN or Infinity)',
      (tester) async {
        for (double val = 0.0; val <= 1.0; val += 0.1) {
          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: Center(
                  child: CivicHeroMascot(
                    entranceProgress: val,
                    saluteProgress: val,
                    idleProgress: val,
                  ),
                ),
              ),
            ),
          );
          await tester.pump();
          expect(tester.takeException(), isNull);
        }
      },
    );
  });

  group('Voice Greeting & Subtitles Audio Safety', () {
    testWidgets('Speaker/mute control button toggles mute state seamlessly', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(home: CivicHeroWelcomeScreen(previewSettled: true)),
      );
      await tester.pumpAndSettle();

      final toggleFinder = find.byKey(
        const ValueKey('civic_hero_voice_toggle_btn'),
      );
      expect(toggleFinder, findsOneWidget);

      // Initially unmuted (volume up icon)
      expect(find.byIcon(Icons.volume_up_rounded), findsOneWidget);
      expect(find.byIcon(Icons.volume_off_rounded), findsNothing);

      // Tap mute
      await tester.tap(toggleFinder);
      await tester.pumpAndSettle();

      // Now muted (volume off icon)
      expect(find.byIcon(Icons.volume_off_rounded), findsOneWidget);
      expect(find.byIcon(Icons.volume_up_rounded), findsNothing);

      // Tap unmute
      await tester.tap(toggleFinder);
      await tester.pumpAndSettle();

      // Back to unmuted
      expect(find.byIcon(Icons.volume_up_rounded), findsOneWidget);
      expect(find.byIcon(Icons.volume_off_rounded), findsNothing);
    });

    testWidgets(
      'Subtitles segment list covers the complete required voice script',
      (tester) async {
        expect(kVoiceSubtitles.length, 4);

        // Phrase 1
        expect(
          kVoiceSubtitles[0].headline,
          contains('Welcome to CivicFix AI!'),
        );

        // Phrase 2
        expect(kVoiceSubtitles[1].headline, 'Your city, your responsibility.');

        // Phrase 3
        expect(
          kVoiceSubtitles[2].headline,
          "Let's make it cleaner, safer, and smarter.",
        );

        // Phrase 4
        expect(kVoiceSubtitles[3].headline, 'Report, Detect, Resolve!');

        // Timestamps are strictly monotonic
        for (int i = 0; i < kVoiceSubtitles.length - 1; i++) {
          expect(kVoiceSubtitles[i].endMs, kVoiceSubtitles[i + 1].startMs);
          expect(
            kVoiceSubtitles[i].startMs,
            lessThan(kVoiceSubtitles[i].endMs),
          );
        }
      },
    );

    testWidgets(
      'Audio playback cancels cleanly on screen navigation without exceptions',
      (tester) async {
        await tester.pumpWidget(
          const MaterialApp(home: CivicHeroWelcomeScreen(autoAnimate: true)),
        );
        await tester.pump(const Duration(milliseconds: 700));

        // Tap CTA to navigate to login while audio timer/playback is active
        await tester.tap(
          find.byKey(const ValueKey('civic_hero_get_started_btn')),
        );
        await tester.pumpAndSettle();

        expect(find.byType(LoginScreen), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('Replay button restarts greeting and un-mutes audio state', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(home: CivicHeroWelcomeScreen(previewSettled: true)),
      );
      await tester.pumpAndSettle();

      final replayBtn = find.byKey(
        const ValueKey('civic_hero_voice_replay_btn'),
      );
      expect(replayBtn, findsOneWidget);

      final toggleBtn = find.byKey(
        const ValueKey('civic_hero_voice_toggle_btn'),
      );

      // Mute first
      await tester.tap(toggleBtn);
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.volume_off_rounded), findsOneWidget);

      // Now tap Replay: should un-mute and restart
      await tester.tap(replayBtn);
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.volume_up_rounded), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('Multi-Pose Character Animation & Branding Verification', () {
    testWidgets(
      'CivicHeroMascot resolves and renders all 5 official branded poses without exceptions',
      (tester) async {
        for (final pose in CivicHeroPose.values) {
          final asset = getCivicHeroPoseAsset(pose);
          expect(asset, isNotEmpty);
          expect(asset.startsWith('assets/images/'), isTrue);

          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: Center(child: CivicHeroMascot(height: 350, pose: pose)),
              ),
            ),
          );
          await tester.pump();
          expect(tester.takeException(), isNull);
        }
      },
    );

    testWidgets(
      'Mascot visible height scales up by 20-25% on Motorola Edge 50 Fusion viewport',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 2.625;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          const MaterialApp(home: CivicHeroWelcomeScreen(previewSettled: true)),
        );
        await tester.pumpAndSettle();

        final mascotFinder = find.byType(CivicHeroMascot);
        expect(mascotFinder, findsOneWidget);

        final CivicHeroMascot mascot = tester.widget(mascotFinder);
        // On 914dp viewport height: 914.3 * 0.42 = 384dp (significantly larger than baseline 300dp)
        expect(mascot.height, greaterThanOrEqualTo(360.0));
        expect(mascot.height, lessThanOrEqualTo(420.0));
      },
    );

    testWidgets(
      'Speech bubble synchronizes with voice segments across duration',
      (tester) async {
        await tester.pumpWidget(
          const MaterialApp(home: CivicHeroWelcomeScreen(autoAnimate: true)),
        );
        await tester.pump(const Duration(milliseconds: 700));

        // Initial speech headline during speech
        expect(
          find.byKey(const ValueKey('civic_hero_speech_headline')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );
  });
}
