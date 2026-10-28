import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/foundation.dart' show debugPrint, kIsWeb, kDebugMode, ValueNotifier;
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:geolocator/geolocator.dart';
import 'package:geocoding/geocoding.dart';
import 'package:image/image.dart' as img;
import 'package:audioplayers/audioplayers.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'core/services/notification_sound_service.dart';


class DetectException implements Exception {
  final String message;
  DetectException(this.message);
  @override
  String toString() => message;
}

class ComplaintSubmissionException implements Exception {
  final String message;
  ComplaintSubmissionException(this.message);
  @override
  String toString() => message;
}

class CategoryValidationException implements Exception {
  final String message;
  CategoryValidationException(this.message);
  @override
  String toString() => message;
}

class ComplaintImageException implements Exception {
  final String message;
  final int? statusCode;
  final bool isNotFound;

  ComplaintImageException(
    this.message, {
    this.statusCode,
    this.isNotFound = false,
  });

  @override
  String toString() => message;
}

class ComplaintImageNotFoundException extends ComplaintImageException {
  final String? diagnostic;
  ComplaintImageNotFoundException(String message, {this.diagnostic})
      : super(message, statusCode: 404, isNotFound: true);
}

class ComplaintImageAuthException extends ComplaintImageException {
  ComplaintImageAuthException(String message, {int statusCode = 401})
      : super(message, statusCode: statusCode);
}

class ComplaintImageNetworkException extends ComplaintImageException {
  ComplaintImageNetworkException(String message)
      : super(message);
}

const String _kProductionBaseUrl = 'https://civicfix-ai-weos.onrender.com';
const String _kLocalHostUrl = 'http://127.0.0.1:8000';
const String _kCustomApiUrl = String.fromEnvironment('API_URL');

/// Base API URL for CivicFix backend communications.
///
/// In release mode, [kDebugMode] is statically false; the compiler dead-code
/// eliminates the debug branch and guarantees the exact production URL is embedded.
///
/// In debug mode, [baseUrl] defaults to [_kLocalHostUrl] (http://127.0.0.1:8000)
/// so that local testing via USB/ADB and ADB reverse works reliably without requiring
/// manual command-line defines. If an explicit `API_URL` is supplied:
/// Active base URL dynamically resolved for CivicFix backend communications.
///
/// In release mode, [kDebugMode] is statically false; guarantees the production URL is used.
/// In debug mode:
/// - If `--dart-define=API_URL=...` is provided, that value is used directly.
/// - Otherwise, defaults to [_kLocalHostUrl] (http://127.0.0.1:8000), but automatically
///   probes and falls back to [_kProductionBaseUrl] if localhost is unreachable from
///   a physical Android device over USB debugging (where 127.0.0.1 refers to the device).
String get baseUrl => ApiService.baseUrl;



class SmartRouteStep {
  final String instruction;
  final String name;
  final double distanceMeters;
  final double durationSeconds;
  final String maneuverType;
  final String? maneuverModifier;

  const SmartRouteStep({
    required this.instruction,
    required this.name,
    required this.distanceMeters,
    required this.durationSeconds,
    this.maneuverType = '',
    this.maneuverModifier,
  });

  factory SmartRouteStep.fromJson(Map<String, dynamic> json) {
    final maneuver = json['maneuver'] as Map<String, dynamic>?;
    return SmartRouteStep(
      instruction: json['instruction'] as String? ?? '',
      name: json['name'] as String? ?? '',
      distanceMeters: (json['distance_meters'] as num?)?.toDouble() ?? 0.0,
      durationSeconds: (json['duration_seconds'] as num?)?.toDouble() ?? 0.0,
      maneuverType: maneuver?['type'] as String? ?? '',
      maneuverModifier: maneuver?['modifier'] as String?,
    );
  }
}

class SmartRoute {
  final String id;
  final String name;
  final double distanceMeters;
  final double durationSeconds;
  final List<LatLng> coordinates;
  final List<SmartRouteStep> steps;
  final bool isFastest;
  final bool isShortest;
  final bool isCivicSmart;
  final String civicScoreStatus;
  final double civicRiskScore;
  final String civicRiskLevel;
  final int nearbyComplaintsCount;
  final Map<String, int> categoryBreakdown;
  final List<String> scoringFactors;
  final String? recommendationReason;
  final List<String> nearbyComplaintIds;
  final RouteWaterloggingIntelligence? waterloggingIntelligence;

  const SmartRoute({
    required this.id,
    required this.name,
    required this.distanceMeters,
    required this.durationSeconds,
    required this.coordinates,
    required this.steps,
    this.isFastest = false,
    this.isShortest = false,
    this.isCivicSmart = false,
    this.civicScoreStatus = 'scored',
    this.civicRiskScore = 0.0,
    this.civicRiskLevel = 'Low',
    this.nearbyComplaintsCount = 0,
    this.categoryBreakdown = const {},
    this.scoringFactors = const [],
    this.recommendationReason,
    this.nearbyComplaintIds = const [],
    this.waterloggingIntelligence,
  });

  /// Waterlogging complaints count on this specific route corridor.
  int get waterloggingComplaintsCount =>
      waterloggingIntelligence?.complaintsCount ?? (categoryBreakdown['Waterlogging / Drainage'] ?? 0);

  /// Waterlogging risk level on this specific route corridor.
  String get waterloggingRiskLevel =>
      waterloggingIntelligence?.riskLevel ?? (waterloggingComplaintsCount > 0 ? 'Moderate' : 'None');

  /// Duration formatted as "X min" or "X hr Y min".
  String get formattedDuration {
    final totalMinutes = (durationSeconds / 60).round();
    if (totalMinutes < 60) {
      return '$totalMinutes min';
    }
    final hours = totalMinutes ~/ 60;
    final minutes = totalMinutes % 60;
    return minutes > 0 ? '$hours hr $minutes min' : '$hours hr';
  }

  /// Distance formatted as "X.X km" or "X m".
  String get formattedDistance {
    if (distanceMeters < 1000) {
      return '${distanceMeters.round()} m';
    }
    return '${(distanceMeters / 1000).toStringAsFixed(1)} km';
  }

  factory SmartRoute.fromJson(Map<String, dynamic> json) {
    final geometry = json['geometry'] as Map<String, dynamic>? ?? {};
    final rawCoords = geometry['coordinates'] as List? ?? [];
    final List<LatLng> points = [];

    for (final item in rawCoords) {
      if (item is List && item.length >= 2) {
        // GeoJSON coordinates use [longitude, latitude] -> convert to LatLng(latitude, longitude)
        final lon = (item[0] as num).toDouble();
        final lat = (item[1] as num).toDouble();
        points.add(LatLng(lat, lon));
      }
    }

    final rawSteps = json['steps'] as List? ?? [];
    final steps = rawSteps
        .map((s) => SmartRouteStep.fromJson(s as Map<String, dynamic>))
        .toList();

    final civicScoring = json['civic_scoring'] as Map<String, dynamic>?;
    final rawBreakdown = civicScoring?['category_breakdown'] as Map<String, dynamic>? ?? {};
    final categoryBreakdown = <String, int>{};
    rawBreakdown.forEach((k, v) {
      if (v is num) categoryBreakdown[k] = v.toInt();
    });

    final rawFactors = civicScoring?['scoring_factors'] as List? ?? [];
    final scoringFactors = rawFactors.map((e) => e.toString()).toList();

    final rawNearbyIds = civicScoring?['nearby_complaint_ids'] as List? ?? [];
    final nearbyComplaintIds = rawNearbyIds.map((e) => e.toString()).toList();

    final riskScore = (civicScoring?['risk_score'] as num?)?.toDouble() ?? 0.0;
    final riskLevel = civicScoring?['risk_level'] as String? ?? 'Low';
    final count = (civicScoring?['nearby_complaints_count'] as num?)?.toInt() ?? 0;

    final rawWl = json['waterlogging_intelligence'] as Map<String, dynamic>?;
    final wlIntel = rawWl != null ? RouteWaterloggingIntelligence.fromJson(rawWl) : null;

    return SmartRoute(
      id: json['id'] as String? ?? 'route_0',
      name: json['name'] as String? ?? 'Standard Route',
      distanceMeters: (json['distance_meters'] as num?)?.toDouble() ?? 0.0,
      durationSeconds: (json['duration_seconds'] as num?)?.toDouble() ?? 0.0,
      coordinates: points,
      steps: steps,
      isFastest: json['is_fastest'] == true,
      isShortest: json['is_shortest'] == true,
      isCivicSmart: json['is_civic_smart'] == true,
      civicScoreStatus: json['civic_score_status'] as String? ?? 'scored',
      civicRiskScore: riskScore,
      civicRiskLevel: riskLevel,
      nearbyComplaintsCount: count,
      categoryBreakdown: categoryBreakdown,
      scoringFactors: scoringFactors,
      recommendationReason: json['recommendation_reason'] as String?,
      nearbyComplaintIds: nearbyComplaintIds,
      waterloggingIntelligence: wlIntel,
    );
  }
}

class RouteWaterloggingIntelligence {
  final int complaintsCount;
  final String riskLevel; // "None", "Low", "Moderate", "High"
  final List<String> factors;
  final String assessment;
  final List<String> nearbyComplaintIds;
  final String disclaimer;

  const RouteWaterloggingIntelligence({
    this.complaintsCount = 0,
    this.riskLevel = 'None',
    this.factors = const [],
    this.assessment = '',
    this.nearbyComplaintIds = const [],
    this.disclaimer = '',
  });

  factory RouteWaterloggingIntelligence.fromJson(Map<String, dynamic> json) {
    final rawFactors = json['waterlogging_factors'] as List? ?? [];
    final rawIds = json['nearby_waterlogging_complaint_ids'] as List? ?? [];
    return RouteWaterloggingIntelligence(
      complaintsCount: (json['waterlogging_complaints_count'] as num?)?.toInt() ?? 0,
      riskLevel: json['waterlogging_risk_level'] as String? ?? 'None',
      factors: rawFactors.map((e) => e.toString()).toList(),
      assessment: json['waterlogging_assessment'] as String? ?? '',
      nearbyComplaintIds: rawIds.map((e) => e.toString()).toList(),
      disclaimer: json['disclaimer'] as String? ?? '',
    );
  }
}

class WeatherCurrent {
  final String time;
  final double temperatureC;
  final double apparentTemperatureC;
  final int relativeHumidityPct;
  final double precipitationMm;
  final double rainMm;
  final int? weatherCode;
  final String condition;
  final String icon;
  final double windSpeedKmh;
  final bool isDay;
  final bool isRaining;

  const WeatherCurrent({
    required this.time,
    required this.temperatureC,
    required this.apparentTemperatureC,
    required this.relativeHumidityPct,
    required this.precipitationMm,
    required this.rainMm,
    this.weatherCode,
    required this.condition,
    required this.icon,
    required this.windSpeedKmh,
    this.isDay = true,
    this.isRaining = false,
  });

  factory WeatherCurrent.fromJson(Map<String, dynamic> json) {
    return WeatherCurrent(
      time: json['time'] as String? ?? '',
      temperatureC: (json['temperature_c'] as num?)?.toDouble() ?? 0.0,
      apparentTemperatureC: (json['apparent_temperature_c'] as num?)?.toDouble() ?? 0.0,
      relativeHumidityPct: (json['relative_humidity_pct'] as num?)?.toInt() ?? 0,
      precipitationMm: (json['precipitation_mm'] as num?)?.toDouble() ?? 0.0,
      rainMm: (json['rain_mm'] as num?)?.toDouble() ?? 0.0,
      weatherCode: (json['weather_code'] as num?)?.toInt(),
      condition: json['condition'] as String? ?? 'Clear',
      icon: json['icon'] as String? ?? 'clear',
      windSpeedKmh: (json['wind_speed_kmh'] as num?)?.toDouble() ?? 0.0,
      isDay: json['is_day'] != false,
      isRaining: json['is_raining'] == true,
    );
  }
}

class WeatherForecastItem {
  final String time;
  final double temperatureC;
  final int precipitationProbabilityPct;
  final double precipitationMm;
  final double rainMm;
  final int weatherCode;
  final String condition;
  final String icon;

  const WeatherForecastItem({
    required this.time,
    required this.temperatureC,
    required this.precipitationProbabilityPct,
    required this.precipitationMm,
    required this.rainMm,
    required this.weatherCode,
    required this.condition,
    required this.icon,
  });

  String get formattedHour {
    if (time.isEmpty) return '';
    try {
      final parsed = DateTime.parse(time);
      final hour = parsed.hour;
      final suffix = hour >= 12 ? 'PM' : 'AM';
      final h12 = hour % 12 == 0 ? 12 : hour % 12;
      return '$h12 $suffix';
    } catch (_) {
      if (time.contains('T')) {
        return time.split('T').last.substring(0, 5);
      }
      return time;
    }
  }

  factory WeatherForecastItem.fromJson(Map<String, dynamic> json) {
    return WeatherForecastItem(
      time: json['time'] as String? ?? '',
      temperatureC: (json['temperature_c'] as num?)?.toDouble() ?? 0.0,
      precipitationProbabilityPct: (json['precipitation_probability_pct'] as num?)?.toInt() ?? 0,
      precipitationMm: (json['precipitation_mm'] as num?)?.toDouble() ?? 0.0,
      rainMm: (json['rain_mm'] as num?)?.toDouble() ?? 0.0,
      weatherCode: (json['weather_code'] as num?)?.toInt() ?? 0,
      condition: json['condition'] as String? ?? 'Clear',
      icon: json['icon'] as String? ?? 'clear',
    );
  }
}

class WeatherInfo {
  final bool isAvailable;
  final String status;
  final String? message;
  final String provider;
  final String license;
  final String attribution;
  final String? fetchedAt;
  final bool isStale;
  final bool fromCache;
  final String locationName;
  final double latitude;
  final double longitude;
  final String forecastPeriod;
  final WeatherCurrent? current;
  final int maxRainProbabilityPct;
  final double totalForecastRainMm;
  final bool rainExpected;
  final List<WeatherForecastItem> forecastHourly;

  const WeatherInfo({
    required this.isAvailable,
    required this.status,
    this.message,
    this.provider = 'Open-Meteo',
    this.license = 'CC BY 4.0 (Creative Commons Attribution 4.0 International)',
    this.attribution = 'Weather data by Open-Meteo.com',
    this.fetchedAt,
    this.isStale = false,
    this.fromCache = false,
    required this.locationName,
    required this.latitude,
    required this.longitude,
    this.forecastPeriod = 'Next 6 Hours',
    this.current,
    this.maxRainProbabilityPct = 0,
    this.totalForecastRainMm = 0.0,
    this.rainExpected = false,
    this.forecastHourly = const [],
  });

  factory WeatherInfo.unavailable({
    String? message,
    required double lat,
    required double lon,
    String? locationName,
  }) {
    return WeatherInfo(
      isAvailable: false,
      status: 'unavailable',
      message: message ?? 'Weather information currently unavailable.',
      provider: 'Open-Meteo',
      license: 'CC BY 4.0',
      attribution: 'Weather data by Open-Meteo.com',
      locationName: locationName ?? '$lat, $lon',
      latitude: lat,
      longitude: lon,
      forecastPeriod: 'Unavailable',
    );
  }

  factory WeatherInfo.fromJson(Map<String, dynamic> json) {
    final isAvail = json['is_available'] == true;
    final loc = json['location'] as Map<String, dynamic>? ?? {};
    final summ = json['summary'] as Map<String, dynamic>? ?? {};
    final currentJson = json['current'] as Map<String, dynamic>?;
    final rawHourly = json['forecast_hourly'] as List? ?? [];

    return WeatherInfo(
      isAvailable: isAvail,
      status: json['status'] as String? ?? (isAvail ? 'ok' : 'unavailable'),
      message: json['message'] as String?,
      provider: json['provider'] as String? ?? 'Open-Meteo',
      license: json['license'] as String? ?? 'CC BY 4.0',
      attribution: json['attribution'] as String? ?? 'Weather data by Open-Meteo.com',
      fetchedAt: json['fetched_at'] as String?,
      isStale: json['is_stale'] == true,
      fromCache: json['from_cache'] == true,
      locationName: loc['name'] as String? ?? '${loc['latitude'] ?? ''}, ${loc['longitude'] ?? ''}',
      latitude: (loc['latitude'] as num?)?.toDouble() ?? 0.0,
      longitude: (loc['longitude'] as num?)?.toDouble() ?? 0.0,
      forecastPeriod: json['forecast_period'] as String? ?? 'Next 6 Hours',
      current: currentJson != null ? WeatherCurrent.fromJson(currentJson) : null,
      maxRainProbabilityPct: (summ['max_rain_probability_pct'] as num?)?.toInt() ?? 0,
      totalForecastRainMm: (summ['total_forecast_rain_mm'] as num?)?.toDouble() ?? 0.0,
      rainExpected: summ['rain_expected'] == true,
      forecastHourly: rawHourly
          .map((h) => WeatherForecastItem.fromJson(h as Map<String, dynamic>))
          .toList(),
    );
  }
}

class EmergencyPlace {
  final String name;
  final String placeType; // "hospital" or "police"
  final String address;
  final double latitude;
  final double longitude;
  final double? distanceMeters;
  final String? phone;
  final String source;

  const EmergencyPlace({
    required this.name,
    required this.placeType,
    required this.address,
    required this.latitude,
    required this.longitude,
    this.distanceMeters,
    this.phone,
    this.source = 'Geoapify Places',
  });

  String get formattedDistance {
    if (distanceMeters == null) return '';
    if (distanceMeters! < 1000) {
      return '${distanceMeters!.round()} m away';
    }
    return '${(distanceMeters! / 1000).toStringAsFixed(1)} km away';
  }

  factory EmergencyPlace.fromJson(Map<String, dynamic> json) {
    return EmergencyPlace(
      name: json['name'] as String? ?? 'Emergency Facility',
      placeType: json['place_type'] as String? ?? 'hospital',
      address: json['address'] as String? ?? '',
      latitude: (json['latitude'] as num).toDouble(),
      longitude: (json['longitude'] as num).toDouble(),
      distanceMeters: (json['distance_meters'] as num?)?.toDouble(),
      phone: json['phone'] as String?,
      source: json['source'] as String? ?? 'Geoapify Places',
    );
  }
}

class RouteWaypoint {
  final String name;
  final double latitude;
  final double longitude;
  final String? category;
  final String? address;

  const RouteWaypoint({
    required this.name,
    required this.latitude,
    required this.longitude,
    this.category,
    this.address,
  });

  Map<String, dynamic> toJson() => {
    'name': name,
    'latitude': latitude,
    'longitude': longitude,
    if (category != null) 'category': category,
    if (address != null) 'address': address,
  };

  factory RouteWaypoint.fromJson(Map<String, dynamic> json) {
    return RouteWaypoint(
      name: json['name'] as String? ?? 'Stop',
      latitude: (json['latitude'] as num).toDouble(),
      longitude: (json['longitude'] as num).toDouble(),
      category: json['category'] as String?,
      address: json['address'] as String?,
    );
  }
}

class CityPlace {
  final String id;
  final String name;
  final String category;
  final String categoryLabel;
  final String address;
  final double latitude;
  final double longitude;
  final double distanceMeters;
  final String? phone;
  final String? website;
  final String? openingHours;
  final String source;

  const CityPlace({
    required this.id,
    required this.name,
    required this.category,
    required this.categoryLabel,
    required this.address,
    required this.latitude,
    required this.longitude,
    required this.distanceMeters,
    this.phone,
    this.website,
    this.openingHours,
    this.source = 'Geoapify Places',
  });

  String get formattedDistance {
    if (distanceMeters < 1000) {
      return '${distanceMeters.round()} m away';
    }
    return '${(distanceMeters / 1000).toStringAsFixed(1)} km away';
  }

  factory CityPlace.fromJson(Map<String, dynamic> json) {
    return CityPlace(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? 'Nearby Place',
      category: json['category'] as String? ?? '',
      categoryLabel: json['category_label'] as String? ?? 'Essential Stop',
      address: json['address'] as String? ?? '',
      latitude: (json['latitude'] as num?)?.toDouble() ?? 0.0,
      longitude: (json['longitude'] as num?)?.toDouble() ?? 0.0,
      distanceMeters: (json['distance_meters'] as num?)?.toDouble() ?? 0.0,
      phone: json['phone'] as String?,
      website: json['website'] as String?,
      openingHours: json['opening_hours'] as String?,
      source: json['source'] as String? ?? 'Geoapify Places',
    );
  }

  RouteWaypoint toWaypoint() {
    return RouteWaypoint(
      name: name,
      latitude: latitude,
      longitude: longitude,
      category: category,
      address: address,
    );
  }
}

class DestinationPlace {
  final String title;
  final String subtitle;
  final double latitude;
  final double longitude;
  final double? distanceMeters;
  final String? phone;
  final String? placeType;

  const DestinationPlace({
    required this.title,
    required this.subtitle,
    required this.latitude,
    required this.longitude,
    this.distanceMeters,
    this.phone,
    this.placeType,
  });

  factory DestinationPlace.fromJson(Map<String, dynamic> json) {
    return DestinationPlace(
      title: json['title'] as String? ?? '',
      subtitle: json['subtitle'] as String? ?? '',
      latitude: (json['latitude'] as num).toDouble(),
      longitude: (json['longitude'] as num).toDouble(),
      distanceMeters: (json['distance_meters'] as num?)?.toDouble(),
      phone: json['phone'] as String?,
      placeType: json['place_type'] as String?,
    );
  }
}

class AppUser {
  final String id;
  final String name;
  final String email;
  final String role;

  AppUser({
    required this.id,
    required this.name,
    required this.email,
    this.role = 'citizen',
  });

  bool get isReviewerOrAdmin =>
      role == 'admin' || role == 'municipality' || role == 'reviewer';

  factory AppUser.fromJson(Map<String, dynamic> json) {
    return AppUser(
      id: json['id'] ?? '',
      name: json['name'] ?? '',
      email: json['email'] ?? '',
      role: json['role'] as String? ?? 'citizen',
    );
  }
}

class AppNotification {
  final String id;
  final String complaintId;
  final String message;
  final bool isRead;
  final String createdAt;

  AppNotification({
    required this.id,
    required this.complaintId,
    required this.message,
    required this.isRead,
    required this.createdAt,
  });

  factory AppNotification.fromJson(Map<String, dynamic> json) {
    return AppNotification(
      id: json['id'],
      complaintId: json['complaint_id'],
      message: json['message'],
      isRead: json['is_read'],
      createdAt: json['created_at'],
    );
  }
}

// NEW: Result of a device GPS lookup — coordinates plus a best-effort
// human-readable address from reverse geocoding.
class LocationResult {
  final double latitude;
  final double longitude;
  final String address;

  LocationResult({
    required this.latitude,
    required this.longitude,
    required this.address,
  });
}

class Complaint {
  final String id;
  final String category;
  final String severity;
  final String status;
  final String location;
  // NEW — optional, only populated if the backend sends them. Every read
  // is defensive (falls back to null) so this never breaks if a field is
  // missing from your current API response.
  final String? createdAt;
  final String? assignedOfficerName;
  final String? assignedDepartmentName;
  final double? latitude;
  final double? longitude;
  final int? roadDamageScore;
  final String? imageStoragePath;
  final String? imageUrl;
  final double? distanceToRouteMeters;

  Complaint({
    required this.id,
    required this.category,
    required this.severity,
    required this.status,
    required this.location,
    this.createdAt,
    this.assignedOfficerName,
    this.assignedDepartmentName,
    this.latitude,
    this.longitude,
    this.roadDamageScore,
    this.imageStoragePath,
    this.imageUrl,
    this.distanceToRouteMeters,
  });

  factory Complaint.fromJson(Map<String, dynamic> json) {
    return Complaint(
      id: json['id'] as String? ?? '',
      category: json['category'] as String? ?? 'General',
      severity: json['severity'] as String? ?? 'Medium',
      status: json['status'] as String? ?? 'Submitted',
      location: json['location'] as String? ?? '',
      createdAt: (json['created_at'] ?? json['reported_at']) as String?,
      assignedOfficerName: json['assigned_officer_name'] as String?,
      assignedDepartmentName: json['assigned_department_name'] as String?,
      latitude: (json['latitude'] as num?)?.toDouble(),
      longitude: (json['longitude'] as num?)?.toDouble(),
      roadDamageScore: (json['road_damage_score'] as num?)?.toInt(),
      imageStoragePath: json['image_storage_path'] as String?,
      imageUrl: json['image_url'] as String?,
      distanceToRouteMeters: (json['distance_to_route_meters'] as num?)?.toDouble(),
    );
  }
}

// NEW: A single nearby-road candidate returned by GET /nearby-roads —
// name and road_type are shown exactly as the backend sends them
// (never fabricated), distance is in meters from the user's GPS point.
class NearbyRoad {
  final String name;
  final String roadType;
  final double distanceMeters;
  final double latitude;
  final double longitude;
  // NEW (landmark-naming feature): set only when the backend genuinely
  // matched this road to a real, nearby named place (e.g. "Graphic
  // Era") — null for roads with an official name or no genuine match.
  // Purely additive/nullable, shown as an optional subtitle in the UI.
  final String? placeContext;

  NearbyRoad({
    required this.name,
    required this.roadType,
    required this.distanceMeters,
    required this.latitude,
    required this.longitude,
    this.placeContext,
  });

  factory NearbyRoad.fromJson(Map<String, dynamic> json) {
    return NearbyRoad(
      name: json['name'] as String? ?? 'Unnamed road',
      roadType: json['road_type'] as String? ?? 'road',
      distanceMeters: (json['distance_meters'] as num?)?.toDouble() ?? 0.0,
      latitude: (json['latitude'] as num).toDouble(),
      longitude: (json['longitude'] as num).toDouble(),
      placeContext: json['place_context'] as String?,
    );
  }
}

// NEW (landmark-naming feature): a real, named nearby place (university,
// hospital, market, etc.) returned by GET /nearby-roads alongside road
// candidates — used to (a) label unnamed roads honestly and (b) show
// landmark markers on the live map. Name/category are exactly what the
// backend sends (sourced from real OSM data), never invented client-side.
class NearbyPlace {
  final String name;
  final String category;
  final double latitude;
  final double longitude;
  final double distanceMeters;

  NearbyPlace({
    required this.name,
    required this.category,
    required this.latitude,
    required this.longitude,
    required this.distanceMeters,
  });

  factory NearbyPlace.fromJson(Map<String, dynamic> json) {
    return NearbyPlace(
      name: json['name'] as String? ?? '',
      category: json['category'] as String? ?? 'place',
      latitude: (json['latitude'] as num).toDouble(),
      longitude: (json['longitude'] as num).toDouble(),
      distanceMeters: (json['distance_meters'] as num?)?.toDouble() ?? 0.0,
    );
  }
}

// NEW: wraps both lists returned together by GET /nearby-roads so the
// caller gets road candidates and nearby places from a single request —
// no extra API call needed for the places used to label/annotate roads.
class NearbyRoadsResult {
  final List<NearbyRoad> roads;
  final List<NearbyPlace> places;

  NearbyRoadsResult({required this.roads, required this.places});
}

class ApiService {
  static String _activeBaseUrl = !kDebugMode
      ? _kProductionBaseUrl
      : (bool.hasEnvironment('API_URL')
          ? (_kCustomApiUrl == 'production'
              ? _kProductionBaseUrl
              : (_kCustomApiUrl == 'local' ? _kLocalHostUrl : _kCustomApiUrl))
          : _kLocalHostUrl);

  static String get baseUrl => _activeBaseUrl;

  static void setBaseUrl(String url) {
    _activeBaseUrl = url;
  }

  static http.Client _httpClient = http.Client();
  static http.Client get httpClient => _httpClient;

  static void resetHttpClient() {
    try {
      _httpClient.close();
    } catch (_) {}
    _httpClient = http.Client();
  }

  /// Predictable Base URL Management:
  /// Disables silent background switching to preserve environment predictability.
  /// If the user wishes to target production, they provide --dart-define=API_URL=production
  /// or invoke [setBaseUrl].
  static Future<void> probeAndEnsureBaseUrl() async {
    // Disabled silent environment switching to maintain predictability.
  }

  static bool _shouldFallbackToProduction(Object error) => false;

  static void fallbackToProduction() {
    // Disabled silent environment switching.
  }

  /// Fetches authentic citizen visual evidence image bytes with Bearer authentication,
  /// structured exception handling, and reliable URL resolution.
  static Future<Uint8List> fetchComplaintImageBytes(
    String complaintId, {
    String? rawImageUrl,
  }) async {
    String targetUrl;
    if (rawImageUrl != null && rawImageUrl.trim().isNotEmpty) {
      final trimmed = rawImageUrl.trim();
      if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
        targetUrl = trimmed;
      } else if (trimmed.startsWith('/')) {
        targetUrl = '$baseUrl$trimmed';
      } else if (!trimmed.contains(':\\') && !trimmed.contains(':/')) {
        targetUrl = '$baseUrl/$trimmed';
      } else {
        targetUrl = '$baseUrl/complaints/$complaintId/image';
      }
    } else {
      targetUrl = '$baseUrl/complaints/$complaintId/image';
    }

    final uri = Uri.parse(targetUrl);
    final headers = <String, String>{
      if (authToken != null && authToken!.isNotEmpty)
        'Authorization': 'Bearer $authToken',
    };

    final isExternal = (targetUrl.startsWith('http://') || targetUrl.startsWith('https://')) &&
        !targetUrl.startsWith(baseUrl);
    final fallbackUrl = '$baseUrl/complaints/$complaintId/image';

    http.Response response;
    try {
      response = await http.get(uri, headers: headers).timeout(const Duration(seconds: 15));
    } on SocketException catch (e) {
      if (isExternal && complaintId.isNotEmpty && targetUrl != fallbackUrl) {
        try {
          final fallbackResp = await http.get(Uri.parse(fallbackUrl), headers: headers).timeout(const Duration(seconds: 15));
          if (fallbackResp.statusCode == 200 && fallbackResp.bodyBytes.isNotEmpty) {
            return fallbackResp.bodyBytes;
          }
        } catch (_) {}
      }
      final isLocal = baseUrl.contains('127.0.0.1') || baseUrl.contains('localhost');
      final hint = isLocal
          ? ' Ensure backend is running on development PC and "adb reverse tcp:8000 tcp:8000" is active.'
          : '';
      throw ComplaintImageNetworkException(
        'Connection refused to $targetUrl.$hint (${e.message})',
      );
    } on TimeoutException {
      if (isExternal && complaintId.isNotEmpty && targetUrl != fallbackUrl) {
        try {
          final fallbackResp = await http.get(Uri.parse(fallbackUrl), headers: headers).timeout(const Duration(seconds: 15));
          if (fallbackResp.statusCode == 200 && fallbackResp.bodyBytes.isNotEmpty) {
            return fallbackResp.bodyBytes;
          }
        } catch (_) {}
      }
      throw ComplaintImageNetworkException('Connection timed out while fetching visual evidence from $targetUrl.');
    } catch (e) {
      if (isExternal && complaintId.isNotEmpty && targetUrl != fallbackUrl) {
        try {
          final fallbackResp = await http.get(Uri.parse(fallbackUrl), headers: headers).timeout(const Duration(seconds: 15));
          if (fallbackResp.statusCode == 200 && fallbackResp.bodyBytes.isNotEmpty) {
            return fallbackResp.bodyBytes;
          }
        } catch (_) {}
      }
      throw ComplaintImageNetworkException('Network error fetching visual evidence: $e');
    }

    if (response.statusCode == 200) {
      if (response.bodyBytes.isEmpty) {
        throw ComplaintImageNotFoundException(
          'Original citizen image unavailable',
          diagnostic: 'Server returned HTTP 200 with an empty body (0 bytes).',
        );
      }
      return response.bodyBytes;
    }

    // If an external URL failed with 400/404, fallback to authentic local backend image endpoint
    if (isExternal && complaintId.isNotEmpty && targetUrl != fallbackUrl) {
      try {
        final fallbackResp = await http.get(Uri.parse(fallbackUrl), headers: headers).timeout(const Duration(seconds: 15));
        if (fallbackResp.statusCode == 200 && fallbackResp.bodyBytes.isNotEmpty) {
          return fallbackResp.bodyBytes;
        }
      } catch (_) {}
    }

    // In debug mode, if active backend returned 404, check local host for authentic disk image
    if (response.statusCode == 404 && kDebugMode && complaintId.isNotEmpty && !baseUrl.contains('127.0.0.1')) {
      try {
        final localUrl = '$_kLocalHostUrl/complaints/$complaintId/image';
        final localResp = await http.get(Uri.parse(localUrl), headers: headers).timeout(const Duration(seconds: 5));
        if (localResp.statusCode == 200 && localResp.bodyBytes.isNotEmpty) {
          return localResp.bodyBytes;
        }
      } catch (_) {}
    }

    if (response.statusCode == 404) {
      String serverDetail = 'Original citizen image unavailable: No persisted image found on server';
      try {
        final decoded = jsonDecode(response.body);
        if (decoded is Map && decoded['detail'] != null) {
          serverDetail = decoded['detail'].toString();
        }
      } catch (_) {}
      throw ComplaintImageNotFoundException(
        'Original citizen image unavailable',
        diagnostic: serverDetail,
      );
    } else if (response.statusCode == 401 || response.statusCode == 403) {
      throw ComplaintImageAuthException(
        'Authentication required to inspect visual evidence (HTTP ${response.statusCode}).',
        statusCode: response.statusCode,
      );
    } else {
      throw ComplaintImageException(
        'Server returned HTTP ${response.statusCode} while loading image.',
        statusCode: response.statusCode,
      );
    }
  }

  // Holds the logged-in user's info for as long as the app stays open.
  // (Simple in-memory session — resets if the app is fully restarted.
  // Good enough for a demo; a real app would persist this with
  // shared_preferences or secure storage.)
  static String? authToken;
  static AppUser? currentUser;
  static Geocoding? _geocodingInstance;
  static Geocoding? get _geocoding {
    if (_geocodingInstance == null) {
      try {
        _geocodingInstance = Geocoding();
      } catch (_) {}
    }
    return _geocodingInstance;
  }

  static bool get isLoggedIn => authToken != null;

  // NEW: Gets the device's real current GPS position and reverse-geocodes
  // it into a readable address. Throws with a user-facing message if
  // location services or permission aren't available — the caller should
  // catch this and show it (and let the user retry or type manually).
  static Future<LocationResult> getCurrentLocation({
    void Function(double lat, double lon)? onCoordinatesAvailable,
  }) async {
    final serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      throw Exception('Location services are turned off. Please enable GPS.');
    }

    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied) {
        throw Exception('Location permission denied.');
      }
    }
    if (permission == LocationPermission.deniedForever) {
      throw Exception(
          'Location permission is permanently denied. Enable it from app settings.');
    }

    Position? position;

    // 1. Try getLastKnownPosition() first for instant warm-start
    try {
      position = await Geolocator.getLastKnownPosition();
      if (position != null && onCoordinatesAvailable != null) {
        onCoordinatesAvailable(position.latitude, position.longitude);
      }
    } catch (_) {}

    // 2. If no cached position, request fresh GPS with a single bounded ~6s attempt (NO secondary waterfall)
    if (position == null) {
      try {
        final freshPosition = await Geolocator.getCurrentPosition(
          desiredAccuracy: LocationAccuracy.medium,
          timeLimit: const Duration(seconds: 6),
        ).timeout(
          const Duration(seconds: 6),
          onTimeout: () =>
              throw TimeoutException('fresh_gps_timeout', const Duration(seconds: 6)),
        );
        position = freshPosition;
        if (onCoordinatesAvailable != null) {
          onCoordinatesAvailable(position.latitude, position.longitude);
        }
      } catch (_) {}
    }

    if (position == null) {
      throw Exception(
          'Could not acquire GPS position. Please check GPS reception and try again.');
    }

    // 3. Default to coordinate-based address; upgrade to street address via non-blocking geocoding
    String address =
        '${position.latitude.toStringAsFixed(4)}° N, ${position.longitude.toStringAsFixed(4)}° E';
    try {
      final g = _geocoding;
      if (g != null) {
        final placemarks = await g
            .placemarkFromCoordinates(position.latitude, position.longitude)
            .timeout(
              const Duration(seconds: 4),
              onTimeout: () =>
                  throw TimeoutException('geocoding_timeout', const Duration(seconds: 4)),
            );
        if (placemarks.isNotEmpty) {
          final p = placemarks.first;
          final parts = [p.street, p.subLocality, p.locality]
              .where((s) => s != null && s.trim().isNotEmpty)
              .toList();
          if (parts.isNotEmpty) address = parts.join(', ');
        }
      }
    } catch (_) {
      // Reverse geocoding can fail or timeout — we keep coordinate-based fallback above.
    }

    return LocationResult(
      latitude: position.latitude,
      longitude: position.longitude,
      address: address,
    );
  }

  static const Duration defaultTimeout = Duration(seconds: 20);
  static const Duration officerLoginTimeout = Duration(seconds: 60);
  static const Duration quickTimeout = Duration(seconds: 15);
  static const Duration submitTimeout = Duration(seconds: 30);

  /// Sanitizes raw network/client exceptions into clean, user-friendly messages
  /// without exposing stack traces, internal URLs, SQL errors, or sensitive data.
  static String sanitizeErrorMessage(Object error, [String fallback = 'An unexpected error occurred. Please try again.']) {
    if (error is TimeoutException) {
      return 'The connection timed out. Please check your internet connection and try again.';
    }
    if (error is http.ClientException) {
      return "Couldn't connect to CivicFix. Please check your internet connection and try again.";
    }
    if (error is FormatException) {
      return 'Received an invalid response from the server. Please try again.';
    }
    final msg = error.toString().replaceFirst('Exception: ', '').trim();
    final lower = msg.toLowerCase();
    if (lower.contains('socketexception') ||
        lower.contains('failed host lookup') ||
        lower.contains('connection refused') ||
        lower.contains('clientexception') ||
        lower.contains('os error') ||
        lower.contains('handshake') ||
        lower.contains('errno')) {
      return "Couldn't connect to CivicFix. Please check your internet connection and try again.";
    }
    if (msg.isEmpty || msg.contains('http://') || msg.contains('https://')) {
      return fallback;
    }
    return msg;
  }

  static Future<Map<String, dynamic>> validateRoadLocation({
    required double latitude,
    required double longitude,
  }) async {
    try {
      final uri = Uri.parse('$baseUrl/validate-road-location').replace(
        queryParameters: {
          'latitude': latitude.toString(),
          'longitude': longitude.toString(),
        },
      );

      final response = await http.get(uri).timeout(quickTimeout);
      final data = jsonDecode(response.body);

      if (response.statusCode == 200) {
        return data as Map<String, dynamic>;
      }

      if (response.statusCode == 422) {
        return {
          'valid': false,
          'near_road': false,
          'distance_meters': data['detail'] is String
              ? null
              : data['detail']?['distance_meters'],
          'road_name': null,
          'message': data['detail'] is String
              ? data['detail']
              : 'This location is not close enough to a mapped road.',
        };
      }

      throw Exception(
        data is Map<String, dynamic> && data['detail'] != null
            ? data['detail']
            : 'Could not verify road location.',
      );
    } catch (e) {
      debugPrint('[ApiService][validateRoadLocation] $e');
      throw Exception(sanitizeErrorMessage(e, 'Could not verify road location.'));
    }
  }

  // NEW: Fetches multiple nearby road candidates around a GPS point so
  // the user can pick which one the complaint actually belongs to,
  static Future<NearbyRoadsResult> Function({
    required double latitude,
    required double longitude,
  })? getNearbyRoadsOverride;

  static Future<NearbyRoadsResult> getNearbyRoads({
    required double latitude,
    required double longitude,
  }) async {
    if (getNearbyRoadsOverride != null) {
      return await getNearbyRoadsOverride!(
        latitude: latitude,
        longitude: longitude,
      );
    }
    try {
      final uri = Uri.parse('$baseUrl/nearby-roads').replace(
        queryParameters: {
          'latitude': latitude.toString(),
          'longitude': longitude.toString(),
        },
      );

      final response = await http.get(uri).timeout(quickTimeout);
      final data = jsonDecode(response.body);

      if (response.statusCode == 200) {
        final List roadsJson = (data is Map<String, dynamic> ? data['roads'] as List? : null) ?? [];
        final List placesJson = (data is Map<String, dynamic> ? data['nearby_places'] as List? : null) ?? [];
        return NearbyRoadsResult(
          roads: roadsJson
              .map((r) => NearbyRoad.fromJson(r as Map<String, dynamic>))
              .toList(),
          places: placesJson
              .map((p) => NearbyPlace.fromJson(p as Map<String, dynamic>))
              .toList(),
        );
      }

      throw Exception(
        data is Map<String, dynamic> && data['detail'] != null
            ? data['detail'].toString()
            : 'Could not load nearby roads.',
      );
    } catch (e) {
      debugPrint('[ApiService][getNearbyRoads] $e');
      throw Exception(sanitizeErrorMessage(e, 'Could not load nearby roads.'));
    }
  }

  static Future<String> register({
    required String name,
    required String email,
    required String password,
  }) async {
    try {
      final response = await http.post(
        Uri.parse('$baseUrl/auth/register'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'name': name, 'email': email, 'password': password}),
      ).timeout(defaultTimeout);
      final data = jsonDecode(response.body);
      if (response.statusCode == 200) {
        return data['message'] as String;
      } else {
        throw Exception(data['detail'] ?? 'Registration failed');
      }
    } catch (e) {
      debugPrint('[ApiService][register] $e');
      throw Exception(sanitizeErrorMessage(e, 'Registration failed. Please try again.'));
    }
  }

  static Future<AppUser> verifyOtp({
    required String email,
    required String otp,
  }) async {
    try {
      final response = await http.post(
        Uri.parse('$baseUrl/auth/verify-otp'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'email': email, 'otp': otp}),
      ).timeout(defaultTimeout);
      final data = jsonDecode(response.body);
      if (response.statusCode == 200) {
        authToken = data['access_token'];
        currentUser = AppUser.fromJson(data['user']);
        return currentUser!;
      } else {
        throw Exception(data['detail'] ?? 'OTP verification failed');
      }
    } catch (e) {
      debugPrint('[ApiService][verifyOtp] $e');
      throw Exception(sanitizeErrorMessage(e, 'OTP verification failed. Please try again.'));
    }
  }

  static Future<String> resendOtp({required String email}) async {
    try {
      final response = await http.post(
        Uri.parse('$baseUrl/auth/resend-otp'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'email': email}),
      ).timeout(defaultTimeout);
      final data = jsonDecode(response.body);
      if (response.statusCode == 200) {
        return data['message'] as String;
      } else {
        throw Exception(data['detail'] ?? 'Could not resend OTP');
      }
    } catch (e) {
      debugPrint('[ApiService][resendOtp] $e');
      throw Exception(sanitizeErrorMessage(e, 'Could not resend OTP. Please try again.'));
    }
  }

  static Future<String> login({
    required String email,
    required String password,
  }) async {
    final stopwatch = Stopwatch()..start();
    debugPrint(
      '[ApiService][login_send] POST /auth/login — starting at '
      '${DateTime.now().toIso8601String()} (email=$email)',
    );

    late final http.Response response;
    try {
      response = await http.post(
        Uri.parse('$baseUrl/auth/login'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'email': email, 'password': password}),
      ).timeout(defaultTimeout);
      debugPrint(
        '[ApiService][login_response] status=${response.statusCode} '
        'elapsed=${stopwatch.elapsedMilliseconds}ms body=${response.body}',
      );
    } catch (e, stackTrace) {
      debugPrint(
        '[ApiService][login_error] ${e.runtimeType}: $e '
        'elapsed=${stopwatch.elapsedMilliseconds}ms\n$stackTrace',
      );
      throw Exception(sanitizeErrorMessage(e, 'Login failed. Please check your credentials and connection.'));
    } finally {
      stopwatch.stop();
    }

    final data = jsonDecode(response.body);
    if (response.statusCode == 200) {
      return data['message'] as String;
    } else {
      throw Exception(data['detail'] ?? 'Login failed');
    }
  }

  static Future<String> forgotPassword({required String email}) async {
    try {
      final response = await http.post(
        Uri.parse('$baseUrl/auth/forgot-password'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'email': email}),
      ).timeout(defaultTimeout);
      final data = jsonDecode(response.body);
      if (response.statusCode == 200) {
        return data['message'] as String;
      }
      throw Exception(data['detail'] ?? 'Could not send password reset code');
    } catch (e) {
      debugPrint('[ApiService][forgotPassword] $e');
      throw Exception(sanitizeErrorMessage(e, 'Could not send password reset code. Please try again.'));
    }
  }

  static Future<String> verifyPasswordResetOtp({
    required String email,
    required String otp,
  }) async {
    try {
      final response = await http.post(
        Uri.parse('$baseUrl/auth/verify-password-reset-otp'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'email': email, 'otp': otp}),
      ).timeout(defaultTimeout);
      final data = jsonDecode(response.body);
      if (response.statusCode == 200) {
        return data['reset_token'] as String;
      }
      throw Exception(data['detail'] ?? 'Could not verify password reset code');
    } catch (e) {
      debugPrint('[ApiService][verifyPasswordResetOtp] $e');
      throw Exception(sanitizeErrorMessage(e, 'Could not verify password reset code. Please try again.'));
    }
  }

  static Future<String> resetPassword({
    required String email,
    required String resetToken,
    required String newPassword,
  }) async {
    try {
      final response = await http.post(
        Uri.parse('$baseUrl/auth/reset-password'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'email': email,
          'reset_token': resetToken,
          'new_password': newPassword,
        }),
      ).timeout(defaultTimeout);
      final data = jsonDecode(response.body);
      if (response.statusCode == 200) {
        return data['message'] as String;
      }
      throw Exception(data['detail'] ?? 'Could not reset password');
    } catch (e) {
      debugPrint('[ApiService][resetPassword] $e');
      throw Exception(sanitizeErrorMessage(e, 'Could not reset password. Please try again.'));
    }
  }

  static void logout() {
    authToken = null;
    currentUser = null;
    invalidateCache();
    clearLocalCache();
    resetHttpClient();
    NotificationSoundService.clearProcessedMessageIds();
    NotificationSoundService.resetStartupState();
  }

  // --- Persistent & In-Memory Stale-While-Revalidate (SWR) Caching ---
  static List<Complaint>? _cachedComplaints;
  static DateTime? _complaintsCacheTime;
  static bool _isComplaintsStale = false;

  static Map<String, dynamic>? _cachedStats;
  static DateTime? _statsCacheTime;
  static bool _isStatsStale = false;

  static const Duration cacheFreshTtl = Duration(seconds: 60);
  static const Duration cacheMaxStale = Duration(hours: 24);

  static List<Complaint>? get cachedComplaints => _cachedComplaints;
  static Map<String, dynamic>? get cachedStats => _cachedStats;
  static bool get isComplaintsStale => _isComplaintsStale;
  static bool get isStatsStale => _isStatsStale;

  /// Reactive notifier for UI dashboard components to observe stale/cached data status.
  static final ValueNotifier<bool> isFeedStaleNotifier = ValueNotifier<bool>(false);

  static void _updateStaleNotifier() {
    isFeedStaleNotifier.value = _isComplaintsStale || _isStatsStale;
  }

  static String get _cacheDirPath => '${Directory.systemTemp.path}/civicfix_cache';

  static Future<void> saveLocalCache(String key, String jsonData) async {
    try {
      final dir = Directory(_cacheDirPath);
      if (!dir.existsSync()) {
        dir.createSync(recursive: true);
      }
      final file = File('${dir.path}/$key.json');
      await file.writeAsString(jsonData);
    } catch (e) {
      debugPrint('[ApiService][saveLocalCache] $e');
    }
  }

  static Future<String?> readLocalCache(String key) async {
    try {
      final file = File('$_cacheDirPath/$key.json');
      if (file.existsSync()) {
        return await file.readAsString();
      }
    } catch (e) {
      debugPrint('[ApiService][readLocalCache] $e');
    }
    return null;
  }

  static Future<void> clearLocalCache() async {
    try {
      final dir = Directory(_cacheDirPath);
      if (dir.existsSync()) {
        dir.deleteSync(recursive: true);
      }
    } catch (e) {
      debugPrint('[ApiService][clearLocalCache] $e');
    }
  }

  static void invalidateCache() {
    _cachedComplaints = null;
    _complaintsCacheTime = null;
    _isComplaintsStale = false;
    _cachedStats = null;
    _statsCacheTime = null;
    _isStatsStale = false;
    _updateStaleNotifier();
  }

  static Future<List<Complaint>> getComplaints({bool forceRefresh = false}) async {
    final now = DateTime.now();

    // 1. Fresh in-memory cache hit (< 60s)
    if (!forceRefresh &&
        _cachedComplaints != null &&
        _complaintsCacheTime != null &&
        now.difference(_complaintsCacheTime!) < cacheFreshTtl) {
      _isComplaintsStale = false;
      _updateStaleNotifier();
      return _cachedComplaints!;
    }

    // 2. Stale-While-Revalidate: Return cached complaints immediately (< 24h old) and refresh in background
    if (!forceRefresh &&
        _cachedComplaints != null &&
        _complaintsCacheTime != null &&
        now.difference(_complaintsCacheTime!) < cacheMaxStale) {
      _isComplaintsStale = true;
      _updateStaleNotifier();
      unawaited(_fetchFreshComplaintsSilently());
      return _cachedComplaints!;
    }

    // 3. Try reading from persistent local cache if memory cache is null (e.g. cold launch)
    if (!forceRefresh && _cachedComplaints == null) {
      try {
        final cachedJson = await readLocalCache('complaints_public');
        if (cachedJson != null) {
          final List data = jsonDecode(cachedJson);
          _cachedComplaints = data.map((j) => Complaint.fromJson(j)).toList();
          _complaintsCacheTime = DateTime.now();
          _isComplaintsStale = true;
          _updateStaleNotifier();
          unawaited(_fetchFreshComplaintsSilently());
          return _cachedComplaints!;
        }
      } catch (_) {}
    }

    // 4. Fresh network fetch
    return await _fetchFreshComplaints();
  }

  static Future<List<Complaint>> _fetchFreshComplaints() async {
    try {
      final response = await _httpClient.get(Uri.parse('$baseUrl/complaints')).timeout(defaultTimeout);
      if (response.statusCode == 200) {
        final List data = jsonDecode(response.body);
        final list = data.map((json) => Complaint.fromJson(json)).toList();
        _cachedComplaints = list;
        _complaintsCacheTime = DateTime.now();
        _isComplaintsStale = false;
        _updateStaleNotifier();
        unawaited(saveLocalCache('complaints_public', response.body));
        return list;
      } else {
        throw Exception('Failed to load complaints');
      }
    } catch (e) {
      if (_cachedComplaints != null) {
        _isComplaintsStale = true;
        _updateStaleNotifier();
        return _cachedComplaints!;
      }
      debugPrint('[ApiService][getComplaints] $e');
      throw Exception(sanitizeErrorMessage(e, 'Failed to load complaints. Please check your connection.'));
    }
  }

  static Future<void> _fetchFreshComplaintsSilently() async {
    try {
      final response = await _httpClient.get(Uri.parse('$baseUrl/complaints')).timeout(defaultTimeout);
      if (response.statusCode == 200) {
        final List data = jsonDecode(response.body);
        final list = data.map((json) => Complaint.fromJson(json)).toList();
        _cachedComplaints = list;
        _complaintsCacheTime = DateTime.now();
        _isComplaintsStale = false;
        _updateStaleNotifier();
        unawaited(saveLocalCache('complaints_public', response.body));
      }
    } catch (_) {
      _isComplaintsStale = true;
      _updateStaleNotifier();
    }
  }

  // NEW: Fetches a single complaint by id (for the Timeline screen).
  // Falls back to searching the full complaints list if backend doesn't expose GET /complaints/{id}.
  static Future<Complaint> getComplaintById(String id) async {
    try {
      try {
        final response = await _httpClient.get(Uri.parse('$baseUrl/complaints/$id')).timeout(defaultTimeout);
        if (response.statusCode == 200) {
          return Complaint.fromJson(jsonDecode(response.body));
        }
      } catch (_) {
        // fall through to list-search fallback below
      }
      final all = await getComplaints();
      return all.firstWhere(
        (c) => c.id == id,
        orElse: () => throw Exception('Complaint not found'),
      );
    } catch (e) {
      debugPrint('[ApiService][getComplaintById] $e');
      throw Exception(sanitizeErrorMessage(e, 'Could not load complaint details.'));
    }
  }

  static Future<Map<String, dynamic>> getStats({bool forceRefresh = false}) async {
    final now = DateTime.now();

    // 1. Fresh in-memory cache hit (< 60s)
    if (!forceRefresh &&
        _cachedStats != null &&
        _statsCacheTime != null &&
        now.difference(_statsCacheTime!) < cacheFreshTtl) {
      _isStatsStale = false;
      _updateStaleNotifier();
      return _cachedStats!;
    }

    // 2. Stale-While-Revalidate: Return cached stats immediately (< 24h old) and refresh in background
    if (!forceRefresh &&
        _cachedStats != null &&
        _statsCacheTime != null &&
        now.difference(_statsCacheTime!) < cacheMaxStale) {
      _isStatsStale = true;
      _updateStaleNotifier();
      unawaited(_fetchFreshStatsSilently());
      return _cachedStats!;
    }

    // 3. Try reading from persistent local cache if memory cache is null
    if (!forceRefresh && _cachedStats == null) {
      try {
        final cachedJson = await readLocalCache('stats_public');
        if (cachedJson != null) {
          final stats = jsonDecode(cachedJson) as Map<String, dynamic>;
          _cachedStats = stats;
          _statsCacheTime = DateTime.now();
          _isStatsStale = true;
          _updateStaleNotifier();
          unawaited(_fetchFreshStatsSilently());
          return _cachedStats!;
        }
      } catch (_) {}
    }

    // 4. Fresh network fetch
    return await _fetchFreshStats();
  }

  static Future<Map<String, dynamic>> _fetchFreshStats() async {
    try {
      final response = await _httpClient.get(Uri.parse('$baseUrl/stats')).timeout(defaultTimeout);
      if (response.statusCode == 200) {
        final stats = jsonDecode(response.body) as Map<String, dynamic>;
        _cachedStats = stats;
        _statsCacheTime = DateTime.now();
        _isStatsStale = false;
        _updateStaleNotifier();
        unawaited(saveLocalCache('stats_public', response.body));
        return stats;
      } else {
        throw Exception('Failed to load stats');
      }
    } catch (e) {
      if (_cachedStats != null) {
        _isStatsStale = true;
        _updateStaleNotifier();
        return _cachedStats!;
      }
      debugPrint('[ApiService][getStats] $e');
      throw Exception(sanitizeErrorMessage(e, 'Failed to load statistics.'));
    }
  }

  static Future<void> _fetchFreshStatsSilently() async {
    try {
      final response = await _httpClient.get(Uri.parse('$baseUrl/stats')).timeout(defaultTimeout);
      if (response.statusCode == 200) {
        final stats = jsonDecode(response.body) as Map<String, dynamic>;
        _cachedStats = stats;
        _statsCacheTime = DateTime.now();
        _isStatsStale = false;
        _updateStaleNotifier();
        unawaited(saveLocalCache('stats_public', response.body));
      }
    } catch (_) {
      _isStatsStale = true;
      _updateStaleNotifier();
    }
  }

  static Future<Complaint> createComplaint({
    required String category,
    required double latitude,
    required double longitude,
    required String location,
  }) async {
    try {
      final response = await http.post(
        Uri.parse('$baseUrl/complaints'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'category': category,
          'latitude': latitude,
          'longitude': longitude,
          'location': location,
        }),
      ).timeout(submitTimeout);
      if (response.statusCode == 200) {
        invalidateCache();
        return Complaint.fromJson(jsonDecode(response.body));
      } else {
        throw Exception('Failed to submit complaint');
      }
    } catch (e) {
      debugPrint('[ApiService][createComplaint] $e');
      throw Exception(sanitizeErrorMessage(e, 'Failed to submit complaint.'));
    }
  }

  /// Optimizes image bytes before upload:
  /// - Inspects actual dimensions and byte size.
  /// - If the image exceeds [maxDimension] (default 1024) OR encoded size exceeds 500 KB,
  ///   downscales and recompresses to JPEG (quality ~80).
  /// - Bakes EXIF orientation into pixels so the image remains properly oriented.
  /// - Preserves already-small images (<= 1024x1024 AND <= 500 KB) without re-encoding overhead.
  /// - Falls back safely to input bytes on decode errors.
  static Future<Uint8List> optimizeImageBytes(
    XFile imageFile, {
    int maxDimension = 1024,
    Uint8List? preLoadedBytes,
    int quality = 80,
  }) async {
    Uint8List bytes;
    try {
      bytes = preLoadedBytes ?? await imageFile.readAsBytes();
    } catch (_) {
      bytes = Uint8List(0);
    }
    if (bytes.isEmpty) {
      return bytes;
    }

    try {
      // Decode image metadata/pixels using pure-Dart package:image
      final decoded = img.decodeImage(bytes);
      if (decoded == null) {
        return bytes;
      }

      // Check if image already satisfies constraints:
      // dimensions <= maxDimension AND byte size <= 500 KB
      final bool isJpeg = bytes.length >= 2 && bytes[0] == 0xFF && bytes[1] == 0xD8;
      if (isJpeg &&
          decoded.width <= maxDimension &&
          decoded.height <= maxDimension &&
          bytes.lengthInBytes <= 500 * 1024) {
        return bytes;
      }

      // Bake EXIF orientation so image pixels are right-side-up
      var processed = img.bakeOrientation(decoded);

      // Downscale if either dimension exceeds maxDimension
      if (processed.width > maxDimension || processed.height > maxDimension) {
        if (processed.width >= processed.height) {
          processed = img.copyResize(
            processed,
            width: maxDimension,
            interpolation: img.Interpolation.linear,
          );
        } else {
          processed = img.copyResize(
            processed,
            height: maxDimension,
            interpolation: img.Interpolation.linear,
          );
        }
      }

      // Re-encode to high-quality lightweight JPEG (target: ~100-300 KB)
      final compressed = Uint8List.fromList(img.encodeJpg(processed, quality: quality));

      // Adopt compressed bytes if smaller than original or if original was oversized
      if (compressed.lengthInBytes < bytes.lengthInBytes || bytes.lengthInBytes > 500 * 1024) {
        return compressed;
      }
      return bytes;
    } catch (e) {
      debugPrint('[ApiService][optimizeImageBytes] Fallback to raw bytes: $e');
      return bytes;
    }
  }

  // NOTE: /detect runs YOLO inference on Render's free-tier CPU, which can
  // take up to ~90+ seconds (confirmed via direct curl test: 200 OK in
  // ~93s). The default http client has no fixed timeout, but we set an
  // explicit one here so a slow-but-successful response isn't mistaken
  // for a dead server, and so a genuinely stuck request still fails
  // eventually instead of hanging forever.
  static const Duration detectTimeout = Duration(seconds: 150);

  static Future<Map<String, dynamic>> detectPothole(XFile imageFile, {Uint8List? preOptimizedBytes}) async {
    final uri = Uri.parse('$baseUrl/detect');
    final request = http.MultipartRequest('POST', uri);
    final bytes = preOptimizedBytes ?? await optimizeImageBytes(imageFile);
    request.files.add(
      http.MultipartFile.fromBytes('file', bytes, filename: imageFile.name),
    );

    // DIAGNOSTIC (stage: detect_send): logged immediately before the
    // request goes out, so logs clearly show whether the request was
    // even attempted and with what payload size.
    debugPrint(
      '[ApiService][detect_send] POST /detect — starting '
      '(${bytes.length} bytes, timeout=${detectTimeout.inSeconds}s)',
    );

    late final http.StreamedResponse streamedResponse;
    try {
      streamedResponse = await request.send().timeout(
        detectTimeout,
        onTimeout: () => throw TimeoutException(
          'detect_timeout',
          detectTimeout,
        ),
      );
      debugPrint(
        '[ApiService][detect_send] headers received — '
        'status=${streamedResponse.statusCode}',
      );
    } on TimeoutException {
      debugPrint(
        '[ApiService][detect_send] TIMEOUT after $detectTimeout '
        '(no response headers received in time)',
      );
      rethrow;
    } on http.ClientException catch (e) {
      if (_shouldFallbackToProduction(e)) {
        fallbackToProduction();
        return await detectPothole(imageFile, preOptimizedBytes: bytes);
      }
      // DIAGNOSTIC: exact exception type + message + which stage.
      debugPrint(
        '[ApiService][detect_send] http.ClientException: ${e.message} '
        '(uri=${e.uri})',
      );
      rethrow;
    } catch (e, stackTrace) {
      if (_shouldFallbackToProduction(e)) {
        fallbackToProduction();
        return await detectPothole(imageFile, preOptimizedBytes: bytes);
      }
      // DIAGNOSTIC: catches anything NOT already named above (e.g.
      // SocketException, HandshakeException) at the exact stage it
      // happened, instead of letting it escape unlabeled to the UI layer.
      debugPrint(
        '[ApiService][detect_send] Unexpected ${e.runtimeType}: $e\n$stackTrace',
      );
      rethrow;
    }

    // FIX: this body-read step was previously OUTSIDE any try/catch.
    // request.send() only waits for response HEADERS — for a ~93s-slow
    // endpoint, the connection can still be reset by the OS/mobile
    // network WHILE the body streams in, after headers already arrived.
    // That failure was escaping to the UI layer's generic catch-all
    // with no stage information. Now it's caught and labeled here.
    late final http.Response response;
    try {
      response = await http.Response.fromStream(streamedResponse);
    } on http.ClientException catch (e) {
      debugPrint(
        '[ApiService][detect_read_body] http.ClientException while '
        'reading response body: ${e.message} (uri=${e.uri})',
      );
      throw DetectException(
        'Connection was interrupted while receiving the AI result. '
        'Please try again.',
      );
    } catch (e, stackTrace) {
      debugPrint(
        '[ApiService][detect_read_body] Unexpected ${e.runtimeType} '
        'while reading response body: $e\n$stackTrace',
      );
      throw DetectException(
        'Connection was interrupted while receiving the AI result. '
        'Please try again.',
      );
    }

    // DIAGNOSTIC (stage: detect_response): status code + body, always
    // logged after the call completes, success or failure.
    debugPrint(
      '[ApiService][detect_response] status=${response.statusCode} '
      'body=${response.body}',
    );

    if (response.statusCode != 200) {
      throw DetectException(
        'AI detection failed (status ${response.statusCode}).',
      );
    }

    try {
      return jsonDecode(response.body) as Map<String, dynamic>;
    } on FormatException catch (e) {
      debugPrint('[ApiService][detect_response] JSON parse error: $e');
      throw DetectException('The AI server sent an unreadable response.');
    }
  }

  static const Duration validateCategoryTimeout = Duration(seconds: 90);

  static Future<Map<String, dynamic>> validateCategory({
    required XFile imageFile,
    required String selectedCategory,
    Uint8List? preOptimizedBytes,
  }) async {
    final uri = Uri.parse('$baseUrl/validate-category');
    final request = http.MultipartRequest('POST', uri);
    final bytes = preOptimizedBytes ?? await optimizeImageBytes(imageFile);
    request.files.add(
      http.MultipartFile.fromBytes('file', bytes, filename: imageFile.name),
    );
    request.fields['selected_category'] = selectedCategory;

    debugPrint(
      '[ApiService][validate_category_send] POST /validate-category — starting '
      '(${bytes.length} bytes, category=$selectedCategory, timeout=${validateCategoryTimeout.inSeconds}s)',
    );

    late final http.StreamedResponse streamedResponse;
    try {
      streamedResponse = await request.send().timeout(
        validateCategoryTimeout,
        onTimeout: () => throw TimeoutException(
          'validate_category_timeout',
          validateCategoryTimeout,
        ),
      );
      debugPrint(
        '[ApiService][validate_category_send] headers received — '
        'status=${streamedResponse.statusCode}',
      );
    } on TimeoutException {
      debugPrint(
        '[ApiService][validate_category_send] TIMEOUT after $validateCategoryTimeout',
      );
      throw CategoryValidationException(
        'Category validation timed out. Please try again.',
      );
    } on http.ClientException catch (e) {
      if (_shouldFallbackToProduction(e)) {
        fallbackToProduction();
        return await validateCategory(
          imageFile: imageFile,
          selectedCategory: selectedCategory,
          preOptimizedBytes: bytes,
        );
      }
      debugPrint(
        '[ApiService][validate_category_send] http.ClientException: ${e.message} '
        '(uri=${e.uri})',
      );
      throw CategoryValidationException(
        'Could not connect to category validation service. Please check your internet connection.',
      );
    } catch (e, stackTrace) {
      if (_shouldFallbackToProduction(e)) {
        fallbackToProduction();
        return await validateCategory(
          imageFile: imageFile,
          selectedCategory: selectedCategory,
          preOptimizedBytes: bytes,
        );
      }
      debugPrint(
        '[ApiService][validate_category_send] Unexpected ${e.runtimeType}: $e\n$stackTrace',
      );
      throw CategoryValidationException(
        'Category validation encountered an unexpected error. Please try again.',
      );
    }

    late final http.Response response;
    try {
      response = await http.Response.fromStream(streamedResponse);
    } on http.ClientException catch (e) {
      debugPrint(
        '[ApiService][validate_category_read_body] http.ClientException: ${e.message}',
      );
      throw CategoryValidationException(
        'Connection interrupted while receiving category validation result. Please try again.',
      );
    } catch (e, stackTrace) {
      debugPrint(
        '[ApiService][validate_category_read_body] Unexpected ${e.runtimeType}: $e\n$stackTrace',
      );
      throw CategoryValidationException(
        'Connection interrupted while receiving category validation result. Please try again.',
      );
    }

    debugPrint(
      '[ApiService][validate_category_response] status=${response.statusCode} '
      'body=${response.body}',
    );

    if (response.statusCode != 200) {
      String detail = 'status ${response.statusCode}';
      try {
        final data = jsonDecode(response.body);
        if (data is Map<String, dynamic> && data['detail'] != null) {
          detail = data['detail'].toString();
        }
      } catch (_) {}
      throw CategoryValidationException(
        'Category validation failed: $detail',
      );
    }

    try {
      return jsonDecode(response.body) as Map<String, dynamic>;
    } on FormatException catch (e) {
      debugPrint('[ApiService][validate_category_response] JSON parse error: $e');
      throw CategoryValidationException(
        'The category validation server sent an unreadable response.',
      );
    }
  }

  // Phase 2: Duplicate check and complaint submission test overrides
  static Future<Map<String, dynamic>> Function({
    required XFile imageFile,
    required String category,
    required double latitude,
    required double longitude,
    Uint8List? preOptimizedBytes,
  })? checkNearbyDuplicateOverride;

  static Future<Map<String, dynamic>> Function({
    required XFile imageFile,
    required String category,
    String? severity,
    int? roadDamageScore,
    required double latitude,
    required double longitude,
    required String location,
    String? userDescription,
    Uint8List? preOptimizedBytes,
    bool confirmDifferentIssue,
  })? checkAndCreateComplaintOverride;

  /// Phase 2: Pre-submission check for nearby duplicate or recurring complaints.
  /// Inspects perceptual hash, GPS distance, and category matching.
  static Future<Map<String, dynamic>> checkNearbyDuplicate({
    required XFile imageFile,
    required String category,
    required double latitude,
    required double longitude,
    Uint8List? preOptimizedBytes,
  }) async {
    if (checkNearbyDuplicateOverride != null) {
      return await checkNearbyDuplicateOverride!(
        imageFile: imageFile,
        category: category,
        latitude: latitude,
        longitude: longitude,
        preOptimizedBytes: preOptimizedBytes,
      );
    }

    final uri = Uri.parse('$baseUrl/complaints/check-duplicate');
    final request = http.MultipartRequest('POST', uri);
    if (authToken != null) {
      request.headers['Authorization'] = 'Bearer $authToken';
    }
    final bytes = preOptimizedBytes ?? await optimizeImageBytes(imageFile);
    request.files.add(
      http.MultipartFile.fromBytes('file', bytes, filename: imageFile.name),
    );
    request.fields['category'] = category;
    request.fields['latitude'] = latitude.toString();
    request.fields['longitude'] = longitude.toString();

    debugPrint(
      '[ApiService][duplicate_check] POST /complaints/check-duplicate — '
      'category=$category, lat=$latitude, lon=$longitude',
    );

    late final http.StreamedResponse streamedResponse;
    try {
      streamedResponse = await request.send().timeout(defaultTimeout);
    } on TimeoutException {
      debugPrint('[ApiService][duplicate_check] TIMEOUT after $defaultTimeout');
      rethrow;
    } catch (e) {
      debugPrint('[ApiService][duplicate_check] Exception: $e');
      rethrow;
    }

    final response = await http.Response.fromStream(streamedResponse);
    if (response.statusCode != 200) {
      String detail = 'status ${response.statusCode}';
      try {
        final data = jsonDecode(response.body);
        if (data is Map<String, dynamic> && data['detail'] != null) {
          detail = data['detail'].toString();
        }
      } catch (_) {}
      throw ComplaintSubmissionException('Duplicate check failed: $detail');
    }

    try {
      return jsonDecode(response.body) as Map<String, dynamic>;
    } on FormatException catch (e) {
      debugPrint('[ApiService][duplicate_check] JSON parse error: $e');
      throw ComplaintSubmissionException(
        'The server sent an unreadable response during duplicate check.',
      );
    }
  }

  // NOTE: no explicit timeout existed here before — this call does its own
  // network work (OSRM road check, Supabase image upload, DB commit), so a
  // generous but bounded timeout is added rather than leaving it unbounded.
  static const Duration complaintSubmitTimeout = Duration(seconds: 60);

  static Future<Map<String, dynamic>> checkAndCreateComplaint({
    required XFile imageFile,
    required String category,
    String? severity,
    int? roadDamageScore,
    required double latitude,
    required double longitude,
    required String location,
    String? userDescription,
    Uint8List? preOptimizedBytes,
    bool confirmDifferentIssue = false,
  }) async {
    if (checkAndCreateComplaintOverride != null) {
      return await checkAndCreateComplaintOverride!(
        imageFile: imageFile,
        category: category,
        severity: severity,
        roadDamageScore: roadDamageScore,
        latitude: latitude,
        longitude: longitude,
        location: location,
        userDescription: userDescription,
        preOptimizedBytes: preOptimizedBytes,
        confirmDifferentIssue: confirmDifferentIssue,
      );
    }
    final uri = Uri.parse('$baseUrl/complaints/check-and-create');
    final request = http.MultipartRequest('POST', uri);
    if (authToken != null) {
      request.headers['Authorization'] = 'Bearer $authToken';
    }
    // Attach Idempotency-Key and X-Request-ID to prevent duplicate submissions on retry/timeout
    final idempotencyToken = 'cfx_${DateTime.now().millisecondsSinceEpoch}_${imageFile.name.hashCode.abs()}';
    request.headers['Idempotency-Key'] = idempotencyToken;
    request.headers['X-Request-ID'] = idempotencyToken;
    final bytes = preOptimizedBytes ?? await optimizeImageBytes(imageFile);
    request.files.add(
      http.MultipartFile.fromBytes('file', bytes, filename: imageFile.name),
    );
    request.fields['category'] = category;
    request.fields['severity'] = severity ?? 'Not analyzed';
    request.fields['road_damage_score'] = (roadDamageScore ?? 0).toString();
    request.fields['latitude'] = latitude.toString();
    request.fields['longitude'] = longitude.toString();
    request.fields['location'] = location;
    if (userDescription != null && userDescription.trim().isNotEmpty) {
      request.fields['user_description'] = userDescription.trim();
    }
    if (confirmDifferentIssue) {
      request.fields['confirm_different_issue'] = 'true';
    }

    debugPrint(
      '[ApiService][complaint_send] POST /complaints/check-and-create — '
      'starting (category=$category, lat=$latitude, lon=$longitude, '
      'timeout=${complaintSubmitTimeout.inSeconds}s, '
      'auth=${authToken != null ? "present" : "none"})',
    );

    late final http.StreamedResponse streamedResponse;
    try {
      streamedResponse = await request.send().timeout(
        complaintSubmitTimeout,
        onTimeout: () => throw TimeoutException(
          'complaint_timeout',
          complaintSubmitTimeout,
        ),
      );
      debugPrint(
        '[ApiService][complaint_send] headers received — '
        'status=${streamedResponse.statusCode}',
      );
    } on TimeoutException {
      debugPrint(
        '[ApiService][complaint_send] TIMEOUT after $complaintSubmitTimeout '
        '(no response headers received in time)',
      );
      rethrow;
    } on http.ClientException catch (e) {
      debugPrint(
        '[ApiService][complaint_send] http.ClientException: ${e.message} '
        '(uri=${e.uri})',
      );
      rethrow;
    } catch (e, stackTrace) {
      debugPrint(
        '[ApiService][complaint_send] Unexpected ${e.runtimeType}: $e\n$stackTrace',
      );
      rethrow;
    }

    // FIX: same gap as detectPothole() — body read was previously
    // outside any try/catch, so a connection drop while streaming the
    // response body (after headers already arrived) escaped unlabeled.
    late final http.Response response;
    try {
      response = await http.Response.fromStream(streamedResponse);
    } on http.ClientException catch (e) {
      debugPrint(
        '[ApiService][complaint_read_body] http.ClientException while '
        'reading response body: ${e.message} (uri=${e.uri})',
      );
      throw ComplaintSubmissionException(
        'Connection was interrupted while submitting the complaint. '
        'Please try again.',
      );
    } catch (e, stackTrace) {
      debugPrint(
        '[ApiService][complaint_read_body] Unexpected ${e.runtimeType} '
        'while reading response body: $e\n$stackTrace',
      );
      throw ComplaintSubmissionException(
        'Connection was interrupted while submitting the complaint. '
        'Please try again.',
      );
    }

    debugPrint(
      '[ApiService][complaint_response] status=${response.statusCode} '
      'body=${response.body}',
    );

    if (response.statusCode == 401 || response.statusCode == 403) {
      // DIAGNOSTIC: authentication failures are now their own labeled
      // branch instead of falling into the generic non-200 message.
      debugPrint(
        '[ApiService][complaint_response] AUTH ERROR '
        '(status=${response.statusCode})',
      );
      throw ComplaintSubmissionException(
        'You need to be signed in to submit this complaint.',
      );
    }

    if (response.statusCode != 200) {
      String detail = 'status ${response.statusCode}';
      try {
        final data = jsonDecode(response.body);
        if (data is Map<String, dynamic> && data['detail'] != null) {
          detail = data['detail'].toString();
        }
      } catch (_) {
        // response body wasn't JSON — keep the plain status-code detail
      }
      throw ComplaintSubmissionException('Could not submit complaint: $detail');
    }

    try {
      final result = jsonDecode(response.body) as Map<String, dynamic>;
      invalidateCache();
      return result;
    } on FormatException catch (e) {
      debugPrint('[ApiService][complaint_response] JSON parse error: $e');
      throw ComplaintSubmissionException(
        'The server sent an unreadable response after submitting.',
      );
    }
  }

  static Future<List<AppNotification>> getNotifications() async {
    try {
      final response = await _httpClient.get(
        Uri.parse('$baseUrl/notifications'),
        headers: {'Authorization': 'Bearer $authToken'},
      ).timeout(defaultTimeout);
      if (response.statusCode == 200) {
        final List data = jsonDecode(response.body);
        return data.map((json) => AppNotification.fromJson(json)).toList();
      } else {
        throw Exception('Failed to load notifications');
      }
    } catch (e) {
      debugPrint('[ApiService][getNotifications] $e');
      throw Exception(sanitizeErrorMessage(e, 'Failed to load notifications. Please check your connection.'));
    }
  }

  static Future<int> getUnreadNotificationCount() async {
    if (authToken == null) return 0;
    try {
      final response = await _httpClient.get(
        Uri.parse('$baseUrl/notifications/unread-count'),
        headers: {'Authorization': 'Bearer $authToken'},
      ).timeout(quickTimeout);
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        return data['unread_count'] as int;
      } else {
        return 0;
      }
    } catch (e) {
      debugPrint('[ApiService][getUnreadNotificationCount] $e');
      return 0;
    }
  }

  static Future<void> markAllNotificationsRead() async {
    try {
      await http.patch(
        Uri.parse('$baseUrl/notifications/mark-all-read'),
        headers: {'Authorization': 'Bearer $authToken'},
      ).timeout(quickTimeout);
    } catch (e) {
      debugPrint('[ApiService][markAllNotificationsRead] $e');
    }
  }

  static Future<void> registerFcmToken(String fcmToken) async {
    if (authToken == null) return;
    try {
      await http.post(
        Uri.parse('$baseUrl/users/fcm-token'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $authToken',
        },
        body: jsonEncode({'fcm_token': fcmToken}),
      ).timeout(quickTimeout);
    } catch (e) {
      debugPrint('[ApiService][registerFcmToken] $e');
    }
  }

  /// Plays local bundled custom notification sound (stay_interstellar.wav) once.
  /// Strictly fail-safe: any failure does not break the submission flow.
  static Future<void> playSuccessSound() async {
    if (!kIsWeb && Platform.environment.containsKey('FLUTTER_TEST')) {
      return;
    }
    try {
      final player = AudioPlayer();
      await player.play(AssetSource('sounds/stay_interstellar.wav')).catchError((e) {
        debugPrint('[ApiService][playSuccessSound] Ignored sound playback error: $e');
      });
    } catch (e) {
      // Sound failure must never interrupt the user flow
      debugPrint('[ApiService][playSuccessSound] Ignored sound playback error: $e');
    }
  }

  /// Plays the custom CivicFix notification sound (stay_interstellar.wav).
  static Future<void> playNotificationSound() async {
    await playSuccessSound();
  }

  /// Submits human ground-truth ML labels (Severity, Priority, Human Review Required)
  /// from the mobile app to the backend review service.
  static Future<Map<String, dynamic>> saveMobileMlLabel({
    required String complaintId,
    required String finalSeverity,
    required String finalPriority,
    required bool humanReviewRequired,
    String? notes,
  }) async {
    final uri = Uri.parse('$baseUrl/reviews/mobile-label');
    final headers = <String, String>{
      'Content-Type': 'application/json',
      if (authToken != null) 'Authorization': 'Bearer $authToken',
    };
    final payload = {
      'complaint_id': complaintId,
      'final_severity': finalSeverity,
      'final_priority': finalPriority,
      'human_review_required': humanReviewRequired,
      if (notes != null && notes.trim().isNotEmpty) 'notes': notes.trim(),
    };

    try {
      final response = await http
          .post(uri, headers: headers, body: jsonEncode(payload))
          .timeout(submitTimeout);

      if (response.statusCode == 200) {
        return jsonDecode(response.body) as Map<String, dynamic>;
      } else if (response.statusCode == 409) {
        throw Exception('This complaint has already been verified and labeled.');
      } else if (response.statusCode == 401 || response.statusCode == 403) {
        throw Exception('Only authorized municipal reviewers and admins can save ML ground-truth labels.');
      } else {
        String detail = 'Server returned status ${response.statusCode}';
        try {
          final data = jsonDecode(response.body);
          if (data is Map<String, dynamic> && data['detail'] != null) {
            detail = data['detail'].toString();
          }
        } catch (_) {}
        throw Exception(detail);
      }
    } catch (e) {
      debugPrint('[ApiService][saveMobileMlLabel] $e');
      rethrow;
    }
  }

  /// Fetches complaint details and AI review info for the ML Verification screen.
  static Future<Map<String, dynamic>> getComplaintReviewInfo(String complaintId) async {
    final uri = Uri.parse('$baseUrl/reviews/complaint/$complaintId');
    final headers = <String, String>{
      if (authToken != null) 'Authorization': 'Bearer $authToken',
    };

    try {
      final response = await http.get(uri, headers: headers).timeout(defaultTimeout);
      if (response.statusCode == 200) {
        return jsonDecode(response.body) as Map<String, dynamic>;
      } else {
        throw Exception('Failed to load review details (status: ${response.statusCode})');
      }
    } catch (e) {
      if (_shouldFallbackToProduction(e)) {
        fallbackToProduction();
        return await getComplaintReviewInfo(complaintId);
      }
      debugPrint('[ApiService][getComplaintReviewInfo] $e');
      rethrow;
    }
  }

  /// Exchanges a Firebase ID token for the CivicFix API JWT after backend RBAC.
  static Future<AppUser> officerLogin({
    required String idToken,
  }) async {
    final uri = Uri.parse('$baseUrl/auth/officer-login');
    final stopwatch = Stopwatch()..start();
    try {
      debugPrint('[OfficerTiming] http_start');
      final response = await http
          .post(
            uri,
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'id_token': idToken}),
          )
          .timeout(officerLoginTimeout);
      // package:http's post helper buffers the body before returning Response,
      // so headers and body completion are observable together here.
      debugPrint('[OfficerTiming] http_response_received elapsed_ms=${stopwatch.elapsedMilliseconds} status=${response.statusCode}');
      debugPrint('[OfficerTiming] http_body_complete elapsed_ms=${stopwatch.elapsedMilliseconds}');

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        debugPrint('[OfficerTiming] json_complete elapsed_ms=${stopwatch.elapsedMilliseconds}');
        authToken = data['access_token'];
        debugPrint('[OfficerTiming] jwt_extracted elapsed_ms=${stopwatch.elapsedMilliseconds}');
        currentUser = AppUser.fromJson(data['user']);
        return currentUser!;
      } else if (response.statusCode == 403) {
        throw Exception('Access denied — This account is not authorized for municipal operations.');
      } else if (response.statusCode == 401) {
        throw Exception('Firebase sign-in could not be verified. Please sign in again.');
      } else if (response.statusCode == 503) {
        throw Exception('Officer authentication is temporarily unavailable. Please try again later.');
      } else {
        String msg = 'Officer login failed (status ${response.statusCode})';
        try {
          final data = jsonDecode(response.body);
          if (data is Map && data['detail'] != null) {
            msg = data['detail'].toString();
          }
        } catch (_) {}
        throw Exception(msg);
      }
    } catch (e) {
      if (_shouldFallbackToProduction(e)) {
        fallbackToProduction();
        return await officerLogin(idToken: idToken);
      }
      // Never log the Firebase ID token or request body.
      if (e is TimeoutException) {
        debugPrint('[OfficerTiming] http_timeout elapsed_ms=${stopwatch.elapsedMilliseconds}');
      }
      debugPrint('[ApiService][officerLogin] ${e.runtimeType}');
      rethrow;
    }
  }

  /// Fetches authoritative summary metrics for Municipal Command Center.
  static Future<Map<String, dynamic>> getOfficerSummary() async {
    final uri = Uri.parse('$baseUrl/reviews/officer/summary');
    final headers = <String, String>{
      if (authToken != null) 'Authorization': 'Bearer $authToken',
    };
    try {
      final response = await http.get(uri, headers: headers).timeout(defaultTimeout);
      if (response.statusCode == 200) {
        return jsonDecode(response.body) as Map<String, dynamic>;
      } else if (response.statusCode == 401 || response.statusCode == 403) {
        throw Exception('Access denied — This account is not authorized for municipal operations.');
      } else {
        throw Exception('Failed to load officer summary (status ${response.statusCode})');
      }
    } catch (e) {
      debugPrint('[ApiService][getOfficerSummary] $e');
      rethrow;
    }
  }

  /// Fetches enriched complaints queue for municipal officers with search and filters.
  static Future<Map<String, dynamic>> getOfficerComplaints({
    String? search,
    String? filter,
    String? category,
    String? queueType,
    int limit = 50,
    int offset = 0,
  }) async {
    final params = <String, String>{
      'limit': limit.toString(),
      'offset': offset.toString(),
      if (search != null && search.trim().isNotEmpty) 'search': search.trim(),
      if (filter != null && filter.isNotEmpty) 'filter': filter,
      if (category != null && category.isNotEmpty) 'category': category,
      if (queueType != null && queueType.isNotEmpty) 'queue_type': queueType,
    };
    final uri = Uri.parse('$baseUrl/reviews/officer/complaints').replace(queryParameters: params);
    final headers = <String, String>{
      if (authToken != null) 'Authorization': 'Bearer $authToken',
    };
    try {
      final response = await http.get(uri, headers: headers).timeout(defaultTimeout);
      if (response.statusCode == 200) {
        return jsonDecode(response.body) as Map<String, dynamic>;
      } else if (response.statusCode == 401 || response.statusCode == 403) {
        throw Exception('Access denied — This account is not authorized for municipal operations.');
      } else {
        throw Exception('Failed to load complaint queue (status ${response.statusCode})');
      }
    } catch (e) {
      debugPrint('[ApiService][getOfficerComplaints] $e');
      rethrow;
    }
  }

  /// Transitions complaint status (e.g. Submitted -> In Progress -> Resolved).
  static Future<Map<String, dynamic>> updateComplaintStatus({
    required String complaintId,
    required String newStatus,
  }) async {
    final uri = Uri.parse('$baseUrl/complaints/$complaintId/status').replace(queryParameters: {'status': newStatus});
    final headers = <String, String>{
      if (authToken != null) 'Authorization': 'Bearer $authToken',
    };
    try {
      final response = await http.patch(uri, headers: headers).timeout(defaultTimeout);
      if (response.statusCode == 200) {
        invalidateCache();
        return jsonDecode(response.body) as Map<String, dynamic>;
      } else if (response.statusCode == 409) {
        throw Exception('Status conflict: cannot transition complaint to "$newStatus".');
      } else if (response.statusCode == 401 || response.statusCode == 403) {
        throw Exception('Access denied: authorized municipal role required to update status.');
      } else {
        throw Exception('Failed to update status (status ${response.statusCode})');
      }
    } catch (e) {
      debugPrint('[ApiService][updateComplaintStatus] $e');
      rethrow;
    }
  }

  // ===========================================================================
  // PHASE D: ISOLATED BENCHMARK HUMAN REVIEW WORKFLOW
  // ===========================================================================

  /// Fetches paginated benchmark discrepancy cases from the isolated test manifest.
  /// Decoupled completely from production complaints and Supabase.
  static Future<Map<String, dynamic>> getBenchmarkCases({
    int limit = 100,
    int offset = 0,
    int? priority,
    String? category,
    String? action,
  }) async {
    final params = <String, String>{
      'limit': limit.toString(),
      'offset': offset.toString(),
      if (priority != null) 'priority': priority.toString(),
      if (category != null && category.isNotEmpty) 'category': category,
      if (action != null && action.isNotEmpty) 'action': action,
    };
    final uri = Uri.parse('$baseUrl/benchmark-review/cases').replace(queryParameters: params);
    final headers = <String, String>{
      if (authToken != null) 'Authorization': 'Bearer $authToken',
    };
    try {
      final response = await http.get(uri, headers: headers).timeout(defaultTimeout);
      if (response.statusCode == 200) {
        return jsonDecode(response.body) as Map<String, dynamic>;
      } else if (response.statusCode == 401 || response.statusCode == 403) {
        throw Exception('Access denied: reviewer or admin credentials required for benchmark review.');
      } else {
        throw Exception('Failed to load benchmark review cases (status ${response.statusCode})');
      }
    } catch (e) {
      debugPrint('[ApiService][getBenchmarkCases] $e');
      rethrow;
    }
  }

  /// Securely loads raw image bytes for a benchmark discrepancy case using Bearer authentication.
  /// Enforces server-side path traversal guards and whitelist root restrictions.
  static Future<Uint8List> getBenchmarkCaseImageBytes(String caseId) async {
    final uri = Uri.parse('$baseUrl/benchmark-review/cases/$caseId/image');
    final headers = <String, String>{
      if (authToken != null) 'Authorization': 'Bearer $authToken',
    };
    try {
      final response = await http.get(uri, headers: headers).timeout(defaultTimeout);
      if (response.statusCode == 200) {
        return response.bodyBytes;
      } else if (response.statusCode == 401 || response.statusCode == 403) {
        throw Exception('Access denied: unauthorized to access benchmark image for $caseId.');
      } else if (response.statusCode == 404) {
        throw Exception('Benchmark image for case $caseId not found on disk.');
      } else {
        throw Exception('Failed to load benchmark image (status ${response.statusCode})');
      }
    } catch (e) {
      debugPrint('[ApiService][getBenchmarkCaseImageBytes] $e');
      rethrow;
    }
  }

  /// Submits an authoritative human reviewer decision for a benchmark discrepancy case.
  /// Writes exclusively to the versioned proposals audit ledger (JSONL).
  static Future<Map<String, dynamic>> submitBenchmarkDecision({
    required String caseId,
    required String action,
    int? correctedClassId,
    String? correctedClassName,
    List<List<double>>? proposedBboxes,
    String? notes,
  }) async {
    final uri = Uri.parse('$baseUrl/benchmark-review/submit');
    final headers = <String, String>{
      'Content-Type': 'application/json',
      if (authToken != null) 'Authorization': 'Bearer $authToken',
    };

    final payload = <String, dynamic>{
      'case_id': caseId,
      'action': action,
    };
    if (correctedClassId != null) {
      payload['corrected_class_id'] = correctedClassId;
    }
    if (correctedClassName != null) {
      payload['corrected_class_name'] = correctedClassName;
    }
    if (proposedBboxes != null) {
      payload['proposed_bboxes'] = proposedBboxes;
    }
    if (notes != null && notes.trim().isNotEmpty) {
      payload['notes'] = notes.trim();
    }

    try {
      final response = await http
          .post(uri, headers: headers, body: jsonEncode(payload))
          .timeout(submitTimeout);

      if (response.statusCode == 200) {
        return jsonDecode(response.body) as Map<String, dynamic>;
      } else if (response.statusCode == 401 || response.statusCode == 403) {
        throw Exception('Access denied: reviewer or admin credentials required to submit benchmark review.');
      } else if (response.statusCode == 422) {
        String detail = 'Validation error: invalid bounding box coordinates or class ID.';
        try {
          final err = jsonDecode(response.body);
          if (err is Map && err['detail'] != null) {
            detail = err['detail'].toString();
          }
        } catch (_) {}
        throw Exception(detail);
      } else {
        String msg = 'Failed to submit review (status ${response.statusCode})';
        try {
          final err = jsonDecode(response.body);
          if (err is Map && err['detail'] != null) {
            msg = err['detail'].toString();
          }
        } catch (_) {}
        throw Exception(msg);
      }
    } catch (e) {
      debugPrint('[ApiService][submitBenchmarkDecision] $e');
      rethrow;
    }
  }

  // ===========================================================================
  // PHASE B: MUNICIPAL HUMAN REVIEW CONSOLE ENDPOINTS
  // ===========================================================================

  /// Fetches paginated review tickets from GET /reviews/queue.
  static Future<Map<String, dynamic>> getReviewQueue({
    String? status,
    String? category,
    int limit = 50,
    int offset = 0,
  }) async {
    final params = <String, String>{
      'limit': limit.toString(),
      'offset': offset.toString(),
      if (status != null && status != 'ALL' && status.isNotEmpty) 'status': status,
      if (category != null && category != 'ALL' && category.isNotEmpty) 'category': category,
    };
    final uri = Uri.parse('$baseUrl/reviews/queue').replace(queryParameters: params);
    final headers = <String, String>{
      if (authToken != null) 'Authorization': 'Bearer $authToken',
    };
    try {
      final response = await http.get(uri, headers: headers).timeout(defaultTimeout);
      if (response.statusCode == 200) {
        return jsonDecode(response.body) as Map<String, dynamic>;
      } else if (response.statusCode == 401 || response.statusCode == 403) {
        throw Exception('Access denied: reviewer or admin authorization required.');
      } else {
        throw Exception('Failed to load review queue (status ${response.statusCode})');
      }
    } catch (e) {
      debugPrint('[ApiService][getReviewQueue] $e');
      rethrow;
    }
  }

  /// Fetches real review counts from GET /reviews/stats.
  static Future<Map<String, dynamic>> getReviewStats() async {
    final uri = Uri.parse('$baseUrl/reviews/stats');
    final headers = <String, String>{
      if (authToken != null) 'Authorization': 'Bearer $authToken',
    };
    try {
      final response = await http.get(uri, headers: headers).timeout(defaultTimeout);
      if (response.statusCode == 200) {
        return jsonDecode(response.body) as Map<String, dynamic>;
      } else if (response.statusCode == 401 || response.statusCode == 403) {
        throw Exception('Access denied: reviewer or admin authorization required.');
      } else {
        throw Exception('Failed to load review stats (status ${response.statusCode})');
      }
    } catch (e) {
      debugPrint('[ApiService][getReviewStats] $e');
      rethrow;
    }
  }

  /// Fetches review details by reviewId from GET /reviews/{review_id}.
  static Future<Map<String, dynamic>> getReviewDetail(String reviewId) async {
    final uri = Uri.parse('$baseUrl/reviews/$reviewId');
    final headers = <String, String>{
      if (authToken != null) 'Authorization': 'Bearer $authToken',
    };
    try {
      final response = await http.get(uri, headers: headers).timeout(defaultTimeout);
      if (response.statusCode == 200) {
        return jsonDecode(response.body) as Map<String, dynamic>;
      } else {
        throw Exception('Failed to load review details for $reviewId (status ${response.statusCode})');
      }
    } catch (e) {
      debugPrint('[ApiService][getReviewDetail] $e');
      rethrow;
    }
  }

  /// Claims an unassigned review ticket for the current reviewer (POST /reviews/{review_id}/claim).
  static Future<Map<String, dynamic>> claimReview(String reviewId) async {
    final uri = Uri.parse('$baseUrl/reviews/$reviewId/claim');
    final headers = <String, String>{
      if (authToken != null) 'Authorization': 'Bearer $authToken',
    };
    try {
      final response = await http.post(uri, headers: headers).timeout(defaultTimeout);
      if (response.statusCode == 200) {
        return jsonDecode(response.body) as Map<String, dynamic>;
      } else if (response.statusCode == 401 || response.statusCode == 403) {
        throw Exception('Access denied: reviewer or admin credentials required to claim review.');
      } else {
        String msg = 'Could not claim review ticket (status ${response.statusCode})';
        try {
          final data = jsonDecode(response.body);
          if (data is Map && data['detail'] != null) {
            msg = data['detail'].toString();
          }
        } catch (_) {}
        throw Exception(msg);
      }
    } catch (e) {
      debugPrint('[ApiService][claimReview] $e');
      rethrow;
    }
  }

  /// Resolves a review ticket with human ground truth (POST /reviews/{review_id}/resolve).
  /// Supported decisions:
  /// - Confirm Detection: is_valid=true, final_decision='CONFIRMED', final_category=..., final_severity=...
  /// - Correct Category: is_valid=true, final_decision='CATEGORY_CORRECTED', final_category=...
  /// - Reject False Positive: is_valid=false, final_decision='INVALID', reason=..., notes=...
  static Future<Map<String, dynamic>> resolveReview({
    required String reviewId,
    required bool isValid,
    String? finalCategory,
    String? finalSeverity,
    String? finalPriority,
    bool? humanReviewRequired,
    String? notes,
    String? reason,
    String? outcome,
    String? finalDecision,
  }) async {
    final uri = Uri.parse('$baseUrl/reviews/$reviewId/resolve');
    final headers = <String, String>{
      'Content-Type': 'application/json',
      if (authToken != null) 'Authorization': 'Bearer $authToken',
    };
    final payload = <String, dynamic>{
      'is_valid': isValid,
      if (finalCategory != null) 'final_category': finalCategory,
      if (finalSeverity != null) 'final_severity': finalSeverity,
      if (finalPriority != null) 'final_priority': finalPriority,
      if (humanReviewRequired != null) 'human_review_required': humanReviewRequired,
      if (notes != null && notes.isNotEmpty) 'notes': notes,
      if (reason != null && reason.isNotEmpty) 'reason': reason,
      if (outcome != null && outcome.isNotEmpty) 'outcome': outcome,
      if (finalDecision != null && finalDecision.isNotEmpty) 'final_decision': finalDecision,
    };
    try {
      final response = await http
          .post(uri, headers: headers, body: jsonEncode(payload))
          .timeout(submitTimeout);
      if (response.statusCode == 200) {
        invalidateCache();
        return jsonDecode(response.body) as Map<String, dynamic>;
      } else if (response.statusCode == 401 || response.statusCode == 403) {
        throw Exception('Access denied: reviewer or admin credentials required to resolve review.');
      } else if (response.statusCode == 422) {
        String detail = 'Validation error occurred while resolving review.';
        try {
          final err = jsonDecode(response.body);
          if (err is Map && err['detail'] != null) {
            detail = err['detail'].toString();
          }
        } catch (_) {}
        throw Exception(detail);
      } else {
        String msg = 'Failed to resolve review (status ${response.statusCode})';
        try {
          final err = jsonDecode(response.body);
          if (err is Map && err['detail'] != null) {
            msg = err['detail'].toString();
          }
        } catch (_) {}
        throw Exception(msg);
      }
    } catch (e) {
      debugPrint('[ApiService][resolveReview] $e');
      rethrow;
    }
  }

  /// Escalates a review ticket for on-site physical survey inspection (POST /reviews/{review_id}/escalate).
  static Future<Map<String, dynamic>> escalateReview({
    required String reviewId,
    required String reason,
    String? notes,
  }) async {
    final uri = Uri.parse('$baseUrl/reviews/$reviewId/escalate');
    final headers = <String, String>{
      'Content-Type': 'application/json',
      if (authToken != null) 'Authorization': 'Bearer $authToken',
    };
    final payload = <String, dynamic>{
      'reason': reason,
      if (notes != null && notes.isNotEmpty) 'notes': notes,
    };
    try {
      final response = await http
          .post(uri, headers: headers, body: jsonEncode(payload))
          .timeout(submitTimeout);
      if (response.statusCode == 200) {
        invalidateCache();
        return jsonDecode(response.body) as Map<String, dynamic>;
      } else if (response.statusCode == 401 || response.statusCode == 403) {
        throw Exception('Access denied: reviewer or admin credentials required to escalate review.');
      } else {
        String msg = 'Failed to escalate review (status ${response.statusCode})';
        try {
          final err = jsonDecode(response.body);
          if (err is Map && err['detail'] != null) {
            msg = err['detail'].toString();
          }
        } catch (_) {}
        throw Exception(msg);
      }
    } catch (e) {
      debugPrint('[ApiService][escalateReview] $e');
      rethrow;
    }
  }

  /// Exports verified ground-truth ML dataset (GET /reviews/export/ml-dataset).
  static Future<Map<String, dynamic>> exportMlDataset() async {
    final uri = Uri.parse('$baseUrl/reviews/export/ml-dataset');
    final headers = <String, String>{
      if (authToken != null) 'Authorization': 'Bearer $authToken',
    };
    try {
      final response = await http.get(uri, headers: headers).timeout(defaultTimeout);
      if (response.statusCode == 200) {
        return jsonDecode(response.body) as Map<String, dynamic>;
      } else {
        throw Exception('Failed to export ML dataset (status ${response.statusCode})');
      }
    } catch (e) {
      debugPrint('[ApiService][exportMlDataset] $e');
      rethrow;
    }
  }

  /// Fetches human ground-truth bounding box annotations for a complaint (GET /reviews/complaint/{id}/annotations).
  static Future<Map<String, dynamic>> getComplaintAnnotations(String complaintId) async {
    final uri = Uri.parse('$baseUrl/reviews/complaint/$complaintId/annotations');
    final headers = <String, String>{
      if (authToken != null) 'Authorization': 'Bearer $authToken',
    };
    try {
      final response = await http.get(uri, headers: headers).timeout(defaultTimeout);
      if (response.statusCode == 200) {
        return jsonDecode(response.body) as Map<String, dynamic>;
      } else if (response.statusCode == 404) {
        return {
          'complaint_id': complaintId,
          'annotations': <Map<String, dynamic>>[],
          'count': 0,
        };
      } else if (response.statusCode == 401 || response.statusCode == 403) {
        throw Exception('Access denied: reviewer or admin credentials required to view annotations.');
      } else {
        throw Exception('Failed to load annotations (status ${response.statusCode})');
      }
    } catch (e) {
      debugPrint('[ApiService][getComplaintAnnotations] $e');
      rethrow;
    }
  }

  /// Persists human ground-truth bounding box annotations for a complaint (POST /reviews/complaint/{id}/annotations).
  static Future<Map<String, dynamic>> saveComplaintAnnotations({
    required String complaintId,
    required List<Map<String, dynamic>> annotations,
    String? notes,
    String? status,
  }) async {
    final uri = Uri.parse('$baseUrl/reviews/complaint/$complaintId/annotations');
    final headers = <String, String>{
      'Content-Type': 'application/json',
      if (authToken != null) 'Authorization': 'Bearer $authToken',
    };
    final body = jsonEncode({
      'annotations': annotations,
      if (notes != null && notes.isNotEmpty) 'notes': notes,
      if (status != null && status.isNotEmpty) 'status': status,
    });
    try {
      var response = await http.post(uri, headers: headers, body: body).timeout(defaultTimeout);
      if (response.statusCode == 404) {
        // Fallback to alias route /reviews/{id}/annotations
        try {
          final altUri = Uri.parse('$baseUrl/reviews/$complaintId/annotations');
          final altResponse = await http.post(altUri, headers: headers, body: body).timeout(defaultTimeout);
          if (altResponse.statusCode == 200) {
            response = altResponse;
          }
        } catch (_) {}
      }
      if (response.statusCode == 200) {
        return jsonDecode(response.body) as Map<String, dynamic>;
      } else if (response.statusCode == 401 || response.statusCode == 403) {
        throw Exception('Access denied: reviewer or admin credentials required to save annotations.');
      } else {
        String detail = 'Failed to save annotations (status ${response.statusCode})';
        try {
          final errBody = jsonDecode(response.body);
          if (errBody is Map && errBody['detail'] != null) {
            final serverDetail = errBody['detail'].toString();
            if (response.statusCode == 404 && serverDetail == 'Not Found') {
              detail = 'Endpoint not found on $baseUrl. Ensure backend server is running and updated with annotation routes.';
            } else {
              detail = serverDetail;
            }
          }
        } catch (_) {}
        throw Exception(detail);
      }
    } catch (e) {
      debugPrint('[ApiService][saveComplaintAnnotations] $e');
      rethrow;
    }
  }

  /// Verifies or rejects human ground-truth annotations (POST /reviews/complaint/{id}/verify-annotations).
  static Future<Map<String, dynamic>> verifyComplaintAnnotations({
    required String complaintId,
    required String action, // 'APPROVE' or 'REJECT'
    String? rejectionReason,
    String? notes,
  }) async {
    final uri = Uri.parse('$baseUrl/reviews/complaint/$complaintId/verify-annotations');
    final headers = <String, String>{
      'Content-Type': 'application/json',
      if (authToken != null) 'Authorization': 'Bearer $authToken',
    };
    final body = jsonEncode({
      'action': action,
      if (rejectionReason != null && rejectionReason.isNotEmpty)
        'rejection_reason': rejectionReason,
      if (notes != null && notes.isNotEmpty) 'notes': notes,
    });
    try {
      var response = await http.post(uri, headers: headers, body: body).timeout(defaultTimeout);
      if (response.statusCode == 404) {
        try {
          final altUri = Uri.parse('$baseUrl/reviews/$complaintId/verify-annotations');
          final altResponse = await http.post(altUri, headers: headers, body: body).timeout(defaultTimeout);
          if (altResponse.statusCode == 200) {
            response = altResponse;
          }
        } catch (_) {}
      }
      if (response.statusCode == 200) {
        return jsonDecode(response.body) as Map<String, dynamic>;
      } else if (response.statusCode == 401 || response.statusCode == 403) {
        throw Exception('Access denied: reviewer or admin credentials required to verify annotations.');
      } else {
        String detail = 'Failed to verify annotations (status ${response.statusCode})';
        try {
          final errBody = jsonDecode(response.body);
          if (errBody is Map && errBody['detail'] != null) {
            detail = errBody['detail'].toString();
          }
        } catch (_) {}
        throw Exception(detail);
      }
    } catch (e) {
      debugPrint('[ApiService][verifyComplaintAnnotations] $e');
      rethrow;
    }
  }

  /// Fetches complaints with human annotations awaiting verification (GET /reviews/annotations/pending).
  static Future<List<Map<String, dynamic>>> getPendingVerificationAnnotations() async {
    final uri = Uri.parse('$baseUrl/reviews/annotations/pending');
    final headers = <String, String>{
      if (authToken != null) 'Authorization': 'Bearer $authToken',
    };
    try {
      final response = await http.get(uri, headers: headers).timeout(defaultTimeout);
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        final list = data['pending_annotations'] as List<dynamic>? ?? [];
        return list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
      } else if (response.statusCode == 401 || response.statusCode == 403) {
        throw Exception('Access denied: reviewer or admin credentials required to view pending verification.');
      } else {
        throw Exception('Failed to load pending annotations (status ${response.statusCode})');
      }
    } catch (e) {
      debugPrint('[ApiService][getPendingVerificationAnnotations] $e');
      rethrow;
    }
  }

  /// Admin: Fetches list of municipal departments (GET /admin/departments).
  static Future<List<Map<String, dynamic>>> getDepartments() async {
    final uri = Uri.parse('$baseUrl/admin/departments');
    final headers = <String, String>{
      if (authToken != null) 'Authorization': 'Bearer $authToken',
    };
    try {
      final response = await http.get(uri, headers: headers).timeout(defaultTimeout);
      if (response.statusCode == 200) {
        final list = jsonDecode(response.body) as List;
        return list.cast<Map<String, dynamic>>();
      } else {
        throw Exception('Failed to load departments');
      }
    } catch (e) {
      debugPrint('[ApiService][getDepartments] $e');
      rethrow;
    }
  }

  /// Admin: Fetches list of municipal officers (GET /admin/officers).
  static Future<List<Map<String, dynamic>>> getOfficers() async {
    final uri = Uri.parse('$baseUrl/admin/officers');
    final headers = <String, String>{
      if (authToken != null) 'Authorization': 'Bearer $authToken',
    };
    try {
      final response = await http.get(uri, headers: headers).timeout(defaultTimeout);
      if (response.statusCode == 200) {
        final list = jsonDecode(response.body) as List;
        return list.cast<Map<String, dynamic>>();
      } else {
        throw Exception('Failed to load officers');
      }
    } catch (e) {
      debugPrint('[ApiService][getOfficers] $e');
      rethrow;
    }
  }

  /// Admin: Creates a new municipal officer (POST /admin/officers).
  static Future<Map<String, dynamic>> createOfficer({
    required String name,
    required String email,
    required String departmentId,
    String? phone,
    List<String>? assignedCategories,
    bool isActive = true,
  }) async {
    final uri = Uri.parse('$baseUrl/admin/officers');
    final headers = <String, String>{
      'Content-Type': 'application/json',
      if (authToken != null) 'Authorization': 'Bearer $authToken',
    };
    final payload = <String, dynamic>{
      'name': name.trim(),
      'email': email.trim().toLowerCase(),
      'department_id': departmentId,
      if (phone != null && phone.trim().isNotEmpty) 'phone': phone.trim(),
      if (assignedCategories case final cats?) 'assigned_categories': cats,
      'is_active': isActive,
    };
    try {
      final response = await http
          .post(uri, headers: headers, body: jsonEncode(payload))
          .timeout(submitTimeout);
      if (response.statusCode == 200 || response.statusCode == 201) {
        return jsonDecode(response.body) as Map<String, dynamic>;
      } else {
        String msg = 'Failed to create officer (status ${response.statusCode})';
        try {
          final err = jsonDecode(response.body);
          if (err is Map && err['detail'] != null) {
            msg = err['detail'].toString();
          }
        } catch (_) {}
        throw Exception(msg);
      }
    } catch (e) {
      debugPrint('[ApiService][createOfficer] $e');
      rethrow;
    }
  }

  /// Admin: Assigns complaint to department and/or officer (PATCH /complaints/{id}/assign).
  static Future<Map<String, dynamic>> assignComplaint({
    required String complaintId,
    String? departmentId,
    String? officerId,
  }) async {
    final uri = Uri.parse('$baseUrl/complaints/$complaintId/assign');
    final headers = <String, String>{
      'Content-Type': 'application/json',
      if (authToken != null) 'Authorization': 'Bearer $authToken',
    };
    final payload = <String, dynamic>{
      'department_id': departmentId,
      'officer_id': officerId,
    };
    try {
      final response = await http
          .patch(uri, headers: headers, body: jsonEncode(payload))
          .timeout(submitTimeout);
      if (response.statusCode == 200) {
        invalidateCache();
        return jsonDecode(response.body) as Map<String, dynamic>;
      } else {
        String msg = 'Failed to assign complaint (status ${response.statusCode})';
        try {
          final err = jsonDecode(response.body);
          if (err is Map && err['detail'] != null) {
            msg = err['detail'].toString();
          }
        } catch (_) {}
        throw Exception(msg);
      }
    } catch (e) {
      debugPrint('[ApiService][assignComplaint] $e');
      rethrow;
    }
  }

  /// Admin: Fetches list of all users (GET /admin/users).
  static Future<List<Map<String, dynamic>>> getAllUsers() async {
    final uri = Uri.parse('$baseUrl/admin/users');
    final headers = <String, String>{
      if (authToken != null) 'Authorization': 'Bearer $authToken',
    };
    try {
      final response = await http.get(uri, headers: headers).timeout(defaultTimeout);
      if (response.statusCode == 200) {
        final list = jsonDecode(response.body) as List;
        return list.cast<Map<String, dynamic>>();
      } else {
        throw Exception('Failed to load users (status ${response.statusCode})');
      }
    } catch (e) {
      debugPrint('[ApiService][getAllUsers] $e');
      rethrow;
    }
  }

  /// Admin: Updates user role (PATCH /admin/users/{userId}/role).
  static Future<Map<String, dynamic>> updateUserRole({
    required String userId,
    required String role,
  }) async {
    final uri = Uri.parse('$baseUrl/admin/users/$userId/role');
    final headers = <String, String>{
      'Content-Type': 'application/json',
      if (authToken != null) 'Authorization': 'Bearer $authToken',
    };
    try {
      final response = await http
          .patch(uri, headers: headers, body: jsonEncode({'role': role}))
          .timeout(submitTimeout);
      if (response.statusCode == 200) {
        return jsonDecode(response.body) as Map<String, dynamic>;
      } else {
        String msg = 'Failed to update user role (status ${response.statusCode})';
        try {
          final err = jsonDecode(response.body);
          if (err is Map && err['detail'] != null) {
            msg = err['detail'].toString();
          }
        } catch (_) {}
        throw Exception(msg);
      }
    } catch (e) {
      debugPrint('[ApiService][updateUserRole] $e');
      rethrow;
    }
  }

  /// Admin: Updates user active status (PATCH /admin/users/{userId}/status).
  static Future<Map<String, dynamic>> updateUserStatus({
    required String userId,
    required bool isActive,
  }) async {
    final uri = Uri.parse('$baseUrl/admin/users/$userId/status');
    final headers = <String, String>{
      'Content-Type': 'application/json',
      if (authToken != null) 'Authorization': 'Bearer $authToken',
    };
    try {
      final response = await http
          .patch(uri, headers: headers, body: jsonEncode({'is_active': isActive}))
          .timeout(submitTimeout);
      if (response.statusCode == 200) {
        return jsonDecode(response.body) as Map<String, dynamic>;
      } else {
        String msg = 'Failed to update user status (status ${response.statusCode})';
        try {
          final err = jsonDecode(response.body);
          if (err is Map && err['detail'] != null) {
            msg = err['detail'].toString();
          }
        } catch (_) {}
        throw Exception(msg);
      }
    } catch (e) {
      debugPrint('[ApiService][updateUserStatus] $e');
      rethrow;
    }
  }

  /// Admin: Updates officer category permissions (PATCH /admin/officers/{officerId}/categories).
  static Future<Map<String, dynamic>> updateOfficerCategories({
    required String officerId,
    required List<String> categories,
  }) async {
    final uri = Uri.parse('$baseUrl/admin/officers/$officerId/categories');
    final headers = <String, String>{
      'Content-Type': 'application/json',
      if (authToken != null) 'Authorization': 'Bearer $authToken',
    };
    try {
      final response = await http
          .patch(uri, headers: headers, body: jsonEncode({'categories': categories}))
          .timeout(submitTimeout);
      if (response.statusCode == 200) {
        return jsonDecode(response.body) as Map<String, dynamic>;
      } else {
        String msg = 'Failed to update officer categories (status ${response.statusCode})';
        try {
          final err = jsonDecode(response.body);
          if (err is Map && err['detail'] != null) {
            msg = err['detail'].toString();
          }
        } catch (_) {}
        throw Exception(msg);
      }
    } catch (e) {
      debugPrint('[ApiService][updateOfficerCategories] $e');
      rethrow;
    }
  }

  /// Admin: Updates officer active status (PATCH /admin/officers/{officerId}/status).
  static Future<Map<String, dynamic>> updateOfficerStatus({
    required String officerId,
    required bool isActive,
  }) async {
    final uri = Uri.parse('$baseUrl/admin/officers/$officerId/status');
    final headers = <String, String>{
      'Content-Type': 'application/json',
      if (authToken != null) 'Authorization': 'Bearer $authToken',
    };
    try {
      final response = await http
          .patch(uri, headers: headers, body: jsonEncode({'is_active': isActive}))
          .timeout(submitTimeout);
      if (response.statusCode == 200) {
        return jsonDecode(response.body) as Map<String, dynamic>;
      } else {
        String msg = 'Failed to update officer status (status ${response.statusCode})';
        try {
          final err = jsonDecode(response.body);
          if (err is Map && err['detail'] != null) {
            msg = err['detail'].toString();
          }
        } catch (_) {}
        throw Exception(msg);
      }
    } catch (e) {
      debugPrint('[ApiService][updateOfficerStatus] $e');
      rethrow;
    }
  }

  /// Admin: Fetches audit logs (GET /admin/audit-logs).
  static Future<List<Map<String, dynamic>>> getAuditLogs({int limit = 100}) async {
    final uri = Uri.parse('$baseUrl/admin/audit-logs?limit=$limit');
    final headers = <String, String>{
      if (authToken != null) 'Authorization': 'Bearer $authToken',
    };
    try {
      final response = await http.get(uri, headers: headers).timeout(defaultTimeout);
      if (response.statusCode == 200) {
        final list = jsonDecode(response.body) as List;
        return list.cast<Map<String, dynamic>>();
      } else {
        throw Exception('Failed to load audit logs (status ${response.statusCode})');
      }
    } catch (e) {
      debugPrint('[ApiService][getAuditLogs] $e');
      rethrow;
    }
  }

  // --- Smart Route Handlers & Methods ---
  static List<Complaint> lastNearbyComplaints = [];
  static WeatherInfo? lastWeatherInfo;

  static dynamic getSmartRoutesHandler;

  static Future<List<DestinationPlace>> Function(
    String query, {
    double? proximityLat,
    double? proximityLon,
  })? searchDestinationsHandler;

  static Future<List<EmergencyPlace>> Function({
    required double lat,
    required double lon,
    required String placeType,
    int radiusMeters,
  })? getNearbyEmergencyPlacesHandler;

  static Future<List<CityPlace>> Function({
    required double lat,
    required double lon,
    required String category,
    int radiusMeters,
    int limit,
    String? query,
  })? getNearbyCityPlacesHandler;

  static Future<WeatherInfo> Function({
    required double lat,
    required double lon,
    String? locationName,
    bool forceRefresh,
  })? getWeatherHandler;

  static Stream<Position> Function({LocationSettings? locationSettings})? positionStreamHandler;

  /// Returns a stream of real device GPS position updates.
  /// Uses positionStreamHandler if set in test environments.
  static Stream<Position> getPositionStream({LocationSettings? locationSettings}) {
    if (positionStreamHandler != null) {
      return positionStreamHandler!(locationSettings: locationSettings);
    }
    return Geolocator.getPositionStream(
      locationSettings: locationSettings ??
          const LocationSettings(
            accuracy: LocationAccuracy.high,
            distanceFilter: 5,
          ),
    );
  }

  /// Determines if a complaint represents a Street Light or nocturnal illumination issue.
  static bool isStreetlightComplaint(Complaint c) {
    final cat = c.category.toLowerCase();
    return cat.contains('light') || cat.contains('lamp');
  }

  /// Determines if a complaint represents an active Waterlogging or drainage issue.
  static bool isWaterloggingComplaint(Complaint c) {
    final cat = c.category.toLowerCase();
    return cat.contains('waterlog') || cat.contains('drainage');
  }

  /// Fetches real-time weather and forecast via backend Open-Meteo proxy.
  static Future<WeatherInfo> getWeather({
    required double lat,
    required double lon,
    String? locationName,
    bool forceRefresh = false,
  }) async {
    if (getWeatherHandler != null) {
      return getWeatherHandler!(
        lat: lat,
        lon: lon,
        locationName: locationName,
        forceRefresh: forceRefresh,
      );
    }

    final queryParams = {
      'lat': lat.toString(),
      'lon': lon.toString(),
      if (locationName != null) 'location_name': locationName,
      if (forceRefresh) 'force_refresh': 'true',
    };
    final uri = Uri.parse('$baseUrl/routes/weather').replace(queryParameters: queryParams);

    try {
      final response = await http.get(uri).timeout(const Duration(seconds: 8));
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        final info = WeatherInfo.fromJson(data);
        lastWeatherInfo = info;
        return info;
      } else {
        return WeatherInfo.unavailable(
          message: 'Weather service returned ${response.statusCode}',
          lat: lat,
          lon: lon,
          locationName: locationName ?? '$lat, $lon',
        );
      }
    } catch (e) {
      debugPrint('[ApiService][getWeather] $e');
      return WeatherInfo.unavailable(
        message: sanitizeErrorMessage(e, 'Unable to load weather information.'),
        lat: lat,
        lon: lon,
        locationName: locationName ?? '$lat, $lon',
      );
    }
  }

  /// Fetches nearby verified emergency facilities (hospitals or police stations) from backend.
  static Future<List<EmergencyPlace>> getNearbyEmergencyPlaces({
    required double lat,
    required double lon,
    required String placeType,
    int radiusMeters = 8000,
  }) async {
    if (getNearbyEmergencyPlacesHandler != null) {
      return getNearbyEmergencyPlacesHandler!(
        lat: lat,
        lon: lon,
        placeType: placeType,
        radiusMeters: radiusMeters,
      );
    }

    try {
      final uri = Uri.parse('$baseUrl/routes/nearby-emergency-places').replace(
        queryParameters: {
          'lat': lat.toString(),
          'lon': lon.toString(),
          'place_type': placeType,
          'radius_meters': radiusMeters.toString(),
        },
      );
      final response = await http.get(uri).timeout(defaultTimeout);
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        final results = data['results'] as List? ?? [];
        return results
            .map((item) => EmergencyPlace.fromJson(item as Map<String, dynamic>))
            .toList();
      } else {
        String msg = 'Failed to load emergency facilities (${response.statusCode})';
        try {
          final err = jsonDecode(response.body);
          if (err is Map && err['detail'] != null) {
            msg = err['detail'].toString();
          }
        } catch (_) {}
        throw Exception(msg);
      }
    } catch (e) {
      debugPrint('[ApiService][getNearbyEmergencyPlaces] $e');
      rethrow;
    }
  }

  /// Fetches nearby provider-backed city places (fuel, ev_charging, pharmacy, atm, toilet, parking, restaurant, cafe, park, attraction).
  static Future<List<CityPlace>> getNearbyCityPlaces({
    required double lat,
    required double lon,
    required String category,
    int radiusMeters = 5000,
    int limit = 10,
    String? query,
  }) async {
    if (getNearbyCityPlacesHandler != null) {
      return getNearbyCityPlacesHandler!(
        lat: lat,
        lon: lon,
        category: category,
        radiusMeters: radiusMeters,
        limit: limit,
        query: query,
      );
    }

    try {
      final queryParams = {
        'lat': lat.toString(),
        'lon': lon.toString(),
        'category': category,
        'radius_meters': radiusMeters.toString(),
        'limit': limit.toString(),
      };
      if (query != null && query.trim().isNotEmpty) {
        queryParams['query'] = query.trim();
      }
      final uri = Uri.parse('$baseUrl/routes/nearby-city-places').replace(
        queryParameters: queryParams,
      );
      final response = await http.get(uri).timeout(defaultTimeout);
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        final results = data['results'] as List? ?? [];
        return results
            .map((item) => CityPlace.fromJson(item as Map<String, dynamic>))
            .toList();
      } else {
        throw Exception('Failed to load places (status ' + response.statusCode.toString() + ')');
      }
    } catch (e) {
      debugPrint('[ApiService][getNearbyCityPlaces] ' + e.toString());
      rethrow;
    }
  }

  /// Returns True only if complaint has valid GPS coordinates and is an active, unresolved issue.
  /// Explicitly excludes 'Resolved' and 'Rejected'.
  /// Does NOT silently reinterpret unknown or missing statuses as active.
  static bool isEligibleCivicComplaint(Complaint c) {
    if (c.latitude == null || c.longitude == null) return false;
    final lat = c.latitude!;
    final lon = c.longitude!;
    if (lat < -90.0 || lat > 90.0 || lon < -180.0 || lon > 180.0) return false;
    if (lat.abs() < 1e-6 && lon.abs() < 1e-6) return false;

    final status = c.status.toLowerCase().trim();
    if (status == 'resolved' || status == 'rejected') return false;
    return status == 'submitted' ||
        status == 'pending' ||
        status == 'pending review' ||
        status == 'in progress';
  }

  /// Fetches real driving or walking routes between origin and destination via OSRM proxy.
  /// Supports optional intermediate waypoints along the journey.
  /// Also stores nearby civic complaints from Phase 2 response in [lastNearbyComplaints].
  static Future<List<SmartRoute>> getSmartRoutes({
    required double originLat,
    required double originLon,
    required double destLat,
    required double destLon,
    int maxAlternatives = 3,
    List<RouteWaypoint>? waypoints,
    String mode = 'driving',
  }) async {
    if (getSmartRoutesHandler != null) {
      try {
        return await (getSmartRoutesHandler as dynamic)(
          originLat: originLat,
          originLon: originLon,
          destLat: destLat,
          destLon: destLon,
          maxAlternatives: maxAlternatives,
          waypoints: waypoints,
          mode: mode,
        );
      } catch (e) {
        return await (getSmartRoutesHandler as dynamic)(
          originLat: originLat,
          originLon: originLon,
          destLat: destLat,
          destLon: destLon,
          maxAlternatives: maxAlternatives,
        );
      }
    }

    final uri = Uri.parse('$baseUrl/routes/smart-route');
    final Map<String, dynamic> payload = {
      'origin': [originLat, originLon],
      'destination': [destLat, destLon],
      'max_alternatives': maxAlternatives,
      'mode': mode,
    };
    if (waypoints != null && waypoints.isNotEmpty) {
      payload['waypoints'] = waypoints.map((w) => [w.latitude, w.longitude]).toList();
    }

    try {
      final response = await http
          .post(
            uri,
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode(payload),
          )
          .timeout(const Duration(seconds: 10));

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        final rawRoutes = data['routes'] as List? ?? [];
        final rawNearby = data['nearby_complaints'] as List? ?? [];
        lastNearbyComplaints = rawNearby
            .map((c) => Complaint.fromJson(c as Map<String, dynamic>))
            .where((c) => isEligibleCivicComplaint(c))
            .toList();

        final rawWeather = data['metadata']?['weather'] as Map<String, dynamic>?;
        if (rawWeather != null) {
          try {
            lastWeatherInfo = WeatherInfo.fromJson(rawWeather);
          } catch (_) {}
        }

        return rawRoutes
            .map((r) => SmartRoute.fromJson(r as Map<String, dynamic>))
            .toList();
      } else {
        String msg = 'Failed to calculate route (status ${response.statusCode})';
        try {
          final err = jsonDecode(response.body);
          if (err is Map && err['detail'] != null) {
            msg = err['detail'].toString();
          }
        } catch (_) {}
        throw Exception(msg);
      }
    } catch (e) {
      debugPrint('[ApiService][getSmartRoutes] $e');
      rethrow;
    }
  }

  /// Searches for destinations matching query via backend Geoapify proxy or device Geocoder fallback.
  static Future<List<DestinationPlace>> searchDestinations(
    String query, {
    double? proximityLat,
    double? proximityLon,
  }) async {
    if (searchDestinationsHandler != null) {
      return searchDestinationsHandler!(
        query,
        proximityLat: proximityLat,
        proximityLon: proximityLon,
      );
    }

    final trimmed = query.trim();
    if (trimmed.length < 2) return [];

    // 1. Attempt backend search proxy first (uses server-side Geoapify without exposing API keys)
    try {
      final queryParams = <String, String>{'q': trimmed};
      if (proximityLat != null && proximityLon != null) {
        queryParams['proximity_lat'] = proximityLat.toString();
        queryParams['proximity_lon'] = proximityLon.toString();
      }
      final uri = Uri.parse('$baseUrl/routes/search-destinations')
          .replace(queryParameters: queryParams);
      final response = await http.get(uri).timeout(const Duration(seconds: 6));

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        final results = data['results'] as List? ?? [];
        if (results.isNotEmpty) {
          return results
              .map((item) =>
                  DestinationPlace.fromJson(item as Map<String, dynamic>))
              .toList();
        }
      }
    } catch (e) {
      debugPrint('[ApiService][searchDestinations] backend search error: $e');
    }

    // 2. Fallback to device Geocoder
    try {
      final g = _geocoding;
      if (g != null) {
        final locations = await g
            .locationFromAddress(trimmed)
            .timeout(const Duration(seconds: 4));
        final List<DestinationPlace> fallbackResults = [];
        for (final loc in locations.take(5)) {
          String subtitle =
              '${loc.latitude.toStringAsFixed(4)}, ${loc.longitude.toStringAsFixed(4)}';
          try {
            final placemarks = await g
                .placemarkFromCoordinates(loc.latitude, loc.longitude)
                .timeout(const Duration(seconds: 2));
            if (placemarks.isNotEmpty) {
              final p = placemarks.first;
              final parts = [
                p.street,
                p.subLocality,
                p.locality,
                p.administrativeArea
              ].where((s) => s != null && s.trim().isNotEmpty).toList();
              if (parts.isNotEmpty) subtitle = parts.join(', ');
            }
          } catch (_) {}

          double? dist;
          if (proximityLat != null && proximityLon != null) {
            dist = Geolocator.distanceBetween(
                proximityLat, proximityLon, loc.latitude, loc.longitude);
          }

          fallbackResults.add(DestinationPlace(
            title: trimmed,
            subtitle: subtitle,
            latitude: loc.latitude,
            longitude: loc.longitude,
            distanceMeters: dist,
          ));
        }
        return fallbackResults;
      }
      return [];
    } catch (e) {
      debugPrint(
          '[ApiService][searchDestinations] device geocoder fallback error: $e');
      return [];
    }
  }

  /// Reverse geocodes coordinates to a clean place or street name.
  static Future<String?> reverseGeocodeCoordinates(
      double lat, double lon) async {
    try {
      final g = _geocoding;
      if (g == null) return null;
      final placemarks = await g
          .placemarkFromCoordinates(lat, lon)
          .timeout(const Duration(seconds: 3));
      if (placemarks.isNotEmpty) {
        final p = placemarks.first;
        final name = [p.name, p.street, p.subLocality, p.locality]
            .whereType<String>()
            .where((s) => s.trim().isNotEmpty)
            .firstOrNull;
        return name;
      }
    } catch (_) {}
    return null;
  }
}

