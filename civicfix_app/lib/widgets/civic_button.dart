import 'package:flutter/material.dart';
import '../core/theme/app_colors.dart';
import '../core/theme/app_radius.dart';
import '../core/theme/app_spacing.dart';
import '../core/theme/app_text_styles.dart';

/// Button visual variants in CivicFIX design system.
enum CivicButtonVariant {
  /// Filled button with primary brand color
  primary,

  /// Outlined button with brand border and transparent background
  secondary,

  /// Text button with transparent background and no border
  text,

  /// Filled destructive button for dangerous actions (e.g. delete/cancel)
  danger,
}

/// Button size presets in CivicFIX design system.
enum CivicButtonSize {
  /// Small compact button (height: 38)
  small,

  /// Standard medium button (height: 46)
  medium,

  /// Large prominent CTA button (height: 52)
  large,
}

/// Reusable CivicFIX Button Component.
///
/// Supports primary, secondary (outlined), text, and danger variants,
/// multiple sizes, loading state with spinner, disabled state, and icon integration.
class CivicButton extends StatelessWidget {
  const CivicButton({
    super.key,
    required this.text,
    this.onPressed,
    this.variant = CivicButtonVariant.primary,
    this.size = CivicButtonSize.large,
    this.isLoading = false,
    this.icon,
    this.fullWidth = true,
    this.backgroundColor,
    this.foregroundColor,
    this.borderRadius,
  });

  /// Button label text.
  final String text;

  /// Callback when button is pressed. If null or [isLoading] is true, button is disabled.
  final VoidCallback? onPressed;

  /// Visual style variant.
  final CivicButtonVariant variant;

  /// Size preset determining height and typography.
  final CivicButtonSize size;

  /// Whether the button is currently in a loading state.
  final bool isLoading;

  /// Optional leading icon.
  final IconData? icon;

  /// Whether button should take maximum available horizontal width.
  final bool fullWidth;

  /// Custom background color override.
  final Color? backgroundColor;

  /// Custom foreground/text color override.
  final Color? foregroundColor;

  /// Custom border radius override.
  final BorderRadius? borderRadius;

  bool get _isEnabled => onPressed != null && !isLoading;

  double get _height {
    switch (size) {
      case CivicButtonSize.small:
        return 38.0;
      case CivicButtonSize.medium:
        return 46.0;
      case CivicButtonSize.large:
        return 52.0;
    }
  }

  TextStyle get _textStyle {
    TextStyle base;
    switch (size) {
      case CivicButtonSize.small:
        base = AppTextStyles.buttonSmall;
      case CivicButtonSize.medium:
        base = AppTextStyles.buttonMedium;
      case CivicButtonSize.large:
        base = AppTextStyles.buttonLarge;
    }

    Color color;
    if (!_isEnabled) {
      color = AppColors.textMuted;
    } else if (foregroundColor != null) {
      color = foregroundColor!;
    } else {
      switch (variant) {
        case CivicButtonVariant.primary:
        case CivicButtonVariant.danger:
          color = AppColors.textOnPrimary;
        case CivicButtonVariant.secondary:
          color = AppColors.primary;
        case CivicButtonVariant.text:
          color = AppColors.primary;
      }
    }

    return base.copyWith(color: color);
  }

  double get _iconSize {
    switch (size) {
      case CivicButtonSize.small:
        return 16.0;
      case CivicButtonSize.medium:
        return 18.0;
      case CivicButtonSize.large:
        return 20.0;
    }
  }

  @override
  Widget build(BuildContext context) {
    final effectiveBorderRadius = borderRadius ?? AppRadius.allMd;

    Widget content;
    if (isLoading) {
      final spinnerColor = variant == CivicButtonVariant.primary ||
              variant == CivicButtonVariant.danger
          ? Colors.white
          : AppColors.primary;

      content = SizedBox(
        height: _iconSize + 2,
        width: _iconSize + 2,
        child: CircularProgressIndicator(
          strokeWidth: 2.2,
          valueColor: AlwaysStoppedAnimation<Color>(spinnerColor),
        ),
      );
    } else {
      content = Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (icon != null) ...[
            Icon(
              icon,
              size: _iconSize,
              color: _textStyle.color,
            ),
            const SizedBox(width: AppSpacing.sm),
          ],
          Flexible(
            child: Text(
              text,
              style: _textStyle,
              textAlign: TextAlign.center,
              softWrap: true,
            ),
          ),
        ],
      );
    }

    Widget button;
    switch (variant) {
      case CivicButtonVariant.primary:
        button = ElevatedButton(
          onPressed: _isEnabled ? onPressed : null,
          style: ElevatedButton.styleFrom(
            backgroundColor: backgroundColor ?? AppColors.primary,
            foregroundColor: foregroundColor ?? AppColors.textOnPrimary,
            disabledBackgroundColor:
                (backgroundColor ?? AppColors.primary).withValues(alpha: 0.5),
            disabledForegroundColor: Colors.white.withValues(alpha: 0.8),
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: effectiveBorderRadius,
            ),
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: AppSpacing.xs),
            minimumSize: Size(fullWidth ? double.infinity : 0, _height),
          ),
          child: content,
        );

      case CivicButtonVariant.secondary:
        final borderColor = _isEnabled
            ? (foregroundColor ?? AppColors.primary)
            : AppColors.border;
        button = OutlinedButton(
          onPressed: _isEnabled ? onPressed : null,
          style: OutlinedButton.styleFrom(
            foregroundColor: foregroundColor ?? AppColors.primary,
            disabledForegroundColor: AppColors.textMuted,
            side: BorderSide(color: borderColor, width: 1.5),
            backgroundColor: backgroundColor ?? Colors.transparent,
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: effectiveBorderRadius,
            ),
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: AppSpacing.xs),
            minimumSize: Size(fullWidth ? double.infinity : 0, _height),
          ),
          child: content,
        );

      case CivicButtonVariant.text:
        button = TextButton(
          onPressed: _isEnabled ? onPressed : null,
          style: TextButton.styleFrom(
            foregroundColor: foregroundColor ?? AppColors.primary,
            disabledForegroundColor: AppColors.textMuted,
            backgroundColor: backgroundColor ?? Colors.transparent,
            shape: RoundedRectangleBorder(
              borderRadius: effectiveBorderRadius,
            ),
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.xs),
            minimumSize: Size(fullWidth ? double.infinity : 0, _height),
          ),
          child: content,
        );

      case CivicButtonVariant.danger:
        button = ElevatedButton(
          onPressed: _isEnabled ? onPressed : null,
          style: ElevatedButton.styleFrom(
            backgroundColor: backgroundColor ?? AppColors.error,
            foregroundColor: foregroundColor ?? AppColors.textOnPrimary,
            disabledBackgroundColor:
                (backgroundColor ?? AppColors.error).withValues(alpha: 0.5),
            disabledForegroundColor: Colors.white.withValues(alpha: 0.8),
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: effectiveBorderRadius,
            ),
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: AppSpacing.xs),
            minimumSize: Size(fullWidth ? double.infinity : 0, _height),
          ),
          child: content,
        );
    }

    return Semantics(
      button: true,
      enabled: _isEnabled,
      label: text,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          minHeight: _height,
          minWidth: fullWidth ? double.infinity : 44.0,
        ),
        child: button,
      ),
    );
  }
}
