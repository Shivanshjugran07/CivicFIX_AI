import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:civicfix_app/officer_portal_screens.dart';
import 'package:civicfix_app/widgets/hanging_mascot_banner.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Finder findHangingMascot() {
    return find.byWidgetPredicate(
      (w) =>
          w is Image &&
          w.image is AssetImage &&
          (w.image as AssetImage).assetName == kHangingMascotAsset,
    );
  }

  Finder findPeekingMascot() {
    return find.byWidgetPredicate(
      (w) =>
          w is Image &&
          w.image is AssetImage &&
          (w.image as AssetImage).assetName == kPeekingMascotAsset,
    );
  }

  group('Multi-Directional Mascot Animation Sequence & Lifecycle', () {
    testWidgets(
      'Full alternating cycle: 2s delay -> Top Mascot -> Pause -> Bottom-Right Mascot -> Pause -> Repeat',
      (tester) async {
        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: Stack(
                children: [
                  HangingMascotBanner(
                    autoAnimate: true,
                  ),
                ],
              ),
            ),
          ),
        );

        // 1. Initial State (t = 0): Completely hidden
        expect(findHangingMascot(), findsNothing);
        expect(findPeekingMascot(), findsNothing);

        // 2. Initial Delay (t = 1s): Still completely hidden
        await tester.pump(const Duration(seconds: 1));
        expect(findHangingMascot(), findsNothing);
        expect(findPeekingMascot(), findsNothing);

        // 3. At t = 2s: Initial delay finishes, Top Mascot entry begins
        await tester.pump(const Duration(seconds: 1));

        // 4. Sequence A: Top Mascot enters smoothly (1.5s)
        await tester.pump(const Duration(milliseconds: 1500));
        // Top mascot is fully entered and displayed
        expect(findHangingMascot(), findsOneWidget);
        expect(findPeekingMascot(), findsNothing);

        // 5. Sequence A: Top Mascot displays & sways for 4.5s
        await tester.pump(const Duration(milliseconds: 4500));
        expect(findHangingMascot(), findsOneWidget);
        expect(findPeekingMascot(), findsNothing);

        // 6. Sequence A: Top Mascot exits smoothly upward (1.5s)
        await tester.pump(const Duration(milliseconds: 1500));
        // Top mascot has exited completely off-screen
        expect(findHangingMascot(), findsNothing);
        expect(findPeekingMascot(), findsNothing);

        // 7. Intermediate Pause: 1.5s rest before bottom-right appearance
        await tester.pump(const Duration(milliseconds: 1500));
        expect(findHangingMascot(), findsNothing);
        expect(findPeekingMascot(), findsNothing);

        // 8. Sequence B: Bottom-Right Mascot peeks into view (1.2s entry)
        await tester.pump(const Duration(milliseconds: 1200));
        // Bottom-Right mascot is visible and displaying awareness board
        expect(findPeekingMascot(), findsOneWidget);
        expect(findHangingMascot(), findsNothing);

        // 9. Sequence B: Bottom-Right Mascot displays & sways for 3.8s
        await tester.pump(const Duration(milliseconds: 3800));
        expect(findPeekingMascot(), findsOneWidget);
        expect(findHangingMascot(), findsNothing);

        // 10. Sequence B: Bottom-Right Mascot exits smoothly (1.2s retreat)
        await tester.pump(const Duration(milliseconds: 1200));
        // Bottom-Right mascot has exited completely
        expect(findPeekingMascot(), findsNothing);
        expect(findHangingMascot(), findsNothing);

        // 11. End-of-Cycle Pause: 2.3s
        await tester.pump(const Duration(milliseconds: 2300));
        expect(findPeekingMascot(), findsNothing);
        expect(findHangingMascot(), findsNothing);

        // 12. Sequence C: Cycle Repeats! Top mascot enters again (1.5s)
        await tester.pump(const Duration(milliseconds: 1500));
        expect(findHangingMascot(), findsOneWidget);
        expect(findPeekingMascot(), findsNothing);

        // Verify no uncaught exceptions occurred
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('Parametric boundary safety across entire multi-directional cycle (No NaN or Infinity)', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Stack(
              children: [
                HangingMascotBanner(
                  autoAnimate: true,
                ),
              ],
            ),
          ),
        ),
      );

      // Trigger initial timer
      await tester.pump(const Duration(seconds: 2));

      // Pump 80 discrete frames across all phase boundaries
      for (int i = 0; i < 80; i++) {
        await tester.pump(const Duration(milliseconds: 250));
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('Both mascot appearances preview correctly in static/test modes', (tester) async {
      // Test top hanging preview
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Stack(
              children: [
                HangingMascotBanner(
                  previewPhase: MascotSequencePhase.topHanging,
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pump();
      expect(findHangingMascot(), findsOneWidget);
      expect(findPeekingMascot(), findsNothing);

      // Test bottom-right peeking preview
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Stack(
              children: [
                HangingMascotBanner(
                  previewPhase: MascotSequencePhase.bottomRightPeeking,
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pump();
      expect(findPeekingMascot(), findsOneWidget);
      expect(findHangingMascot(), findsNothing);
    });

    testWidgets('Mascot safely hides when software keyboard is active', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Stack(
              children: [
                HangingMascotBanner(
                  isKeyboardVisible: true,
                  previewPhase: MascotSequencePhase.bottomRightPeeking,
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pump();

      expect(findHangingMascot(), findsNothing);
      expect(findPeekingMascot(), findsNothing);
    });

    testWidgets('Mascot respects disableAnimations accessibility setting', (tester) async {
      await tester.pumpWidget(
        const MediaQuery(
          data: MediaQueryData(disableAnimations: true),
          child: MaterialApp(
            home: Scaffold(
              body: Stack(
                children: [
                  HangingMascotBanner(
                    autoAnimate: true,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 4));

      expect(tester.takeException(), isNull);
      expect(findHangingMascot(), findsNothing);
      expect(findPeekingMascot(), findsNothing);
    });

    testWidgets('OfficerLoginScreen integration: non-blocking IgnorePointer & controls accessibility', (tester) async {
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

      expect(tester.takeException(), isNull);

      // Verify HangingMascotBanner is mounted
      expect(find.byType(HangingMascotBanner), findsOneWidget);

      // Verify IgnorePointer ancestor inside HangingMascotBanner
      final mascotFinder = find.byType(HangingMascotBanner);
      final ignorePointerFinder = find.descendant(
        of: mascotFinder,
        matching: find.byType(IgnorePointer),
      );
      expect(ignorePointerFinder, findsWidgets);

      // Verify all login fields and buttons are still present and accessible
      expect(find.widgetWithText(TextField, 'Official Email'), findsOneWidget);
      expect(find.widgetWithText(TextField, 'Password'), findsOneWidget);
      expect(find.text('Sign In as Officer'), findsOneWidget);
      expect(find.text('Back to Citizen Login'), findsOneWidget);

      // Tapping password visibility toggle works without interference
      await tester.tap(find.byIcon(Icons.visibility_outlined));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.visibility_off_outlined), findsOneWidget);
    });
  });
}
