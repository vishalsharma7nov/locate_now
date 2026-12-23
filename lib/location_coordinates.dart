/// Device coordinates for Flutter on Android (Fused Location Provider) and
/// iOS (Core Location, Swift Package Manager), given only when the user has
/// allowed location access.
library;

import 'location_coordinates_platform_interface.dart';
import 'src/messages.g.dart';

export 'src/exceptions.dart';
export 'src/messages.g.dart'
    show LocationAccuracy, LocationPermission, Position;

/// Entry point. Cheap to create; all instances share the same native plugin.
///
/// Position methods never show the permission dialog: they throw
/// [LocationPermissionDeniedException] unless access was granted earlier with
/// [requestPermission].
class LocationCoordinates {
  /// Timeout used by [getCurrentPosition] when none is given.
  static const Duration defaultTimeout = Duration(seconds: 10);

  /// Longest timeout [getCurrentPosition] accepts.
  static const Duration maxTimeout = Duration(minutes: 2);

  /// Longest interval [getPositionStream] accepts.
  static const Duration maxInterval = Duration(hours: 1);

  LocationCoordinatesPlatform get _platform =>
      LocationCoordinatesPlatform.instance;

  /// Current permission, without prompting.
  Future<LocationPermission> checkPermission() => _platform.checkPermission();

  /// Shows the system permission dialog when the system allows it, and returns
  /// the permission afterwards.
  ///
  /// With [always] true (default false), also asks for background access:
  /// - iOS: needs `NSLocationAlwaysAndWhenInUseUsageDescription` in Info.plist.
  ///   iOS shows the upgrade prompt at most once.
  /// - Android 10+: the app manifest must declare `ACCESS_BACKGROUND_LOCATION`;
  ///   without it the result stays [LocationPermission.whileInUse]. Android 11+
  ///   opens the settings page instead of a dialog.
  ///
  /// Throws [LocationException] with code `NO_ACTIVITY` (Android, no visible
  /// activity) or `PERMISSION_REQUEST_IN_PROGRESS` (another request is open).
  Future<LocationPermission> requestPermission({bool always = false}) =>
      _platform.requestPermission(always: always);

  /// Whether the device location switch is on.
  Future<bool> isLocationServiceEnabled() =>
      _platform.isLocationServiceEnabled();

  /// The last fix the device has cached, or null when there is none. Fast and
  /// battery-free, but may be old: check [Position.timestamp].
  ///
  /// Throws [LocationPermissionDeniedException] without permission.
  Future<Position?> getLastKnownPosition() => _platform.getLastKnownPosition();

  /// A fresh fix at [accuracy] (default [LocationAccuracy.high]), or null when
  /// none arrives within [timeout] (default [defaultTimeout], 1 ms to
  /// [maxTimeout]).
  ///
  /// Throws [RangeError] for a bad [timeout],
  /// [LocationPermissionDeniedException] without permission,
  /// [LocationServiceDisabledException] when location is off, and
  /// [LocationException] (`LOCATION_ERROR`) when the device fails.
  Future<Position?> getCurrentPosition({
    LocationAccuracy accuracy = LocationAccuracy.high,
    Duration timeout = defaultTimeout,
  }) {
    RangeError.checkValueInInterval(
      timeout.inMilliseconds,
      1,
      maxTimeout.inMilliseconds,
      'timeout',
      'milliseconds',
    );
    return _platform.getCurrentPosition(accuracy, timeout);
  }

  /// Fixes until the subscription is cancelled. Each listen starts its own
  /// native request; cancel to stop GPS use.
  ///
  /// - [accuracy]: default [LocationAccuracy.high].
  /// - [distanceFilterM]: minimum metres moved between fixes, default 0 (all).
  /// - [interval]: Android's target time between fixes, default 1 s, 0 to
  ///   [maxInterval]. iOS ignores it and sends fixes as they come.
  ///
  /// Throws [ArgumentError] or [RangeError] for bad arguments. The stream
  /// emits the same errors as [getCurrentPosition].
  ///
  /// Tracking stops when the app is in the background; this plugin does not
  /// run a background service.
  Stream<Position> getPositionStream({
    LocationAccuracy accuracy = LocationAccuracy.high,
    double distanceFilterM = 0,
    Duration interval = const Duration(seconds: 1),
  }) {
    if (!distanceFilterM.isFinite) {
      throw ArgumentError.value(
        distanceFilterM,
        'distanceFilterM',
        'must be finite',
      );
    }
    RangeError.checkNotNegative(distanceFilterM.ceil(), 'distanceFilterM');
    RangeError.checkValueInInterval(
      interval.inMilliseconds,
      0,
      maxInterval.inMilliseconds,
      'interval',
      'milliseconds',
    );
    return _platform.getPositionStream(accuracy, distanceFilterM, interval);
  }

  /// Opens this app's page in system settings, where the user can change a
  /// [LocationPermission.deniedForever] permission. True when it opened.
  Future<bool> openAppSettings() => _platform.openAppSettings();

  /// Opens the system location settings, where the user can turn location on.
  /// True when it opened. iOS does not allow this and opens app settings.
  Future<bool> openLocationSettings() => _platform.openLocationSettings();
}

/// Convenience getters on [Position].
extension PositionTime on Position {
  /// [Position.timestampMs] as a UTC [DateTime].
  DateTime get timestamp =>
      DateTime.fromMillisecondsSinceEpoch(timestampMs, isUtc: true);
}

/// Convenience getters on [LocationPermission].
extension LocationPermissionGranted on LocationPermission {
  /// True for [LocationPermission.whileInUse] and [LocationPermission.always].
  bool get isGranted =>
      this == LocationPermission.whileInUse ||
      this == LocationPermission.always;
}
