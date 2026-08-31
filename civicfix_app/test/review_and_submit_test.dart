import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:civicfix_app/core/theme/theme_controller.dart';
import 'package:civicfix_app/core/theme/app_theme.dart';
import 'package:civicfix_app/report_flow.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    CivicThemeController.setThemeMode(ThemeMode.light);
  });

  tearDown(() {
    CivicThemeController.setThemeMode(ThemeMode.light);
  });

  group('Phase 4C: Premium Review & Submit Experience Widget Tests', () {
    testWidgets('Report Issue screen renders categories with Phase 4 styling in Light Mode',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: ThemeMode.light,
          home: const ReportIssueScreen(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Report an Issue'), findsWidgets);
      expect(find.text('CivicFix AI'), findsOneWidget);
      expect(find.text('AI-assisted issue detection'), findsOneWidget);
      expect(find.text('Pothole / Road Damage'), findsOneWidget);
      expect(find.text('Garbage / Waste'), findsOneWidget);

      // Verify category navigation to photo step
      await tester.tap(find.text('Pothole / Road Damage'));
      await tester.pumpAndSettle();

      expect(find.text('Add Photo'), findsOneWidget);
      expect(find.text('Pothole / Road Damage'), findsWidgets);
    });

    testWidgets('Report Issue and Category Flow in Dark Mode',
        (WidgetTester tester) async {
      CivicThemeController.setThemeMode(ThemeMode.dark);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: ThemeMode.dark,
          home: const ReportIssueScreen(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Report an Issue'), findsWidgets);
      expect(find.text('Pothole / Road Damage'), findsOneWidget);
      expect(find.text('Garbage / Waste'), findsOneWidget);
      expect(find.text('Street Light'), findsOneWidget);
    });
  });
}
