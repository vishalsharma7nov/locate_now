import 'package:pigeon/pigeon.dart';

// Single source of truth for the Dart <-> Kotlin/Swift bridge. After editing,
// regenerate all outputs with:
//   dart run pigeon --input pigeon/messages.dart
@ConfigurePigeon(
  PigeonOptions(
    dartPackageName: 'location_coordinates',
    dartOut: 'lib/src/messages.g.dart',
    kotlinOut:
        'android/src/main/kotlin/com/hovr/location_coordinates/Messages.g.kt',
    kotlinOptions: KotlinOptions(package: 'com.hovr.location_coordinates'),
    swiftOut: [
      'ios/location_coordinates/Sources/location_coordinates/Messages.g.swift',
    ],
  ),
)
/// Location access the user has granted to this app.
enum LocationPermission {
  /// Not granted. Asking again with `requestPermission` may show the dialog.
  denied,

  /// Not granted, and the system will no longer show the dialog. Send the user
  /// to app settings with `openAppSettings`.
  deniedForever,

  /// Granted while the app is in use (foreground).
  whileInUse,

  /// Granted at all times, including in the background.
  always,

  /// iOS only: blocked by parental controls or device management. The user
  /// cannot change it.
  restricted,
}

/// How accurate a fix should be. Higher accuracy uses more battery.
enum LocationAccuracy {
  /// City level (about 3 km). Android: passive, only fixes other apps asked for.
  lowest,

  /// About 1 km (Android: low power, about 10 km city block level).
  low,

  /// About 100 m. Good default for most apps.
  balanced,

  /// About 10 m, uses GPS.
  high,

  /// Best the device can give, uses GPS.
  best,
}

/// One location fix sent from the device.
///
/// Optional values are null when the device did not measure them.
class Position {
  Position({
    required this.latitude,
    required this.longitude,
    required this.accuracyM,
    required this.timestampMs,
    required this.isMocked,
    this.altitudeM,
    this.altitudeAccuracyM,
    this.speedMps,
    this.speedAccuracyMps,
    this.headingDeg,
    this.headingAccuracyDeg,
  });

  /// Latitude in degrees, -90 to 90 (WGS84).
  double latitude;

  /// Longitude in degrees, -180 to 180 (WGS84).
  double longitude;

  /// Horizontal accuracy radius in metres (68% confidence).
  double accuracyM;

  /// Altitude above the WGS84 ellipsoid (Android) or sea level (iOS), metres.
  double? altitudeM;

  /// Vertical accuracy in metres.
  double? altitudeAccuracyM;

  /// Ground speed in metres per second.
  double? speedMps;

  /// Speed accuracy in metres per second.
  double? speedAccuracyMps;

  /// Direction of travel in degrees clockwise from true north, 0 to 360.
  double? headingDeg;

  /// Heading accuracy in degrees.
  double? headingAccuracyDeg;

  /// Time of the fix, milliseconds since the Unix epoch (UTC).
  int timestampMs;

  /// True when the fix came from a mock provider (Android) or was simulated by
  /// software (iOS).
  bool isMocked;
}

@HostApi()
abstract class LocationCoordinatesHostApi {
  /// Current permission, without prompting.
  LocationPermission checkPermission();

  /// Shows the system dialog when it can; returns the permission afterwards.
  @asyncCallback
  LocationPermission requestPermission(bool always);

  /// Whether the device location switch is on. Async because iOS warns when
  /// this is read on the main thread.
  @asyncCallback
  bool isLocationServiceEnabled();

  /// Cached fix, or null. Errors: PERMISSION_DENIED.
  @asyncCallback
  Position? getLastKnownPosition();

  /// Fresh fix, or null after [timeoutMs].
  /// Errors: PERMISSION_DENIED, SERVICE_DISABLED, LOCATION_ERROR.
  @asyncCallback
  Position? getCurrentPosition(LocationAccuracy accuracy, int timeoutMs);

  /// Fixes until the subscription is cancelled.
  /// Errors: PERMISSION_DENIED, SERVICE_DISABLED, LOCATION_ERROR.
  @asyncCallback
  Stream<Position> positionStream(
    LocationAccuracy accuracy,
    double distanceFilterM,
    int intervalMs,
  );

  /// Opens this app's page in system settings. Returns true when it opened.
  bool openAppSettings();

  /// Opens the system location settings. Returns true when it opened.
  bool openLocationSettings();
}
