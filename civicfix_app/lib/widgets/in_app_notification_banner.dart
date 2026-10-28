import 'dart:async';
import 'package:flutter/material.dart';

/// Visually consistent, non-overlapping in-app notification banner for CivicFix AI.
/// Displays incoming push notifications ("CivicFix AI Update") near the top of the screen
/// below the status bar, safely away from primary bottom action buttons like "Track Complaint".
class InAppNotificationBanner extends StatelessWidget {
  final String title;
  final String body;
  final VoidCallback? onView;
  final VoidCallback? onDismiss;
  final bool isDark;

  const InAppNotificationBanner({
    super.key,
    required this.title,
    required this.body,
    this.onView,
    this.onDismiss,
    this.isDark = false,
  });

  @override
  Widget build(BuildContext context) {
    final bgColor = isDark ? const Color(0xFF1E293B) : const Color(0xFF1B7A3E);
    final borderColor = isDark
        ? Colors.white.withValues(alpha: 0.12)
        : Colors.white.withValues(alpha: 0.18);

    return Dismissible(
      key: const Key('in_app_notification_dismissible'),
      direction: DismissDirection.up,
      onDismissed: (_) => onDismiss?.call(),
      child: Material(
        color: Colors.transparent,
        child: Container(
          key: const Key('in_app_notification_card'),
          constraints: const BoxConstraints(maxWidth: 600),
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: borderColor, width: 1.0),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.22),
                blurRadius: 16,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.15),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.notifications_active_rounded,
                  color: Colors.white,
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                        fontSize: 13,
                        letterSpacing: -0.1,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      body,
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 11.5,
                        height: 1.25,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              if (onView != null) ...[
                const SizedBox(width: 4),
                TextButton(
                  key: const Key('in_app_notification_view_button'),
                  onPressed: onView,
                  style: TextButton.styleFrom(
                    foregroundColor: const Color(0xFFFACC15),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: const Text(
                    'VIEW',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.5,
                    ),
                  ),
                ),
              ],
              if (onDismiss != null) ...[
                const SizedBox(width: 2),
                InkWell(
                  key: const Key('in_app_notification_close_button'),
                  onTap: onDismiss,
                  borderRadius: BorderRadius.circular(16),
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: Icon(
                      Icons.close_rounded,
                      color: Colors.white.withValues(alpha: 0.7),
                      size: 18,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Global In-App Notification Overlay Manager.
/// Positions notifications near the top of the screen within SafeArea, ensuring bottom primary action
/// buttons (such as "Track Complaint") remain 100% visible, unobstructed, and clickable.
class InAppNotificationOverlay {
  static OverlayEntry? _activeEntry;
  static Timer? _dismissTimer;
  static String? _currentTitle;
  static String? _currentBody;

  static bool get isShowing => _activeEntry != null;
  static String? get currentTitle => _currentTitle;
  static String? get currentBody => _currentBody;

  /// Shows the in-app notification banner at the top of the screen within SafeArea.
  /// Automatically clears any previously showing banner to prevent duplicate overlays.
  static void show({
    required BuildContext context,
    required String title,
    required String body,
    VoidCallback? onView,
    Duration duration = const Duration(seconds: 4),
  }) {
    // Dismiss any active banner first to prevent duplicate overlays
    dismiss();

    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;

    _currentTitle = title;
    _currentBody = body;

    final isDark = Theme.of(context).brightness == Brightness.dark;

    late OverlayEntry entry;
    entry = OverlayEntry(
      builder: (ctx) {
        final topPadding = MediaQuery.of(ctx).padding.top;
        return Positioned(
          top: topPadding + 8,
          left: 16,
          right: 16,
          child: InAppNotificationBanner(
            title: title,
            body: body,
            isDark: isDark,
            onView: () {
              dismiss();
              onView?.call();
            },
            onDismiss: () => dismiss(),
          ),
        );
      },
    );

    _activeEntry = entry;
    overlay.insert(entry);

    _dismissTimer = Timer(duration, () {
      dismiss();
    });
  }

  /// Dismisses the currently active overlay banner immediately.
  static void dismiss() {
    _dismissTimer?.cancel();
    _dismissTimer = null;
    _currentTitle = null;
    _currentBody = null;
    if (_activeEntry != null) {
      _activeEntry?.remove();
      _activeEntry = null;
    }
  }
}
