import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:civicfix_app/widgets/citizen_dashboard_mascot.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Finder findTopBoyMascot() {
    return find.byWidgetPredicate(
      (w) =>
          w is Image &&
          w.image is AssetImage &&
          (w.image as AssetImage).assetName == kCitizenBoyTopAsset,
    );
  }

  Finder findRightBoyMascot() {
    return find.byWidgetPredicate(
      (w) =>
          w is Image &&
          w.image is AssetImage &&
          (w.image as AssetImage).assetName == kCitizenBoyRightAsset,
    );
  }

  Finder findLeftBoyMascot() {
    return find.byWidgetPredicate(
      (w) =>
          w is Image &&
          w.image is AssetImage &&
          (w.image as AssetImage).assetName == kCitizenBoyLeftAsset,
    );
  }

  group('Citizen Dashboard 3D Cartoon Boy Mascot - Animation Sequence', () {
    testWidgets(
      'Full 3-Phase Multi-Directional Cycle: 2s delay -> Top -> Pause -> Bottom-Right -> Pause -> Bottom-Left -> Pause -> Repeat',
      (tester) async {
        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: Stack(
                children: [CitizenDashboardMascot(autoAnimate: true)],
              ),
            ),
          ),
        );

        // 1. Initial State (t = 0): Completely hidden
        expect(findTopBoyMascot(), findsNothing);
        expect(findRightBoyMascot(), findsNothing);
        expect(findLeftBoyMascot(), findsNothing);

        // 2. Initial Delay (t = 1s): Still completely hidden
        await tester.pump(const Duration(seconds: 1));
        expect(findTopBoyMascot(), findsNothing);
        expect(findRightBoyMascot(), findsNothing);
        expect(findLeftBoyMascot(), findsNothing);

        // 3. At t = 2s: Initial delay finishes, Phase 1 (Top Entrance) begins
        await tester.pump(const Duration(seconds: 1));

        // 4. Phase 1: Top Mascot enters smoothly (1.5s descent)
        await tester.pump(const Duration(milliseconds: 1500));
        // Top mascot is fully visible and hanging from leafy vine
        expect(findTopBoyMascot(), findsOneWidget);
        expect(findRightBoyMascot(), findsNothing);
        expect(findLeftBoyMascot(), findsNothing);

        // 5. Phase 1: Top Mascot displays awareness board & idle pendulum swing (3.5s)
        await tester.pump(const Duration(milliseconds: 3500));
        expect(findTopBoyMascot(), findsOneWidget);
        expect(findRightBoyMascot(), findsNothing);
        expect(findLeftBoyMascot(), findsNothing);

        // 6. Phase 1: Top Mascot exits smoothly upward (1.5s ascent)
        await tester.pump(const Duration(milliseconds: 1500));
        // Top mascot has ascended off-screen
        expect(findTopBoyMascot(), findsNothing);
        expect(findRightBoyMascot(), findsNothing);
        expect(findLeftBoyMascot(), findsNothing);

        // 7. Intermediate Pause 1: 1.5s rest before bottom-right entrance
        await tester.pump(const Duration(milliseconds: 1500));
        expect(findTopBoyMascot(), findsNothing);
        expect(findRightBoyMascot(), findsNothing);
        expect(findLeftBoyMascot(), findsNothing);

        // 8. Phase 2: Bottom-Right Mascot peeks into view (1.2s entry)
        await tester.pump(const Duration(milliseconds: 1200));
        // Bottom-Right mascot is visible displaying awareness board
        expect(findRightBoyMascot(), findsOneWidget);
        expect(findTopBoyMascot(), findsNothing);
        expect(findLeftBoyMascot(), findsNothing);

        // 9. Phase 2: Bottom-Right Mascot displays & curiosity sway (3.0s)
        await tester.pump(const Duration(milliseconds: 3000));
        expect(findRightBoyMascot(), findsOneWidget);
        expect(findTopBoyMascot(), findsNothing);
        expect(findLeftBoyMascot(), findsNothing);

        // 10. Phase 2: Bottom-Right Mascot exits smoothly (1.2s retreat)
        await tester.pump(const Duration(milliseconds: 1200));
        expect(findTopBoyMascot(), findsNothing);
        expect(findRightBoyMascot(), findsNothing);
        expect(findLeftBoyMascot(), findsNothing);

        // 11. Intermediate Pause 2: 1.5s rest before bottom-left entrance
        await tester.pump(const Duration(milliseconds: 1500));
        expect(findTopBoyMascot(), findsNothing);
        expect(findRightBoyMascot(), findsNothing);
        expect(findLeftBoyMascot(), findsNothing);

        // 12. Phase 3: Bottom-Left Mascot peeks into view with thumbs-up (1.2s entry)
        await tester.pump(const Duration(milliseconds: 1200));
        // Bottom-Left mascot is visible displaying awareness board
        expect(findLeftBoyMascot(), findsOneWidget);
        expect(findTopBoyMascot(), findsNothing);
        expect(findRightBoyMascot(), findsNothing);

        // 13. Phase 3: Bottom-Left Mascot displays & cheerful sway (3.0s)
        await tester.pump(const Duration(milliseconds: 3000));
        expect(findLeftBoyMascot(), findsOneWidget);
        expect(findTopBoyMascot(), findsNothing);
        expect(findRightBoyMascot(), findsNothing);

        // 14. Phase 3: Bottom-Left Mascot exits smoothly (1.2s retreat)
        await tester.pump(const Duration(milliseconds: 1200));
        expect(findTopBoyMascot(), findsNothing);
        expect(findRightBoyMascot(), findsNothing);
        expect(findLeftBoyMascot(), findsNothing);

        // 15. End-of-Cycle Pause 3: 2.2s rest
        await tester.pump(const Duration(milliseconds: 2200));
        expect(findTopBoyMascot(), findsNothing);
        expect(findRightBoyMascot(), findsNothing);
        expect(findLeftBoyMascot(), findsNothing);

        // 16. Cycle repeats: Phase 1 (Top Mascot) enters again (1.5s)
        await tester.pump(const Duration(milliseconds: 1500));
        expect(findTopBoyMascot(), findsOneWidget);
        expect(findRightBoyMascot(), findsNothing);
        expect(findLeftBoyMascot(), findsNothing);

        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Parametric boundary safety across entire 23-second cycle (No NaN or Infinity)',
      (tester) async {
        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: Stack(
                children: [CitizenDashboardMascot(autoAnimate: true)],
              ),
            ),
          ),
        );

        // Trigger initial timer
        await tester.pump(const Duration(seconds: 2));

        // Pump 92 discrete frames across all phase transitions
        for (int i = 0; i < 92; i++) {
          await tester.pump(const Duration(milliseconds: 250));
          expect(tester.takeException(), isNull);
        }
      },
    );

    testWidgets('Static preview modes show exact expected mascot phases', (
      tester,
    ) async {
      // Top Entrance Preview
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Stack(
              children: [
                CitizenDashboardMascot(
                  previewPhase: CitizenMascotPhase.topEntrance,
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pump();
      expect(findTopBoyMascot(), findsOneWidget);
      expect(findRightBoyMascot(), findsNothing);
      expect(findLeftBoyMascot(), findsNothing);

      // Bottom-Right Preview
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Stack(
              children: [
                CitizenDashboardMascot(
                  previewPhase: CitizenMascotPhase.bottomRight,
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pump();
      expect(findRightBoyMascot(), findsOneWidget);
      expect(findTopBoyMascot(), findsNothing);
      expect(findLeftBoyMascot(), findsNothing);

      // Bottom-Left Preview
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Stack(
              children: [
                CitizenDashboardMascot(
                  previewPhase: CitizenMascotPhase.bottomLeft,
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pump();
      expect(findLeftBoyMascot(), findsOneWidget);
      expect(findTopBoyMascot(), findsNothing);
      expect(findRightBoyMascot(), findsNothing);
    });

    testWidgets('Mascot safely hides when software keyboard is active', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Stack(
              children: [
                CitizenDashboardMascot(
                  isKeyboardVisible: true,
                  previewPhase: CitizenMascotPhase.bottomRight,
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pump();

      expect(findTopBoyMascot(), findsNothing);
      expect(findRightBoyMascot(), findsNothing);
      expect(findLeftBoyMascot(), findsNothing);
    });

    testWidgets('Mascot respects disableAnimations accessibility setting', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MediaQuery(
          data: MediaQueryData(disableAnimations: true),
          child: MaterialApp(
            home: Scaffold(
              body: Stack(
                children: [CitizenDashboardMascot(autoAnimate: true)],
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 4));

      expect(tester.takeException(), isNull);
      expect(findTopBoyMascot(), findsNothing);
      expect(findRightBoyMascot(), findsNothing);
      expect(findLeftBoyMascot(), findsNothing);
    });

    testWidgets(
      'Citizen Dashboard integration: non-blocking touch passthrough and controls remain accessible',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 2.625;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        bool buttonTapped = false;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Stack(
                children: [
                  Center(
                    child: ElevatedButton(
                      onPressed: () => buttonTapped = true,
                      child: const Text('Dashboard Action'),
                    ),
                  ),
                  const CitizenDashboardMascot(
                    previewPhase: CitizenMascotPhase.topEntrance,
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pump();

        // Mascot is present
        expect(findTopBoyMascot(), findsOneWidget);

        // Verify IgnorePointer ancestor
        final mascotWidget = find.byType(CitizenDashboardMascot);
        final ignorePointer = find.descendant(
          of: mascotWidget,
          matching: find.byType(IgnorePointer),
        );
        expect(ignorePointer, findsWidgets);

        // Verify underlying button is tappable
        await tester.tap(find.text('Dashboard Action'));
        await tester.pump();
        expect(buttonTapped, isTrue);
      },
    );
  });
}
