import 'package:flutter/material.dart';

/// Centralized CivicFIX corner radius system.
abstract final class AppRadius {
  // Radius Scale Values
  static const double xs = 4.0;
  static const double sm = 8.0;
  static const double md = 12.0;
  static const double lg = 16.0;
  static const double xl = 20.0;
  static const double xxl = 24.0;
  static const double full = 999.0;

  // Radius Objects
  static const Radius radiusXs = Radius.circular(xs);
  static const Radius radiusSm = Radius.circular(sm);
  static const Radius radiusMd = Radius.circular(md);
  static const Radius radiusLg = Radius.circular(lg);
  static const Radius radiusXl = Radius.circular(xl);
  static const Radius radiusXxl = Radius.circular(xxl);
  static const Radius radiusFull = Radius.circular(full);

  // BorderRadius Objects
  static const BorderRadius allXs = BorderRadius.all(radiusXs);
  static const BorderRadius allSm = BorderRadius.all(radiusSm);
  static const BorderRadius allMd = BorderRadius.all(radiusMd);
  static const BorderRadius allLg = BorderRadius.all(radiusLg);
  static const BorderRadius allXl = BorderRadius.all(radiusXl);
  static const BorderRadius allXxl = BorderRadius.all(radiusXxl);
  static const BorderRadius allFull = BorderRadius.all(radiusFull);

  // Specialized BorderRadius
  static const BorderRadius topSheet = BorderRadius.vertical(top: radiusXxl);
  static const BorderRadius topCard = BorderRadius.vertical(top: radiusLg);
  static const BorderRadius bottomCard = BorderRadius.vertical(bottom: radiusLg);

  // RoundedRectangleBorder Shapes
  static const RoundedRectangleBorder shapeSm = RoundedRectangleBorder(borderRadius: allSm);
  static const RoundedRectangleBorder shapeMd = RoundedRectangleBorder(borderRadius: allMd);
  static const RoundedRectangleBorder shapeLg = RoundedRectangleBorder(borderRadius: allLg);
  static const RoundedRectangleBorder shapeXl = RoundedRectangleBorder(borderRadius: allXl);
  static const RoundedRectangleBorder shapeXxl = RoundedRectangleBorder(borderRadius: allXxl);
  static const RoundedRectangleBorder shapeFull = RoundedRectangleBorder(borderRadius: allFull);
}
