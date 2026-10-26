import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:civicfix_app/widgets/civic_category_mascot.dart';

void main() {
  group('CivicCategoryMascot Widget & Animation Tests', () {
    testWidgets('Renders Pothole mascot in Submitted status', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: CivicCategoryMascot(
              category: 'Pothole / Road Damage',
              status: 'Submitted',
            ),
          ),
        ),
      );

      // Verify header badge & speech tag
      expect(find.text('Awaiting Municipal Assignment'), findsOneWidget);
      expect(find.text('Inspecting defect...'), findsOneWidget);
      expect(find.byType(CustomPaint), findsWidgets);

      // Let animation tick
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.takeException(), isNull);
    });

    testWidgets('Renders Pothole mascot in Assigned status', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: CivicCategoryMascot(
              category: 'Pothole',
              status: 'Submitted',
              assignedOfficerName: 'Officer Rajesh',
            ),
          ),
        ),
      );

      expect(find.text('Officer Dispatched'), findsOneWidget);
      expect(find.text('Officer Rajesh is on it!'), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.takeException(), isNull);
    });

    testWidgets('Renders Pothole mascot in In Progress status with active repair', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: CivicCategoryMascot(
              category: 'pothole',
              status: 'In Progress',
            ),
          ),
        ),
      );

      expect(find.text('Active Road Repair'), findsOneWidget);
      expect(find.text('Patching asphalt...'), findsOneWidget);

      // Advance through digging loop
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pump(const Duration(milliseconds: 700));
      expect(tester.takeException(), isNull);
    });

    testWidgets('Renders Pothole mascot in Resolved status with victory celebration', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: CivicCategoryMascot(
              category: 'Road Crack',
              status: 'Resolved',
            ),
          ),
        ),
      );

      expect(find.text('Road Restored & Inspected'), findsOneWidget);
      expect(find.text('Road is safe!'), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 1000));
      expect(tester.takeException(), isNull);
    });

    testWidgets('Renders Pothole mascot in Rejected status', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: CivicCategoryMascot(
              category: 'Pothole / Road Damage',
              status: 'Rejected',
            ),
          ),
        ),
      );

      expect(find.text('Issue Closed'), findsOneWidget);
      expect(find.text('Reviewed by team'), findsOneWidget);
    });

    testWidgets('Renders generic fallback card for non-pothole category', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: CivicCategoryMascot(
              category: 'Street Light',
              status: 'Submitted',
            ),
          ),
        ),
      );

      expect(find.text('Street Light'), findsOneWidget);
      expect(find.text('Awaiting officer assignment'), findsOneWidget);
    });

    testWidgets('Respects MediaQuery disableAnimations (Reduced Motion)', (tester) async {
      await tester.pumpWidget(
        const MediaQuery(
          data: MediaQueryData(disableAnimations: true),
          child: MaterialApp(
            home: Scaffold(
              body: CivicCategoryMascot(
                category: 'Pothole / Road Damage',
                status: 'In Progress',
              ),
            ),
          ),
        ),
      );

      expect(find.text('Active Road Repair'), findsOneWidget);
      // Advance frames without exception
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.takeException(), isNull);
    });

    testWidgets('Clean controller disposal on unmount', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: CivicCategoryMascot(
              category: 'Pothole / Road Damage',
              status: 'In Progress',
            ),
          ),
        ),
      );

      await tester.pump(const Duration(milliseconds: 100));

      // Unmount widget
      await tester.pumpWidget(const MaterialApp(home: Scaffold(body: SizedBox())));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });
}
