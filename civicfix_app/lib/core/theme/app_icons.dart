import 'package:flutter/material.dart';

/// Centralized CivicFIX icon library mapping to standard Material icons.
abstract final class AppIcons {
  // Navigation & Core App
  static const IconData home = Icons.home_rounded;
  static const IconData map = Icons.map_rounded;
  static const IconData report = Icons.add_circle_outline_rounded;
  static const IconData reportFilled = Icons.add_circle_rounded;
  static const IconData history = Icons.history_rounded;
  static const IconData profile = Icons.person_rounded;
  static const IconData settings = Icons.settings_rounded;
  static const IconData notifications = Icons.notifications_outlined;

  // Actions & Controls
  static const IconData back = Icons.arrow_back_rounded;
  static const IconData forward = Icons.arrow_forward_rounded;
  static const IconData close = Icons.close_rounded;
  static const IconData check = Icons.check_rounded;
  static const IconData chevronRight = Icons.chevron_right_rounded;
  static const IconData chevronDown = Icons.keyboard_arrow_down_rounded;
  static const IconData search = Icons.search_rounded;
  static const IconData filter = Icons.filter_list_rounded;
  static const IconData refresh = Icons.refresh_rounded;
  static const IconData edit = Icons.edit_outlined;
  static const IconData delete = Icons.delete_outline_rounded;
  static const IconData share = Icons.share_rounded;

  // Media & Camera
  static const IconData camera = Icons.camera_alt_rounded;
  static const IconData photoLibrary = Icons.photo_library_rounded;
  static const IconData image = Icons.image_rounded;

  // Location & Navigation
  static const IconData location = Icons.location_on_rounded;
  static const IconData locationOutline = Icons.location_on_outlined;
  static const IconData myLocation = Icons.my_location_rounded;
  static const IconData navigation = Icons.navigation_rounded;

  // Issue Categories
  static const IconData pothole = Icons.remove_road_rounded;
  static const IconData garbage = Icons.delete_sweep_rounded;
  static const IconData streetLight = Icons.lightbulb_outline_rounded;
  static const IconData waterLeakage = Icons.water_drop_outlined;
  static const IconData waterlogging = Icons.waves_rounded;
  static const IconData trafficLight = Icons.traffic_rounded;
  static const IconData otherIssue = Icons.report_problem_outlined;

  // Status & Alerts
  static const IconData success = Icons.check_circle_rounded;
  static const IconData warning = Icons.warning_amber_rounded;
  static const IconData error = Icons.error_outline_rounded;
  static const IconData info = Icons.info_outline_rounded;
  static const IconData pending = Icons.hourglass_top_rounded;
  static const IconData inProgress = Icons.autorenew_rounded;
  static const IconData resolved = Icons.task_alt_rounded;
}
