import 'dart:io' show Platform;

import 'package:geolocator/geolocator.dart';
// Both packages export a ServiceStatus type; the location one comes from geolocator.
import 'package:permission_handler/permission_handler.dart' hide ServiceStatus;
import 'package:ride_tracking_app/features/rides/models.dart';

enum LocationReadiness { ready, serviceOff, permissionNeeded, permissionDeniedForever }

/// The only class that talks to the location APIs.
class LocationService {
  Future<LocationReadiness> readiness() async {
    if (!await Geolocator.isLocationServiceEnabled()) return LocationReadiness.serviceOff;
    return _fromPermission(await Geolocator.checkPermission());
  }

  /// Asks for "while using the app" location. That is enough for background
  /// tracking because the stream starts while the app is in the foreground:
  /// a foreground service on Android, background location updates on iOS.
  Future<LocationReadiness> requestPermission() async {
    if (Platform.isAndroid) {
      // Android 13+: lets the "ride tracking is on" notification show.
      await Permission.notification.request();
    }
    if (!await Geolocator.isLocationServiceEnabled()) return LocationReadiness.serviceOff;
    return _fromPermission(await Geolocator.requestPermission());
  }

  /// False when the rider allowed only approximate location.
  Future<bool> isPrecise() async {
    try {
      return await Geolocator.getLocationAccuracy() != LocationAccuracyStatus.reduced;
    } on Object {
      return true;
    }
  }

  /// Fixes from the moment of listening, kept alive in the background.
  Stream<GpsFix> fixes() => Geolocator.getPositionStream(locationSettings: _settings()).map(_toFix);

  /// True when location services are switched back on, false when off.
  Stream<bool> serviceChanges() =>
      Geolocator.getServiceStatusStream().map((status) => status == ServiceStatus.enabled);

  Future<bool> openAppSettingsPage() => Geolocator.openAppSettings();

  Future<bool> openLocationSettingsPage() => Geolocator.openLocationSettings();

  static LocationReadiness _fromPermission(LocationPermission permission) {
    switch (permission) {
      case LocationPermission.always:
      case LocationPermission.whileInUse:
        return LocationReadiness.ready;
      case LocationPermission.deniedForever:
        return LocationReadiness.permissionDeniedForever;
      case LocationPermission.denied:
      case LocationPermission.unableToDetermine:
        return LocationReadiness.permissionNeeded;
    }
  }

  static LocationSettings _settings() {
    if (Platform.isAndroid) {
      return AndroidSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 10,
        intervalDuration: const Duration(seconds: 5),
        foregroundNotificationConfig: ForegroundNotificationConfig(
          notificationTitle: 'Ride tracking is on',
          notificationText: 'Rides start and stop automatically when you move.',
          enableWakeLock: true,
        ),
      );
    }
    if (Platform.isIOS) {
      return AppleSettings(
        accuracy: LocationAccuracy.high,
        activityType: ActivityType.otherNavigation,
        distanceFilter: 10,
        pauseLocationUpdatesAutomatically: false,
        showBackgroundLocationIndicator: true,
      );
    }
    return LocationSettings(accuracy: LocationAccuracy.high, distanceFilter: 10);
  }

  static GpsFix _toFix(Position position) => GpsFix(
        time: position.timestamp.toUtc(),
        latitude: position.latitude,
        longitude: position.longitude,
        accuracyM: position.accuracy,
        // iOS reports -1 when it doesn't know the speed or heading.
        speedMps: position.speed >= 0 ? position.speed : null,
        headingDeg: position.heading >= 0 ? position.heading : null,
        altitudeM: position.altitude,
      );
}
