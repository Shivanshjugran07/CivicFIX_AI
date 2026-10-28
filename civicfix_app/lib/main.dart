import 'dart:async';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' hide Path;
import 'package:geolocator/geolocator.dart';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'report_flow.dart';
import 'more_screens.dart';
import 'api_service.dart';
import 'screens/smart_route_screen.dart';
import 'officer_portal_screens.dart';
import 'core/theme/app_colors.dart';
import 'core/theme/app_animations.dart';
import 'core/theme/app_text_styles.dart';
import 'core/theme/app_theme.dart';
import 'widgets/civic_button.dart';
import 'core/theme/app_radius.dart';
import 'core/theme/app_shadows.dart';
import 'core/theme/app_icons.dart';
import 'widgets/civic_entry_transition.dart';
import 'core/theme/theme_controller.dart';
import 'widgets/civic_rain_painter.dart';
import 'widgets/operational_portal_ui.dart';
import 'widgets/citizen_dashboard_mascot.dart';
import 'civic_hero_welcome_screen.dart';
import 'core/services/notification_sound_service.dart';
import 'widgets/in_app_notification_banner.dart';

@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  await Firebase.initializeApp();
  debugPrint('[FirebaseMessaging][Background] Message received: id=${message.messageId}, channel=${message.notification?.android?.channelId}');
}
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp();
  FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);
  await NotificationSoundService.initialize();
  runApp(const CivicFixApp());
}

const kPrimaryGreen = AppColors.primary;
const kBackground = AppColors.background;
const kTextDark = AppColors.textDark;
const kTextGrey = AppColors.textGrey;

Route<T> slideFadeRoute<T>(Widget page, {RouteSettings? settings}) {
  return PageRouteBuilder<T>(
    settings: settings,
    pageBuilder: (context, animation, secondaryAnimation) => page,
    transitionDuration: const Duration(milliseconds: 320),
    reverseTransitionDuration: const Duration(milliseconds: 260),
    transitionsBuilder: (context, animation, secondaryAnimation, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
      );
      return FadeTransition(
        opacity: curved,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0.06, 0),
            end: Offset.zero,
          ).animate(curved),
          child: child,
        ),
      );
    },
  );
}

class CivicFixApp extends StatelessWidget {
  const CivicFixApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: CivicThemeController.modeNotifier,
      builder: (context, themeMode, _) {
        return MaterialApp(
          title: 'CivicFix AI',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: themeMode,
          home: const SplashScreen(),
        );
      },
    );
  }
}

// ================= SPLASH SCREEN BACKGROUND & PAINTERS =================

/// Renders a natural, modern civic-city boulevard and skyline environment.
///
/// Features layered architectural skyline silhouettes, distant eco-turbines,
/// a realistic paved dark-asphalt boulevard with perspective lane markings & curbs,
/// dense multi-layered organic trees converging toward the horizon vanishing point,
/// and elegant gooseneck streetlamps emitting subtle warm-yellow illumination (#FFD36A / #FFE08A).
class CivicCityBackgroundPainter extends CustomPainter {
  CivicCityBackgroundPainter({
    required this.skylineProgress,
    required this.midProgress,
    required this.roadProgress,
    required this.treeProgress,
    required this.detailsProgress,
    required this.leaf1Progress,
    required this.leaf2Progress,
    required this.leaf3Progress,
    required this.leaf4Progress,
    required this.bird1Progress,
    required this.bird2Progress,
    required this.primaryColor,
  });

  final double skylineProgress;
  final double midProgress;
  final double roadProgress;
  final double treeProgress;
  final double detailsProgress;
  final double leaf1Progress;
  final double leaf2Progress;
  final double leaf3Progress;
  final double leaf4Progress;
  final double bird1Progress;
  final double bird2Progress;
  final Color primaryColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;

    final w = size.width;
    final h = size.height;
    final horizonY = h * 0.64;
    final groundBaseY = h * 0.90;

    // -------------------------------------------------------------------------
    // 1. ATMOSPHERIC HORIZON MIST & SOFT CIVIC GLOW
    // -------------------------------------------------------------------------
    final mistPaint = Paint()
      ..shader = RadialGradient(
        center: const Alignment(0.0, 0.28),
        radius: 0.85,
        colors: [
          primaryColor.withValues(alpha: 0.09 * skylineProgress),
          primaryColor.withValues(alpha: 0.0),
        ],
      ).createShader(Rect.fromLTWH(0, 0, w, h));
    canvas.drawRect(Rect.fromLTWH(0, 0, w, h), mistPaint);

    // -------------------------------------------------------------------------
    // 2. LAYER 1: FAR SKYLINE ARCHITECTURAL SILHOUETTES & ECO WIND TURBINE
    // -------------------------------------------------------------------------
    if (skylineProgress > 0.01) {
      final farOffset = (1.0 - skylineProgress) * 35.0;
      final farPaint = Paint()
        ..color = primaryColor.withValues(
          alpha: (0.068 * skylineProgress).clamp(0.0, 1.0),
        )
        ..style = PaintingStyle.fill;

      final farPath = Path()..moveTo(0, horizonY + farOffset);

      // (xNorm, widthNorm, heightPx, crownType: 0=flat, 1=spire, 2=slant, 3=stepped)
      final farBuildings = [
        (0.01, 0.08, 68.0, 0),
        (0.10, 0.11, 118.0, 1),
        (0.22, 0.09, 88.0, 2),
        (0.33, 0.14, 152.0, 3),
        (0.49, 0.11, 126.0, 0),
        (0.62, 0.13, 164.0, 2),
        (0.77, 0.10, 102.0, 1),
        (0.89, 0.09, 72.0, 3),
      ];

      for (final b in farBuildings) {
        final bx = b.$1 * w;
        final bw = b.$2 * w;
        final bh = b.$3;
        final crown = b.$4;
        final by = horizonY - bh + farOffset;

        farPath.lineTo(bx, horizonY + farOffset);

        if (crown == 1) {
          // Tower with antenna / spire
          farPath
            ..lineTo(bx, by + 20)
            ..lineTo(bx + bw * 0.48, by + 20)
            ..lineTo(bx + bw * 0.50, by)
            ..lineTo(bx + bw * 0.52, by + 20)
            ..lineTo(bx + bw, by + 20);
        } else if (crown == 2) {
          // Modern angled roof
          farPath
            ..lineTo(bx, by + 16)
            ..lineTo(bx + bw, by);
        } else if (crown == 3) {
          // Stepped architectural crown
          farPath
            ..lineTo(bx, by + 18)
            ..lineTo(bx + bw * 0.2, by + 18)
            ..lineTo(bx + bw * 0.2, by + 9)
            ..lineTo(bx + bw * 0.8, by + 9)
            ..lineTo(bx + bw * 0.8, by + 18)
            ..lineTo(bx + bw, by + 18);
        } else {
          // Clean flat parapet
          farPath
            ..lineTo(bx, by)
            ..lineTo(bx + bw, by);
        }
        farPath.lineTo(bx + bw, horizonY + farOffset);
      }
      farPath
        ..lineTo(w, horizonY + farOffset)
        ..lineTo(w, h)
        ..lineTo(0, h)
        ..close();
      canvas.drawPath(farPath, farPaint);

      // Distant sleek wind turbine (civic sustainability landmark)
      final tx = 0.20 * w;
      final ty = horizonY - 110.0 + farOffset;
      final mastPaint = Paint()
        ..color = primaryColor.withValues(
          alpha: (0.12 * skylineProgress).clamp(0.0, 1.0),
        )
        ..strokeWidth = 1.6
        ..style = PaintingStyle.stroke;
      canvas.drawLine(
        Offset(tx, horizonY + farOffset),
        Offset(tx, ty),
        mastPaint,
      );
      canvas.drawCircle(Offset(tx, ty), 2.2, farPaint);

      final bladePaint = Paint()
        ..color = primaryColor.withValues(
          alpha: (0.10 * skylineProgress).clamp(0.0, 1.0),
        )
        ..strokeWidth = 1.3
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(Offset(tx, ty), Offset(tx - 13, ty - 8), bladePaint);
      canvas.drawLine(Offset(tx, ty), Offset(tx + 14, ty - 6), bladePaint);
      canvas.drawLine(Offset(tx, ty), Offset(tx, ty + 15), bladePaint);
    }

    // -------------------------------------------------------------------------
    // 3. LAYER 2: MID SKYLINE ARCHITECTURE & CIVIC CITY HALL
    // -------------------------------------------------------------------------
    if (midProgress > 0.01) {
      final midOffset = (1.0 - midProgress) * 45.0;
      final midPaint = Paint()
        ..color = primaryColor.withValues(
          alpha: (0.13 * midProgress).clamp(0.0, 1.0),
        )
        ..style = PaintingStyle.fill;

      final midPath = Path()..moveTo(0, horizonY + midOffset);

      final midBuildings = [
        (0.00, 0.08, 58.0),
        (0.08, 0.12, 94.0),
        (0.22, 0.13, 134.0),
        (0.37, 0.11, 102.0),
        (0.50, 0.14, 116.0),
        (0.66, 0.12, 88.0),
        (0.79, 0.13, 140.0),
        (0.93, 0.07, 64.0),
      ];

      for (final b in midBuildings) {
        final bx = b.$1 * w;
        final bw = b.$2 * w;
        final bh = b.$3;
        final by = horizonY - bh + midOffset;

        midPath
          ..lineTo(bx, horizonY + midOffset)
          ..lineTo(bx, by)
          ..lineTo(bx + bw, by)
          ..lineTo(bx + bw, horizonY + midOffset);
      }
      midPath
        ..lineTo(w, horizonY + midOffset)
        ..lineTo(w, h)
        ..lineTo(0, h)
        ..close();
      canvas.drawPath(midPath, midPaint);

      // Fine architectural warm window matrix
      final winAlpha = (0.38 * midProgress).clamp(0.0, 1.0);
      final winPaint = Paint()
        ..color = Colors.white.withValues(alpha: winAlpha)
        ..style = PaintingStyle.fill;

      for (final bxRatio in [0.22, 0.50, 0.79]) {
        final bx = bxRatio * w + 7.0;
        final topY = horizonY - 105.0 + midOffset;
        for (int r = 0; r < 4; r++) {
          for (int c = 0; c < 3; c++) {
            final wx = bx + c * 9.5;
            final wy = topY + r * 15.0;
            if (wx + 3.5 < (bxRatio + 0.13) * w &&
                wy < horizonY + midOffset - 12.0) {
              canvas.drawRRect(
                RRect.fromRectAndRadius(
                  Rect.fromLTWH(wx, wy, 3.5, 5.5),
                  const Radius.circular(1),
                ),
                winPaint,
              );
            }
          }
        }
      }
    }

    // -------------------------------------------------------------------------
    // 4. LAYER 3: NATURAL ASPHALT BOULEVARD ROAD, SIDEWALKS & CURBS
    // -------------------------------------------------------------------------
    if (roadProgress > 0.01) {
      final roadAlpha = roadProgress.clamp(0.0, 1.0);

      // Distant rolling terrain embankment integrating with horizon
      final terrainPaint = Paint()
        ..color = primaryColor.withValues(
          alpha: (0.10 * roadAlpha).clamp(0.0, 1.0),
        )
        ..style = PaintingStyle.fill;

      final terrainPath = Path()
        ..moveTo(0, horizonY)
        ..quadraticBezierTo(w * 0.28, horizonY - 4, w * 0.5, horizonY)
        ..quadraticBezierTo(w * 0.76, horizonY + 3, w, horizonY)
        ..lineTo(w, h)
        ..lineTo(0, h)
        ..close();
      canvas.drawPath(terrainPath, terrainPaint);

      // Vanishing Point at center horizon
      final vpX = w * 0.50;
      final vpY = horizonY;

      // Realistic Boulevard Road Geometry (Perspective Trapezoids)
      final roadTopWidth = w * 0.09;
      final roadBottomWidth = w * 0.84;

      final roadTopL = Offset(vpX - roadTopWidth * 0.5, vpY);
      final roadTopR = Offset(vpX + roadTopWidth * 0.5, vpY);
      final roadBotL = Offset(vpX - roadBottomWidth * 0.5, groundBaseY + 45.0);
      final roadBotR = Offset(vpX + roadBottomWidth * 0.5, groundBaseY + 45.0);

      // Sidewalk Outer Boundaries (Flanking the boulevard)
      final swTopWidth = w * 0.22;
      final swBottomWidth = w * 1.16;

      final swTopL = Offset(vpX - swTopWidth * 0.5, vpY);
      final swTopR = Offset(vpX + swTopWidth * 0.5, vpY);
      final swBotL = Offset(vpX - swBottomWidth * 0.5, groundBaseY + 45.0);
      final swBotR = Offset(vpX + swBottomWidth * 0.5, groundBaseY + 45.0);

      // Landscaped Green Verges (Flanking outer sidewalks)
      final vergePaint = Paint()
        ..color = const Color(
          0xFF14532D,
        ).withValues(alpha: (0.16 * roadAlpha).clamp(0.0, 1.0))
        ..style = PaintingStyle.fill;
      canvas.drawRect(Rect.fromLTRB(0, vpY, w, h), vergePaint);

      // Sidewalk Pavement Surfaces (Natural slate/granite urban sidewalk paving)
      final sidewalkPaint = Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            const Color(
              0xFF334155,
            ).withValues(alpha: (0.09 * roadAlpha).clamp(0.0, 1.0)),
            const Color(
              0xFF1E293B,
            ).withValues(alpha: (0.18 * roadAlpha).clamp(0.0, 1.0)),
          ],
        ).createShader(Rect.fromLTRB(0, vpY, w, h));

      final swLeftPath = Path()
        ..moveTo(swTopL.dx, swTopL.dy)
        ..lineTo(roadTopL.dx, roadTopL.dy)
        ..lineTo(roadBotL.dx, roadBotL.dy)
        ..lineTo(swBotL.dx, swBotL.dy)
        ..close();
      canvas.drawPath(swLeftPath, sidewalkPaint);

      final swRightPath = Path()
        ..moveTo(roadTopR.dx, roadTopR.dy)
        ..lineTo(swTopR.dx, swTopR.dy)
        ..lineTo(swBotR.dx, swBotR.dy)
        ..lineTo(roadBotR.dx, roadBotR.dy)
        ..close();
      canvas.drawPath(swRightPath, sidewalkPaint);

      // Subtle Sidewalk Pavement Score Lines (Perspective Joint Lines)
      final jointPaint = Paint()
        ..color = Colors.white.withValues(
          alpha: (0.09 * roadAlpha).clamp(0.0, 1.0),
        )
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.9;

      for (final t in [0.20, 0.38, 0.58, 0.78, 0.95]) {
        final curY = vpY + (groundBaseY + 45.0 - vpY) * (t * t);
        final swLeftX = swTopL.dx + (swBotL.dx - swTopL.dx) * t;
        final roadLeftX = roadTopL.dx + (roadBotL.dx - roadTopL.dx) * t;
        final roadRightX = roadTopR.dx + (roadBotR.dx - roadTopR.dx) * t;
        final swRightX = swTopR.dx + (swBotR.dx - swTopR.dx) * t;

        canvas.drawLine(
          Offset(swLeftX, curY),
          Offset(roadLeftX, curY),
          jointPaint,
        );
        canvas.drawLine(
          Offset(roadRightX, curY),
          Offset(swRightX, curY),
          jointPaint,
        );
      }

      // Natural Asphalt Pavement Surface (Dark neutral asphalt tone with depth variation)
      final asphaltPaint = Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            const Color(
              0xFF262C34,
            ).withValues(alpha: (0.85 * roadAlpha).clamp(0.0, 1.0)),
            const Color(
              0xFF1B2026,
            ).withValues(alpha: (0.92 * roadAlpha).clamp(0.0, 1.0)),
            const Color(
              0xFF111418,
            ).withValues(alpha: (0.97 * roadAlpha).clamp(0.0, 1.0)),
          ],
        ).createShader(Rect.fromLTRB(roadBotL.dx, vpY, roadBotR.dx, h));

      final asphaltPath = Path()
        ..moveTo(roadTopL.dx, roadTopL.dy)
        ..lineTo(roadTopR.dx, roadTopR.dy)
        ..lineTo(roadBotR.dx, roadBotR.dy)
        ..lineTo(roadBotL.dx, roadBotL.dy)
        ..close();
      canvas.drawPath(asphaltPath, asphaltPaint);

      // Subtle asphalt roadway crown sheen (subtle ambient skylight reflection)
      final crownPaint = Paint()
        ..shader = LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [
            Colors.white.withValues(alpha: 0.0),
            Colors.white.withValues(alpha: (0.045 * roadAlpha).clamp(0.0, 1.0)),
            Colors.white.withValues(alpha: 0.0),
          ],
        ).createShader(Rect.fromLTRB(roadBotL.dx, vpY, roadBotR.dx, h));
      canvas.drawPath(asphaltPath, crownPaint);

      // 3D Curb Edges (Stone bevel profile with shadow and highlight lines)
      final curbShadowPaint = Paint()
        ..color = const Color(
          0xFF0F172A,
        ).withValues(alpha: (0.65 * roadAlpha).clamp(0.0, 1.0))
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4;
      canvas.drawLine(roadTopL, roadBotL, curbShadowPaint);
      canvas.drawLine(roadTopR, roadBotR, curbShadowPaint);

      final curbHighlightPaint = Paint()
        ..color = const Color(
          0xFF94A3B8,
        ).withValues(alpha: (0.28 * roadAlpha).clamp(0.0, 1.0))
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1;
      canvas.drawLine(
        Offset(roadTopL.dx - 1.2, roadTopL.dy),
        Offset(roadBotL.dx - 2.8, roadBotL.dy),
        curbHighlightPaint,
      );
      canvas.drawLine(
        Offset(roadTopR.dx + 1.2, roadTopR.dy),
        Offset(roadBotR.dx + 2.8, roadBotR.dy),
        curbHighlightPaint,
      );

      // Perspective Solid Outer Fog Lines
      final edgeLinePaint = Paint()
        ..color = const Color(
          0xFFF1F5F9,
        ).withValues(alpha: (0.42 * roadAlpha).clamp(0.0, 1.0))
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.3;
      canvas.drawLine(
        Offset(roadTopL.dx + 3.0, roadTopL.dy),
        Offset(roadBotL.dx + 16.0, roadBotL.dy),
        edgeLinePaint,
      );
      canvas.drawLine(
        Offset(roadTopR.dx - 3.0, roadTopR.dy),
        Offset(roadBotR.dx - 16.0, roadBotR.dy),
        edgeLinePaint,
      );

      // Perspective Dashed Road Centerlines (Exponential scaling with depth)
      final dashPaint = Paint()
        ..color = Colors.white.withValues(
          alpha: (0.80 * roadAlpha).clamp(0.0, 1.0),
        )
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round;

      final dashT = [0.08, 0.20, 0.36, 0.54, 0.74, 0.94];
      for (final t in dashT) {
        final startY = vpY + (groundBaseY + 45.0 - vpY) * (t * t);
        final dashLen = 4.0 + 38.0 * (t * 1.5);
        final endY = startY + dashLen;
        dashPaint.strokeWidth = 0.9 + 2.8 * t;
        canvas.drawLine(Offset(vpX, startY), Offset(vpX, endY), dashPaint);
      }
    }

    // -------------------------------------------------------------------------
    // 5. LAYER 4: DENSE NATURAL TREE-LINED BOULEVARD (HORIZON TO FOREGROUND)
    // -------------------------------------------------------------------------
    if (treeProgress > 0.01) {
      final tScale = treeProgress.clamp(0.0, 1.0);

      // Dense, realistic tree layout flanking the boulevard across all depth tiers:
      // (xNorm, yOffsetPx, baseRadius, trunkHeight, seedVariation)
      final treeList = [
        // 1. Distant Horizon Canopy Clusters (Dense green horizon lining the road exit)
        (w * 0.44, horizonY + 2.0, 6.0, 7.5, 10),
        (w * 0.56, horizonY + 2.0, 5.8, 7.5, 11),
        (w * 0.39, horizonY + 3.5, 7.5, 9.0, 12),
        (w * 0.61, horizonY + 3.5, 7.2, 9.0, 13),
        (w * 0.34, horizonY + 5.5, 9.0, 11.0, 14),
        (w * 0.66, horizonY + 5.5, 9.2, 11.0, 15),
        (w * 0.29, horizonY + 8.0, 11.0, 13.5, 16),
        (w * 0.71, horizonY + 8.0, 10.8, 13.5, 17),

        // 2. Deep Midground Boulevard Trees
        (w * 0.24, horizonY + 11.5, 13.0, 16.0, 18),
        (w * 0.76, horizonY + 11.5, 13.2, 16.0, 19),
        (w * 0.19, horizonY + 16.0, 15.5, 19.5, 20),
        (w * 0.81, horizonY + 16.0, 15.8, 19.5, 21),
        (w * 0.28, horizonY + 15.0, 12.5, 15.5, 22),
        (w * 0.72, horizonY + 15.0, 12.8, 15.5, 23),

        // 3. Midground Boulevard Trees (Lush mature street trees flanking sidewalks)
        (w * 0.14, horizonY + 22.5, 18.5, 23.5, 24),
        (w * 0.86, horizonY + 22.5, 19.0, 24.0, 25),
        (w * 0.09, horizonY + 31.0, 22.0, 28.0, 26),
        (w * 0.91, horizonY + 31.0, 22.5, 28.5, 27),
        (w * 0.18, horizonY + 28.0, 17.0, 21.5, 28),
        (w * 0.82, horizonY + 28.0, 17.5, 22.0, 29),

        // 4. Foreground Outer Framing Trees (Tall mature framing greenery)
        (w * 0.05, horizonY + 42.0, 27.5, 35.0, 30),
        (w * 0.95, horizonY + 42.0, 28.0, 35.5, 31),
        (w * 0.01, horizonY + 56.0, 33.0, 42.0, 32),
        (w * 0.99, horizonY + 56.0, 34.0, 43.0, 33),
      ];

      for (final tree in treeList) {
        final tx = tree.$1;
        final ty = tree.$2;
        final r = tree.$3 * tScale;
        final th = tree.$4 * tScale;
        final seed = tree.$5;

        _drawRealisticTree(
          canvas: canvas,
          baseX: tx,
          baseY: ty,
          radius: r,
          trunkHeight: th,
          scale: tScale,
          primaryColor: primaryColor,
          seed: seed,
        );
      }
    }

    // -------------------------------------------------------------------------
    // 6. LAYER 5: ELEGANT GOOSENECK STREETLIGHTS & WARM CIVIC ILLUMINATION (#FFD36A / #FFE08A)
    // -------------------------------------------------------------------------
    if (detailsProgress > 0.01) {
      final dAlpha = detailsProgress.clamp(0.0, 1.0);

      final lampSteelPaint = Paint()
        ..color = const Color(
          0xFF1E293B,
        ).withValues(alpha: (0.60 * dAlpha).clamp(0.0, 1.0))
        ..strokeWidth = 1.8
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round;

      // Realistic perspective streetlamps flanking both sides of the boulevard:
      // (xNorm, yPx, poleHeightPx, isLeftPole)
      final streetlamps = [
        (w * 0.42, horizonY + 4.0, 13.0, true),
        (w * 0.58, horizonY + 4.0, 13.0, false),
        (w * 0.33, horizonY + 10.0, 19.0, true),
        (w * 0.67, horizonY + 10.0, 19.0, false),
        (w * 0.23, horizonY + 21.0, 29.0, true),
        (w * 0.77, horizonY + 21.0, 29.0, false),
        (w * 0.12, horizonY + 39.0, 43.0, true),
        (w * 0.88, horizonY + 39.0, 43.0, false),
      ];

      for (final l in streetlamps) {
        final lx = l.$1;
        final ly = l.$2;
        final lh = l.$3 * dAlpha;
        final isLeft = l.$4;

        if (lh <= 1.0) continue;

        final topY = ly - lh;
        final armOffset = isLeft ? lh * 0.32 : -lh * 0.32;
        final lampHeadX = lx + armOffset;
        final lampHeadY = topY + lh * 0.09;

        // Slender Architectural Gooseneck Pole
        final polePath = Path()..moveTo(lx, ly);
        polePath
          ..lineTo(lx, topY + lh * 0.16)
          ..quadraticBezierTo(lx, topY, lampHeadX, lampHeadY);
        canvas.drawPath(polePath, lampSteelPaint);

        // Small base flange at sidewalk ground
        canvas.drawLine(
          Offset(lx - 2.0, ly),
          Offset(lx + 2.0, ly),
          lampSteelPaint..strokeWidth = 2.2,
        );
        lampSteelPaint.strokeWidth = 1.8;

        // Modern Luminaire Head Fixture (Dark streamlined housing)
        final headFixturePaint = Paint()
          ..color = const Color(
            0xFF0F172A,
          ).withValues(alpha: (0.80 * dAlpha).clamp(0.0, 1.0))
          ..style = PaintingStyle.fill;
        canvas.drawCircle(
          Offset(lampHeadX, lampHeadY),
          (lh * 0.075).clamp(1.6, 3.2),
          headFixturePaint,
        );

        // Warm Luminaire Optical Core (#FFFBEB warm-white core + #FFE08A outer ring)
        final bulbOuterPaint = Paint()
          ..color = const Color(0xFFFFE08A)
          ..style = PaintingStyle.fill;
        canvas.drawCircle(
          Offset(lampHeadX, lampHeadY + 1.0),
          (lh * 0.048).clamp(1.1, 2.2),
          bulbOuterPaint,
        );

        final bulbCorePaint = Paint()
          ..color = const Color(0xFFFFFBEB)
          ..style = PaintingStyle.fill;
        canvas.drawCircle(
          Offset(lampHeadX, lampHeadY + 1.0),
          (lh * 0.026).clamp(0.6, 1.3),
          bulbCorePaint,
        );

        // Subtle, Natural Warm Yellow Localized Glow (#FFD36A / #FFE08A)
        // Soft and localized around lamp head, illuminating immediate surroundings without neon bloom
        final glowRadius = (lh * 0.44).clamp(5.0, 22.0);
        final lampGlowPaint = Paint()
          ..shader =
              RadialGradient(
                center: Alignment.center,
                radius: 0.85,
                colors: [
                  const Color(
                    0xFFFFD36A,
                  ).withValues(alpha: (0.38 * dAlpha).clamp(0.0, 1.0)),
                  const Color(
                    0xFFFFE08A,
                  ).withValues(alpha: (0.12 * dAlpha).clamp(0.0, 1.0)),
                  const Color(0xFFFFE08A).withValues(alpha: 0.0),
                ],
              ).createShader(
                Rect.fromCircle(
                  center: Offset(lampHeadX, lampHeadY + 1.0),
                  radius: glowRadius,
                ),
              );

        canvas.drawCircle(
          Offset(lampHeadX, lampHeadY + 1.0),
          glowRadius,
          lampGlowPaint,
        );

        // Gentle ground light pool on sidewalk beneath lamp head
        final poolPaint = Paint()
          ..shader =
              RadialGradient(
                colors: [
                  const Color(
                    0xFFFFE08A,
                  ).withValues(alpha: (0.07 * dAlpha).clamp(0.0, 1.0)),
                  const Color(0xFFFFE08A).withValues(alpha: 0.0),
                ],
              ).createShader(
                Rect.fromCenter(
                  center: Offset(lampHeadX, ly),
                  width: lh * 0.65,
                  height: lh * 0.20,
                ),
              );
        canvas.drawOval(
          Rect.fromCenter(
            center: Offset(lampHeadX, ly),
            width: lh * 0.65,
            height: lh * 0.20,
          ),
          poolPaint,
        );
      }
    }

    // -------------------------------------------------------------------------
    // 7. LAYER 6: AMBIENT BIRDS (FLIGHT MOTION & SUBTLE WING FLAP)
    // -------------------------------------------------------------------------
    // Bird Group 1: 2 birds flying left-to-right across upper sky above logo
    if (bird1Progress > 0.01 && bird1Progress < 0.99) {
      final t = bird1Progress;
      final baseAlpha = t < 0.14
          ? (t / 0.14)
          : (t > 0.82 ? ((1.0 - t) / 0.18) : 1.0);
      final birdColor = const Color(0xFF14532D);

      // Lead Bird (Group 1): Flies from left edge across upper sky
      final b1StartX = -0.06 * w;
      final b1EndX = 0.72 * w;
      final b1StartY = h * 0.08;
      final b1EndY = h * 0.15;
      final b1X = b1StartX + (b1EndX - b1StartX) * t;
      final b1Y =
          b1StartY +
          (b1EndY - b1StartY) * t +
          math.sin(t * math.pi * 1.5) * 4.0;
      final b1Flap = math.sin(t * 22.0);

      _drawRealisticBird(
        canvas: canvas,
        x: b1X,
        y: b1Y,
        span: 6.6,
        flap: b1Flap,
        opacity: (baseAlpha * 0.82).clamp(0.0, 1.0),
        isFlyingRight: true,
        color: birdColor,
      );

      // Companion Bird (Group 1): Slightly trailing and higher in sky
      final b2StartX = -0.14 * w;
      final b2EndX = 0.62 * w;
      final b2StartY = h * 0.05;
      final b2EndY = h * 0.11;
      final b2X = b2StartX + (b2EndX - b2StartX) * t;
      final b2Y =
          b2StartY +
          (b2EndY - b2StartY) * t -
          math.sin(t * math.pi * 1.5) * 3.5;
      final b2Flap = math.sin(t * 22.0 + 1.2);

      _drawRealisticBird(
        canvas: canvas,
        x: b2X,
        y: b2Y,
        span: 5.2,
        flap: b2Flap,
        opacity: (baseAlpha * 0.72).clamp(0.0, 1.0),
        isFlyingRight: true,
        color: birdColor,
      );
    }

    // Bird Group 2: 2 birds flying right-to-left across upper-right sky
    if (bird2Progress > 0.01 && bird2Progress < 0.99) {
      final t = bird2Progress;
      final baseAlpha = t < 0.14
          ? (t / 0.14)
          : (t > 0.82 ? ((1.0 - t) / 0.18) : 1.0);
      final birdColor = const Color(0xFF1E3A2F);

      // Lead Bird (Group 2): Flies from right edge toward center-left
      final b3StartX = 1.06 * w;
      final b3EndX = 0.34 * w;
      final b3StartY = h * 0.14;
      final b3EndY = h * 0.21;
      final b3X = b3StartX + (b3EndX - b3StartX) * t;
      final b3Y =
          b3StartY +
          (b3EndY - b3StartY) * t +
          math.sin(t * math.pi * 1.8) * 4.5;
      final b3Flap = math.sin(t * 20.0);

      _drawRealisticBird(
        canvas: canvas,
        x: b3X,
        y: b3Y,
        span: 6.0,
        flap: b3Flap,
        opacity: (baseAlpha * 0.78).clamp(0.0, 1.0),
        isFlyingRight: false,
        color: birdColor,
      );

      // Companion Bird (Group 2): Trailing behind lead bird
      final b4StartX = 1.15 * w;
      final b4EndX = 0.44 * w;
      final b4StartY = h * 0.17;
      final b4EndY = h * 0.24;
      final b4X = b4StartX + (b4EndX - b4StartX) * t;
      final b4Y =
          b4StartY +
          (b4EndY - b4StartY) * t -
          math.sin(t * math.pi * 1.8) * 3.0;
      final b4Flap = math.sin(t * 20.0 + 1.4);

      _drawRealisticBird(
        canvas: canvas,
        x: b4X,
        y: b4Y,
        span: 4.8,
        flap: b4Flap,
        opacity: (baseAlpha * 0.68).clamp(0.0, 1.0),
        isFlyingRight: false,
        color: birdColor,
      );
    }

    // -------------------------------------------------------------------------
    // 8. LAYER 7: NOTICEABLE ORGANIC LEAF MOTION (UPPER AREA & BREEZE DRIFT)
    // -------------------------------------------------------------------------
    // Leaf 1: Upper-left sky drifting slowly toward center/right above logo
    if (leaf1Progress > 0.01 && leaf1Progress < 0.99) {
      final t = leaf1Progress;
      final startX = w * 0.06;
      final endX = w * 0.38;
      final startY = h * 0.08;
      final endY = h * 0.22;

      final curX =
          startX + (endX - startX) * t + math.cos(t * math.pi * 1.5) * 6.0;
      final curY =
          startY + (endY - startY) * t + math.sin(t * math.pi * 1.5) * 8.0;
      final alpha =
          (t < 0.16 ? (t / 0.16) : (t > 0.82 ? ((1.0 - t) / 0.18) : 1.0)) *
          0.85;
      final rotation = -0.35 + 0.95 * t + math.sin(t * math.pi * 2.0) * 0.15;

      _drawSubtleLeaf(
        canvas: canvas,
        x: curX,
        y: curY,
        rotation: rotation,
        opacity: alpha,
        size: 1.25,
        color: const Color(0xFF16A34A),
      );
    }

    // Leaf 2: Upper-right sky drifting slowly downward/left
    if (leaf2Progress > 0.01 && leaf2Progress < 0.99) {
      final t = leaf2Progress;
      final startX = w * 0.94;
      final endX = w * 0.64;
      final startY = h * 0.06;
      final endY = h * 0.24;

      final curX =
          startX + (endX - startX) * t - math.sin(t * math.pi * 1.5) * 6.0;
      final curY =
          startY + (endY - startY) * t + math.cos(t * math.pi * 1.5) * 7.0;
      final alpha =
          (t < 0.16 ? (t / 0.16) : (t > 0.82 ? ((1.0 - t) / 0.18) : 1.0)) *
          0.80;
      final rotation = 0.40 - 1.10 * t + math.sin(t * math.pi * 2.0) * 0.12;

      _drawSubtleLeaf(
        canvas: canvas,
        x: curX,
        y: curY,
        rotation: rotation,
        opacity: alpha,
        size: 1.15,
        color: const Color(0xFF22C55E),
      );
    }

    // Leaf 3: Near upper-center/left floating downward toward the skyline & city
    if (leaf3Progress > 0.01 && leaf3Progress < 0.99) {
      final t = leaf3Progress;
      final startX = w * 0.24;
      final endX = w * 0.44;
      final startY = h * 0.12;
      final endY = horizonY - 12.0;

      final curX =
          startX + (endX - startX) * t + math.sin(t * math.pi * 2.0) * 8.0;
      final curY = startY + (endY - startY) * t + math.cos(t * math.pi) * 5.0;
      final alpha =
          (t < 0.16 ? (t / 0.16) : (t > 0.84 ? ((1.0 - t) / 0.16) : 1.0)) *
          0.82;
      final rotation = -0.20 + 1.25 * t;

      _drawSubtleLeaf(
        canvas: canvas,
        x: curX,
        y: curY,
        rotation: rotation,
        opacity: alpha,
        size: 1.28,
        color: const Color(0xFF15803D),
      );
    }

    // Leaf 4: Ambient upper-right background leaf floating across breeze
    if (leaf4Progress > 0.01 && leaf4Progress < 0.99) {
      final t = leaf4Progress;
      final startX = w * 0.74;
      final endX = w * 0.90;
      final startY = h * 0.14;
      final endY = h * 0.30;

      final curX = startX + (endX - startX) * t + math.sin(t * math.pi) * 5.0;
      final curY =
          startY + (endY - startY) * t + math.cos(t * math.pi * 1.5) * 6.0;
      final alpha =
          (t < 0.16 ? (t / 0.16) : (t > 0.82 ? ((1.0 - t) / 0.18) : 1.0)) *
          0.72;
      final rotation = 0.25 - 0.75 * t;

      _drawSubtleLeaf(
        canvas: canvas,
        x: curX,
        y: curY,
        rotation: rotation,
        opacity: alpha,
        size: 1.05,
        color: const Color(0xFF10B981),
      );
    }
  }

  /// Draws a small, natural silhouette bird gliding with realistic curved wings and flap animation.
  void _drawRealisticBird({
    required Canvas canvas,
    required double x,
    required double y,
    required double span,
    required double flap,
    required double opacity,
    required bool isFlyingRight,
    required Color color,
  }) {
    if (opacity <= 0.005) return;

    final birdPaint = Paint()
      ..color = color.withValues(alpha: opacity.clamp(0.0, 1.0))
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final dir = isFlyingRight ? 1.0 : -1.0;
    final wingTipY = y - (flap * span * 0.45);
    final wingMidY =
        y - (flap > 0 ? (flap * span * 0.70) : (flap * span * 0.20));

    final path = Path();

    // Left wing
    final leftTipX = x - dir * span * 0.95;
    final leftMidX = x - dir * span * 0.45;
    path.moveTo(leftTipX, wingTipY);
    path.quadraticBezierTo(leftMidX, wingMidY, x, y);

    // Right wing
    final rightMidX = x + dir * span * 0.45;
    final rightTipX = x + dir * span * 0.95;
    path.quadraticBezierTo(rightMidX, wingMidY, rightTipX, wingTipY);

    canvas.drawPath(path, birdPaint);

    // Distant bird body / head silhouette
    final bodyPaint = Paint()
      ..color = color.withValues(alpha: (opacity * 0.90).clamp(0.0, 1.0))
      ..style = PaintingStyle.fill;
    canvas.drawCircle(Offset(x + dir * 0.8, y - 0.2), 0.9, bodyPaint);
  }

  /// Draws a single delicate, realistic organic leaf drifting in the breeze.
  void _drawSubtleLeaf({
    required Canvas canvas,
    required double x,
    required double y,
    required double rotation,
    required double opacity,
    required double size,
    required Color color,
  }) {
    if (opacity <= 0.005) return;

    final leafPaint = Paint()
      ..color = color.withValues(alpha: opacity.clamp(0.0, 1.0))
      ..style = PaintingStyle.fill;

    final veinPaint = Paint()
      ..color = const Color(
        0xFF0F291E,
      ).withValues(alpha: (opacity * 0.70).clamp(0.0, 1.0))
      ..strokeWidth = 0.8
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    canvas.save();
    canvas.translate(x, y);
    canvas.rotate(rotation);
    canvas.scale(size);

    final path = Path()
      ..moveTo(0, -6.5)
      ..cubicTo(4.2, -2.5, 3.8, 3.5, 0.9, 6.2)
      ..quadraticBezierTo(0, 7.0, -0.9, 6.2)
      ..cubicTo(-3.8, 3.5, -4.2, -2.5, 0, -6.5);

    canvas.drawPath(path, leafPaint);
    canvas.drawLine(const Offset(0, -4.8), const Offset(0, 5.0), veinPaint);
    canvas.drawLine(
      const Offset(0, -1.0),
      const Offset(1.6, -2.2),
      veinPaint..strokeWidth = 0.6,
    );
    canvas.drawLine(
      const Offset(0, 1.5),
      const Offset(-1.6, 0.4),
      veinPaint..strokeWidth = 0.6,
    );

    canvas.restore();
  }

  /// Draws an organic, multi-layered realistic tree with volumetric foliage and natural branching.
  void _drawRealisticTree({
    required Canvas canvas,
    required double baseX,
    required double baseY,
    required double radius,
    required double trunkHeight,
    required double scale,
    required Color primaryColor,
    required int seed,
  }) {
    if (radius <= 1.0 || trunkHeight <= 1.0) return;

    final trunkColor = const Color(0xFF1E2922);
    final shadowFoliage = const Color(0xFF072714);
    final midFoliage = const Color(0xFF15803D);
    final highlightFoliage = const Color(0xFF22C55E);
    final topHighlight = const Color(0xFF86EFAC);

    // 1. Natural Wood Trunk & Branch Forking
    final trunkWidth = (radius * 0.19).clamp(1.4, 4.8);
    final trunkPaint = Paint()
      ..color = trunkColor.withValues(alpha: (0.50 * scale).clamp(0.0, 1.0))
      ..strokeWidth = trunkWidth
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    final crownCenterY = baseY - trunkHeight;

    // Main Trunk
    canvas.drawLine(
      Offset(baseX, baseY),
      Offset(baseX, crownCenterY + radius * 0.22),
      trunkPaint,
    );

    // Subtle Natural Branches inside Canopy
    if (radius > 8.0) {
      final branchPaint = Paint()
        ..color = trunkColor.withValues(alpha: (0.38 * scale).clamp(0.0, 1.0))
        ..strokeWidth = (trunkWidth * 0.62).clamp(1.0, 2.8)
        ..strokeCap = StrokeCap.round
        ..style = PaintingStyle.stroke;

      final branchSide = (seed % 2 == 0) ? 1.0 : -1.0;
      canvas.drawLine(
        Offset(baseX, crownCenterY + radius * 0.32),
        Offset(
          baseX + radius * 0.36 * branchSide,
          crownCenterY - radius * 0.05,
        ),
        branchPaint,
      );
      canvas.drawLine(
        Offset(baseX, crownCenterY + radius * 0.28),
        Offset(
          baseX - radius * 0.32 * branchSide,
          crownCenterY + radius * 0.05,
        ),
        branchPaint,
      );
    }

    // 2. Roadside Shrub / Ground Roots at Tree Base
    final shrubPaint = Paint()
      ..color = midFoliage.withValues(alpha: (0.34 * scale).clamp(0.0, 1.0))
      ..style = PaintingStyle.fill;
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(baseX, baseY),
        width: radius * 0.85,
        height: radius * 0.26,
      ),
      shrubPaint,
    );

    // 3. Volumetric Multi-Lobed Foliage Canopies
    final cX = baseX;
    final cY = crownCenterY;

    // Organic aspect-ratio variation based on seed
    final aspectW = 1.0 + ((seed % 5) - 2) * 0.06;
    final aspectH = 1.0 - ((seed % 5) - 2) * 0.05;

    // Layer A: Under-Canopy Deep Shadow Mass (Gives depth & grounding)
    final darkPaint = Paint()
      ..color = shadowFoliage.withValues(alpha: (0.38 * scale).clamp(0.0, 1.0))
      ..style = PaintingStyle.fill;

    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(cX - radius * 0.38 * aspectW, cY + radius * 0.14),
        width: radius * 1.12 * aspectW,
        height: radius * 0.92 * aspectH,
      ),
      darkPaint,
    );
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(cX + radius * 0.40 * aspectW, cY + radius * 0.16),
        width: radius * 1.08 * aspectW,
        height: radius * 0.88 * aspectH,
      ),
      darkPaint,
    );

    // Layer B: Main Rich Body Foliage (Organic overlapping lobes)
    final midPaint = Paint()
      ..color = midFoliage.withValues(alpha: (0.44 * scale).clamp(0.0, 1.0))
      ..style = PaintingStyle.fill;

    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(cX - radius * 0.28 * aspectW, cY - radius * 0.08),
        width: radius * 1.20 * aspectW,
        height: radius * 1.12 * aspectH,
      ),
      midPaint,
    );
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(cX + radius * 0.30 * aspectW, cY - radius * 0.05),
        width: radius * 1.16 * aspectW,
        height: radius * 1.10 * aspectH,
      ),
      midPaint,
    );
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(cX, cY - radius * 0.24),
        width: radius * 1.32 * aspectW,
        height: radius * 1.18 * aspectH,
      ),
      midPaint,
    );

    // Layer C: Sunlit Outer Foliage Highlights (Sunlight from top-right)
    final lightPaint = Paint()
      ..color = highlightFoliage.withValues(
        alpha: (0.30 * scale).clamp(0.0, 1.0),
      )
      ..style = PaintingStyle.fill;

    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(cX + radius * 0.16 * aspectW, cY - radius * 0.36),
        width: radius * 0.92 * aspectW,
        height: radius * 0.78 * aspectH,
      ),
      lightPaint,
    );
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(cX - radius * 0.14 * aspectW, cY - radius * 0.30),
        width: radius * 0.82 * aspectW,
        height: radius * 0.70 * aspectH,
      ),
      lightPaint,
    );

    // Layer D: Delicate Top Crest Highlight
    final topPaint = Paint()
      ..color = topHighlight.withValues(alpha: (0.24 * scale).clamp(0.0, 1.0))
      ..style = PaintingStyle.fill;

    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(cX + radius * 0.10 * aspectW, cY - radius * 0.50),
        width: radius * 0.52 * aspectW,
        height: radius * 0.42 * aspectH,
      ),
      topPaint,
    );
  }

  @override
  bool shouldRepaint(covariant CivicCityBackgroundPainter oldDelegate) {
    return oldDelegate.skylineProgress != skylineProgress ||
        oldDelegate.midProgress != midProgress ||
        oldDelegate.roadProgress != roadProgress ||
        oldDelegate.treeProgress != treeProgress ||
        oldDelegate.detailsProgress != detailsProgress ||
        oldDelegate.leaf1Progress != leaf1Progress ||
        oldDelegate.leaf2Progress != leaf2Progress ||
        oldDelegate.leaf3Progress != leaf3Progress ||
        oldDelegate.leaf4Progress != leaf4Progress ||
        oldDelegate.bird1Progress != bird1Progress ||
        oldDelegate.bird2Progress != bird2Progress ||
        oldDelegate.primaryColor != primaryColor;
  }
}

// ================= SPLASH SCREEN =================
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with TickerProviderStateMixin {
  late AnimationController _entranceController;
  late AnimationController _ambientController;

  // Staggered sequential entrance animations (Total sequence: 2700ms)
  late Animation<double> _skylineProgressAnimation;
  late Animation<double> _midProgressAnimation;
  late Animation<double> _roadProgressAnimation;
  late Animation<double> _treeProgressAnimation;
  late Animation<double> _detailsProgressAnimation;

  late Animation<double> _logoAssemblyAnimation;
  late Animation<double> _brandRevealAnimation;
  late Animation<double> _aiBadgeRevealAnimation;
  late Animation<double> _taglineWord1Animation;
  late Animation<double> _taglineDot1Animation;
  late Animation<double> _taglineWord2Animation;
  late Animation<double> _taglineDot2Animation;
  late Animation<double> _taglineWord3Animation;
  late Animation<double> _ctaEntranceAnimation;

  @override
  void initState() {
    super.initState();
    // 1. Entrance Controller: runs once (2700ms) to settle UI
    _entranceController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2700),
    );

    // 2. Ambient Controller: continuous loop (60s periodic cycle)
    _ambientController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 60),
    );

    // 1. City Environment Stagger: 0ms - 1300ms
    _skylineProgressAnimation = CurvedAnimation(
      parent: _entranceController,
      curve: const Interval(0.00, 0.24, curve: AppAnimations.emphasized),
    );
    _midProgressAnimation = CurvedAnimation(
      parent: _entranceController,
      curve: const Interval(0.07, 0.32, curve: AppAnimations.emphasized),
    );
    _roadProgressAnimation = CurvedAnimation(
      parent: _entranceController,
      curve: const Interval(0.14, 0.40, curve: AppAnimations.emphasized),
    );
    _treeProgressAnimation = CurvedAnimation(
      parent: _entranceController,
      curve: const Interval(0.18, 0.44, curve: AppAnimations.emphasized),
    );
    _detailsProgressAnimation = CurvedAnimation(
      parent: _entranceController,
      curve: const Interval(0.25, 0.48, curve: AppAnimations.emphasized),
    );

    // 3. Logo Entrance: 0.4s - 1.3s (405ms - 1296ms, ~890ms slow premium settle)
    _logoAssemblyAnimation = CurvedAnimation(
      parent: _entranceController,
      curve: const Interval(0.15, 0.48, curve: Curves.easeOutCubic),
    );

    // 4. CIVICFIX Brand Reveal: 1300ms - 1780ms (0.48 - 0.66)
    _brandRevealAnimation = CurvedAnimation(
      parent: _entranceController,
      curve: const Interval(0.48, 0.66, curve: AppAnimations.emphasized),
    );

    // 5. AI Badge Reveal: 1485ms - 1944ms (0.55 - 0.72)
    _aiBadgeRevealAnimation = CurvedAnimation(
      parent: _entranceController,
      curve: const Interval(0.55, 0.72, curve: AppAnimations.emphasized),
    );

    // 6. Tagline Stagger: 1700ms - 2400ms (0.63 - 0.89)
    _taglineWord1Animation = CurvedAnimation(
      parent: _entranceController,
      curve: const Interval(0.63, 0.74, curve: AppAnimations.emphasized),
    );
    _taglineDot1Animation = CurvedAnimation(
      parent: _entranceController,
      curve: const Interval(0.68, 0.78, curve: AppAnimations.emphasized),
    );
    _taglineWord2Animation = CurvedAnimation(
      parent: _entranceController,
      curve: const Interval(0.72, 0.82, curve: AppAnimations.emphasized),
    );
    _taglineDot2Animation = CurvedAnimation(
      parent: _entranceController,
      curve: const Interval(0.76, 0.85, curve: AppAnimations.emphasized),
    );
    _taglineWord3Animation = CurvedAnimation(
      parent: _entranceController,
      curve: const Interval(0.79, 0.89, curve: AppAnimations.emphasized),
    );

    // 7. CTA Entrance: 2180ms - 2650ms (0.81 - 0.98)
    _ctaEntranceAnimation = CurvedAnimation(
      parent: _entranceController,
      curve: const Interval(0.81, 0.98, curve: AppAnimations.emphasized),
    );

    _entranceController.forward();
    if (!isRunningUnderWidgetTest()) {
      _ambientController.repeat();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.of(context).disableAnimations) {
      _entranceController.value = 1.0;
      _ambientController.stop();
    }
  }

  @override
  void dispose() {
    _entranceController.dispose();
    _ambientController.dispose();
    super.dispose();
  }

  /// Calculates a continuous, asynchronous periodic progress (0.0 -> 1.0) with pause duration between loops.
  double _getPeriodicProgress({
    required double controllerValue,
    required double totalLoopSeconds,
    required double periodSeconds,
    required double activeSeconds,
    required double offsetSeconds,
  }) {
    final tElapsed = controllerValue * totalLoopSeconds;
    final tLocal = (tElapsed + offsetSeconds) % periodSeconds;
    if (tLocal < activeSeconds) {
      return (tLocal / activeSeconds).clamp(0.0, 1.0);
    }
    return 0.0;
  }

  void _goToWelcome(BuildContext context) {
    Navigator.of(context).push(slideFadeRoute(const CivicHeroWelcomeScreen()));
  }

  Widget _buildTaglineWord(
    String word,
    Animation<double> animation, {
    bool isHighlighted = false,
  }) {
    return AnimatedBuilder(
      animation: animation,
      builder: (context, _) {
        final opacity = animation.value.clamp(0.0, 1.0);
        final slideY = (1.0 - animation.value) * 10.0;

        return Transform.translate(
          offset: Offset(0, slideY),
          child: Opacity(
            opacity: opacity,
            child: Text(
              word,
              style: AppTextStyles.bodyMedium.copyWith(
                fontSize: 14,
                fontWeight: isHighlighted ? FontWeight.w600 : FontWeight.w500,
                color: isHighlighted
                    ? AppColors.primary
                    : AppColors.textSecondary,
                letterSpacing: 0.3,
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildTaglineDot(Animation<double> animation) {
    return AnimatedBuilder(
      animation: animation,
      builder: (context, _) {
        final opacity = animation.value.clamp(0.0, 1.0);
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6.0),
          child: Opacity(
            opacity: opacity,
            child: Container(
              width: 3.5,
              height: 3.5,
              decoration: BoxDecoration(
                color: AppColors.primary.withValues(alpha: 0.45),
                shape: BoxShape.circle,
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: Stack(
        children: [
          // 1. CITY COMES ALIVE: Layered Vector Skyline Atmosphere & Infinite Living Ambient Leaves/Birds
          Positioned.fill(
            child: AnimatedBuilder(
              animation: Listenable.merge([
                _entranceController,
                _ambientController,
              ]),
              builder: (context, _) {
                return CustomPaint(
                  painter: CivicCityBackgroundPainter(
                    skylineProgress: _skylineProgressAnimation.value,
                    midProgress: _midProgressAnimation.value,
                    roadProgress: _roadProgressAnimation.value,
                    treeProgress: _treeProgressAnimation.value,
                    detailsProgress: _detailsProgressAnimation.value,
                    leaf1Progress: _getPeriodicProgress(
                      controllerValue: _ambientController.value,
                      totalLoopSeconds: 60.0,
                      periodSeconds: 4.0,
                      activeSeconds: 3.2,
                      offsetSeconds: 0.1,
                    ),
                    leaf2Progress: _getPeriodicProgress(
                      controllerValue: _ambientController.value,
                      totalLoopSeconds: 60.0,
                      periodSeconds: 5.0,
                      activeSeconds: 4.0,
                      offsetSeconds: 3.5,
                    ),
                    leaf3Progress: _getPeriodicProgress(
                      controllerValue: _ambientController.value,
                      totalLoopSeconds: 60.0,
                      periodSeconds: 6.0,
                      activeSeconds: 4.8,
                      offsetSeconds: 3.2,
                    ),
                    leaf4Progress: _getPeriodicProgress(
                      controllerValue: _ambientController.value,
                      totalLoopSeconds: 60.0,
                      periodSeconds: 4.0,
                      activeSeconds: 3.2,
                      offsetSeconds: 3.2,
                    ),
                    bird1Progress: _getPeriodicProgress(
                      controllerValue: _ambientController.value,
                      totalLoopSeconds: 60.0,
                      periodSeconds: 7.5,
                      activeSeconds: 6.0,
                      offsetSeconds: 7.2,
                    ),
                    bird2Progress: _getPeriodicProgress(
                      controllerValue: _ambientController.value,
                      totalLoopSeconds: 60.0,
                      periodSeconds: 10.0,
                      activeSeconds: 7.5,
                      offsetSeconds: 6.5,
                    ),
                    primaryColor: AppColors.primary,
                  ),
                );
              },
            ),
          ),

          // 2. Foreground Hero Content & Actions (Responsive Layout)
          SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final availableHeight = constraints.maxHeight;
                final availableWidth = constraints.maxWidth;

                // Responsive vertical spacing:
                // - Reduces excessive empty space above logo while keeping comfortable breathing room below status bar
                // - Elevates Get Started button clearly above Android navigation bar
                final topSpacing = (availableHeight * 0.065).clamp(20.0, 54.0);
                final bottomSpacing = (availableHeight * 0.055).clamp(
                  28.0,
                  48.0,
                );
                final horizontalPadding = (availableWidth * 0.07).clamp(
                  20.0,
                  32.0,
                );

                return SingleChildScrollView(
                  physics: const ClampingScrollPhysics(),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: availableHeight,
                      minWidth: availableWidth,
                    ),
                    child: IntrinsicHeight(
                      child: Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: horizontalPadding,
                        ),
                        child: Column(
                          children: [
                            SizedBox(height: topSpacing),

                            // LOGO HERO (Enlarged C-Emblem with existing natural checkmark asset)
                            AnimatedBuilder(
                              animation: _entranceController,
                              builder: (context, child) {
                                final progress = _logoAssemblyAnimation.value;
                                final opacity = progress.clamp(0.0, 1.0);
                                final scale = 0.88 + (0.12 * progress);
                                final slideY = -(1.0 - progress) * 38.0;

                                return Transform.translate(
                                  offset: Offset(0, slideY),
                                  child: Transform.scale(
                                    scale: scale,
                                    child: Opacity(
                                      opacity: opacity,
                                      child: child,
                                    ),
                                  ),
                                );
                              },
                              child: SizedBox(
                                width: 105.0,
                                height: 108.0,
                                child: ClipRect(
                                  child: OverflowBox(
                                    maxWidth: 265.5,
                                    maxHeight: 266.46,
                                    alignment: Alignment.topLeft,
                                    child: Transform.translate(
                                      offset: const Offset(-81.66, -44.22),
                                      child: Image.asset(
                                        'assets/images/logo.png',
                                        width: 265.5,
                                        height: 266.46,
                                        fit: BoxFit.fill,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),

                            const SizedBox(height: 14),

                            // CIVICFIX BRAND REVEAL & AI BADGE
                            AnimatedBuilder(
                              animation: _entranceController,
                              builder: (context, child) {
                                final progress = _brandRevealAnimation.value;
                                final opacity = progress.clamp(0.0, 1.0);
                                final slideY = (1.0 - progress) * 16.0;

                                return Transform.translate(
                                  offset: Offset(0, slideY),
                                  child: Opacity(
                                    opacity: opacity,
                                    child: child,
                                  ),
                                );
                              },
                              child: Text.rich(
                                TextSpan(
                                  children: [
                                    TextSpan(
                                      text: 'CIVIC',
                                      style: AppTextStyles.hero.copyWith(
                                        fontSize: 31,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: 2.0,
                                        color: AppColors.textPrimary,
                                      ),
                                    ),
                                    TextSpan(
                                      text: 'FIX',
                                      style: AppTextStyles.hero.copyWith(
                                        fontSize: 31,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: 2.0,
                                        color: AppColors.primary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),

                            const SizedBox(height: 5),

                            // AI BADGE REVEAL
                            AnimatedBuilder(
                              animation: _entranceController,
                              builder: (context, child) {
                                final progress = _aiBadgeRevealAnimation.value;
                                final opacity = progress.clamp(0.0, 1.0);
                                final slideY = (1.0 - progress) * 10.0;

                                return Transform.translate(
                                  offset: Offset(0, slideY),
                                  child: Opacity(
                                    opacity: opacity,
                                    child: child,
                                  ),
                                );
                              },
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    width: 26,
                                    height: 1.5,
                                    decoration: BoxDecoration(
                                      color: AppColors.primary.withValues(
                                        alpha: 0.35,
                                      ),
                                      borderRadius: BorderRadius.circular(1),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    'AI',
                                    style: AppTextStyles.labelLarge.copyWith(
                                      color: AppColors.primary,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: 2.5,
                                      fontSize: 13,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Container(
                                    width: 26,
                                    height: 1.5,
                                    decoration: BoxDecoration(
                                      color: AppColors.primary.withValues(
                                        alpha: 0.35,
                                      ),
                                      borderRadius: BorderRadius.circular(1),
                                    ),
                                  ),
                                ],
                              ),
                            ),

                            const SizedBox(height: 14),

                            // TAGLINE STAGGER: Report. • Detect. • Resolve.
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  _buildTaglineWord(
                                    'Report.',
                                    _taglineWord1Animation,
                                  ),
                                  _buildTaglineDot(_taglineDot1Animation),
                                  _buildTaglineWord(
                                    'Detect.',
                                    _taglineWord2Animation,
                                  ),
                                  _buildTaglineDot(_taglineDot2Animation),
                                  _buildTaglineWord(
                                    'Resolve.',
                                    _taglineWord3Animation,
                                    isHighlighted: true,
                                  ),
                                ],
                              ),
                            ),

                            const Spacer(),

                            // CTA ENTRANCE: Get Started
                            AnimatedBuilder(
                              animation: _entranceController,
                              builder: (context, child) {
                                final progress = _ctaEntranceAnimation.value;
                                final opacity = progress.clamp(0.0, 1.0);
                                final slideY = (1.0 - progress) * 20.0;

                                return Transform.translate(
                                  offset: Offset(0, slideY),
                                  child: Opacity(
                                    opacity: opacity,
                                    child: child,
                                  ),
                                );
                              },
                              child: CivicButton(
                                key: const ValueKey('splash_get_started_btn'),
                                text: 'Get Started',
                                variant: CivicButtonVariant.primary,
                                size: CivicButtonSize.large,
                                fullWidth: true,
                                onPressed: () => _goToWelcome(context),
                              ),
                            ),

                            SizedBox(height: bottomSpacing),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

// ================= MULTI-DIRECTIONAL AMBIENT LEAVES PAINTER =================

/// Renders 14 naturally staggered, multi-directional organic leaves drifting in an ambient breeze.
/// Supports varied natural trajectories (top->bottom, top-left->bottom-right, top-right->bottom-left,
/// left->right, right->left, and harmonic curved paths) with infinite seamless looping.
class CivicSubtleLeavesPainter extends CustomPainter {
  CivicSubtleLeavesPainter({required this.progress});

  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;

    final w = size.width;
    final h = size.height;
    final sec = progress * 60.0;

    // 1. Top -> Bottom: Left-mid steady descent
    _drawDriftingLeaf(
      canvas: canvas,
      w: w,
      h: h,
      startX: w * 0.28,
      startY: -20.0,
      driftX: 35.0,
      driftY: h + 50.0,
      periodSec: 15.0,
      ambientSec: sec,
      offsetSec: 0.0,
      leafSize: 1.15,
      swayFreq: 3.2,
      swayAmp: 20.0,
      baseRot: 0.2,
      color: const Color(0xFF16A34A),
    );

    // 2. Top-Left -> Bottom-Right: Wide diagonal drift
    _drawDriftingLeaf(
      canvas: canvas,
      w: w,
      h: h,
      startX: w * 0.06,
      startY: -22.0,
      driftX: w * 0.55,
      driftY: h + 50.0,
      periodSec: 16.0,
      ambientSec: sec,
      offsetSec: 2.6,
      leafSize: 1.10,
      swayFreq: 3.0,
      swayAmp: 18.0,
      baseRot: 0.6,
      color: const Color(0xFF22C55E),
    );

    // 3. Top-Right -> Bottom-Left: Opposite diagonal sweep
    _drawDriftingLeaf(
      canvas: canvas,
      w: w,
      h: h,
      startX: w * 0.94,
      startY: -20.0,
      driftX: -w * 0.58,
      driftY: h + 50.0,
      periodSec: 16.5,
      ambientSec: sec,
      offsetSec: 5.0,
      leafSize: 1.25,
      swayFreq: 3.1,
      swayAmp: -22.0,
      baseRot: -0.6,
      color: const Color(0xFF15803D),
    );

    // 4. Top -> Bottom: Right flank steady descent
    _drawDriftingLeaf(
      canvas: canvas,
      w: w,
      h: h,
      startX: w * 0.72,
      startY: -25.0,
      driftX: -28.0,
      driftY: h + 60.0,
      periodSec: 18.0,
      ambientSec: sec,
      offsetSec: 7.4,
      leafSize: 1.20,
      swayFreq: 2.8,
      swayAmp: 24.0,
      baseRot: -0.3,
      color: const Color(0xFF15803D),
    );

    // 5. Left -> Right: Upper sky cross breeze with slight downward drift
    _drawDriftingLeaf(
      canvas: canvas,
      w: w,
      h: h,
      startX: -25.0,
      startY: h * 0.16,
      driftX: w + 50.0,
      driftY: h * 0.35,
      periodSec: 17.0,
      ambientSec: sec,
      offsetSec: 9.8,
      leafSize: 0.90,
      swayFreq: 3.3,
      swayAmp: 26.0,
      baseRot: 1.1,
      color: const Color(0xFF22C55E),
    );

    // 6. Top-Left -> Bottom-Right: Mid-screen angle
    _drawDriftingLeaf(
      canvas: canvas,
      w: w,
      h: h,
      startX: w * 0.18,
      startY: -25.0,
      driftX: w * 0.65,
      driftY: h + 55.0,
      periodSec: 19.5,
      ambientSec: sec,
      offsetSec: 12.2,
      leafSize: 0.95,
      swayFreq: 2.6,
      swayAmp: 22.0,
      baseRot: 0.7,
      color: const Color(0xFF16A34A),
    );

    // 7. Right -> Left: Mid-altitude cross breeze with downward drift
    _drawDriftingLeaf(
      canvas: canvas,
      w: w,
      h: h,
      startX: w + 25.0,
      startY: h * 0.28,
      driftX: -(w + 50.0),
      driftY: h * 0.38,
      periodSec: 19.0,
      ambientSec: sec,
      offsetSec: 14.6,
      leafSize: 1.15,
      swayFreq: 2.7,
      swayAmp: -28.0,
      baseRot: -1.1,
      color: const Color(0xFF15803D),
    );

    // 8. Top-Right -> Bottom-Left: Upper flank descent
    _drawDriftingLeaf(
      canvas: canvas,
      w: w,
      h: h,
      startX: w * 0.82,
      startY: -25.0,
      driftX: -w * 0.50,
      driftY: h + 55.0,
      periodSec: 17.5,
      ambientSec: sec,
      offsetSec: 17.0,
      leafSize: 1.05,
      swayFreq: 2.9,
      swayAmp: -25.0,
      baseRot: -0.5,
      color: const Color(0xFF10B981),
    );

    // 9. Curved harmonic path: Left flank looping sweep
    _drawDriftingLeaf(
      canvas: canvas,
      w: w,
      h: h,
      startX: w * 0.10,
      startY: h * 0.08,
      driftX: w * 0.38,
      driftY: h * 0.75,
      periodSec: 20.0,
      ambientSec: sec,
      offsetSec: 19.5,
      leafSize: 1.30,
      swayFreq: 4.2,
      swayAmp: 38.0,
      baseRot: 0.3,
      color: const Color(0xFF22C55E),
    );

    // 10. Top -> Bottom: Center delicate flutter
    _drawDriftingLeaf(
      canvas: canvas,
      w: w,
      h: h,
      startX: w * 0.52,
      startY: -15.0,
      driftX: 12.0,
      driftY: h + 40.0,
      periodSec: 21.0,
      ambientSec: sec,
      offsetSec: 22.0,
      leafSize: 0.85,
      swayFreq: 3.5,
      swayAmp: 28.0,
      baseRot: 0.4,
      color: const Color(0xFF10B981),
    );

    // 11. Left -> Right: Lower screen breeze
    _drawDriftingLeaf(
      canvas: canvas,
      w: w,
      h: h,
      startX: -20.0,
      startY: h * 0.58,
      driftX: w + 40.0,
      driftY: h * 0.28,
      periodSec: 18.5,
      ambientSec: sec,
      offsetSec: 24.5,
      leafSize: 1.00,
      swayFreq: 3.0,
      swayAmp: -22.0,
      baseRot: 1.0,
      color: const Color(0xFF16A34A),
    );

    // 12. Right -> Left: Lower altitude breeze
    _drawDriftingLeaf(
      canvas: canvas,
      w: w,
      h: h,
      startX: w + 20.0,
      startY: h * 0.65,
      driftX: -(w + 40.0),
      driftY: h * 0.28,
      periodSec: 15.5,
      ambientSec: sec,
      offsetSec: 27.0,
      leafSize: 0.95,
      swayFreq: 3.2,
      swayAmp: 20.0,
      baseRot: -1.0,
      color: const Color(0xFF10B981),
    );

    // 13. Curved harmonic path: Right flank inward curve
    _drawDriftingLeaf(
      canvas: canvas,
      w: w,
      h: h,
      startX: w * 0.88,
      startY: h * 0.12,
      driftX: -w * 0.42,
      driftY: h * 0.70,
      periodSec: 22.0,
      ambientSec: sec,
      offsetSec: 29.5,
      leafSize: 1.05,
      swayFreq: 3.8,
      swayAmp: -36.0,
      baseRot: -0.3,
      color: const Color(0xFF16A34A),
    );

    // 14. Top -> Bottom: Slow graceful center-right descent
    _drawDriftingLeaf(
      canvas: canvas,
      w: w,
      h: h,
      startX: w * 0.64,
      startY: -20.0,
      driftX: 18.0,
      driftY: h + 45.0,
      periodSec: 14.5,
      ambientSec: sec,
      offsetSec: 32.0,
      leafSize: 1.15,
      swayFreq: 4.0,
      swayAmp: 32.0,
      baseRot: 0.1,
      color: const Color(0xFF15803D),
    );
  }

  void _drawDriftingLeaf({
    required Canvas canvas,
    required double w,
    required double h,
    required double startX,
    required double startY,
    required double driftX,
    required double driftY,
    required double periodSec,
    required double ambientSec,
    required double offsetSec,
    required double leafSize,
    required double swayFreq,
    required double swayAmp,
    required double baseRot,
    required Color color,
  }) {
    final t = ((ambientSec + offsetSec) % periodSec) / periodSec;
    final progressX = startX + (t * driftX);
    final progressY = startY + (t * driftY);

    final sway = math.sin(t * math.pi * swayFreq) * swayAmp;
    final x = (progressX + sway) % (w + 60.0) - 30.0;
    final y = progressY % (h + 60.0) - 30.0;

    final rotation = baseRot + math.sin(t * math.pi * (swayFreq * 0.8)) * 0.55;
    final alpha =
        (t < 0.08 ? (t / 0.08) : (t > 0.92 ? ((1.0 - t) / 0.08) : 1.0)) * 0.75;

    if (alpha <= 0.01) return;

    final leafPaint = Paint()
      ..color = color.withValues(alpha: alpha.clamp(0.0, 1.0))
      ..style = PaintingStyle.fill;

    final veinPaint = Paint()
      ..color = const Color(
        0xFF0F291E,
      ).withValues(alpha: (alpha * 0.60).clamp(0.0, 1.0))
      ..strokeWidth = 0.8
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    canvas.save();
    canvas.translate(x, y);
    canvas.rotate(rotation);
    canvas.scale(leafSize);

    final path = Path()
      ..moveTo(0, -6.5)
      ..cubicTo(4.0, -2.5, 3.8, 3.5, 0.9, 6.2)
      ..quadraticBezierTo(0, 7.0, -0.9, 6.2)
      ..cubicTo(-3.8, 3.5, -4.0, -2.5, 0, -6.5);

    canvas.drawPath(path, leafPaint);
    canvas.drawLine(const Offset(0, -5.0), const Offset(0, 5.0), veinPaint);

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant CivicSubtleLeavesPainter oldDelegate) {
    return oldDelegate.progress != progress;
  }
}

// ================= LOGIN / REGISTER SCREEN (REAL) =================
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen>
    with SingleTickerProviderStateMixin {
  late AnimationController _ambientController;

  bool _isRegisterMode = false;
  bool _loading = false;
  bool _openingOfficerPortal = false;
  bool _obscurePassword = true;
  String? _errorText;

  final _nameController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _ambientController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 60),
    );
    if (!isRunningUnderWidgetTest()) {
      _ambientController.repeat();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.of(context).disableAnimations) {
      _ambientController.stop();
    }
  }

  @override
  void dispose() {
    _ambientController.dispose();
    _nameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final email = _emailController.text.trim();
    final password = _passwordController.text;
    final name = _nameController.text.trim();

    if (email.isEmpty ||
        password.isEmpty ||
        (_isRegisterMode && name.isEmpty)) {
      setState(() => _errorText = 'Please fill in all fields.');
      return;
    }

    setState(() {
      _loading = true;
      _errorText = null;
    });

    try {
      if (_isRegisterMode) {
        await ApiService.register(name: name, email: email, password: password);
      } else {
        await ApiService.login(email: email, password: password);
      }
      if (!mounted) return;
      Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => OtpVerificationScreen(email: email)),
      );
    } catch (e) {
      setState(() {
        _errorText = ApiService.sanitizeErrorMessage(
          e,
          'Login failed. Please check your credentials and connection.',
        );
      });
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _goToHome(BuildContext context) {
    Navigator.of(
      context,
    ).pushReplacement(MaterialPageRoute(builder: (_) => const HomeScreen()));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      resizeToAvoidBottomInset: true,
      body: Stack(
        children: [
          // 1. FULL-SCREEN REALISTIC NATURE + CLEAN WATER BACKGROUND IMAGE
          Positioned.fill(
            child: Image.asset(
              'assets/images/login_bg.png',
              fit: BoxFit.cover,
              alignment: Alignment.center,
            ),
          ),

          // 2. READABILITY OVERLAY (Subtle gradient keeping nature background visible and bright)
          Positioned.fill(
            child: Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.white.withValues(alpha: 0.20),
                    Colors.white.withValues(alpha: 0.10),
                    Colors.white.withValues(alpha: 0.25),
                    Colors.white.withValues(alpha: 0.50),
                  ],
                  stops: const [0.0, 0.30, 0.65, 1.0],
                ),
              ),
            ),
          ),

          // 3. OPTIONAL SUBTLE DRIFTING LEAVES AMBIENT LAYER
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedBuilder(
                animation: _ambientController,
                builder: (context, _) {
                  return CustomPaint(
                    painter: CivicSubtleLeavesPainter(
                      progress: _ambientController.value,
                    ),
                  );
                },
              ),
            ),
          ),

          // 4. FOREGROUND SCROLLABLE LOGIN UI
          SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(
                  horizontal: 24.0,
                  vertical: 16.0,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // LOGO EMBLEM HERO
                    SizedBox(
                      width: 68.0,
                      height: 70.0,
                      child: ClipRect(
                        child: OverflowBox(
                          maxWidth: 172.0,
                          maxHeight: 172.6,
                          alignment: Alignment.topLeft,
                          child: Transform.translate(
                            offset: const Offset(-53.0, -28.7),
                            child: Image.asset(
                              'assets/images/logo.png',
                              width: 172.0,
                              height: 172.6,
                              fit: BoxFit.fill,
                            ),
                          ),
                        ),
                      ),
                    ),

                    const SizedBox(height: 6),

                    // BRAND NAME & AI BADGE
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(
                                text: 'CIVIC',
                                style: AppTextStyles.headingMedium.copyWith(
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 1.5,
                                  color: AppColors.textPrimary,
                                  fontSize: 22,
                                ),
                              ),
                              TextSpan(
                                text: 'FIX',
                                style: AppTextStyles.headingMedium.copyWith(
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 1.5,
                                  color: AppColors.primary,
                                  fontSize: 22,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6.0,
                            vertical: 2.0,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.primary.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(
                              color: AppColors.primary.withValues(alpha: 0.35),
                              width: 0.8,
                            ),
                          ),
                          child: Text(
                            'AI',
                            style: AppTextStyles.labelMedium.copyWith(
                              color: AppColors.primary,
                              fontWeight: FontWeight.w700,
                              fontSize: 10,
                              letterSpacing: 1.0,
                            ),
                          ),
                        ),
                      ],
                    ),

                    const SizedBox(height: 8),

                    // CIVICFIX AI VISION: REPORT -> DETECT -> RESOLVE
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12.0,
                        vertical: 5.0,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.88),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: AppColors.primary.withValues(alpha: 0.20),
                          width: 0.8,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.04),
                            blurRadius: 8,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _buildVisionItem(
                            icon: Icons.camera_alt_outlined,
                            label: 'Report',
                            color: AppColors.textSecondary,
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6.0,
                            ),
                            child: Icon(
                              Icons.arrow_forward_rounded,
                              size: 11,
                              color: AppColors.textMuted,
                            ),
                          ),
                          _buildVisionItem(
                            icon: Icons.auto_awesome_outlined,
                            label: 'Detect',
                            color: AppColors.textSecondary,
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6.0,
                            ),
                            child: Icon(
                              Icons.arrow_forward_rounded,
                              size: 11,
                              color: AppColors.textMuted,
                            ),
                          ),
                          _buildVisionItem(
                            icon: Icons.check_circle_outline_rounded,
                            label: 'Resolve',
                            color: AppColors.primary,
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 4),

                    // VISION TAGLINE & SUBTITLE
                    Text(
                      'Report. Detect. Resolve.',
                      style: AppTextStyles.caption.copyWith(
                        color: AppColors.textPrimary,
                        fontWeight: FontWeight.w600,
                        fontSize: 11.5,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Building cleaner, safer and smarter cities.',
                      style: AppTextStyles.caption.copyWith(
                        color: AppColors.textSecondary,
                        fontSize: 10.5,
                      ),
                    ),

                    const SizedBox(height: 12),

                    // SEMI-TRANSPARENT LOGIN CARD CONTAINER
                    Container(
                      width: double.infinity,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.92),
                        borderRadius: BorderRadius.circular(22),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.80),
                          width: 1.2,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.08),
                            blurRadius: 20,
                            offset: const Offset(0, 6),
                          ),
                          BoxShadow(
                            color: AppColors.primary.withValues(alpha: 0.05),
                            blurRadius: 10,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 22.0,
                        vertical: 20.0,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _isRegisterMode
                                ? 'Create Account'
                                : 'Welcome Back!',
                            style: AppTextStyles.headingLarge.copyWith(
                              fontSize: 22,
                              fontWeight: FontWeight.w800,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            _isRegisterMode
                                ? 'Sign up to start reporting issues'
                                : 'Login to continue',
                            style: AppTextStyles.bodySecondary.copyWith(
                              fontSize: 13,
                              color: AppColors.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 18),

                          if (_isRegisterMode) ...[
                            _buildTextField(
                              controller: _nameController,
                              label: 'Full Name',
                              icon: Icons.person_outline_rounded,
                            ),
                            const SizedBox(height: 12),
                          ],
                          _buildTextField(
                            controller: _emailController,
                            label: 'Email',
                            icon: Icons.email_outlined,
                            keyboardType: TextInputType.emailAddress,
                          ),
                          const SizedBox(height: 12),
                          _buildTextField(
                            controller: _passwordController,
                            label: 'Password',
                            icon: Icons.lock_outline_rounded,
                            obscureText: _obscurePassword,
                            suffixIcon: IconButton(
                              icon: Icon(
                                _obscurePassword
                                    ? Icons.visibility_outlined
                                    : Icons.visibility_off_outlined,
                                size: 18,
                                color: AppColors.textMuted,
                              ),
                              onPressed: () => setState(
                                () => _obscurePassword = !_obscurePassword,
                              ),
                            ),
                          ),
                          if (!_isRegisterMode)
                            Align(
                              alignment: Alignment.centerRight,
                              child: TextButton(
                                onPressed: _loading
                                    ? null
                                    : () => Navigator.of(context).push(
                                        MaterialPageRoute(
                                          builder: (_) =>
                                              const ForgotPasswordScreen(),
                                        ),
                                      ),
                                style: TextButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 0,
                                    vertical: 4,
                                  ),
                                  tapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                ),
                                child: Text(
                                  'Forgot Password?',
                                  style: AppTextStyles.labelMedium.copyWith(
                                    color: AppColors.primary,
                                    fontWeight: FontWeight.w600,
                                    fontSize: 12,
                                  ),
                                ),
                              ),
                            ),

                          if (_errorText != null) ...[
                            const SizedBox(height: 10),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 8,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.errorContainer,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: AppColors.error.withValues(alpha: 0.3),
                                ),
                              ),
                              child: Row(
                                children: [
                                  const Icon(
                                    Icons.error_outline,
                                    size: 16,
                                    color: AppColors.error,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      _errorText!,
                                      style: AppTextStyles.caption.copyWith(
                                        color: AppColors.textOnError,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],

                          const SizedBox(height: 16),

                          CivicButton(
                            text: _isRegisterMode ? 'Register' : 'Login',
                            isLoading: _loading,
                            onPressed: _loading ? null : _submit,
                            variant: CivicButtonVariant.primary,
                            size: CivicButtonSize.large,
                            fullWidth: true,
                          ),

                          const SizedBox(height: 10),

                          Center(
                            child: TextButton(
                              onPressed: _loading
                                  ? null
                                  : () => setState(() {
                                      _isRegisterMode = !_isRegisterMode;
                                      _errorText = null;
                                    }),
                              style: TextButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 4,
                                ),
                              ),
                              child: Text(
                                _isRegisterMode
                                    ? 'Already have an account? Login'
                                    : "Don't have an account? Register",
                                style: AppTextStyles.labelMedium.copyWith(
                                  color: AppColors.primary,
                                  fontWeight: FontWeight.w600,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                          ),

                          Center(
                            child: TextButton(
                              onPressed: _loading
                                  ? null
                                  : () => _goToHome(context),
                              style: TextButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 2,
                                ),
                              ),
                              child: Text(
                                'Continue as Guest',
                                style: AppTextStyles.bodySecondary.copyWith(
                                  color: AppColors.textSecondary,
                                  fontWeight: FontWeight.w500,
                                  fontSize: 12.5,
                                ),
                              ),
                            ),
                          ),

                          // ==================================================
                          // AUTHORIZED OFFICER / MUNICIPAL REVIEWER ENTRY
                          // ==================================================
                          const SizedBox(height: 14),
                          OfficerAccessButton(
                            onPressed: (_loading || _openingOfficerPortal)
                                ? null
                                : _openOfficerPortal,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _openOfficerPortal() {
    if (_openingOfficerPortal || _loading) return;
    setState(() => _openingOfficerPortal = true);

    Navigator.of(context)
        .push(
          PageRouteBuilder<void>(
            transitionDuration: const Duration(milliseconds: 300),
            pageBuilder: (_, _, _) => OperationalPortalOpeningSplash(
              onComplete: (splashContext) {
                Navigator.of(splashContext).pushReplacement(
                  PageRouteBuilder<void>(
                    transitionDuration: const Duration(milliseconds: 400),
                    pageBuilder: (_, _, _) => const OfficerLoginScreen(),
                    transitionsBuilder: (_, animation, _, child) =>
                        FadeTransition(opacity: animation, child: child),
                  ),
                );
              },
            ),
            transitionsBuilder: (_, animation, _, child) =>
                FadeTransition(opacity: animation, child: child),
          ),
        )
        .then((_) {
          if (mounted) {
            setState(() => _openingOfficerPortal = false);
          }
        });
  }

  Widget _buildVisionItem({
    required IconData icon,
    required String label,
    required Color color,
  }) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 13, color: color),
        const SizedBox(width: 4),
        Text(
          label,
          style: AppTextStyles.caption.copyWith(
            color: color,
            fontWeight: FontWeight.w600,
            fontSize: 11,
          ),
        ),
      ],
    );
  }

  Widget _buildTextField({
    required TextEditingController controller,
    required String label,
    required IconData icon,
    bool obscureText = false,
    TextInputType? keyboardType,
    Widget? suffixIcon,
  }) {
    return TextField(
      controller: controller,
      obscureText: obscureText,
      keyboardType: keyboardType,
      style: AppTextStyles.bodyLarge,
      decoration: InputDecoration(
        labelText: label,
        labelStyle: AppTextStyles.bodyMedium.copyWith(
          color: AppColors.textSecondary,
        ),
        prefixIcon: Icon(
          icon,
          color: AppColors.primary.withValues(alpha: 0.80),
          size: 20,
        ),
        suffixIcon: suffixIcon,
        filled: true,
        fillColor: AppColors.surfaceSubdued,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 14,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: AppColors.border, width: 1.0),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: AppColors.border, width: 1.0),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: AppColors.primary, width: 1.5),
        ),
      ),
    );
  }
}

// ================= FORGOT PASSWORD =================
class ForgotPasswordScreen extends StatefulWidget {
  const ForgotPasswordScreen({super.key});

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  final _emailController = TextEditingController();
  final _otpController = TextEditingController();
  final _newPasswordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();

  int _step = 0;
  bool _loading = false;
  String? _resetToken;
  String? _errorText;
  String? _infoText;

  @override
  void dispose() {
    _emailController.dispose();
    _otpController.dispose();
    _newPasswordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  Future<void> _sendOtp() async {
    final email = _emailController.text.trim();
    if (email.isEmpty || !email.contains('@')) {
      setState(() => _errorText = 'Enter your registered email address.');
      return;
    }
    setState(() {
      _loading = true;
      _errorText = null;
      _infoText = null;
    });
    try {
      final message = await ApiService.forgotPassword(email: email);
      if (!mounted) return;
      setState(() {
        _step = 1;
        _infoText = message;
      });
    } catch (e) {
      setState(() => _errorText = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _verifyOtp() async {
    final otp = _otpController.text.trim();
    if (!RegExp(r'^\d{6}$').hasMatch(otp)) {
      setState(() => _errorText = 'Enter the 6-digit code from your email.');
      return;
    }
    setState(() {
      _loading = true;
      _errorText = null;
      _infoText = null;
    });
    try {
      final token = await ApiService.verifyPasswordResetOtp(
        email: _emailController.text.trim(),
        otp: otp,
      );
      if (!mounted) return;
      setState(() {
        _resetToken = token;
        _step = 2;
      });
    } catch (e) {
      setState(
        () => _errorText = ApiService.sanitizeErrorMessage(
          e,
          'Could not verify password reset code.',
        ),
      );
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _setNewPassword() async {
    final password = _newPasswordController.text;
    if (password.length < 8) {
      setState(
        () => _errorText = 'Password must be at least 8 characters long.',
      );
      return;
    }
    if (password != _confirmPasswordController.text) {
      setState(() => _errorText = 'Passwords do not match.');
      return;
    }
    if (_resetToken == null) {
      setState(
        () => _errorText =
            'Your reset session expired. Please request a new code.',
      );
      return;
    }
    setState(() {
      _loading = true;
      _errorText = null;
    });
    try {
      final message = await ApiService.resetPassword(
        email: _emailController.text.trim(),
        resetToken: _resetToken!,
        newPassword: password,
      );
      if (!mounted) return;
      setState(() {
        _step = 3;
        _infoText = message;
      });
    } catch (e) {
      setState(
        () => _errorText = ApiService.sanitizeErrorMessage(
          e,
          'Could not reset password.',
        ),
      );
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final titles = [
      'Reset Password',
      'Verify Reset Code',
      'Choose New Password',
      'Password Updated',
    ];
    final subtitles = [
      'Enter your email and we will send a reset code.',
      'Enter the 6-digit code sent to your email.',
      'Use at least 8 characters for your new password.',
      'Your password has been changed successfully.',
    ];
    return Scaffold(
      backgroundColor: kBackground,
      appBar: AppBar(
        backgroundColor: kBackground,
        elevation: 0,
        iconTheme: const IconThemeData(color: kTextDark),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 24),
              Icon(
                _step == 3
                    ? Icons.check_circle_outline
                    : Icons.lock_reset_outlined,
                color: kPrimaryGreen,
                size: 54,
              ),
              const SizedBox(height: 18),
              Text(
                titles[_step],
                style: const TextStyle(
                  fontSize: 26,
                  fontWeight: FontWeight.w800,
                  color: kTextDark,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                subtitles[_step],
                style: const TextStyle(fontSize: 15, color: kTextGrey),
              ),
              const SizedBox(height: 30),
              if (_step == 0) _emailField(),
              if (_step == 1) _otpField(),
              if (_step == 2) ...[
                _passwordField(_newPasswordController, 'New Password'),
                const SizedBox(height: 14),
                _passwordField(_confirmPasswordController, 'Confirm Password'),
              ],
              if (_infoText != null) ...[
                const SizedBox(height: 14),
                Text(
                  _infoText!,
                  style: const TextStyle(color: kPrimaryGreen, fontSize: 13),
                ),
              ],
              if (_errorText != null) ...[
                const SizedBox(height: 14),
                Text(
                  _errorText!,
                  style: const TextStyle(color: Colors.red, fontSize: 13),
                ),
              ],
              const SizedBox(height: 24),
              SizedBox(
                width: double.infinity,
                height: 52,
                child: ElevatedButton(
                  onPressed: _loading || _step == 3
                      ? (_step == 3
                            ? () => Navigator.of(
                                context,
                              ).popUntil((route) => route.isFirst)
                            : null)
                      : (_step == 0
                            ? _sendOtp
                            : _step == 1
                            ? _verifyOtp
                            : _setNewPassword),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: kPrimaryGreen,
                    foregroundColor: Colors.white,
                    disabledBackgroundColor: kPrimaryGreen.withOpacity(0.6),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                    elevation: 0,
                  ),
                  child: _loading
                      ? const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(
                            color: Colors.white,
                            strokeWidth: 2.5,
                          ),
                        )
                      : Text(
                          _step == 0
                              ? 'Send Reset Code'
                              : _step == 1
                              ? 'Verify Code'
                              : _step == 2
                              ? 'Update Password'
                              : 'Back to Login',
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                ),
              ),
              if (_step == 1)
                Center(
                  child: TextButton(
                    onPressed: _loading ? null : _sendOtp,
                    child: const Text(
                      'Resend code',
                      style: TextStyle(
                        color: kPrimaryGreen,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _emailField() => TextField(
    controller: _emailController,
    keyboardType: TextInputType.emailAddress,
    decoration: _decoration('Email', Icons.email_outlined),
  );

  Widget _otpField() => TextField(
    controller: _otpController,
    keyboardType: TextInputType.number,
    maxLength: 6,
    decoration: _decoration('6-digit reset code', Icons.pin_outlined),
  );

  Widget _passwordField(TextEditingController controller, String label) =>
      TextField(
        controller: controller,
        obscureText: true,
        decoration: _decoration(label, Icons.lock_outline),
      );

  InputDecoration _decoration(String label, IconData icon) => InputDecoration(
    labelText: label,
    prefixIcon: Icon(icon, color: kTextGrey),
    filled: true,
    fillColor: Colors.white,
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide.none,
    ),
  );
}

// ================= OTP VERIFICATION SCREEN =================
class OtpVerificationScreen extends StatefulWidget {
  final String email;
  const OtpVerificationScreen({super.key, required this.email});

  @override
  State<OtpVerificationScreen> createState() => _OtpVerificationScreenState();
}

class _OtpVerificationScreenState extends State<OtpVerificationScreen> {
  final _otpController = TextEditingController();
  bool _loading = false;
  bool _resending = false;
  String? _errorText;
  String? _infoText;

  @override
  void dispose() {
    _otpController.dispose();
    super.dispose();
  }

  Future<void> _verify() async {
    final otp = _otpController.text.trim();
    if (otp.length != 6) {
      setState(() => _errorText = 'Please enter the 6-digit code.');
      return;
    }

    setState(() {
      _loading = true;
      _errorText = null;
      _infoText = null;
    });

    try {
      await ApiService.verifyOtp(email: widget.email, otp: otp);

      // Asynchronous background FCM registration without blocking user entry to HomeScreen
      unawaited(() async {
        try {
          final messaging = FirebaseMessaging.instance;
          await messaging.requestPermission();
          final fcmToken = await messaging.getToken();
          if (fcmToken != null) {
            await ApiService.registerFcmToken(fcmToken);
          }
        } catch (_) {}
      }());

      if (!mounted) return;
      Navigator.of(
        context,
      ).pushReplacement(MaterialPageRoute(builder: (_) => const HomeScreen()));
    } catch (e) {
      setState(() {
        _errorText = ApiService.sanitizeErrorMessage(
          e,
          'OTP verification failed. Please try again.',
        );
      });
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _resend() async {
    setState(() {
      _resending = true;
      _errorText = null;
      _infoText = null;
    });
    try {
      final message = await ApiService.resendOtp(email: widget.email);
      setState(() => _infoText = message);
    } catch (e) {
      setState(() {
        _errorText = ApiService.sanitizeErrorMessage(
          e,
          'Could not resend OTP. Please try again.',
        );
      });
    } finally {
      if (mounted) setState(() => _resending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: kBackground,
        elevation: 0,
        iconTheme: const IconThemeData(color: kTextDark),
      ),
      backgroundColor: kBackground,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 28.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(
                Icons.mark_email_read_outlined,
                color: kPrimaryGreen,
                size: 54,
              ),
              const SizedBox(height: 20),
              const Text(
                'Verify Your Email',
                style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w800,
                  color: kTextDark,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Enter the 6-digit code sent to\n${widget.email}',
                style: const TextStyle(fontSize: 14, color: kTextGrey),
              ),
              const SizedBox(height: 28),
              TextField(
                controller: _otpController,
                keyboardType: TextInputType.number,
                maxLength: 6,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 22,
                  letterSpacing: 8,
                  fontWeight: FontWeight.w700,
                ),
                decoration: InputDecoration(
                  counterText: '',
                  hintText: '000000',
                  filled: true,
                  fillColor: Colors.white,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              if (_errorText != null) ...[
                const SizedBox(height: 12),
                Text(
                  _errorText!,
                  style: const TextStyle(color: Colors.red, fontSize: 13),
                ),
              ],
              if (_infoText != null) ...[
                const SizedBox(height: 12),
                Text(
                  _infoText!,
                  style: const TextStyle(color: kPrimaryGreen, fontSize: 13),
                ),
              ],
              const SizedBox(height: 22),
              SizedBox(
                width: double.infinity,
                height: 52,
                child: ElevatedButton(
                  onPressed: _loading ? null : _verify,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: kPrimaryGreen,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                    elevation: 0,
                  ),
                  child: _loading
                      ? const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(
                            color: Colors.white,
                            strokeWidth: 2.5,
                          ),
                        )
                      : const Text(
                          'Verify',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                ),
              ),
              const SizedBox(height: 16),
              Center(
                child: TextButton(
                  onPressed: _resending ? null : _resend,
                  child: Text(
                    _resending ? 'Resending...' : "Didn't get the code? Resend",
                    style: const TextStyle(
                      color: kPrimaryGreen,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ================= HOME SCREEN (with bottom nav) =================
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, this.showEntryAnimation = false});

  /// When true, plays the signature letter-by-letter CivicFIX AI entry transition.
  final bool showEntryAnimation;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen>
    with SingleTickerProviderStateMixin {
  int _navIndex = 0;
  final Set<int> _activatedTabs = {0};
  late final AnimationController _leafAmbientController;

  final List<Widget> _pages = const [
    HomeDashboardTab(),
    MapScreen(),
    ReportIssueScreen(),
    MyComplaintsScreen(),
    ProfileScreen(),
  ];

  void _onTabTapped(int index) {
    setState(() {
      _navIndex = index;
      _activatedTabs.add(index);
    });
  }

  StreamSubscription<RemoteMessage>? _foregroundNotifSub;

  @override
  void initState() {
    super.initState();
    NotificationSoundService.registerTokenIfLoggedIn();
    _leafAmbientController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 60),
    )..repeat();

    _foregroundNotifSub = NotificationSoundService.onForegroundNotification.listen((message) {
      if (!mounted) return;
      final title = message.notification?.title ?? message.data['title'] ?? 'CivicFix AI Update';
      final body = message.notification?.body ?? message.data['body'] ?? 'New notification received.';
      InAppNotificationOverlay.show(
        context: context,
        title: title,
        body: body,
        onView: () {
          Navigator.of(context).push(slideFadeRoute(const NotificationsScreen()));
        },
      );
    });
  }

  @override
  void dispose() {
    _foregroundNotifSub?.cancel();
    _leafAmbientController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    Widget content = Scaffold(
      backgroundColor: isDark ? AppDarkColors.background : AppColors.background,
      body: Stack(
        children: [
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedBuilder(
                animation: _leafAmbientController,
                builder: (context, _) {
                  if (MediaQuery.of(context).disableAnimations) {
                    return const SizedBox.shrink();
                  }
                  if (isDark) {
                    return CustomPaint(
                      painter: CivicRainPainter(
                        progress: _leafAmbientController.value,
                      ),
                    );
                  }
                  return CustomPaint(
                    painter: CivicSubtleLeavesPainter(
                      progress: _leafAmbientController.value,
                    ),
                  );
                },
              ),
            ),
          ),
          SafeArea(
            child: IndexedStack(
              index: _navIndex,
              children: List.generate(_pages.length, (index) {
                if (_activatedTabs.contains(index)) {
                  return _pages[index];
                }
                return const SizedBox.shrink();
              }),
            ),
          ),
        ],
      ),
      floatingActionButton: Semantics(
        button: true,
        label: 'Report Issue',
        child: FloatingActionButton(
          elevation: 4,
          highlightElevation: 8,
          backgroundColor: isDark ? AppDarkColors.primary : AppColors.primary,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
          ),
          onPressed: () => _onTabTapped(2),
          tooltip: 'Report Issue',
          child: Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                colors: isDark
                    ? const [AppDarkColors.primary, AppDarkColors.primaryDark]
                    : const [AppColors.primary, AppColors.primaryDark],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              boxShadow: isDark
                  ? AppShadows.darkFabGlow
                  : [
                      BoxShadow(
                        color: AppColors.primary.withValues(alpha: 0.35),
                        blurRadius: 10,
                        offset: const Offset(0, 4),
                      ),
                    ],
            ),
            child: const Icon(Icons.add_rounded, color: Colors.white, size: 30),
          ),
        ),
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerDocked,
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          boxShadow: isDark
              ? AppShadows.darkBottomSheet
              : AppShadows.bottomSheet,
          border: isDark
              ? const Border(
                  top: BorderSide(
                    color: AppDarkColors.borderSubtle,
                    width: 1.0,
                  ),
                )
              : null,
        ),
        child: BottomAppBar(
          shape: const CircularNotchedRectangle(),
          notchMargin: 8,
          color: isDark ? AppDarkColors.surface : AppColors.surface,
          elevation: 0,
          height: 72,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              _navItem(Icons.home_rounded, 'Home', 0, isDark),
              _navItem(Icons.map_rounded, 'Map', 1, isDark),
              const SizedBox(width: 48), // Space for centered Report FAB
              _navItem(Icons.assignment_outlined, 'Complaints', 3, isDark),
              _navItem(Icons.person_rounded, 'Profile', 4, isDark),
            ],
          ),
        ),
      ),
    );

    if (widget.showEntryAnimation) {
      return CivicFixEntryTransition(child: content);
    }

    return content;
  }

  Widget _navItem(IconData icon, String label, int index, bool isDark) {
    final bool selected = _navIndex == index;
    final selectedColor = isDark ? AppDarkColors.primary : AppColors.primary;
    final unselectedColor = isDark
        ? AppDarkColors.textMuted
        : AppColors.textMuted;
    final selectedTint = isDark
        ? AppDarkColors.primaryTint
        : AppColors.primaryTint;

    return Semantics(
      button: true,
      selected: selected,
      label: '$label Tab',
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => _onTabTapped(index),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: selected ? selectedTint : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AnimatedScale(
                scale: selected ? 1.10 : 1.0,
                duration: const Duration(milliseconds: 180),
                child: Icon(
                  icon,
                  color: selected ? selectedColor : unselectedColor,
                  size: 23,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                label,
                style: TextStyle(
                  fontSize: 10.5,
                  color: selected ? selectedColor : unselectedColor,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  letterSpacing: 0.2,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------- Home Dashboard Tab (Screen 3 Modernized) ----------------
class HomeDashboardTab extends StatefulWidget {
  const HomeDashboardTab({super.key});

  @override
  State<HomeDashboardTab> createState() => _HomeDashboardTabState();
}

class _HomeDashboardTabState extends State<HomeDashboardTab>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  int _unreadCount = 0;
  Map<String, dynamic>? _stats;
  bool _statsLoading = true;
  List<Complaint>? _recentComplaints;
  bool _complaintsLoading = true;

  StreamSubscription<RemoteMessage>? _foregroundNotifSub;
  Timer? _periodicSyncTimer;
  late final AnimationController _entranceController;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _entranceController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 700),
    )..forward();

    // Instant Render from in-memory cache if available (0ms first paint)
    _recentComplaints = ApiService.cachedComplaints;
    _stats = ApiService.cachedStats;
    if (_recentComplaints != null) _complaintsLoading = false;
    if (_stats != null) _statsLoading = false;

    // 1. Initial data load: seeds historical notifications without playing sound
    _loadAllData(initialSeed: true);

    // 2. Listen to foreground FCM messages to immediately update badge count
    _foregroundNotifSub = NotificationSoundService.onForegroundNotification.listen((_) {
      if (!mounted) return;
      _loadUnreadCount(syncSound: false);
    });

    // 3. Periodic synchronization (every 60s) while dashboard remains visible
    _startPeriodicSync();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _foregroundNotifSub?.cancel();
    _stopPeriodicSync();
    _entranceController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.hidden) {
      _stopPeriodicSync();
    } else if (state == AppLifecycleState.resumed) {
      _startPeriodicSync();
      if (mounted && ApiService.isLoggedIn) {
        _loadUnreadCount(syncSound: true);
      }
    }
  }

  void _startPeriodicSync() {
    _periodicSyncTimer?.cancel();
    _periodicSyncTimer = Timer.periodic(const Duration(seconds: 60), (_) {
      if (mounted && ApiService.isLoggedIn) {
        _loadUnreadCount(syncSound: true);
      }
    });
  }

  void _stopPeriodicSync() {
    _periodicSyncTimer?.cancel();
    _periodicSyncTimer = null;
  }

  Future<void> _loadAllData({bool forceRefresh = false, bool initialSeed = false}) async {
    final notifsFuture = ApiService.isLoggedIn
        ? ApiService.getNotifications().catchError((_) => <AppNotification>[])
        : Future.value(<AppNotification>[]);
    final statsFuture = ApiService.getStats(forceRefresh: forceRefresh);
    final complaintsFuture = ApiService.getComplaints(
      forceRefresh: forceRefresh,
    );

    try {
      final results = await Future.wait([
        statsFuture.catchError((_) => _stats ?? <String, dynamic>{}),
        complaintsFuture.catchError((_) => _recentComplaints ?? <Complaint>[]),
        notifsFuture,
      ]);

      if (!mounted) return;

      final rawStats = results[0] as Map<String, dynamic>;
      final rawComplaints = results[1] as List<Complaint>;
      final notifs = results[2] as List<AppNotification>;
      final count = notifs.where((n) => !n.isRead).length;

      if (initialSeed) {
        final played = await NotificationSoundService.checkStartupPendingNotifications(
          notifications: notifs,
          unreadCount: count,
        );
        if (played && count > 0 && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              behavior: SnackBarBehavior.floating,
              backgroundColor: Theme.of(context).brightness == Brightness.dark
                  ? const Color(0xFF1E293B)
                  : const Color(0xFF1B7A3E),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              duration: const Duration(seconds: 4),
              content: Row(
                children: [
                  const Icon(Icons.volume_up_rounded, color: Colors.white, size: 20),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      '${NotificationSoundService.soundMessage} • $count unread',
                      style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.white, fontSize: 13),
                    ),
                  ),
                ],
              ),
              action: SnackBarAction(
                label: 'VIEW',
                textColor: const Color(0xFFFACC15),
                onPressed: _openNotifications,
              ),
            ),
          );
        }
      } else {
        await NotificationSoundService.syncNewNotifications(notifs);
      }

      setState(() {
        _unreadCount = count;
        if (rawStats.isNotEmpty) _stats = rawStats;
        _statsLoading = false;

        if (rawComplaints.isNotEmpty || _recentComplaints == null) {
          _recentComplaints = rawComplaints;
        }
        _complaintsLoading = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _statsLoading = false;
          _complaintsLoading = false;
        });
      }
    }
  }

  Future<void> _loadUnreadCount({bool syncSound = false}) async {
    if (!ApiService.isLoggedIn) return;
    try {
      if (syncSound) {
        final notifs = await ApiService.getNotifications().catchError((_) => <AppNotification>[]);
        final count = notifs.where((n) => !n.isRead).length;
        await NotificationSoundService.syncNewNotifications(notifs);
        if (mounted) setState(() => _unreadCount = count);
      } else {
        final count = await ApiService.getUnreadNotificationCount();
        if (mounted) setState(() => _unreadCount = count);
      }
    } catch (_) {}
  }

  Future<void> _openNotifications() async {
    await Navigator.of(
      context,
    ).push(slideFadeRoute(const NotificationsScreen()));
    _loadUnreadCount(syncSound: false);
  }

  String get _greeting {
    final hour = DateTime.now().hour;
    if (hour < 12) return 'Good Morning,';
    if (hour < 17) return 'Good Afternoon,';
    return 'Good Evening,';
  }

  String _formatTimeAgo(String? isoString) {
    if (isoString == null || isoString.isEmpty) return 'Recently reported';
    final time = DateTime.tryParse(isoString);
    if (time == null) return 'Recently reported';
    final diff = DateTime.now().toUtc().difference(time.toUtc());
    if (diff.inMinutes < 1) return 'Just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    if (diff.inDays < 7) return '${diff.inDays}d ago';
    return '${(diff.inDays / 7).floor()}w ago';
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final displayName =
        ApiService.currentUser?.name ??
        'Guest'; // Calculate real stats from _stats or fallback to parsed complaints
    final resolvedCount =
        _stats?['resolved'] ??
        (_recentComplaints?.where((c) => c.status == 'Resolved').length ?? 0);
    final inProgressCount =
        _stats?['in_progress'] ??
        (_recentComplaints?.where((c) => c.status == 'In Progress').length ??
            0);
    final pendingCount =
        _stats?['pending'] ??
        (_recentComplaints
                ?.where(
                  (c) => c.status != 'Resolved' && c.status != 'In Progress',
                )
                .length ??
            0);
    final activeCount = inProgressCount + pendingCount;
    final totalCount = _stats?['total'] ?? (_recentComplaints?.length ?? 0);

    final titleColor = isDark ? AppDarkColors.textPrimary : AppColors.textDark;
    final subColor = isDark
        ? AppDarkColors.textSecondary
        : AppColors.textSecondary;
    final surfaceColor = isDark ? AppDarkColors.surface : AppColors.surface;
    final borderColor = isDark ? AppDarkColors.border : AppColors.borderSubtle;
    final brandPrimary = isDark ? AppDarkColors.primary : AppColors.primary;

    // Phase 6A.1: Dynamic AI City Insight derived strictly from real loaded data
    String dynamicInsight;
    if (_statsLoading && _complaintsLoading) {
      dynamicInsight = 'Analyzing local civic intelligence...';
    } else if (totalCount == 0 &&
        (_recentComplaints == null || _recentComplaints!.isEmpty)) {
      dynamicInsight =
          'All monitored civic zones are currently clear & operating smoothly.';
    } else if (activeCount == 0 && totalCount > 0) {
      dynamicInsight =
          'All $totalCount reported civic issues have been successfully resolved.';
    } else {
      final activeComplaints =
          _recentComplaints?.where((c) => c.status != 'Resolved').toList() ??
          [];
      final targetList = activeComplaints.isNotEmpty
          ? activeComplaints
          : (_recentComplaints ?? []);
      String? dominantCat;
      int dominantMax = 0;
      if (targetList.isNotEmpty) {
        final Map<String, int> counts = {};
        for (final c in targetList) {
          counts[c.category] = (counts[c.category] ?? 0) + 1;
        }
        for (final entry in counts.entries) {
          if (entry.value > dominantMax) {
            dominantMax = entry.value;
            dominantCat = entry.key;
          }
        }
      }
      if (dominantCat != null && (dominantMax >= 2 || targetList.length <= 2)) {
        dynamicInsight =
            'Civic activity is currently highest in $dominantCat reports ($dominantMax active).';
      } else {
        dynamicInsight =
            '$activeCount reported issue${activeCount == 1 ? '' : 's'} in your city currently need attention.';
      }
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        RefreshIndicator(
          color: brandPrimary,
          backgroundColor: surfaceColor,
          onRefresh: () => _loadAllData(forceRefresh: true),
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 100),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // 1. HEADER / GREETING ROW
                _StaggerIn(
                  controller: _entranceController,
                  interval: const Interval(
                    0.0,
                    0.55,
                    curve: Curves.easeOutCubic,
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '$_greeting $displayName 👋',
                              style: AppTextStyles.headingMedium.copyWith(
                                fontSize: 21,
                                fontWeight: FontWeight.w800,
                                color: titleColor,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              "Let's make our city better together.",
                              style: AppTextStyles.bodySmall.copyWith(
                                fontSize: 13,
                                color: subColor,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      // Theme Toggle (Light ☀️ / Dark 🌙)
                      GestureDetector(
                        key: const ValueKey('home_theme_toggle_button'),
                        onTap: CivicThemeController.toggle,
                        child: Tooltip(
                          message: isDark
                              ? 'Switch to Light Mode'
                              : 'Switch to Dark Mode',
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 300),
                            curve: Curves.easeInOut,
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(
                              color: isDark
                                  ? AppDarkColors.surfaceElevated
                                  : AppColors.surfaceSubdued,
                              shape: BoxShape.circle,
                              boxShadow: isDark
                                  ? AppShadows.darkCard
                                  : AppShadows.subtle,
                              border: Border.all(
                                color: isDark
                                    ? AppDarkColors.border
                                    : AppColors.borderSubtle,
                                width: 1.0,
                              ),
                            ),
                            child: AnimatedSwitcher(
                              duration: const Duration(milliseconds: 300),
                              switchInCurve: Curves.easeOutCubic,
                              switchOutCurve: Curves.easeInCubic,
                              transitionBuilder:
                                  (Widget child, Animation<double> animation) {
                                    return RotationTransition(
                                      turns: Tween<double>(
                                        begin: 0.75,
                                        end: 1.0,
                                      ).animate(animation),
                                      child: FadeTransition(
                                        opacity: animation,
                                        child: child,
                                      ),
                                    );
                                  },
                              child: Icon(
                                isDark
                                    ? Icons.dark_mode_rounded
                                    : Icons.light_mode_rounded,
                                key: ValueKey<bool>(isDark),
                                color: isDark
                                    ? AppDarkColors.primary
                                    : AppColors.primary,
                                size: 22,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      GestureDetector(
                        onTap: _openNotifications,
                        child: Stack(
                          clipBehavior: Clip.none,
                          children: [
                            Container(
                              width: 44,
                              height: 44,
                              decoration: BoxDecoration(
                                color: surfaceColor,
                                borderRadius: BorderRadius.circular(14),
                                boxShadow: isDark
                                    ? AppShadows.darkCard
                                    : AppShadows.subtle,
                                border: Border.all(
                                  color: borderColor,
                                  width: 1.0,
                                ),
                              ),
                              child: Icon(
                                Icons.notifications_outlined,
                                color: titleColor,
                                size: 22,
                              ),
                            ),
                            if (_unreadCount > 0)
                              Positioned(
                                top: -4,
                                right: -4,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: isDark
                                        ? AppDarkColors.error
                                        : AppColors.error,
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(
                                      color: Colors.white,
                                      width: 1.5,
                                    ),
                                  ),
                                  child: Text(
                                    _unreadCount > 9 ? '9+' : '$_unreadCount',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 10,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                // Subtle Stale-Data Indicator (SWR / Offline feedback)
                ValueListenableBuilder<bool>(
                  valueListenable: ApiService.isFeedStaleNotifier,
                  builder: (context, isStale, _) {
                    if (!isStale) return const SizedBox.shrink();
                    return Padding(
                      padding: const EdgeInsets.only(top: 10, bottom: 6),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(
                          color: isDark ? const Color(0xFF332A15) : const Color(0xFFFEF9C3),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: isDark ? const Color(0xFF854D0E) : const Color(0xFFFACC15),
                            width: 1,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.cloud_off_rounded,
                              size: 14,
                              color: isDark ? const Color(0xFFFDE047) : const Color(0xFF854D0E),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              'Offline • Showing cached data',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: isDark ? const Color(0xFFFDE047) : const Color(0xFF854D0E),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
                const SizedBox(height: 18),

                // 2. CIVIC IMPACT / CITY HEALTH CARD (Phase 6A.2)
                _StaggerIn(
                  controller: _entranceController,
                  interval: const Interval(
                    0.12,
                    0.65,
                    curve: Curves.easeOutCubic,
                  ),
                  child: InkWell(
                    borderRadius: AppRadius.allXxl,
                    onTap: () => Navigator.of(
                      context,
                    ).push(slideFadeRoute(const CivicImpactScreen())),
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        gradient: isDark
                            ? const LinearGradient(
                                colors: [Color(0xFF102A4A), Color(0xFF09172A)],
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                              )
                            : const LinearGradient(
                                colors: [
                                  AppColors.primary,
                                  AppColors.primaryDark,
                                ],
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                              ),
                        borderRadius: AppRadius.allXxl,
                        border: isDark
                            ? Border.all(
                                color: const Color(0x331687FF),
                                width: 1.0,
                              )
                            : null,
                        boxShadow: isDark
                            ? AppShadows.darkPrimaryGlow
                            : AppShadows.primaryGlow,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Row(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.all(6),
                                    decoration: BoxDecoration(
                                      color: isDark
                                          ? const Color(0x281687FF)
                                          : Colors.white.withValues(
                                              alpha: 0.18,
                                            ),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Icon(
                                      Icons.eco_rounded,
                                      color: isDark
                                          ? const Color(0xFF60A5FA)
                                          : Colors.white,
                                      size: 16,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  const Text(
                                    'Civic Impact',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 14,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: 0.3,
                                    ),
                                  ),
                                ],
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: isDark
                                      ? const Color(0x281687FF)
                                      : Colors.white.withValues(alpha: 0.18),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: const Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      'Details',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    SizedBox(width: 2),
                                    Icon(
                                      Icons.chevron_right_rounded,
                                      color: Colors.white,
                                      size: 14,
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 18),

                          // Metrics Row (Real counts with subtle count-up)
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              _buildStatColumn(
                                label: 'Active',
                                count: activeCount,
                                isLoading: _statsLoading && _complaintsLoading,
                              ),
                              Container(
                                width: 1,
                                height: 36,
                                color: isDark
                                    ? const Color(0x331687FF)
                                    : Colors.white.withValues(alpha: 0.20),
                              ),
                              _buildStatColumn(
                                label: 'In Progress',
                                count: inProgressCount,
                                isLoading: _statsLoading && _complaintsLoading,
                              ),
                              Container(
                                width: 1,
                                height: 36,
                                color: isDark
                                    ? const Color(0x331687FF)
                                    : Colors.white.withValues(alpha: 0.20),
                              ),
                              _buildStatColumn(
                                label: 'Resolved',
                                count: resolvedCount,
                                isLoading: _statsLoading && _complaintsLoading,
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 16),

                // 3. CIVICFIX AI INSIGHT (Phase 6A.1)
                _StaggerIn(
                  controller: _entranceController,
                  interval: const Interval(
                    0.20,
                    0.72,
                    curve: Curves.easeOutCubic,
                  ),
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: surfaceColor,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: isDark
                            ? const Color(0x331687FF)
                            : AppColors.primaryLight,
                        width: 1.2,
                      ),
                      boxShadow: isDark
                          ? AppShadows.darkCard
                          : AppShadows.subtle,
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: isDark
                                ? const Color(0x281687FF)
                                : AppColors.primaryLight,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Icon(
                            Icons.auto_awesome_rounded,
                            color: brandPrimary,
                            size: 20,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Text(
                                    'CivicFix AI',
                                    style: AppTextStyles.labelLarge.copyWith(
                                      color: brandPrimary,
                                      fontWeight: FontWeight.w700,
                                      fontSize: 12.5,
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 1.5,
                                    ),
                                    decoration: BoxDecoration(
                                      color: isDark
                                          ? AppDarkColors.primaryTint
                                          : AppColors.primaryTint,
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      'Live Intelligence',
                                      style: AppTextStyles.caption.copyWith(
                                        color: isDark
                                            ? const Color(0xFF60A5FA)
                                            : AppColors.primaryDark,
                                        fontSize: 9.5,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 3),
                              Text(
                                dynamicInsight,
                                style: AppTextStyles.bodyMedium.copyWith(
                                  fontSize: 12.5,
                                  color: titleColor,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 18),

                // 4. CATEGORY DISTRIBUTION SECTION (Phase 6A.3)
                if ((_recentComplaints?.isNotEmpty ?? false))
                  _buildCategoryDistribution(isDark),

                // 5. QUICK ACTIONS GRID
                _StaggerIn(
                  controller: _entranceController,
                  interval: const Interval(
                    0.26,
                    0.82,
                    curve: Curves.easeOutCubic,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Quick Actions',
                        style: AppTextStyles.cardTitle.copyWith(
                          fontSize: 16.5,
                          fontWeight: FontWeight.w700,
                          color: titleColor,
                        ),
                      ),
                      const SizedBox(height: 12),
                      GridView.count(
                        crossAxisCount: 3,
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        mainAxisSpacing: 12,
                        crossAxisSpacing: 12,
                        childAspectRatio: 0.95,
                        children: [
                          _QuickAction(
                            icon: Icons.add_a_photo_rounded,
                            label: 'Report Issue',
                            iconColor: brandPrimary,
                            containerColor: isDark
                                ? AppDarkColors.primaryLight
                                : AppColors.primaryLight,
                            onTap: () => Navigator.of(context).push(
                              slideFadeRoute(
                                const ReportIssueScreen(),
                                settings: const RouteSettings(
                                  name: 'ReportIssue',
                                ),
                              ),
                            ),
                          ),
                          _QuickAction(
                            icon: Icons.near_me_rounded,
                            label: 'Nearby Issues',
                            iconColor: const Color(0xFF1A73E8),
                            containerColor: const Color(0xFFE8F0FE),
                            onTap: () => Navigator.of(
                              context,
                            ).push(slideFadeRoute(const NearbyIssuesScreen())),
                          ),
                          _QuickAction(
                            icon: Icons.assignment_outlined,
                            label: 'My Complaints',
                            iconColor: const Color(0xFFE08E1D),
                            containerColor: const Color(0xFFFEF7E0),
                            onTap: () => Navigator.of(
                              context,
                            ).push(slideFadeRoute(const MyComplaintsScreen())),
                          ),
                          _QuickAction(
                            icon: Icons.alt_route_rounded,
                            label: 'Smart Route',
                            iconColor: const Color(0xFF0D9488),
                            containerColor: const Color(0xFFE6FFFA),
                            onTap: () => Navigator.of(
                              context,
                            ).push(slideFadeRoute(const SmartRouteScreen())),
                          ),
                          _QuickAction(
                            icon: Icons.emoji_events_rounded,
                            label: 'Rewards',
                            iconColor: const Color(0xFF8E24AA),
                            containerColor: const Color(0xFFF3E8FD),
                            onTap: () => Navigator.of(
                              context,
                            ).push(slideFadeRoute(const RewardsScreen())),
                          ),
                          _QuickAction(
                            icon: Icons.person_rounded,
                            label: 'Profile',
                            iconColor: brandPrimary,
                            containerColor: isDark
                                ? AppDarkColors.primaryLight
                                : AppColors.primaryLight,
                            onTap: () => Navigator.of(
                              context,
                            ).push(slideFadeRoute(const ProfileScreen())),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),

                // 6. RECENT ACTIVITY (Phase 6A.4)
                _StaggerIn(
                  controller: _entranceController,
                  interval: const Interval(
                    0.36,
                    1.0,
                    curve: Curves.easeOutCubic,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Recent Activity',
                            style: AppTextStyles.cardTitle.copyWith(
                              fontSize: 16.5,
                              fontWeight: FontWeight.w700,
                              color: titleColor,
                            ),
                          ),
                          if ((_recentComplaints?.length ?? 0) > 0)
                            TextButton(
                              onPressed: () => Navigator.of(context).push(
                                slideFadeRoute(const MyComplaintsScreen()),
                              ),
                              style: TextButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 2,
                                ),
                                minimumSize: Size.zero,
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              ),
                              child: Text(
                                'See All',
                                style: AppTextStyles.labelMedium.copyWith(
                                  color: brandPrimary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      _buildRecentActivityList(isDark),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        const CitizenDashboardMascot(),
      ],
    );
  }

  Widget _buildCategoryDistribution(bool isDark) {
    final complaints = _recentComplaints ?? [];
    final Map<String, int> counts = {};
    for (final c in complaints) {
      counts[c.category] = (counts[c.category] ?? 0) + 1;
    }
    final sorted = counts.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final topCategories = sorted.take(3).toList();

    final titleColor = isDark ? AppDarkColors.textPrimary : AppColors.textDark;
    final surfaceColor = isDark ? AppDarkColors.surface : AppColors.surface;
    final borderColor = isDark ? AppDarkColors.border : AppColors.borderSubtle;
    final brandPrimary = isDark ? AppDarkColors.primary : AppColors.primary;

    return _StaggerIn(
      controller: _entranceController,
      interval: const Interval(0.24, 0.78, curve: Curves.easeOutCubic),
      child: Container(
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 20),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: surfaceColor,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: borderColor),
          boxShadow: isDark ? AppShadows.darkCard : AppShadows.subtle,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Category Distribution',
                  style: AppTextStyles.labelLarge.copyWith(
                    fontWeight: FontWeight.w700,
                    fontSize: 13.5,
                    color: titleColor,
                  ),
                ),
                Text(
                  '${complaints.length} Total',
                  style: AppTextStyles.caption.copyWith(
                    fontWeight: FontWeight.w700,
                    color: brandPrimary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            ...topCategories.map((entry) {
              final pct = complaints.isNotEmpty
                  ? (entry.value / complaints.length)
                  : 0.0;
              return Padding(
                padding: const EdgeInsets.only(bottom: 10.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          entry.key,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: titleColor,
                          ),
                        ),
                        Text(
                          '${entry.value} (${(pct * 100).round()}%)',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: brandPrimary,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: pct.clamp(0.0, 1.0),
                        minHeight: 6,
                        backgroundColor: isDark
                            ? const Color(0xFF162536)
                            : const Color(0xFFE8EEEC),
                        valueColor: AlwaysStoppedAnimation<Color>(brandPrimary),
                      ),
                    ),
                  ],
                ),
              );
            }),
          ],
        ),
      ),
    );
  }

  Widget _buildStatColumn({
    required String label,
    required int count,
    required bool isLoading,
  }) {
    return Column(
      children: [
        Text(
          label,
          style: TextStyle(
            color: Colors.white.withValues(alpha: 0.80),
            fontSize: 12,
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(height: 4),
        if (isLoading)
          const SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              valueColor: AlwaysStoppedAnimation<Color>(Colors.white70),
            ),
          )
        else
          TweenAnimationBuilder<double>(
            tween: Tween<double>(begin: 0, end: count.toDouble()),
            duration: const Duration(milliseconds: 600),
            curve: Curves.easeOutCubic,
            builder: (context, val, _) {
              final formatted = val.round().toString().padLeft(2, '0');
              return Text(
                formatted,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 24,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.5,
                ),
              );
            },
          ),
      ],
    );
  }

  Widget _buildRecentActivityList(bool isDark) {
    final brandPrimary = isDark ? AppDarkColors.primary : AppColors.primary;
    final surfaceColor = isDark ? AppDarkColors.surface : AppColors.surface;
    final borderColor = isDark ? AppDarkColors.border : AppColors.borderSubtle;
    final titleColor = isDark ? AppDarkColors.textPrimary : AppColors.textDark;
    final subColor = isDark
        ? AppDarkColors.textSecondary
        : AppColors.textSecondary;

    if (_complaintsLoading) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(20.0),
          child: CircularProgressIndicator(color: brandPrimary),
        ),
      );
    }

    final complaints = _recentComplaints ?? [];
    if (complaints.isEmpty) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 16),
        decoration: BoxDecoration(
          color: surfaceColor,
          borderRadius: BorderRadius.circular(16),
          boxShadow: isDark ? AppShadows.darkCard : AppShadows.subtle,
          border: Border.all(color: borderColor),
        ),
        child: Column(
          children: [
            Icon(
              Icons.assignment_turned_in_outlined,
              size: 40,
              color: brandPrimary.withValues(alpha: 0.50),
            ),
            const SizedBox(height: 8),
            Text(
              'No recent reports yet',
              style: AppTextStyles.cardTitle.copyWith(
                fontSize: 14,
                color: titleColor,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Tap Report Issue to submit your first civic complaint.',
              textAlign: TextAlign.center,
              style: AppTextStyles.caption.copyWith(color: subColor),
            ),
          ],
        ),
      );
    }

    // Take top 3-4 most recent complaints
    final displayItems = complaints.take(4).toList();

    return Column(
      children: displayItems.map((c) {
        IconData categoryIcon;
        final catLower = c.category.toLowerCase();
        if (catLower.contains('pothole') || catLower.contains('road')) {
          categoryIcon = Icons.warning_amber_rounded;
        } else if (catLower.contains('garbage') || catLower.contains('waste')) {
          categoryIcon = Icons.delete_outline_rounded;
        } else if (catLower.contains('light') || catLower.contains('street')) {
          categoryIcon = Icons.lightbulb_outline_rounded;
        } else if (catLower.contains('water')) {
          categoryIcon = Icons.water_drop_outlined;
        } else {
          categoryIcon = Icons.report_problem_outlined;
        }

        Color statusBg;
        Color statusFg;
        if (c.status == 'Resolved') {
          statusBg = isDark
              ? AppDarkColors.successContainer
              : AppColors.successContainer;
          statusFg = isDark
              ? AppDarkColors.textOnSuccess
              : AppColors.textOnSuccess;
        } else if (c.status == 'In Progress') {
          statusBg = isDark
              ? AppDarkColors.warningContainer
              : AppColors.warningContainer;
          statusFg = isDark
              ? AppDarkColors.textOnWarning
              : AppColors.textOnWarning;
        } else {
          statusBg = isDark
              ? AppDarkColors.infoContainer
              : AppColors.infoContainer;
          statusFg = isDark ? AppDarkColors.textOnInfo : AppColors.textOnInfo;
        }

        return Padding(
          padding: const EdgeInsets.only(bottom: 10.0),
          child: _ActivityTile(
            icon: categoryIcon,
            title: c.category,
            subtitle: '${c.location} • ${_formatTimeAgo(c.createdAt)}',
            status: c.status,
            statusColor: statusFg,
            statusBgColor: statusBg,
            onTap: () => Navigator.of(
              context,
            ).push(slideFadeRoute(TimelineScreen(complaintId: c.id))),
          ),
        );
      }).toList(),
    );
  }
}

class _StaggerIn extends StatelessWidget {
  final AnimationController controller;
  final Interval interval;
  final Widget child;

  const _StaggerIn({
    required this.controller,
    required this.interval,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.of(context).disableAnimations) {
      return child;
    }
    final animation = CurvedAnimation(parent: controller, curve: interval);
    return AnimatedBuilder(
      animation: animation,
      child: child,
      builder: (context, child) {
        final value = animation.value.clamp(0.0, 1.0);
        return Opacity(
          opacity: value,
          child: Transform.translate(
            offset: Offset(0, (1 - value) * 18),
            child: child,
          ),
        );
      },
    );
  }
}

class _QuickAction extends StatefulWidget {
  final IconData icon;
  final String label;
  final Color iconColor;
  final Color containerColor;
  final VoidCallback? onTap;
  final bool comingSoon = false;

  const _QuickAction({
    required this.icon,
    required this.label,
    this.iconColor = AppColors.primary,
    this.containerColor = AppColors.primaryLight,
    this.onTap,
  });

  @override
  State<_QuickAction> createState() => _QuickActionState();
}

class _QuickActionState extends State<_QuickAction> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (_pressed != value) setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final disabled = widget.comingSoon || widget.onTap == null;

    final cardBg = isDark ? AppDarkColors.surface : AppColors.surface;
    final cardBorder = isDark ? AppDarkColors.border : AppColors.borderSubtle;
    final cardShadow = isDark ? AppShadows.darkCard : AppShadows.card;
    final labelColor = widget.comingSoon
        ? (isDark ? AppDarkColors.textMuted : AppColors.textMuted)
        : (isDark ? AppDarkColors.textPrimary : AppColors.textDark);
    final iconBoxColor = widget.comingSoon
        ? (isDark ? const Color(0xFF162536) : Colors.grey.shade100)
        : (isDark
              ? widget.containerColor.withValues(alpha: 0.22)
              : widget.containerColor);
    final iconColor = widget.comingSoon
        ? (isDark ? const Color(0xFF708090) : Colors.grey.shade400)
        : (isDark && widget.iconColor == AppColors.primary
              ? AppDarkColors.primary
              : widget.iconColor);

    return Semantics(
      button: true,
      enabled: !disabled,
      label: widget.comingSoon ? '${widget.label}, Coming soon' : widget.label,
      child: GestureDetector(
        onTap: disabled ? null : widget.onTap,
        onTapDown: disabled ? null : (_) => _setPressed(true),
        onTapUp: disabled ? null : (_) => _setPressed(false),
        onTapCancel: disabled ? null : () => _setPressed(false),
        child: AnimatedScale(
          scale: _pressed ? 0.94 : 1.0,
          duration: const Duration(milliseconds: 110),
          curve: Curves.easeOutCubic,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Container(
                decoration: BoxDecoration(
                  color: cardBg,
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: cardShadow,
                  border: Border.all(color: cardBorder, width: 1.0),
                ),
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 8,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: iconBoxColor,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Icon(widget.icon, color: iconColor, size: 22),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          widget.label,
                          textAlign: TextAlign.center,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            color: labelColor,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0.1,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              if (widget.comingSoon)
                Positioned(
                  top: -5,
                  right: -5,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: isDark
                          ? const Color(0xFF1E334D)
                          : Colors.grey.shade400,
                      borderRadius: BorderRadius.circular(8),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.08),
                          blurRadius: 4,
                          offset: const Offset(0, 1),
                        ),
                      ],
                    ),
                    child: Text(
                      'Soon',
                      style: TextStyle(
                        fontSize: 9,
                        color: isDark ? const Color(0xFF93C5FD) : Colors.white,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ActivityTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final String status;
  final Color statusColor;
  final Color statusBgColor;
  final VoidCallback? onTap;

  const _ActivityTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.status,
    required this.statusColor,
    this.statusBgColor = const Color(0xFFEFF7EE),
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? AppDarkColors.surface : AppColors.surface;
    final cardBorder = isDark ? AppDarkColors.border : AppColors.borderSubtle;
    final cardShadow = isDark ? AppShadows.darkCard : AppShadows.subtle;
    final iconBg = isDark ? const Color(0x281687FF) : AppColors.primaryTint;
    final iconFg = isDark ? AppDarkColors.primary : AppColors.primary;
    final titleFg = isDark ? AppDarkColors.textPrimary : AppColors.textDark;
    final subFg = isDark
        ? AppDarkColors.textSecondary
        : AppColors.textSecondary;

    return Semantics(
      button: true,
      label: '$title, $subtitle, status $status',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: cardBg,
              borderRadius: BorderRadius.circular(16),
              boxShadow: cardShadow,
              border: Border.all(color: cardBorder, width: 1.0),
            ),
            child: Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: iconBg,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(icon, color: iconFg, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.labelLarge.copyWith(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: titleFg,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.caption.copyWith(
                          fontSize: 11.5,
                          color: subFg,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: statusBgColor,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    status,
                    style: TextStyle(
                      fontSize: 11,
                      color: statusColor,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------- Notifications ----------------
class NotificationsScreen extends StatefulWidget {
  final Future<List<AppNotification>> Function()? customLoader;
  final Future<void> Function()? customMarkRead;

  const NotificationsScreen({
    super.key,
    this.customLoader,
    this.customMarkRead,
  });

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  List<AppNotification> _notifications = [];
  bool _loading = true;
  String? _errorMessage;
  String _activeFilter = 'All'; // 'All', 'Unread', 'Read'

  @override
  void initState() {
    super.initState();
    _loadNotifications();
  }

  Future<void> _loadNotifications() async {
    setState(() {
      _loading = true;
      _errorMessage = null;
    });

    try {
      List<AppNotification> items;
      if (widget.customLoader != null) {
        items = await widget.customLoader!();
      } else {
        items = await ApiService.getNotifications();
      }
      if (mounted) {
        setState(() {
          _notifications = items;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage = ApiService.sanitizeErrorMessage(
            e,
            "Couldn't load notifications. Please check your internet connection and try again.",
          );
          _loading = false;
        });
      }
    }
  }

  Future<void> _markAllRead() async {
    if (_notifications.every((n) => n.isRead)) return;

    try {
      if (widget.customMarkRead != null) {
        await widget.customMarkRead!();
      } else {
        await ApiService.markAllNotificationsRead();
      }

      if (mounted) {
        setState(() {
          _notifications = _notifications.map((n) {
            return AppNotification(
              id: n.id,
              complaintId: n.complaintId,
              message: n.message,
              isRead: true,
              createdAt: n.createdAt,
            );
          }).toList();
        });

        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('All notifications marked as read'),
            duration: Duration(seconds: 2),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (_) {
      // Local optimistic fallback
      if (mounted) {
        setState(() {
          _notifications = _notifications.map((n) {
            return AppNotification(
              id: n.id,
              complaintId: n.complaintId,
              message: n.message,
              isRead: true,
              createdAt: n.createdAt,
            );
          }).toList();
        });
      }
    }
  }

  void _onNotificationTap(AppNotification n) {
    if (!n.isRead) {
      setState(() {
        _notifications = _notifications.map((item) {
          if (item.id == n.id) {
            return AppNotification(
              id: item.id,
              complaintId: item.complaintId,
              message: item.message,
              isRead: true,
              createdAt: item.createdAt,
            );
          }
          return item;
        }).toList();
      });
    }

    if (n.complaintId.isNotEmpty) {
      Navigator.of(
        context,
      ).push(slideFadeRoute(TimelineScreen(complaintId: n.complaintId)));
    }
  }

  String _timeAgo(String isoString) {
    final time = DateTime.tryParse(isoString);
    if (time == null) return '';
    final diff = DateTime.now().toUtc().difference(time.toUtc());
    if (diff.inMinutes < 1) return 'Just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    if (diff.inDays == 1) return '1d ago';
    if (diff.inDays < 7) return '${diff.inDays}d ago';
    return '${time.day}/${time.month}/${time.year}';
  }

  String _getDateGroup(String isoString) {
    final time = DateTime.tryParse(isoString);
    if (time == null) return 'Earlier';
    final now = DateTime.now();
    final localTime = time.toLocal();
    if (localTime.year == now.year &&
        localTime.month == now.month &&
        localTime.day == now.day) {
      return 'Today';
    }
    final yesterday = now.subtract(const Duration(days: 1));
    if (localTime.year == yesterday.year &&
        localTime.month == yesterday.month &&
        localTime.day == yesterday.day) {
      return 'Yesterday';
    }
    return 'Earlier';
  }

  _NotificationStyle _getNotificationVisual(String message, bool isDark) {
    final msg = message.toLowerCase();
    if (msg.contains('resolved') ||
        msg.contains('fixed') ||
        msg.contains('completed')) {
      return _NotificationStyle(
        icon: Icons.task_alt_rounded,
        color: isDark ? AppDarkColors.success : AppColors.success,
        bgColor: isDark
            ? AppDarkColors.successContainer
            : AppColors.successContainer,
        title: 'Complaint Resolved',
      );
    } else if (msg.contains('in progress') ||
        msg.contains('working') ||
        msg.contains('underway')) {
      return _NotificationStyle(
        icon: Icons.autorenew_rounded,
        color: isDark ? AppDarkColors.warning : AppColors.warning,
        bgColor: isDark
            ? AppDarkColors.warningContainer
            : AppColors.warningContainer,
        title: 'In Progress Update',
      );
    } else if (msg.contains('assigned') ||
        msg.contains('officer') ||
        msg.contains('department')) {
      return _NotificationStyle(
        icon: Icons.badge_outlined,
        color: isDark ? AppDarkColors.info : AppColors.info,
        bgColor: isDark ? AppDarkColors.infoContainer : AppColors.infoContainer,
        title: 'Department Assigned',
      );
    } else if (msg.contains('verified') ||
        msg.contains('ai') ||
        msg.contains('detection')) {
      return _NotificationStyle(
        icon: Icons.auto_awesome_rounded,
        color: isDark ? const Color(0xFF818CF8) : const Color(0xFF4F46E5),
        bgColor: isDark ? const Color(0xFF1E1E38) : const Color(0xFFEEF2FF),
        title: 'AI Intelligence',
      );
    }
    return _NotificationStyle(
      icon: Icons.notifications_active_rounded,
      color: isDark ? AppDarkColors.primary : AppColors.primary,
      bgColor: isDark
          ? AppDarkColors.surfaceElevated
          : AppColors.surfaceSubdued,
      title: 'Civic Update',
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark ? AppDarkColors.background : AppColors.background;
    final surfaceColor = isDark ? AppDarkColors.surface : AppColors.surface;
    final titleColor = isDark
        ? AppDarkColors.textPrimary
        : AppColors.textPrimary;
    final subColor = isDark
        ? AppDarkColors.textSecondary
        : AppColors.textSecondary;
    final brandPrimary = isDark ? AppDarkColors.primary : AppColors.primary;
    final borderColor = isDark ? AppDarkColors.border : AppColors.borderSubtle;

    final unreadCount = _notifications.where((n) => !n.isRead).length;
    final readCount = _notifications.where((n) => n.isRead).length;

    List<AppNotification> filteredList = _notifications;
    if (_activeFilter == 'Unread') {
      filteredList = _notifications.where((n) => !n.isRead).toList();
    } else if (_activeFilter == 'Read') {
      filteredList = _notifications.where((n) => n.isRead).toList();
    }

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        backgroundColor: bgColor,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: Navigator.of(context).canPop()
            ? IconButton(
                icon: Icon(AppIcons.back, color: titleColor),
                tooltip: 'Back',
                onPressed: () => Navigator.of(context).maybePop(),
              )
            : null,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Notifications',
              style: AppTextStyles.headingMedium.copyWith(
                color: titleColor,
                fontWeight: FontWeight.w700,
                fontSize: 18,
              ),
            ),
            Text(
              'Stay updated on your civic reports.',
              style: AppTextStyles.caption.copyWith(
                color: subColor,
                fontSize: 11.5,
              ),
            ),
          ],
        ),
        actions: [
          if (_notifications.isNotEmpty && unreadCount > 0)
            IconButton(
              icon: Icon(Icons.done_all_rounded, color: subColor, size: 20),
              tooltip: 'Mark all as read',
              onPressed: _markAllRead,
            ),
          IconButton(
            icon: Icon(AppIcons.refresh, color: subColor, size: 20),
            tooltip: 'Refresh',
            onPressed: _loadNotifications,
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: _buildBody(
        isDark: isDark,
        surfaceColor: surfaceColor,
        borderColor: borderColor,
        titleColor: titleColor,
        subColor: subColor,
        brandPrimary: brandPrimary,
        unreadCount: unreadCount,
        readCount: readCount,
        filteredList: filteredList,
      ),
    );
  }

  Widget _buildBody({
    required bool isDark,
    required Color surfaceColor,
    required Color borderColor,
    required Color titleColor,
    required Color subColor,
    required Color brandPrimary,
    required int unreadCount,
    required int readCount,
    required List<AppNotification> filteredList,
  }) {
    // 1. LOADING STATE
    if (_loading) {
      return _buildLoadingSkeleton(isDark);
    }

    // 2. ERROR STATE
    if (_errorMessage != null) {
      return _buildErrorState(
        isDark: isDark,
        error: _errorMessage!,
        titleColor: titleColor,
        subColor: subColor,
        brandPrimary: brandPrimary,
      );
    }

    // 3. ZERO TOTAL NOTIFICATIONS
    if (_notifications.isEmpty) {
      return RefreshIndicator(
        color: brandPrimary,
        backgroundColor: surfaceColor,
        onRefresh: _loadNotifications,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(24),
          children: [
            const SizedBox(height: 80),
            _buildZeroNotificationsEmptyState(
              isDark,
              titleColor,
              subColor,
              surfaceColor: surfaceColor,
              borderColor: borderColor,
              brandPrimary: brandPrimary,
            ),
          ],
        ),
      );
    }

    // 4. MAIN CONTENT WITH SUMMARY, FILTERS, AND GROUPED LIST
    return RefreshIndicator(
      color: brandPrimary,
      backgroundColor: surfaceColor,
      onRefresh: _loadNotifications,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 32),
        children: [
          // A. UNREAD SUMMARY BANNER
          _buildUnreadSummaryBanner(
            isDark: isDark,
            surfaceColor: surfaceColor,
            borderColor: borderColor,
            titleColor: titleColor,
            subColor: subColor,
            brandPrimary: brandPrimary,
            unreadCount: unreadCount,
          ),
          const SizedBox(height: 12),

          // B. NOTIFICATION SOUND STATUS BANNER
          _buildNotificationSoundStatusBanner(
            isDark: isDark,
            surfaceColor: surfaceColor,
            borderColor: borderColor,
            titleColor: titleColor,
            subColor: subColor,
            brandPrimary: brandPrimary,
          ),
          const SizedBox(height: 14),

          // C. FILTER CHIPS
          _buildFilterChips(
            isDark: isDark,
            surfaceColor: surfaceColor,
            borderColor: borderColor,
            titleColor: titleColor,
            subColor: subColor,
            brandPrimary: brandPrimary,
            totalCount: _notifications.length,
            unreadCount: unreadCount,
            readCount: readCount,
          ),
          const SizedBox(height: 16),

          // C. NOTIFICATION LIST OR FILTER EMPTY STATE
          if (filteredList.isEmpty)
            _buildFilterEmptyState(isDark, titleColor, subColor)
          else
            ..._buildGroupedList(
              items: filteredList,
              isDark: isDark,
              surfaceColor: surfaceColor,
              borderColor: borderColor,
              titleColor: titleColor,
              subColor: subColor,
              brandPrimary: brandPrimary,
            ),
        ],
      ),
    );
  }

  // ============================================================
  // UNREAD SUMMARY BANNER
  // ============================================================
  Widget _buildUnreadSummaryBanner({
    required bool isDark,
    required Color surfaceColor,
    required Color borderColor,
    required Color titleColor,
    required Color subColor,
    required Color brandPrimary,
    required int unreadCount,
  }) {
    final hasUnread = unreadCount > 0;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: surfaceColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: hasUnread
              ? brandPrimary.withValues(alpha: isDark ? 0.35 : 0.25)
              : borderColor,
          width: 1.1,
        ),
        boxShadow: isDark ? AppShadows.darkCard : AppShadows.subtle,
      ),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: hasUnread
                  ? (isDark
                        ? AppDarkColors.primaryLight
                        : AppColors.primaryLight)
                  : (isDark
                        ? AppDarkColors.successContainer
                        : AppColors.successContainer),
              shape: BoxShape.circle,
            ),
            child: Icon(
              hasUnread
                  ? Icons.mark_email_unread_rounded
                  : Icons.check_circle_outline_rounded,
              color: hasUnread
                  ? brandPrimary
                  : (isDark ? AppDarkColors.success : AppColors.success),
              size: 18,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  hasUnread
                      ? '$unreadCount unread ${unreadCount == 1 ? 'update' : 'updates'}'
                      : "You're all caught up",
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: titleColor,
                  ),
                ),
                Text(
                  hasUnread
                      ? 'Stay informed about your latest civic reports'
                      : 'All civic updates have been reviewed',
                  style: TextStyle(fontSize: 11.5, color: subColor),
                ),
              ],
            ),
          ),
          if (hasUnread)
            TextButton(
              onPressed: _markAllRead,
              style: TextButton.styleFrom(
                foregroundColor: brandPrimary,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: const Text(
                'Mark all read',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
              ),
            ),
        ],
      ),
    );
  }

  // ============================================================
  // FILTER CHIPS
  // ============================================================
  Widget _buildFilterChips({
    required bool isDark,
    required Color surfaceColor,
    required Color borderColor,
    required Color titleColor,
    required Color subColor,
    required Color brandPrimary,
    required int totalCount,
    required int unreadCount,
    required int readCount,
  }) {
    final filters = [
      {'key': 'All', 'label': 'All ($totalCount)'},
      {'key': 'Unread', 'label': 'Unread ($unreadCount)'},
      {'key': 'Read', 'label': 'Read ($readCount)'},
    ];

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: filters.map((f) {
          final isSelected = _activeFilter == f['key'];
          return Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ChoiceChip(
              label: Text(f['label']!),
              selected: isSelected,
              onSelected: (val) {
                if (val) setState(() => _activeFilter = f['key']!);
              },
              showCheckmark: false,
              selectedColor: brandPrimary,
              backgroundColor: isDark
                  ? AppDarkColors.surfaceElevated
                  : AppColors.surfaceSubdued,
              labelStyle: TextStyle(
                fontSize: 12.5,
                fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                color: isSelected
                    ? Colors.white
                    : (isDark
                          ? AppDarkColors.textPrimary
                          : AppColors.textPrimary),
              ),
              side: BorderSide(
                color: isSelected ? brandPrimary : borderColor,
                width: 1,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            ),
          );
        }).toList(),
      ),
    );
  }

  // ============================================================
  // GROUPED NOTIFICATION LIST
  // ============================================================
  List<Widget> _buildGroupedList({
    required List<AppNotification> items,
    required bool isDark,
    required Color surfaceColor,
    required Color borderColor,
    required Color titleColor,
    required Color subColor,
    required Color brandPrimary,
  }) {
    final Map<String, List<AppNotification>> grouped = {};
    for (final item in items) {
      final group = _getDateGroup(item.createdAt);
      grouped.putIfAbsent(group, () => []).add(item);
    }

    final widgets = <Widget>[];
    const order = ['Today', 'Yesterday', 'Earlier'];

    int globalIndex = 0;
    for (final groupName in order) {
      if (!grouped.containsKey(groupName) || grouped[groupName]!.isEmpty) {
        continue;
      }

      final groupItems = grouped[groupName]!;

      // Header
      widgets.add(
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 4, 10),
          child: Row(
            children: [
              Text(
                groupName,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: isDark
                      ? AppDarkColors.textSecondary
                      : AppColors.textSecondary,
                  letterSpacing: 0.3,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(child: Divider(color: borderColor, height: 1)),
            ],
          ),
        ),
      );

      // Items
      for (final n in groupItems) {
        widgets.add(
          _buildNotificationCard(
            notification: n,
            index: globalIndex++,
            isDark: isDark,
            surfaceColor: surfaceColor,
            borderColor: borderColor,
            titleColor: titleColor,
            subColor: subColor,
            brandPrimary: brandPrimary,
          ),
        );
        widgets.add(const SizedBox(height: 10));
      }
    }

    return widgets;
  }

  // ============================================================
  // INDIVIDUAL NOTIFICATION CARD
  // ============================================================
  Widget _buildNotificationCard({
    required AppNotification notification,
    required int index,
    required bool isDark,
    required Color surfaceColor,
    required Color borderColor,
    required Color titleColor,
    required Color subColor,
    required Color brandPrimary,
  }) {
    final visual = _getNotificationVisual(notification.message, isDark);
    final timeStr = _timeAgo(notification.createdAt);
    final isUnread = !notification.isRead;
    final hasComplaintId = notification.complaintId.isNotEmpty;

    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.0, end: 1.0),
      duration: Duration(milliseconds: 250 + (index * 40).clamp(0, 300)),
      curve: Curves.easeOut,
      builder: (context, value, child) => Opacity(
        opacity: value,
        child: Transform.translate(
          offset: Offset(0, (1 - value) * 12),
          child: child,
        ),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () => _onNotificationTap(notification),
          borderRadius: BorderRadius.circular(16),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: isUnread
                  ? surfaceColor
                  : (isDark
                        ? AppDarkColors.surfaceElevated
                        : AppColors.surfaceSubdued),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: isUnread
                    ? brandPrimary.withValues(alpha: isDark ? 0.45 : 0.35)
                    : borderColor,
                width: isUnread ? 1.2 : 0.8,
              ),
              boxShadow: isUnread
                  ? (isDark ? AppShadows.darkCard : AppShadows.subtle)
                  : [],
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Icon Box
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: visual.bgColor,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(visual.icon, color: visual.color, size: 20),
                ),
                const SizedBox(width: 12),

                // Content Column
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Top row: Title + Time + Unread dot
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              visual.title,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: isUnread ? titleColor : subColor,
                              ),
                            ),
                          ),
                          Text(
                            timeStr,
                            style: TextStyle(fontSize: 11, color: subColor),
                          ),
                          if (isUnread) ...[
                            const SizedBox(width: 6),
                            Container(
                              width: 8,
                              height: 8,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: brandPrimary,
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 5),

                      // Message Body
                      Text(
                        notification.message,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: isUnread
                              ? FontWeight.w600
                              : FontWeight.w400,
                          color: isUnread ? titleColor : subColor,
                          height: 1.35,
                        ),
                      ),

                      // Complaint ID chip if present
                      if (hasComplaintId) ...[
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: isDark
                                    ? AppDarkColors.background
                                    : AppColors.background,
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                  color: borderColor,
                                  width: 0.8,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    '#${notification.complaintId}',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: brandPrimary,
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  Icon(
                                    Icons.arrow_forward_rounded,
                                    size: 11,
                                    color: brandPrimary,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ============================================================
  // EMPTY STATES
  // ============================================================
  Widget _buildZeroNotificationsEmptyState(
    bool isDark,
    Color titleColor,
    Color subColor, {
    Color? surfaceColor,
    Color? borderColor,
    Color? brandPrimary,
  }) {
    final effectiveSurface = surfaceColor ?? (isDark ? AppDarkColors.surface : Colors.white);
    final effectiveBorder = borderColor ?? (isDark ? AppDarkColors.border : AppColors.border);
    final effectiveBrand = brandPrimary ?? (isDark ? AppDarkColors.primary : AppColors.primary);

    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 72,
            height: 72,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: isDark
                  ? AppDarkColors.surfaceElevated
                  : AppColors.surfaceSubdued,
            ),
            child: Icon(
              Icons.notifications_none_rounded,
              color: isDark ? AppDarkColors.textMuted : Colors.grey.shade400,
              size: 38,
            ),
          ),
          const SizedBox(height: 18),
          Text(
            'No notifications yet',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: titleColor,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Updates about your civic reports will appear here.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, color: subColor, height: 1.35),
          ),
          const SizedBox(height: 24),
          _buildNotificationSoundStatusBanner(
            isDark: isDark,
            surfaceColor: effectiveSurface,
            borderColor: effectiveBorder,
            titleColor: titleColor,
            subColor: subColor,
            brandPrimary: effectiveBrand,
          ),
        ],
      ),
    );
  }

  // ============================================================
  // NOTIFICATION SOUND STATUS BANNER
  // ============================================================
  Widget _buildNotificationSoundStatusBanner({
    required bool isDark,
    required Color surfaceColor,
    required Color borderColor,
    required Color titleColor,
    required Color subColor,
    required Color brandPrimary,
  }) {
    return Container(
      key: const Key('notification_sound_status_banner'),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: surfaceColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: borderColor, width: 1.0),
        boxShadow: isDark ? AppShadows.darkCard : AppShadows.subtle,
      ),
      child: Row(
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: brandPrimary.withValues(alpha: isDark ? 0.2 : 0.12),
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.volume_up_rounded,
              color: brandPrimary,
              size: 17,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Check Your Notification Sound',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: titleColor,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'stay_interstellar.wav active for civic alerts',
                  style: TextStyle(fontSize: 11, color: subColor),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
            decoration: BoxDecoration(
              color: isDark ? AppDarkColors.successContainer : AppColors.successContainer,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: isDark ? AppDarkColors.success : AppColors.success,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 5),
                Text(
                  'Active',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: isDark ? AppDarkColors.success : AppColors.success,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterEmptyState(bool isDark, Color titleColor, Color subColor) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 40),
      child: Center(
        child: Column(
          children: [
            Icon(
              Icons.filter_list_off_rounded,
              color: isDark ? AppDarkColors.textMuted : Colors.grey.shade400,
              size: 36,
            ),
            const SizedBox(height: 12),
            Text(
              'No $_activeFilter notifications',
              style: TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w600,
                color: titleColor,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Try selecting another filter tab above.',
              style: TextStyle(fontSize: 12, color: subColor),
            ),
          ],
        ),
      ),
    );
  }

  // ============================================================
  // LOADING SKELETON
  // ============================================================
  Widget _buildLoadingSkeleton(bool isDark) {
    final surfaceColor = isDark ? AppDarkColors.surface : AppColors.surface;
    final borderColor = isDark ? AppDarkColors.border : AppColors.borderSubtle;
    final brandPrimary = isDark ? AppDarkColors.primary : AppColors.primary;

    return ListView(
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.all(18),
      children: [
        Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: CircularProgressIndicator(color: brandPrimary),
          ),
        ),
        ...List.generate(4, (index) {
          return Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: surfaceColor,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: borderColor),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: isDark
                        ? const Color(0xFF162536)
                        : Colors.grey.shade200,
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 120,
                        height: 13,
                        color: isDark
                            ? const Color(0xFF162536)
                            : Colors.grey.shade200,
                      ),
                      const SizedBox(height: 8),
                      Container(
                        width: double.infinity,
                        height: 11,
                        color: isDark
                            ? const Color(0xFF162536)
                            : Colors.grey.shade200,
                      ),
                      const SizedBox(height: 4),
                      Container(
                        width: 160,
                        height: 11,
                        color: isDark
                            ? const Color(0xFF162536)
                            : Colors.grey.shade200,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        }),
      ],
    );
  }

  // ============================================================
  // ERROR STATE
  // ============================================================
  Widget _buildErrorState({
    required bool isDark,
    required String error,
    required Color titleColor,
    required Color subColor,
    required Color brandPrimary,
  }) {
    final isNotLoggedIn = !ApiService.isLoggedIn;

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              isNotLoggedIn
                  ? Icons.lock_outline_rounded
                  : Icons.error_outline_rounded,
              size: 48,
              color: isNotLoggedIn ? brandPrimary : AppColors.error,
            ),
            const SizedBox(height: 16),
            Text(
              isNotLoggedIn
                  ? 'Sign In to View Notifications'
                  : "Couldn't load notifications.",
              style: AppTextStyles.headingMedium.copyWith(
                fontWeight: FontWeight.w700,
                color: titleColor,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              isNotLoggedIn
                  ? 'Log in to your CivicFix account to receive live updates on your reported issues.'
                  : error,
              textAlign: TextAlign.center,
              style: TextStyle(color: subColor, fontSize: 12.5),
            ),
            const SizedBox(height: 20),
            ElevatedButton.icon(
              icon: Icon(
                isNotLoggedIn ? Icons.login_rounded : Icons.refresh_rounded,
                size: 16,
              ),
              label: Text(isNotLoggedIn ? 'Log In' : 'Try Again'),
              onPressed: () {
                if (isNotLoggedIn) {
                  Navigator.of(
                    context,
                  ).push(slideFadeRoute(const LoginScreen()));
                } else {
                  _loadNotifications();
                }
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: brandPrimary,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _NotificationStyle {
  final IconData icon;
  final Color color;
  final Color bgColor;
  final String title;

  _NotificationStyle({
    required this.icon,
    required this.color,
    required this.bgColor,
    required this.title,
  });
}
// ================= MAP SCREEN (Phase 6B: Real Markers, Filters & Navigation) =================

class MapScreen extends StatefulWidget {
  final Future<List<Complaint>> Function()? customComplaintsLoader;

  const MapScreen({super.key, this.customComplaintsLoader});

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> {
  final MapController _mapController = MapController();
  StreamSubscription<Position>? _positionStreamSub;

  double? _latitude;
  double? _longitude;

  bool _loadingLocation = true;
  String? _locationError;

  List<Complaint> _complaints = [];
  bool _loadingComplaints = true;
  String? _complaintsError;

  String _selectedCategory = 'All';
  String _selectedStatus = 'All';
  Complaint? _selectedComplaint;

  @override
  void initState() {
    super.initState();
    _loadCurrentLocation();
    _startLocationStream();
    _loadComplaints();
  }

  @override
  void dispose() {
    _positionStreamSub?.cancel();
    _mapController.dispose();
    super.dispose();
  }

  Future<void> _loadComplaints() async {
    setState(() {
      _loadingComplaints = true;
      _complaintsError = null;
    });
    try {
      final list = widget.customComplaintsLoader != null
          ? await widget.customComplaintsLoader!()
          : await ApiService.getComplaints();
      if (mounted) {
        setState(() {
          _complaints = list;
          _loadingComplaints = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _loadingComplaints = false;
          _complaintsError = ApiService.sanitizeErrorMessage(
            e,
            'Failed to load complaints for map. Please check your connection.',
          );
        });
      }
    }
  }

  void _startLocationStream() {
    try {
      const locationSettings = LocationSettings(
        accuracy: LocationAccuracy.medium,
        distanceFilter: 10,
      );
      _positionStreamSub =
          Geolocator.getPositionStream(
            locationSettings: locationSettings,
          ).listen((Position position) {
            if (!mounted) return;
            final bool hadLocation = _latitude != null && _longitude != null;
            setState(() {
              _latitude = position.latitude;
              _longitude = position.longitude;
              _loadingLocation = false;
            });
            if (!hadLocation) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) {
                  try {
                    _mapController.move(
                      LatLng(position.latitude, position.longitude),
                      15,
                    );
                  } catch (_) {}
                }
              });
            }
          }, onError: (_) {});
    } catch (_) {}
  }

  Future<void> _loadCurrentLocation() async {
    setState(() {
      _loadingLocation = true;
      _locationError = null;
    });

    try {
      final result = await ApiService.getCurrentLocation(
        onCoordinatesAvailable: (lat, lon) {
          if (!mounted) return;
          final bool hadLocation = _latitude != null && _longitude != null;
          setState(() {
            _latitude = lat;
            _longitude = lon;
            _loadingLocation = false;
          });
          if (!hadLocation) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) {
                try {
                  _mapController.move(LatLng(lat, lon), 15);
                } catch (_) {}
              }
            });
          }
        },
      );

      if (!mounted) return;

      setState(() {
        _latitude = result.latitude;
        _longitude = result.longitude;
        _loadingLocation = false;
      });

      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          try {
            _mapController.move(LatLng(result.latitude, result.longitude), 15);
          } catch (_) {}
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingLocation = false;
        _locationError = ApiService.sanitizeErrorMessage(
          e,
          'Could not acquire GPS position. Please check GPS settings and try again.',
        );
      });
    }
  }

  void _goToCurrentLocation() {
    if (_latitude == null || _longitude == null) {
      _loadCurrentLocation();
      return;
    }

    try {
      _mapController.move(LatLng(_latitude!, _longitude!), 16);
    } catch (_) {}
  }

  IconData _getCategoryIcon(String category) {
    final cat = category.toLowerCase();
    if (cat.contains('pothole') || cat.contains('road')) {
      return Icons.warning_amber_rounded;
    } else if (cat.contains('garbage') || cat.contains('waste')) {
      return Icons.delete_outline_rounded;
    } else if (cat.contains('light') || cat.contains('street')) {
      return Icons.lightbulb_outline_rounded;
    } else if (cat.contains('water') || cat.contains('leak')) {
      return Icons.water_drop_outlined;
    } else if (cat.contains('traffic') || cat.contains('sign')) {
      return Icons.traffic_rounded;
    }
    return Icons.report_problem_outlined;
  }

  Color _getStatusColor(String status, bool isDark) {
    if (status == 'Resolved') {
      return isDark ? AppDarkColors.success : kPrimaryGreen;
    } else if (status == 'In Progress') {
      return isDark ? AppDarkColors.warning : const Color(0xFFE08E1D);
    }
    return isDark ? AppDarkColors.error : AppColors.error;
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final hasLocation = _latitude != null && _longitude != null;

    final bgColor = isDark ? AppDarkColors.background : kBackground;
    final surfaceColor = isDark ? AppDarkColors.surface : Colors.white;
    final titleColor = isDark ? AppDarkColors.textPrimary : kTextDark;
    final subColor = isDark ? AppDarkColors.textSecondary : kTextGrey;
    final borderColor = isDark ? AppDarkColors.border : AppColors.borderSubtle;
    final brandPrimary = isDark ? AppDarkColors.primary : kPrimaryGreen;

    // Filter complaints locally for markers
    final filteredComplaints = _complaints.where((c) {
      if (c.latitude == null || c.longitude == null) return false;
      if (c.latitude == 0.0 && c.longitude == 0.0) return false;

      // Category filter
      if (_selectedCategory != 'All') {
        final cCat = c.category.toLowerCase();
        final filterCat = _selectedCategory.toLowerCase();
        if (!cCat.contains(filterCat) && !filterCat.contains(cCat)) {
          return false;
        }
      }

      // Status filter
      if (_selectedStatus != 'All') {
        if (_selectedStatus == 'Active') {
          if (c.status == 'Resolved') return false;
        } else if (_selectedStatus == 'In Progress') {
          if (c.status != 'In Progress') return false;
        } else if (_selectedStatus == 'Resolved') {
          if (c.status != 'Resolved') return false;
        }
      }

      return true;
    }).toList();

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        backgroundColor: bgColor,
        elevation: 0,
        title: Text(
          'Civic Issues Map',
          style: TextStyle(
            color: titleColor,
            fontWeight: FontWeight.w700,
            fontSize: 18,
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'Refresh Map & Issues',
            onPressed: () {
              _loadCurrentLocation();
              _loadComplaints();
            },
            icon: Icon(Icons.refresh_rounded, color: titleColor),
          ),
        ],
      ),
      body: Stack(
        children: [
          // ================= REAL OPENSTREETMAP =================
          FlutterMap(
            mapController: _mapController,
            options: MapOptions(
              initialCenter: hasLocation
                  ? LatLng(_latitude!, _longitude!)
                  : const LatLng(30.3165, 78.0322),
              initialZoom: hasLocation ? 15 : 12,
              minZoom: 4,
              maxZoom: 19,
              onTap: (tapPosition, point) {
                if (_selectedComplaint != null) {
                  setState(() => _selectedComplaint = null);
                }
              },
            ),
            children: [
              TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'com.civicfix.civicfix_app',
              ),

              // Marker Layer for GPS and Real Complaints
              MarkerLayer(
                markers: [
                  // 1. Current GPS Location Marker
                  if (hasLocation)
                    Marker(
                      point: LatLng(_latitude!, _longitude!),
                      width: 50,
                      height: 50,
                      child: Container(
                        decoration: BoxDecoration(
                          color: brandPrimary,
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 3.5),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.25),
                              blurRadius: 8,
                            ),
                          ],
                        ),
                        child: const Icon(
                          Icons.my_location_rounded,
                          color: Colors.white,
                          size: 24,
                        ),
                      ),
                    ),

                  // 2. Real Complaint Issue Markers
                  ...filteredComplaints.map((c) {
                    final isSelected = _selectedComplaint?.id == c.id;
                    final icon = _getCategoryIcon(c.category);
                    final statusCol = _getStatusColor(c.status, isDark);

                    return Marker(
                      point: LatLng(c.latitude!, c.longitude!),
                      width: isSelected ? 48 : 40,
                      height: isSelected ? 48 : 40,
                      child: GestureDetector(
                        onTap: () {
                          setState(() => _selectedComplaint = c);
                        },
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 200),
                          decoration: BoxDecoration(
                            color: surfaceColor,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: isSelected ? brandPrimary : statusCol,
                              width: isSelected ? 3.5 : 2.5,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: isSelected
                                    ? brandPrimary.withValues(alpha: 0.45)
                                    : Colors.black.withValues(alpha: 0.20),
                                blurRadius: isSelected ? 10 : 6,
                                offset: const Offset(0, 2),
                              ),
                            ],
                          ),
                          child: Icon(
                            icon,
                            color: isSelected ? brandPrimary : statusCol,
                            size: isSelected ? 24 : 20,
                          ),
                        ),
                      ),
                    );
                  }),
                ],
              ),
            ],
          ),

          // ================= FILTER BAR AT TOP =================
          Positioned(
            top: 10,
            left: 0,
            right: 0,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Category Filter Chips
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  physics: const BouncingScrollPhysics(),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Row(
                    children:
                        [
                          'All',
                          'Pothole',
                          'Garbage Overflow',
                          'Water Leakage',
                          'Street Light',
                          'Traffic / Signage',
                        ].map((cat) {
                          final isSelected = _selectedCategory == cat;
                          return Padding(
                            padding: const EdgeInsets.only(right: 8.0),
                            child: FilterChip(
                              label: Text(cat),
                              selected: isSelected,
                              onSelected: (selected) {
                                setState(
                                  () => _selectedCategory = selected
                                      ? cat
                                      : 'All',
                                );
                              },
                              backgroundColor: surfaceColor.withValues(
                                alpha: 0.95,
                              ),
                              selectedColor: isDark
                                  ? AppDarkColors.primaryLight
                                  : AppColors.primaryLight,
                              labelStyle: TextStyle(
                                fontSize: 11.5,
                                fontWeight: isSelected
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                color: isSelected
                                    ? (isDark ? Colors.white : brandPrimary)
                                    : (isDark
                                          ? AppDarkColors.textSecondary
                                          : kTextDark),
                              ),
                              side: BorderSide(
                                color: isSelected ? brandPrimary : borderColor,
                                width: 1,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(20),
                              ),
                              showCheckmark: false,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                                vertical: 1,
                              ),
                            ),
                          );
                        }).toList(),
                  ),
                ),
                const SizedBox(height: 6),

                // Status Filter Chips
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  physics: const BouncingScrollPhysics(),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Row(
                    children: ['All', 'Active', 'In Progress', 'Resolved'].map((
                      status,
                    ) {
                      final isSelected = _selectedStatus == status;
                      return Padding(
                        padding: const EdgeInsets.only(right: 8.0),
                        child: ChoiceChip(
                          label: Text(status),
                          selected: isSelected,
                          onSelected: (selected) {
                            setState(
                              () => _selectedStatus = selected ? status : 'All',
                            );
                          },
                          backgroundColor: surfaceColor.withValues(alpha: 0.95),
                          selectedColor: isDark
                              ? const Color(0x331687FF)
                              : const Color(0xFFE8F0FE),
                          labelStyle: TextStyle(
                            fontSize: 11,
                            fontWeight: isSelected
                                ? FontWeight.w700
                                : FontWeight.w500,
                            color: isSelected
                                ? (isDark
                                      ? AppDarkColors.primary
                                      : const Color(0xFF1A73E8))
                                : (isDark
                                      ? AppDarkColors.textMuted
                                      : AppColors.textSecondary),
                          ),
                          side: BorderSide(
                            color: isSelected
                                ? (isDark
                                      ? AppDarkColors.primary
                                      : const Color(0xFF1A73E8))
                                : borderColor,
                            width: 1,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                          showCheckmark: false,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 0,
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ],
            ),
          ),

          // ================= LOCATION / LOADING NOTICES =================
          if (_loadingLocation || _loadingComplaints)
            Positioned(
              top: 86,
              left: 16,
              right: 16,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: surfaceColor.withValues(alpha: 0.95),
                  borderRadius: BorderRadius.circular(12),
                  boxShadow: isDark ? AppShadows.darkCard : AppShadows.subtle,
                  border: Border.all(color: borderColor),
                ),
                child: Row(
                  children: [
                    SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: brandPrimary,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Text(
                      _loadingLocation
                          ? 'Finding your GPS location...'
                          : 'Loading civic issues...',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: titleColor,
                      ),
                    ),
                  ],
                ),
              ),
            )
          else if (_locationError != null || _complaintsError != null)
            Positioned(
              top: 86,
              left: 16,
              right: 16,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: surfaceColor.withValues(alpha: 0.95),
                  borderRadius: BorderRadius.circular(12),
                  boxShadow: isDark ? AppShadows.darkCard : AppShadows.subtle,
                  border: Border.all(color: borderColor),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.location_off_rounded,
                      color: isDark ? AppDarkColors.warning : Colors.orange,
                      size: 18,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _locationError ??
                            _complaintsError ??
                            'Showing city map',
                        style: TextStyle(fontSize: 12, color: subColor),
                      ),
                    ),
                    InkWell(
                      onTap: () {
                        _loadCurrentLocation();
                        _loadComplaints();
                      },
                      child: Text(
                        'Retry',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: brandPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),

          // ================= CURRENT LOCATION FAB =================
          Positioned(
            right: 16,
            bottom: _selectedComplaint != null ? 220 : 24,
            child: FloatingActionButton(
              heroTag: 'map_location_button',
              backgroundColor: surfaceColor,
              elevation: 4,
              onPressed: _goToCurrentLocation,
              child: Icon(Icons.my_location_rounded, color: brandPrimary),
            ),
          ),

          // ================= LEGEND / COUNT CHIP =================
          if (_selectedComplaint == null)
            Positioned(
              left: 16,
              bottom: 24,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: surfaceColor.withValues(alpha: 0.95),
                  borderRadius: BorderRadius.circular(14),
                  boxShadow: isDark ? AppShadows.darkCard : AppShadows.subtle,
                  border: Border.all(color: borderColor),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        color: brandPrimary,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '${filteredComplaints.length} issue${filteredComplaints.length == 1 ? '' : 's'} on map',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: titleColor,
                      ),
                    ),
                  ],
                ),
              ),
            ),

          // ================= COMPLAINT BOTTOM SHEET PREVIEW =================
          if (_selectedComplaint != null)
            Positioned(
              left: 16,
              right: 16,
              bottom: 20,
              child: Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: surfaceColor,
                  borderRadius: BorderRadius.circular(20),
                  boxShadow: isDark
                      ? AppShadows.darkBottomSheet
                      : AppShadows.bottomSheet,
                  border: Border.all(color: borderColor, width: 1.2),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: isDark
                                    ? AppDarkColors.primaryTint
                                    : AppColors.primaryLight,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Icon(
                                _getCategoryIcon(_selectedComplaint!.category),
                                color: brandPrimary,
                                size: 20,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  _selectedComplaint!.category,
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                    color: titleColor,
                                  ),
                                ),
                                Text(
                                  'ID: ${_selectedComplaint!.id}',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: isDark
                                        ? AppDarkColors.textMuted
                                        : AppColors.textMuted,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                        IconButton(
                          icon: const Icon(Icons.close_rounded, size: 20),
                          color: subColor,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(),
                          onPressed: () {
                            setState(() => _selectedComplaint = null);
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        const Icon(
                          Icons.location_on_rounded,
                          size: 14,
                          color: Color(0xFF1A73E8),
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            _selectedComplaint!.location,
                            style: TextStyle(fontSize: 12.5, color: subColor),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: _getStatusColor(
                              _selectedComplaint!.status,
                              isDark,
                            ).withValues(alpha: isDark ? 0.22 : 0.12),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            _selectedComplaint!.status,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: _getStatusColor(
                                _selectedComplaint!.status,
                                isDark,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: isDark
                                ? const Color(0x281687FF)
                                : const Color(0xFFE8F0FE),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            '${_selectedComplaint!.severity} Priority',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: isDark
                                  ? AppDarkColors.primary
                                  : const Color(0xFF1A73E8),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    CivicButton(
                      text: 'View Timeline & Tracking',
                      icon: Icons.timeline_rounded,
                      size: CivicButtonSize.small,
                      onPressed: () {
                        Navigator.of(context).push(
                          slideFadeRoute(
                            TimelineScreen(complaintId: _selectedComplaint!.id),
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class PlaceholderTab extends StatelessWidget {
  final String title;
  const PlaceholderTab({super.key, required this.title});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Text(
        '$title screen\n(coming next)',
        textAlign: TextAlign.center,
        style: const TextStyle(fontSize: 16, color: kTextGrey),
      ),
    );
  }
}
