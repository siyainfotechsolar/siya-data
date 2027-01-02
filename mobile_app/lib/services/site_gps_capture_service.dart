import 'package:flutter/foundation.dart' show kIsWeb, defaultTargetPlatform, TargetPlatform;
import 'package:geolocator/geolocator.dart';
import 'package:siya_shared/siya_shared.dart';

class SiteGpsCaptureResult {
  final double latitude;
  final double longitude;
  final double accuracyMeters;
  final DateTime capturedAt;
  final bool isMocked;

  const SiteGpsCaptureResult({
    required this.latitude,
    required this.longitude,
    required this.accuracyMeters,
    required this.capturedAt,
    this.isMocked = false,
  });
}

class SiteGpsPermissionException implements Exception {
  final String message;
  final bool isServiceDisabled;
  final bool isPermanentlyDenied;

  const SiteGpsPermissionException(
    this.message, {
    this.isServiceDisabled = false,
    this.isPermanentlyDenied = false,
  });

  @override
  String toString() => message;
}

class SiteGpsCaptureService {
  SiteGpsCaptureService._();

  /// Captures actual live device GPS coordinates on site and validates accuracy.
  static Future<SiteGpsCaptureResult> captureLiveGps() async {
    final serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      throw const SiteGpsPermissionException(
        'Device GPS / Location Services are turned OFF. Please enable Location and try again.',
        isServiceDisabled: true,
      );
    }

    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied) {
      throw const SiteGpsPermissionException(
        'Location permission denied. Please grant Location access to capture site GPS.',
      );
    }
    if (permission == LocationPermission.deniedForever) {
      throw const SiteGpsPermissionException(
        'Location permission permanently denied. Enable Location in App Settings or use Manual Selection.',
        isPermanentlyDenied: true,
      );
    }

    final LocationSettings settings;
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      settings = AndroidSettings(
        accuracy: LocationAccuracy.best,
        forceLocationManager: false,
        timeLimit: const Duration(seconds: 20),
      );
    } else {
      settings = const LocationSettings(
        accuracy: LocationAccuracy.best,
        timeLimit: Duration(seconds: 20),
      );
    }

    final Position pos = await Geolocator.getCurrentPosition(
      locationSettings: settings,
    );

    if (pos.isMocked) {
      throw Exception(
        'Mock/simulated GPS location detected. Please disable mock location apps and capture the actual site location.',
      );
    }

    final err = SiteGpsHelper.validateCoordinates(
      latitude: pos.latitude,
      longitude: pos.longitude,
      accuracyMeters: pos.accuracy,
      isManual: false,
    );
    if (err != null) {
      throw Exception(err);
    }

    return SiteGpsCaptureResult(
      latitude: pos.latitude,
      longitude: pos.longitude,
      accuracyMeters: pos.accuracy,
      capturedAt: DateTime.now(),
      isMocked: pos.isMocked,
    );
  }

  static Future<bool> openLocationSettings() => Geolocator.openLocationSettings();

  static Future<bool> openAppSettings() => Geolocator.openAppSettings();
}
