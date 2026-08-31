import 'dart:async';
import 'package:geolocator/geolocator.dart';
import 'package:firebase_messaging/firebase_messaging.dart';

enum CivicPermissionStatus {
  granted,
  denied,
  permanentlyDenied,
  serviceDisabled,
  notDetermined,
}

class SmartPermissionManager {
  static final SmartPermissionManager _instance = SmartPermissionManager._internal();
  factory SmartPermissionManager() => _instance;
  SmartPermissionManager._internal();

  /// Checks actual Location permission status and GPS hardware service status.
  static Future<CivicPermissionStatus> checkLocationStatus() async {
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        return CivicPermissionStatus.serviceDisabled;
      }

      final permission = await Geolocator.checkPermission();
      switch (permission) {
        case LocationPermission.always:
        case LocationPermission.whileInUse:
          return CivicPermissionStatus.granted;
        case LocationPermission.denied:
          return CivicPermissionStatus.denied;
        case LocationPermission.deniedForever:
          return CivicPermissionStatus.permanentlyDenied;
        case LocationPermission.unableToDetermine:
          return CivicPermissionStatus.notDetermined;
      }
    } catch (_) {
      return CivicPermissionStatus.denied;
    }
  }

  /// Contextually requests Location permission using Geolocator.
  static Future<CivicPermissionStatus> requestLocationPermission() async {
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        return CivicPermissionStatus.serviceDisabled;
      }

      final permission = await Geolocator.requestPermission();
      switch (permission) {
        case LocationPermission.always:
        case LocationPermission.whileInUse:
          return CivicPermissionStatus.granted;
        case LocationPermission.denied:
          return CivicPermissionStatus.denied;
        case LocationPermission.deniedForever:
          return CivicPermissionStatus.permanentlyDenied;
        case LocationPermission.unableToDetermine:
          return CivicPermissionStatus.notDetermined;
      }
    } catch (_) {
      return CivicPermissionStatus.denied;
    }
  }

  /// Checks actual Notification permission status from Firebase Messaging.
  static Future<CivicPermissionStatus> checkNotificationStatus() async {
    try {
      final settings = await FirebaseMessaging.instance.getNotificationSettings();
      switch (settings.authorizationStatus) {
        case AuthorizationStatus.authorized:
        case AuthorizationStatus.provisional:
          return CivicPermissionStatus.granted;
        case AuthorizationStatus.denied:
          return CivicPermissionStatus.permanentlyDenied;
        case AuthorizationStatus.notDetermined:
          return CivicPermissionStatus.notDetermined;
      }
    } catch (_) {
      return CivicPermissionStatus.denied;
    }
  }

  /// Contextually requests Notification permission from Firebase Messaging.
  static Future<CivicPermissionStatus> requestNotificationPermission() async {
    try {
      final settings = await FirebaseMessaging.instance.requestPermission(
        alert: true,
        badge: true,
        sound: true,
        provisional: false,
      );
      switch (settings.authorizationStatus) {
        case AuthorizationStatus.authorized:
        case AuthorizationStatus.provisional:
          return CivicPermissionStatus.granted;
        case AuthorizationStatus.denied:
          return CivicPermissionStatus.permanentlyDenied;
        case AuthorizationStatus.notDetermined:
          return CivicPermissionStatus.notDetermined;
      }
    } catch (_) {
      return CivicPermissionStatus.denied;
    }
  }

  /// Opens the device App Settings screen so the user can grant permanently denied permissions.
  static Future<bool> openAppSettings() async {
    try {
      return await Geolocator.openAppSettings();
    } catch (_) {
      return false;
    }
  }

  /// Opens the device Location/GPS Settings screen so the user can enable hardware location services.
  static Future<bool> openLocationSettings() async {
    try {
      return await Geolocator.openLocationSettings();
    } catch (_) {
      return false;
    }
  }
}
