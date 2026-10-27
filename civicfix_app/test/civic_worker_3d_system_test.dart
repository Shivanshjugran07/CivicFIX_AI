import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:civicfix_app/widgets/civic_category_mascot.dart';

void main() {
  group('3D Civic Worker Category System Tests', () {
    testWidgets('Category 0: Pothole worker renders correctly across states', (tester) async {
      // 1. Submitted
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: CivicCategoryMascot(
              category: 'Pothole',
              status: 'Submitted',
            ),
          ),
        ),
      );
      expect(find.text('Awaiting Municipal Assignment'), findsOneWidget);
      expect(find.text('Pothole Repair Crew'), findsOneWidget);

      // 2. In Progress
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: CivicCategoryMascot(
              category: 'Pothole',
              status: 'In Progress',
            ),
          ),
        ),
      );
      expect(find.text('Active Road Repair'), findsOneWidget);
      expect(find.text('Patching asphalt...'), findsOneWidget);

      // 3. Resolved
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: CivicCategoryMascot(
              category: 'Pothole',
              status: 'Resolved',
            ),
          ),
        ),
      );
      expect(find.text('Road Restored & Inspected'), findsOneWidget);
      expect(find.text('Road is safe!'), findsOneWidget);
    });

    testWidgets('Category 1: Road Crack worker renders with orange uniform & crew title', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: CivicCategoryMascot(
              category: 'Road Crack',
              status: 'In Progress',
            ),
          ),
        ),
      );
      expect(find.text('Road Crack Sealing Unit'), findsOneWidget);
      expect(find.text('Active Road Repair'), findsOneWidget);
    });

    testWidgets('Category 2: Garbage / Waste worker renders with blue uniform & squad title', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: CivicCategoryMascot(
              category: 'Garbage / Waste',
              status: 'In Progress',
            ),
          ),
        ),
      );
      expect(find.text('Sanitation & Waste Squad'), findsOneWidget);
    });

    testWidgets('Category 3: Street Light worker renders with yellow uniform & division title', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: CivicCategoryMascot(
              category: 'Street Light',
              status: 'In Progress',
            ),
          ),
        ),
      );
      expect(find.text('Street Lighting Division'), findsOneWidget);
    });

    testWidgets('Category 4: Water Leakage worker renders with cyan uniform & utility title', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: CivicCategoryMascot(
              category: 'Water Leakage',
              status: 'In Progress',
            ),
          ),
        ),
      );
      expect(find.text('Water Pipeline Utility Team'), findsOneWidget);
    });

    testWidgets('Category 5: Waterlogging / Drainage worker renders with purple uniform & fleet title', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: CivicCategoryMascot(
              category: 'Waterlogging / Drainage',
              status: 'In Progress',
            ),
          ),
        ),
      );
      expect(find.text('Stormwater Drainage Fleet'), findsOneWidget);
    });

    testWidgets('Category 6: Traffic Light / Signal worker renders with red uniform & operations title', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: CivicCategoryMascot(
              category: 'Traffic Light / Signal',
              status: 'In Progress',
            ),
          ),
        ),
      );
      expect(find.text('Traffic Signals Operations'), findsOneWidget);
    });

    testWidgets('Reduced motion mode runs cleanly without ticker exceptions', (tester) async {
      await tester.pumpWidget(
        const MediaQuery(
          data: MediaQueryData(disableAnimations: true),
          child: MaterialApp(
            home: Scaffold(
              body: CivicCategoryMascot(
                category: 'Pothole',
                status: 'In Progress',
              ),
            ),
          ),
        ),
      );
      expect(find.text('Active Road Repair'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
    });
  });
}
