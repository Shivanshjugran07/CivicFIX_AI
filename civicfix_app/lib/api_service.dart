import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:geolocator/geolocator.dart';
import 'package:geocoding/geocoding.dart';

// IMPORTANT: If testing on Chrome (web), keep this as-is.
// If testing on a REAL Android phone later, replace with your computer's
// local IP address (e.g. http://192.168.1.5:8000) since the phone can't
// reach "127.0.0.1" (that just means "this device itself" to the phone).
const String baseUrl = 'https://civicfix-ai-weos.onrender.com';

class AppUser {
  final String id;
  final String name;
  final String email;

  AppUser({required this.id, required this.name, required this.email});

  factory AppUser.fromJson(Map<String, dynamic> json) {
    return AppUser(
      id: json['id'],
      name: json['name'],
      email: json['email'],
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

  Complaint({
    required this.id,
    required this.category,
    required this.severity,
    required this.status,
    required this.location,
    this.createdAt,
    this.assignedOfficerName,
    this.assignedDepartmentName,
  });

  factory Complaint.fromJson(Map<String, dynamic> json) {
    return Complaint(
      id: json['id'],
      category: json['category'],
      severity: json['severity'],
      status: json['status'],
      location: json['location'],
      createdAt: json['created_at'] as String?,
      assignedOfficerName: json['assigned_officer_name'] as String?,
      assignedDepartmentName: json['assigned_department_name'] as String?,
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

  NearbyRoad({
    required this.name,
    required this.roadType,
    required this.distanceMeters,
    required this.latitude,
    required this.longitude,
  });

  factory NearbyRoad.fromJson(Map<String, dynamic> json) {
    return NearbyRoad(
      name: json['name'] as String? ?? 'Unnamed road',
      roadType: json['road_type'] as String? ?? 'road',
      distanceMeters: (json['distance_meters'] as num?)?.toDouble() ?? 0.0,
      latitude: (json['latitude'] as num).toDouble(),
      longitude: (json['longitude'] as num).toDouble(),
    );
  }
}

class ApiService {
  // Holds the logged-in user's info for as long as the app stays open.
  // (Simple in-memory session — resets if the app is fully restarted.
  // Good enough for a demo; a real app would persist this with
  // shared_preferences or secure storage.)
  static String? authToken;
  static AppUser? currentUser;
  static final Geocoding _geocoding = Geocoding();

  static bool get isLoggedIn => authToken != null;

  // NEW: Gets the device's real current GPS position and reverse-geocodes
  // it into a readable address. Throws with a user-facing message if
  // location services or permission aren't available — the caller should
  // catch this and show it (and let the user retry or type manually).
  static Future<LocationResult> getCurrentLocation() async {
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

    final position = await Geolocator.getCurrentPosition(
      desiredAccuracy: LocationAccuracy.high,
    );

    // Default to raw coordinates; try to upgrade to a street address.
    String address =
        '${position.latitude.toStringAsFixed(4)}° N, ${position.longitude.toStringAsFixed(4)}° E';
    try {
      final placemarks =
          await _geocoding.placemarkFromCoordinates(position.latitude, position.longitude);
      if (placemarks.isNotEmpty) {
        final p = placemarks.first;
        final parts = [p.street, p.subLocality, p.locality]
            .where((s) => s != null && s.trim().isNotEmpty)
            .toList();
        if (parts.isNotEmpty) address = parts.join(', ');
      }
    } catch (_) {
      // Reverse geocoding can fail (no network, no geocoder on device) —
      // that's fine, we already have a coordinate-based fallback above.
    }

 return LocationResult(
  latitude: position.latitude,
  longitude: position.longitude,
  address: address,
);
}  

static Future<Map<String, dynamic>> validateRoadLocation({
  required double latitude,
  required double longitude,
}) async {
  final uri = Uri.parse('$baseUrl/validate-road-location').replace(
    queryParameters: {
      'latitude': latitude.toString(),
      'longitude': longitude.toString(),
    },
  );

  final response = await http.get(uri);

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
}

// NEW: Fetches multiple nearby road candidates around a GPS point so
// the user can pick which one the complaint actually belongs to,
// instead of trusting a single auto-verified location.
static Future<List<NearbyRoad>> getNearbyRoads({
  required double latitude,
  required double longitude,
}) async {
  final uri = Uri.parse('$baseUrl/nearby-roads').replace(
    queryParameters: {
      'latitude': latitude.toString(),
      'longitude': longitude.toString(),
    },
  );

  final response = await http.get(uri);
  final data = jsonDecode(response.body);

  if (response.statusCode == 200) {
    final List roadsJson = (data is Map<String, dynamic> ? data['roads'] as List? : null) ?? [];
    return roadsJson
        .map((r) => NearbyRoad.fromJson(r as Map<String, dynamic>))
        .toList();
  }

  throw Exception(
    data is Map<String, dynamic> && data['detail'] != null
        ? data['detail'].toString()
        : 'Could not load nearby roads.',
  );
}
  static Future<String> register({
    required String name,
    required String email,
    required String password,
  }) async {
    final response = await http.post(
      Uri.parse('$baseUrl/auth/register'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'name': name, 'email': email, 'password': password}),
    );
    final data = jsonDecode(response.body);
    if (response.statusCode == 200) {
      return data['message'] as String;
    } else {
      throw Exception(data['detail'] ?? 'Registration failed');
    }
  }

  static Future<AppUser> verifyOtp({
    required String email,
    required String otp,
  }) async {
    final response = await http.post(
      Uri.parse('$baseUrl/auth/verify-otp'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'email': email, 'otp': otp}),
    );
    final data = jsonDecode(response.body);
    if (response.statusCode == 200) {
      authToken = data['access_token'];
      currentUser = AppUser.fromJson(data['user']);
      return currentUser!;
    } else {
      throw Exception(data['detail'] ?? 'OTP verification failed');
    }
  }

  static Future<String> resendOtp({required String email}) async {
    final response = await http.post(
      Uri.parse('$baseUrl/auth/resend-otp'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'email': email}),
    );
    final data = jsonDecode(response.body);
    if (response.statusCode == 200) {
      return data['message'] as String;
    } else {
      throw Exception(data['detail'] ?? 'Could not resend OTP');
    }
  }

  static Future<String> login({
    required String email,
    required String password,
  }) async {
    final response = await http.post(
      Uri.parse('$baseUrl/auth/login'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'email': email, 'password': password}),
    );
    final data = jsonDecode(response.body);
    if (response.statusCode == 200) {
      return data['message'] as String;
    } else {
      throw Exception(data['detail'] ?? 'Login failed');
    }
  }

  static Future<String> forgotPassword({required String email}) async {
    final response = await http.post(
      Uri.parse('$baseUrl/auth/forgot-password'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'email': email}),
    );
    final data = jsonDecode(response.body);
    if (response.statusCode == 200) {
      return data['message'] as String;
    }
    throw Exception(data['detail'] ?? 'Could not send password reset code');
  }

  static Future<String> verifyPasswordResetOtp({
    required String email,
    required String otp,
  }) async {
    final response = await http.post(
      Uri.parse('$baseUrl/auth/verify-password-reset-otp'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'email': email, 'otp': otp}),
    );
    final data = jsonDecode(response.body);
    if (response.statusCode == 200) {
      return data['reset_token'] as String;
    }
    throw Exception(data['detail'] ?? 'Could not verify password reset code');
  }

  static Future<String> resetPassword({
    required String email,
    required String resetToken,
    required String newPassword,
  }) async {
    final response = await http.post(
      Uri.parse('$baseUrl/auth/reset-password'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'email': email,
        'reset_token': resetToken,
        'new_password': newPassword,
      }),
    );
    final data = jsonDecode(response.body);
    if (response.statusCode == 200) {
      return data['message'] as String;
    }
    throw Exception(data['detail'] ?? 'Could not reset password');
  }

  static void logout() {
    authToken = null;
    currentUser = null;
  }

  static Future<List<Complaint>> getComplaints() async {
    final response = await http.get(Uri.parse('$baseUrl/complaints'));
    if (response.statusCode == 200) {
      final List data = jsonDecode(response.body);
      return data.map((json) => Complaint.fromJson(json)).toList();
    } else {
      throw Exception('Failed to load complaints');
    }
  }

  // NEW: Fetches a single complaint by id (for the Timeline screen).
  // Falls back to searching the full complaints list if your backend
  // doesn't expose GET /complaints/{id} yet, so this won't break the UI
  // either way — just flag it if you'd like a dedicated endpoint added.
  static Future<Complaint> getComplaintById(String id) async {
    try {
      final response = await http.get(Uri.parse('$baseUrl/complaints/$id'));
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
  }

  static Future<Map<String, dynamic>> getStats() async {
    final response = await http.get(Uri.parse('$baseUrl/stats'));
    if (response.statusCode == 200) {
      return jsonDecode(response.body);
    } else {
      throw Exception('Failed to load stats');
    }
  }

  static Future<Complaint> createComplaint({
    required String category,
    required double latitude,
    required double longitude,
    required String location,
  }) async {
    final response = await http.post(
      Uri.parse('$baseUrl/complaints'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'category': category,
        'latitude': latitude,
        'longitude': longitude,
        'location': location,
      }),
    );
    if (response.statusCode == 200) {
      return Complaint.fromJson(jsonDecode(response.body));
    } else {
      throw Exception('Failed to submit complaint');
    }
  }

  static Future<Map<String, dynamic>> detectPothole(XFile imageFile) async {
    final uri = Uri.parse('$baseUrl/detect');
    final request = http.MultipartRequest('POST', uri);
    final bytes = await imageFile.readAsBytes();
    request.files.add(
      http.MultipartFile.fromBytes('file', bytes, filename: imageFile.name),
    );

    final streamedResponse = await request.send();
    final response = await http.Response.fromStream(streamedResponse);

    if (response.statusCode == 200) {
      return jsonDecode(response.body);
    } else {
      throw Exception('Failed to detect pothole');
    }
  }

  static Future<Map<String, dynamic>> checkAndCreateComplaint({
    required XFile imageFile,
    required String category,
    required String severity,
    required int roadDamageScore,
    required double latitude,
    required double longitude,
    required String location,
  }) async {
    final uri = Uri.parse('$baseUrl/complaints/check-and-create');
    final request = http.MultipartRequest('POST', uri);
    if (authToken != null) {
      request.headers['Authorization'] = 'Bearer $authToken';
    }
    final bytes = await imageFile.readAsBytes();
    request.files.add(
      http.MultipartFile.fromBytes('file', bytes, filename: imageFile.name),
    );
    request.fields['category'] = category;
    request.fields['severity'] = severity;
    request.fields['road_damage_score'] = roadDamageScore.toString();
    request.fields['latitude'] = latitude.toString();
    request.fields['longitude'] = longitude.toString();
    request.fields['location'] = location;

    final streamedResponse = await request.send();
    final response = await http.Response.fromStream(streamedResponse);

    if (response.statusCode == 200) {
      return jsonDecode(response.body);
    } else {
      throw Exception('Failed to submit complaint');
    }
  }

  static Future<List<AppNotification>> getNotifications() async {
    final response = await http.get(
      Uri.parse('$baseUrl/notifications'),
      headers: {'Authorization': 'Bearer $authToken'},
    );
    if (response.statusCode == 200) {
      final List data = jsonDecode(response.body);
      return data.map((json) => AppNotification.fromJson(json)).toList();
    } else {
      throw Exception('Failed to load notifications');
    }
  }

  static Future<int> getUnreadNotificationCount() async {
    if (authToken == null) return 0;
    final response = await http.get(
      Uri.parse('$baseUrl/notifications/unread-count'),
      headers: {'Authorization': 'Bearer $authToken'},
    );
    if (response.statusCode == 200) {
      final data = jsonDecode(response.body);
      return data['unread_count'] as int;
    } else {
      return 0;
    }
  }

  static Future<void> markAllNotificationsRead() async {
    await http.patch(
      Uri.parse('$baseUrl/notifications/mark-all-read'),
      headers: {'Authorization': 'Bearer $authToken'},
    );
  }

  static Future<void> registerFcmToken(String fcmToken) async {
    if (authToken == null) return;
    await http.post(
      Uri.parse('$baseUrl/users/fcm-token'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $authToken',
      },
      body: jsonEncode({'fcm_token': fcmToken}),
    );
  }
}