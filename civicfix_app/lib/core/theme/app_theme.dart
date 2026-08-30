import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'app_colors.dart';
import 'app_text_styles.dart';
import 'app_radius.dart';
import 'app_spacing.dart';

/// Centralized CivicFIX Material 3 application theme.
abstract final class AppTheme {
  /// Primary light theme for CivicFIX.
  static ThemeData get lightTheme {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: AppColors.primary,
      primary: AppColors.primary,
      onPrimary: AppColors.textOnPrimary,
      primaryContainer: AppColors.primaryLight,
      onPrimaryContainer: AppColors.primaryDark,
      secondary: AppColors.primaryDark,
      onSecondary: Colors.white,
      surface: AppColors.surface,
      onSurface: AppColors.textPrimary,
      error: AppColors.error,
      onError: Colors.white,
      outline: AppColors.border,
      outlineVariant: AppColors.borderSubtle,
      brightness: Brightness.light,
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      primaryColor: AppColors.primary,
      scaffoldBackgroundColor: AppColors.background,
      fontFamily: null, // Uses default platform system font

      // AppBar Theme
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        foregroundColor: AppColors.textPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: true,
        titleTextStyle: AppTextStyles.headingMedium,
        iconTheme: IconThemeData(color: AppColors.textPrimary, size: 24),
        systemOverlayStyle: SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: Brightness.dark,
          statusBarBrightness: Brightness.light,
        ),
      ),

      // Text Theme
      textTheme: const TextTheme(
        displayLarge: AppTextStyles.display,
        displayMedium: AppTextStyles.hero,
        headlineLarge: AppTextStyles.headingLarge,
        headlineMedium: AppTextStyles.headingMedium,
        headlineSmall: AppTextStyles.sectionHeading,
        titleLarge: AppTextStyles.headingMedium,
        titleMedium: AppTextStyles.cardTitle,
        titleSmall: AppTextStyles.labelLarge,
        bodyLarge: AppTextStyles.bodyLarge,
        bodyMedium: AppTextStyles.bodyMedium,
        bodySmall: AppTextStyles.bodySmall,
        labelLarge: AppTextStyles.buttonMedium,
        labelMedium: AppTextStyles.labelMedium,
        labelSmall: AppTextStyles.caption,
      ),

      // Elevated Button Theme
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.primary,
          foregroundColor: AppColors.textOnPrimary,
          disabledBackgroundColor: AppColors.primary.withValues(alpha: 0.5),
          disabledForegroundColor: Colors.white.withValues(alpha: 0.8),
          elevation: 0,
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.xxl,
            vertical: AppSpacing.md,
          ),
          minimumSize: const Size(double.infinity, 50),
          shape: AppRadius.shapeMd,
          textStyle: AppTextStyles.buttonLarge,
        ),
      ),

      // Outlined Button Theme
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: AppColors.primary,
          disabledForegroundColor: AppColors.textMuted,
          side: const BorderSide(color: AppColors.primary, width: 1.5),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.xxl,
            vertical: AppSpacing.md,
          ),
          minimumSize: const Size(double.infinity, 50),
          shape: AppRadius.shapeMd,
          textStyle: AppTextStyles.buttonLarge.copyWith(color: AppColors.primary),
        ),
      ),

      // Text Button Theme
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: AppColors.primary,
          disabledForegroundColor: AppColors.textMuted,
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.lg,
            vertical: AppSpacing.sm,
          ),
          shape: AppRadius.shapeSm,
          textStyle: AppTextStyles.buttonMedium.copyWith(color: AppColors.primary),
        ),
      ),

      // Card Theme
      cardTheme: const CardThemeData(
        color: AppColors.surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: AppRadius.shapeMd,
      ),

      // Input Decoration Theme
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppColors.surface,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.lg,
          vertical: AppSpacing.md,
        ),
        hintStyle: AppTextStyles.bodyMedium.copyWith(color: AppColors.textHint),
        labelStyle: AppTextStyles.bodyMedium.copyWith(color: AppColors.textSecondary),
        border: OutlineInputBorder(
          borderRadius: AppRadius.allMd,
          borderSide: const BorderSide(color: AppColors.border, width: 1),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: AppRadius.allMd,
          borderSide: const BorderSide(color: AppColors.border, width: 1),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: AppRadius.allMd,
          borderSide: const BorderSide(color: AppColors.primary, width: 1.8),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: AppRadius.allMd,
          borderSide: const BorderSide(color: AppColors.error, width: 1),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: AppRadius.allMd,
          borderSide: const BorderSide(color: AppColors.error, width: 1.8),
        ),
      ),

      // Divider Theme
      dividerTheme: const DividerThemeData(
        color: AppColors.divider,
        thickness: 1,
        space: 1,
      ),

      // Bottom Sheet Theme
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: AppColors.surface,
        modalBackgroundColor: AppColors.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 16,
        shape: RoundedRectangleBorder(borderRadius: AppRadius.topSheet),
      ),

      // Dialog Theme
      dialogTheme: const DialogThemeData(
        backgroundColor: AppColors.surface,
        surfaceTintColor: Colors.transparent,
        shape: AppRadius.shapeLg,
      ),

      // Chip Theme
      chipTheme: ChipThemeData(
        backgroundColor: AppColors.surfaceSubdued,
        disabledColor: AppColors.borderSubtle,
        selectedColor: AppColors.primaryLight,
        secondarySelectedColor: AppColors.primary,
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: AppSpacing.xs),
        labelStyle: AppTextStyles.bodySmall,
        secondaryLabelStyle: AppTextStyles.bodySmall.copyWith(color: AppColors.primaryDark),
        shape: AppRadius.shapeFull,
        side: const BorderSide(color: AppColors.borderSubtle),
      ),
    );
  }

  /// Dark theme for CivicFIX AI ("Smart city at night + AI + clean technology").
  static ThemeData get darkTheme {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: AppDarkColors.primary,
      primary: AppDarkColors.primary,
      onPrimary: AppDarkColors.textOnPrimary,
      primaryContainer: AppDarkColors.surfaceElevated,
      onPrimaryContainer: AppDarkColors.primary,
      secondary: AppDarkColors.accentGreen,
      onSecondary: Colors.white,
      surface: AppDarkColors.surface,
      onSurface: AppDarkColors.textPrimary,
      error: AppDarkColors.error,
      onError: Colors.white,
      outline: AppDarkColors.border,
      outlineVariant: AppDarkColors.borderSubtle,
      brightness: Brightness.dark,
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      primaryColor: AppDarkColors.primary,
      scaffoldBackgroundColor: AppDarkColors.background,
      fontFamily: null,

      // AppBar Theme
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        foregroundColor: AppDarkColors.textPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: true,
        titleTextStyle: TextStyle(
          fontSize: 20,
          fontWeight: FontWeight.w600,
          color: AppDarkColors.textPrimary,
          letterSpacing: -0.1,
        ),
        iconTheme: IconThemeData(color: AppDarkColors.textPrimary, size: 24),
        systemOverlayStyle: SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: Brightness.light,
          statusBarBrightness: Brightness.dark,
        ),
      ),

      // Text Theme
      textTheme: const TextTheme(
        displayLarge: TextStyle(fontSize: 32, fontWeight: FontWeight.w800, color: AppDarkColors.textPrimary, letterSpacing: -0.5, height: 1.2),
        displayMedium: TextStyle(fontSize: 28, fontWeight: FontWeight.w700, color: AppDarkColors.textPrimary, letterSpacing: -0.3, height: 1.25),
        headlineLarge: TextStyle(fontSize: 24, fontWeight: FontWeight.w700, color: AppDarkColors.textPrimary, letterSpacing: -0.2, height: 1.25),
        headlineMedium: TextStyle(fontSize: 20, fontWeight: FontWeight.w600, color: AppDarkColors.textPrimary, letterSpacing: -0.1, height: 1.3),
        headlineSmall: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: AppDarkColors.textPrimary, height: 1.35),
        titleLarge: TextStyle(fontSize: 20, fontWeight: FontWeight.w600, color: AppDarkColors.textPrimary, height: 1.3),
        titleMedium: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: AppDarkColors.textPrimary, height: 1.35),
        titleSmall: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppDarkColors.textPrimary, height: 1.2),
        bodyLarge: TextStyle(fontSize: 16, fontWeight: FontWeight.w400, color: AppDarkColors.textPrimary, height: 1.45),
        bodyMedium: TextStyle(fontSize: 14, fontWeight: FontWeight.w400, color: AppDarkColors.textPrimary, height: 1.4),
        bodySmall: TextStyle(fontSize: 13, fontWeight: FontWeight.w400, color: AppDarkColors.textSecondary, height: 1.35),
        labelLarge: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppDarkColors.textPrimary, height: 1.2),
        labelMedium: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: AppDarkColors.textSecondary, height: 1.2),
        labelSmall: TextStyle(fontSize: 12, fontWeight: FontWeight.w400, color: AppDarkColors.textMuted, height: 1.3),
      ),

      // Elevated Button Theme
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: AppDarkColors.primary,
          foregroundColor: AppDarkColors.textOnPrimary,
          disabledBackgroundColor: AppDarkColors.primary.withValues(alpha: 0.4),
          disabledForegroundColor: Colors.white.withValues(alpha: 0.6),
          elevation: 0,
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.xxl,
            vertical: AppSpacing.md,
          ),
          minimumSize: const Size(double.infinity, 50),
          shape: AppRadius.shapeMd,
          textStyle: AppTextStyles.buttonLarge,
        ),
      ),

      // Outlined Button Theme
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: AppDarkColors.primary,
          disabledForegroundColor: AppDarkColors.textMuted,
          side: const BorderSide(color: AppDarkColors.primary, width: 1.5),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.xxl,
            vertical: AppSpacing.md,
          ),
          minimumSize: const Size(double.infinity, 50),
          shape: AppRadius.shapeMd,
          textStyle: AppTextStyles.buttonLarge.copyWith(color: AppDarkColors.primary),
        ),
      ),

      // Text Button Theme
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: AppDarkColors.primary,
          disabledForegroundColor: AppDarkColors.textMuted,
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.lg,
            vertical: AppSpacing.sm,
          ),
          shape: AppRadius.shapeSm,
          textStyle: AppTextStyles.buttonMedium.copyWith(color: AppDarkColors.primary),
        ),
      ),

      // Card Theme
      cardTheme: const CardThemeData(
        color: AppDarkColors.surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: AppRadius.shapeMd,
      ),

      // Input Decoration Theme
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppDarkColors.surface,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.lg,
          vertical: AppSpacing.md,
        ),
        hintStyle: const TextStyle(fontSize: 14, color: AppDarkColors.textHint),
        labelStyle: const TextStyle(fontSize: 14, color: AppDarkColors.textSecondary),
        border: OutlineInputBorder(
          borderRadius: AppRadius.allMd,
          borderSide: const BorderSide(color: AppDarkColors.border, width: 1),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: AppRadius.allMd,
          borderSide: const BorderSide(color: AppDarkColors.border, width: 1),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: AppRadius.allMd,
          borderSide: const BorderSide(color: AppDarkColors.primary, width: 1.8),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: AppRadius.allMd,
          borderSide: const BorderSide(color: AppDarkColors.error, width: 1),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: AppRadius.allMd,
          borderSide: const BorderSide(color: AppDarkColors.error, width: 1.8),
        ),
      ),

      // Divider Theme
      dividerTheme: const DividerThemeData(
        color: AppDarkColors.divider,
        thickness: 1,
        space: 1,
      ),

      // Bottom Sheet Theme
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: AppDarkColors.surface,
        modalBackgroundColor: AppDarkColors.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 16,
        shape: RoundedRectangleBorder(borderRadius: AppRadius.topSheet),
      ),

      // Dialog Theme
      dialogTheme: const DialogThemeData(
        backgroundColor: AppDarkColors.surface,
        surfaceTintColor: Colors.transparent,
        shape: AppRadius.shapeLg,
      ),

      // Chip Theme
      chipTheme: ChipThemeData(
        backgroundColor: AppDarkColors.surfaceSubdued,
        disabledColor: AppDarkColors.borderSubtle,
        selectedColor: AppDarkColors.primaryLight,
        secondarySelectedColor: AppDarkColors.primary,
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: AppSpacing.xs),
        labelStyle: const TextStyle(fontSize: 13, color: AppDarkColors.textSecondary),
        secondaryLabelStyle: const TextStyle(fontSize: 13, color: AppDarkColors.primary),
        shape: AppRadius.shapeFull,
        side: const BorderSide(color: AppDarkColors.borderSubtle),
      ),
    );
  }
}
