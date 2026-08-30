import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:civicfix_app/core/theme/app_colors.dart';
import 'package:civicfix_app/core/theme/app_text_styles.dart';
import 'package:civicfix_app/core/theme/app_spacing.dart';
import 'package:civicfix_app/core/theme/app_radius.dart';
import 'package:civicfix_app/core/theme/app_shadows.dart';
import 'package:civicfix_app/core/theme/app_animations.dart';
import 'package:civicfix_app/core/theme/app_icons.dart';
import 'package:civicfix_app/core/theme/app_theme.dart';
import 'package:civicfix_app/widgets/civic_button.dart';
import 'package:civicfix_app/widgets/civic_card.dart';

void main() {
  group('CivicFIX Design System Token Tests', () {
    test('AppColors contains correct brand and semantic colors', () {
      expect(AppColors.primary, const Color(0xFF1B7A3E));
      expect(AppColors.background, const Color(0xFFEFF7EE));
      expect(AppColors.textDark, const Color(0xFF1B1B1B));
      expect(AppColors.textGrey, const Color(0xFF5A5A5A));
      expect(AppColors.surface, const Color(0xFFFFFFFF));
      expect(AppColors.success, const Color(0xFF1E8E3E));
      expect(AppColors.warning, const Color(0xFFE08E1D));
      expect(AppColors.error, const Color(0xFFD93025));
      expect(AppColors.info, const Color(0xFF1A73E8));
    });

    test('AppDarkColors contains correct dark navy, CivicFix blue, and semantic colors', () {
      expect(AppDarkColors.primary, const Color(0xFF1687FF));
      expect(AppDarkColors.background, const Color(0xFF06111F));
      expect(AppDarkColors.surface, const Color(0xFF0D1B2A));
      expect(AppDarkColors.surfaceElevated, const Color(0xFF10243A));
      expect(AppDarkColors.accentGreen, const Color(0xFF2E8B57));
      expect(AppDarkColors.textPrimary, const Color(0xFFF5F7FA));
      expect(AppDarkColors.textSecondary, const Color(0xFFAAB7C5));
      expect(AppDarkColors.success, const Color(0xFF2E8B57));
      expect(AppDarkColors.warning, const Color(0xFFF59E0B));
      expect(AppDarkColors.error, const Color(0xFFEF4444));
      expect(AppDarkColors.info, const Color(0xFF1687FF));
    });

    test('AppSpacing contains correct 4px/8px grid scale values', () {
      expect(AppSpacing.xs, 4.0);
      expect(AppSpacing.sm, 8.0);
      expect(AppSpacing.md, 12.0);
      expect(AppSpacing.lg, 16.0);
      expect(AppSpacing.xl, 20.0);
      expect(AppSpacing.xxl, 24.0);
      expect(AppSpacing.xxxl, 32.0);
      expect(AppSpacing.huge, 40.0);
    });

    test('AppRadius contains correct scale values and shapes', () {
      expect(AppRadius.sm, 8.0);
      expect(AppRadius.md, 12.0);
      expect(AppRadius.lg, 16.0);
      expect(AppRadius.xl, 20.0);
      expect(AppRadius.xxl, 24.0);
      expect(AppRadius.allMd, BorderRadius.circular(12.0));
    });

    test('AppShadows contains defined shadow configurations for light and dark', () {
      expect(AppShadows.none, isEmpty);
      expect(AppShadows.subtle, isNotEmpty);
      expect(AppShadows.card, isNotEmpty);
      expect(AppShadows.elevated, isNotEmpty);
      expect(AppShadows.bottomSheet, isNotEmpty);
      expect(AppShadows.darkPrimaryGlow, isNotEmpty);
      expect(AppShadows.darkCard, isNotEmpty);
      expect(AppShadows.darkFabGlow, isNotEmpty);
      expect(AppShadows.darkBottomSheet, isNotEmpty);
    });

    test('AppAnimations contains standard durations and curves', () {
      expect(AppAnimations.micro.inMilliseconds, 150);
      expect(AppAnimations.fast.inMilliseconds, 200);
      expect(AppAnimations.normal.inMilliseconds, 300);
      expect(AppAnimations.medium.inMilliseconds, 400);
      expect(AppAnimations.slow.inMilliseconds, 600);
      expect(AppAnimations.easeOut, Curves.easeOut);
      expect(AppAnimations.easeInOut, Curves.easeInOut);
    });

    test('AppIcons defines centralized icon mappings', () {
      expect(AppIcons.home, Icons.home_rounded);
      expect(AppIcons.map, Icons.map_rounded);
      expect(AppIcons.camera, Icons.camera_alt_rounded);
      expect(AppIcons.location, Icons.location_on_rounded);
      expect(AppIcons.pothole, Icons.remove_road_rounded);
      expect(AppIcons.garbage, Icons.delete_sweep_rounded);
    });

    test('AppTextStyles provides complete typography hierarchy', () {
      expect(AppTextStyles.display.fontSize, 32.0);
      expect(AppTextStyles.headingLarge.fontSize, 24.0);
      expect(AppTextStyles.headingMedium.fontSize, 20.0);
      expect(AppTextStyles.cardTitle.fontSize, 16.0);
      expect(AppTextStyles.bodyLarge.fontSize, 16.0);
      expect(AppTextStyles.bodyMedium.fontSize, 14.0);
      expect(AppTextStyles.caption.fontSize, 12.0);
    });

    test('AppTheme generates valid lightTheme and darkTheme', () {
      final light = AppTheme.lightTheme;
      expect(light.primaryColor, AppColors.primary);
      expect(light.scaffoldBackgroundColor, AppColors.background);
      expect(light.useMaterial3, isTrue);
      expect(light.colorScheme.primary, AppColors.primary);
      expect(light.colorScheme.surface, AppColors.surface);
      expect(light.cardTheme.color, AppColors.surface);
      expect(light.brightness, Brightness.light);

      final dark = AppTheme.darkTheme;
      expect(dark.primaryColor, AppDarkColors.primary);
      expect(dark.scaffoldBackgroundColor, AppDarkColors.background);
      expect(dark.useMaterial3, isTrue);
      expect(dark.colorScheme.primary, AppDarkColors.primary);
      expect(dark.colorScheme.surface, AppDarkColors.surface);
      expect(dark.cardTheme.color, AppDarkColors.surface);
      expect(dark.brightness, Brightness.dark);
    });
  });

  group('CivicButton Component Tests', () {
    testWidgets('CivicButton renders primary filled button with text and triggers onTap', (WidgetTester tester) async {
      bool tapped = false;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: CivicButton(
              text: 'Submit Report',
              onPressed: () => tapped = true,
            ),
          ),
        ),
      );

      expect(find.text('Submit Report'), findsOneWidget);
      await tester.tap(find.byType(CivicButton));
      expect(tapped, isTrue);
    });

    testWidgets('CivicButton renders with icon', (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: const Scaffold(
            body: CivicButton(
              text: 'Take Photo',
              icon: Icons.camera_alt_rounded,
            ),
          ),
        ),
      );

      expect(find.text('Take Photo'), findsOneWidget);
      expect(find.byIcon(Icons.camera_alt_rounded), findsOneWidget);
    });

    testWidgets('CivicButton shows spinner and does not tap when isLoading is true', (WidgetTester tester) async {
      bool tapped = false;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: CivicButton(
              text: 'Loading Action',
              isLoading: true,
              onPressed: () => tapped = true,
            ),
          ),
        ),
      );

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('Loading Action'), findsNothing);
      await tester.tap(find.byType(CivicButton), warnIfMissed: false);
      expect(tapped, isFalse);
    });

    testWidgets('CivicButton supports secondary and danger variants', (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: Column(
              children: [
                CivicButton(
                  text: 'Secondary',
                  variant: CivicButtonVariant.secondary,
                  onPressed: () {},
                ),
                CivicButton(
                  text: 'Danger',
                  variant: CivicButtonVariant.danger,
                  onPressed: () {},
                ),
                CivicButton(
                  text: 'Text Button',
                  variant: CivicButtonVariant.text,
                  onPressed: () {},
                ),
              ],
            ),
          ),
        ),
      );

      expect(find.text('Secondary'), findsOneWidget);
      expect(find.text('Danger'), findsOneWidget);
      expect(find.text('Text Button'), findsOneWidget);
    });
  });

  group('CivicCard Component Tests', () {
    testWidgets('CivicCard renders child widget with bordered variant', (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: const Scaffold(
            body: CivicCard(
              variant: CivicCardVariant.bordered,
              child: Text('Card Content'),
            ),
          ),
        ),
      );

      expect(find.text('Card Content'), findsOneWidget);
    });

    testWidgets('CivicCard triggers onTap callback when tapped', (WidgetTester tester) async {
      bool tapped = false;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: CivicCard(
              onTap: () => tapped = true,
              child: const Text('Interactive Card'),
            ),
          ),
        ),
      );

      expect(find.text('Interactive Card'), findsOneWidget);
      await tester.tap(find.text('Interactive Card'));
      expect(tapped, isTrue);
    });

    testWidgets('CivicCard supports elevated and flat variants', (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: const Scaffold(
            body: Column(
              children: [
                CivicCard(
                  variant: CivicCardVariant.elevated,
                  child: Text('Elevated Card'),
                ),
                CivicCard(
                  variant: CivicCardVariant.flat,
                  child: Text('Flat Card'),
                ),
              ],
            ),
          ),
        ),
      );

      expect(find.text('Elevated Card'), findsOneWidget);
      expect(find.text('Flat Card'), findsOneWidget);
    });
  });
}
