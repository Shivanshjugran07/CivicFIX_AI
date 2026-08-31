import 'package:flutter/material.dart';
import '../core/theme/app_colors.dart';
import '../core/theme/app_radius.dart';
import '../core/theme/app_shadows.dart';
import '../core/theme/app_spacing.dart';

/// Card style variants in CivicFIX design system.
enum CivicCardVariant {
  /// Bordered card with subtle green-tinted border and no shadow
  bordered,

  /// Card with subtle, modern elevation shadow
  elevated,

  /// Flat card with surface background and no border or shadow
  flat,
}

/// Reusable CivicFIX Card Component.
///
/// Provides consistent padding, radius, background, border, and elevation options.
/// Supports interactive tap ripples when [onTap] is provided.
class CivicCard extends StatelessWidget {
  const CivicCard({
    super.key,
    required this.child,
    this.variant = CivicCardVariant.bordered,
    this.padding = AppSpacing.cardPadding,
    this.margin,
    this.borderRadius,
    this.backgroundColor,
    this.borderColor,
    this.customShadow,
    this.onTap,
    this.width,
    this.height,
    this.semanticsLabel,
  });

  /// Widget content placed inside the card.
  final Widget child;

  /// Card style variant.
  final CivicCardVariant variant;

  /// Internal padding for the card content.
  final EdgeInsetsGeometry? padding;

  /// Outer margin surrounding the card.
  final EdgeInsetsGeometry? margin;

  /// Corner radius of the card.
  final BorderRadius? borderRadius;

  /// Background color override.
  final Color? backgroundColor;

  /// Border color override (used for [CivicCardVariant.bordered]).
  final Color? borderColor;

  /// Custom box shadow list override.
  final List<BoxShadow>? customShadow;

  /// Callback when the card is tapped.
  final VoidCallback? onTap;

  /// Optional fixed width.
  final double? width;

  /// Optional fixed height.
  final double? height;

  /// Optional accessibility semantic label.
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final effectiveRadius = borderRadius ?? AppRadius.allMd;
    final effectiveBgColor = backgroundColor ??
        (isDark ? AppDarkColors.surface : AppColors.surface);

    List<BoxShadow> shadows;
    Border? border;

    if (customShadow != null) {
      shadows = customShadow!;
    } else {
      switch (variant) {
        case CivicCardVariant.bordered:
          shadows = AppShadows.none;
          border = Border.all(
            color: borderColor ??
                (isDark ? AppDarkColors.border : AppColors.border),
            width: 1.0,
          );
        case CivicCardVariant.elevated:
          shadows = isDark ? AppShadows.darkCard : AppShadows.card;
          border = isDark
              ? Border.all(color: AppDarkColors.borderSubtle, width: 1.0)
              : null;
        case CivicCardVariant.flat:
          shadows = AppShadows.none;
          border = null;
      }
    }

    Widget content = padding != null
        ? Padding(
            padding: padding!,
            child: child,
          )
        : child;

    if (onTap != null) {
      content = Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: effectiveRadius,
          onTap: onTap,
          splashColor: AppColors.primary.withValues(alpha: 0.08),
          highlightColor: AppColors.primary.withValues(alpha: 0.04),
          child: content,
        ),
      );
    }

    Widget cardWidget = Container(
      width: width,
      height: height,
      margin: margin,
      decoration: BoxDecoration(
        color: effectiveBgColor,
        borderRadius: effectiveRadius,
        border: border,
        boxShadow: shadows,
      ),
      child: ClipRRect(
        borderRadius: effectiveRadius,
        child: content,
      ),
    );

    if (semanticsLabel != null) {
      return Semantics(
        label: semanticsLabel,
        button: onTap != null,
        child: cardWidget,
      );
    }

    return cardWidget;
  }
}
