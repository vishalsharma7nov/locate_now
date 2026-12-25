import 'package:pigeon/pigeon.dart';

// Single source of truth for the Dart <-> native bridge.
// - Android (Kotlin): direct calls over JNI (`useJni`), no platform channel.
// - iOS and macOS (Swift, shared `darwin/` source): Pigeon platform channels.
// - Web does not use Pigeon (see lib/locate_now_web.dart).
//
// Regenerate with `tool/regenerate.sh` (JNIgen needs the Kotlin compiled first).
@ConfigurePigeon(
  PigeonOptions(
    dartPackageName: 'locate_now',
    appDirectory: 'example/',
    dartOut: 'lib/src/messages.g.dart',
    kotlinOut:
        'android/src/main/kotlin/com/hovr/locate_now/Messages.g.kt',
    kotlinOptions: KotlinOptions(
      package: 'com.hovr.locate_now',
      useJni: true,
    ),
    swiftOut: [
      'darwin/locate_now/Sources/locate_now/Messages.g.swift',
    ],
  ),
)
/// Location access the user has granted to this app.
enum LocationPermission {
  /// Not granted. `requestPermission` may show the system dialog.
  denied,

  /// Not granted, and the system will not show the dialog again. Send the
  /// user to app settings with `openAppSettings`.
  deniedForever,

  /// Granted while the app is in use.
  whileInUse,

  /// Granted at all times, including when the app is not in use.
  always,

  /// iOS and macOS only: blocked by parental controls or device management.
  restricted,
}

/// Wanted accuracy. Higher accuracy uses more battery.
enum LocationAccuracy {
  /// About 3 km. Android: passive, only fixes other apps asked for.
  lowest,

  /// About 1 km (Android: about 10 km, low power).
  low,

  /// About 100 m. Good default for most apps.
  balanced,

  /// About 10 m, uses GPS.
  high,

  /// Best the device can give, uses GPS.
  best,
}

/// How a stream gets its fixes.
enum LocationMode {
  /// Regular fixes at the chosen accuracy, interval and distance filter.
  continuous,

  /// Battery-saving fixes only after moving about 500 m (iOS and macOS:
  /// significant-change service, which can relaunch the app; Android:
  /// balanced power with a 500 m filter and batching).
  significantChanges,

  /// iOS only: places where the user stayed for a while (arrival and
  /// departure). Lowest battery use. Other platforms fail with
  /// `unsupportedPlatform`.
  visits,
}

/// Where a fix came from.
enum PositionSource {
  /// Not reported by the device.
  unknown,

  /// Satellite positioning.
  gps,

  /// Wi-Fi and cell towers.
  network,

  /// Fused from several sources (Google Play services, Android 12+ fused
  /// provider, Core Location).
  fused,

  /// Fixes other apps requested (Android passive provider).
  passive,
}

/// iOS and macOS hint for how the device moves, used to save battery.
/// Android ignores it.
enum ActivityType {
  /// Unknown movement.
  other,

  /// Car or other road vehicle.
  automotive,

  /// Walking, running, cycling.
  fitness,

  /// Boat, train or other non-road vehicle.
  otherNavigation,

  /// Aircraft.
  airborne,
}

/// Whether a geofence was entered or left.
enum GeofenceTransition {
  /// The device moved inside the circle.
  enter,

  /// The device moved outside the circle.
  exit,
}

/// One location fix sent from the device. Optional values are null when the
/// device did not measure them.
class Position {
  Position({
    required this.latitude,
    required this.longitude,
    required this.accuracyM,
    required this.timestampMs,
    required this.ageMs,
    required this.isMocked,
    required this.source,
    this.altitudeM,
    this.ellipsoidalAltitudeM,
    this.altitudeAccuracyM,
    this.speedMps,
    this.speedAccuracyMps,
    this.headingDeg,
    this.headingAccuracyDeg,
    this.satellites,
    this.floor,
    this.visitArrivalMs,
    this.visitDepartureMs,
  });

  /// Latitude in degrees, -90 to 90 (WGS84).
  double latitude;

  /// Longitude in degrees, -180 to 180 (WGS84).
  double longitude;

  /// Horizontal accuracy radius in metres (68% confidence).
  double accuracyM;

  /// Altitude above mean sea level, metres. Android: only when the provider
  /// reports it (Android 14+).
  double? altitudeM;

  /// Altitude above the WGS84 ellipsoid, metres.
  double? ellipsoidalAltitudeM;

  /// Vertical accuracy in metres.
  double? altitudeAccuracyM;

  /// Ground speed in metres per second.
  double? speedMps;

  /// Speed accuracy in metres per second.
  double? speedAccuracyMps;

  /// Direction of travel, degrees clockwise from true north (not the compass;
  /// see `getHeadingStream`).
  double? headingDeg;

  /// Heading accuracy in degrees.
  double? headingAccuracyDeg;

  /// Time of the fix, milliseconds since the Unix epoch (UTC, wall clock).
  int timestampMs;

  /// Age of the fix when it was sent to Dart, milliseconds. Android uses the
  /// monotonic clock, so it is right even when the wall clock changes.
  int ageMs;

  /// True when the fix came from a mock provider (Android) or was simulated
  /// by software (iOS and macOS).
  bool isMocked;

  /// Where the fix came from.
  PositionSource source;

  /// Android GPS provider only: satellites used for the fix.
  int? satellites;

  /// iOS only: building floor, when the venue supports it.
  int? floor;

  /// Visits mode only: arrival time, ms since the epoch; null when unknown.
  int? visitArrivalMs;

  /// Visits mode only: departure time; null while the user is still there.
  int? visitDepartureMs;
}

/// Everything that decides whether a fix can be fetched right now.
class LocationStatus {
  LocationStatus({
    required this.permission,
    required this.precise,
    required this.serviceEnabled,
    required this.playServicesAvailable,
    required this.shouldShowRationale,
    required this.backgroundDeclared,
    required this.notificationsAllowed,
    required this.batteryOptimized,
    required this.locationButtonOnly,
  });

  /// App permission.
  LocationPermission permission;

  /// True when precise location is allowed; false for approximate only
  /// (Android coarse, iOS reduced accuracy) or no permission.
  bool precise;

  /// Device location switch.
  bool serviceEnabled;

  /// Android: Google Play services usable. Without it the plugin falls back
  /// to the platform location API. Always true elsewhere.
  bool playServicesAvailable;

  /// Android: show your own explanation before asking again. Always false
  /// elsewhere.
  bool shouldShowRationale;

  /// The app declared what background tracking needs (Android: the
  /// foreground service; iOS: `UIBackgroundModes` `location`).
  bool backgroundDeclared;

  /// Android 13+: the app may show notifications, which the background
  /// tracking notification needs to be visible. Always true elsewhere.
  bool notificationsAllowed;

  /// Android: battery optimisation applies to this app, so some phones stop
  /// background tracking. iOS: Low Power Mode is on. False elsewhere.
  bool batteryOptimized;

  /// Android 17+: the manifest marks `ACCESS_FINE_LOCATION` as
  /// `onlyForLocationButton`, so precise location comes only from the system
  /// location button. False elsewhere.
  bool locationButtonOnly;
}

/// Settings for a position stream or background tracking.
class StreamSettings {
  StreamSettings({
    required this.accuracy,
    required this.distanceFilterM,
    required this.intervalMs,
    required this.maxUpdateDelayMs,
    required this.background,
    required this.activityType,
    required this.pauseAutomatically,
    required this.mode,
    this.notificationTitle,
    this.notificationText,
    this.notificationIcon,
    this.notificationStopLabel,
  });

  LocationAccuracy accuracy;

  /// Minimum metres moved between fixes; 0 sends all.
  double distanceFilterM;

  /// Android: target time between fixes.
  int intervalMs;

  /// Android: batch fixes up to this delay to save battery; 0 disables.
  int maxUpdateDelayMs;

  /// Keep sending fixes while the app is in the background.
  bool background;

  /// iOS and macOS movement hint.
  ActivityType activityType;

  /// iOS and macOS: let the system pause updates when the device is not moving.
  bool pauseAutomatically;

  /// How fixes are produced.
  LocationMode mode;

  /// Android background notification title; native default when null.
  String? notificationTitle;

  /// Android background notification text; native default when null.
  String? notificationText;

  /// Android: drawable resource name for the notification small icon (for
  /// example `ic_stat_location`); the app icon when null.
  String? notificationIcon;

  /// Android: label of a "Stop" action on the notification; no action when
  /// null. Tapping it ends tracking as if the app stopped it.
  String? notificationStopLabel;
}

/// A circle to watch for entering or leaving.
class Geofence {
  Geofence({
    required this.id,
    required this.latitude,
    required this.longitude,
    required this.radiusM,
    required this.notifyOnEntry,
    required this.notifyOnExit,
  });

  /// App-chosen id, unique among this app's geofences.
  String id;

  double latitude;

  double longitude;

  /// Radius in metres.
  double radiusM;

  bool notifyOnEntry;

  bool notifyOnExit;
}

/// A geofence was entered or left.
class GeofenceEvent {
  GeofenceEvent({
    required this.geofenceId,
    required this.transition,
    required this.timestampMs,
    this.position,
  });

  String geofenceId;

  GeofenceTransition transition;

  /// When it happened, ms since the epoch.
  int timestampMs;

  /// Android: the fix that triggered it, when known.
  Position? position;
}

/// Something that happened while tracking or watching geofences, saved on
/// the device until Dart takes it. Exactly one field is set.
class BackgroundEvent {
  BackgroundEvent({this.position, this.geofence, this.trackingStoppedCode});

  Position? position;

  GeofenceEvent? geofence;

  /// Error code when background tracking ended on its own (location switched
  /// off, permission removed); it is not restarted.
  String? trackingStoppedCode;
}

/// Device compass reading.
class Heading {
  Heading({
    required this.magneticHeadingDeg,
    required this.needsCalibration,
    required this.timestampMs,
    this.trueHeadingDeg,
    this.accuracyDeg,
  });

  /// Degrees clockwise from magnetic north, where the top of the device points
  /// (portrait).
  double magneticHeadingDeg;

  /// Degrees clockwise from true north; null until a location is known.
  double? trueHeadingDeg;

  /// Expected error in degrees; null when unknown.
  double? accuracyDeg;

  /// The compass is unreliable; ask the user to move the phone in a figure 8.
  bool needsCalibration;

  int timestampMs;
}

/// Error codes are listed in lib/src/exceptions.dart (`LocationFailure`).
@HostApi()
abstract class LocateNowHostApi {
  /// Current status, without prompting.
  @async
  LocationStatus getStatus();

  /// Current status on listen, then every change.
  Stream<LocationStatus> statusStream();

  /// Shows the system dialog when the system allows it.
  @async
  LocationPermission requestPermission(bool always);

  /// Asks to upgrade approximate location to precise. iOS: temporary full
  /// accuracy for [purposeKey] (key of `NSLocationTemporaryUsageDescriptionDictionary`).
  @async
  bool requestPrecise(String purposeKey);

  /// Android: shows the Google Play "turn on location" dialog. Elsewhere it
  /// returns the current switch state.
  @async
  bool requestServiceEnable();

  /// Android 13+: asks to show notifications. True when allowed afterwards.
  @async
  bool requestNotificationPermission();

  /// Cached fix, or null.
  @async
  Position? getLastKnownPosition();

  /// Fresh fix no older than [maxAgeMs]. When [desiredAccuracyM] is set,
  /// waits for a fix that accurate and returns the best one at [timeoutMs];
  /// fails with TIMEOUT only when no fix arrived.
  @async
  Position getCurrentPosition(
    LocationAccuracy accuracy,
    int timeoutMs,
    int maxAgeMs,
    double? desiredAccuracyM,
  );

  /// Fixes until the subscription is cancelled.
  Stream<Position> positionStream(StreamSettings settings);

  /// Compass readings that changed by at least [filterDeg].
  Stream<Heading> headingStream(double filterDeg);

  /// Starts tracking owned by native code: it keeps running when the app is
  /// closed, and fixes are saved for `takeBackgroundEvents`.
  @async
  void startBackgroundTracking(StreamSettings settings);

  @async
  void stopBackgroundTracking();

  bool isBackgroundTracking();

  /// Adds or replaces the geofence with the same id.
  @async
  void addGeofence(Geofence geofence);

  @async
  void removeGeofence(String id);

  List<Geofence> getGeofences();

  /// Saves the callback handles of the background entry point and the app's
  /// handler; 0 clears them.
  void setBackgroundHandles(int dispatcherHandle, int handlerHandle);

  /// The app's handler handle, or 0.
  int getHandlerHandle();

  /// Emits whenever saved background events are waiting.
  Stream<int> backgroundEventSignals();

  /// Removes and returns up to [max] saved events, oldest first.
  List<BackgroundEvent> takeBackgroundEvents(int max);

  /// The background isolate finished handling events; native code may stop
  /// its engine when nothing else needs it.
  void backgroundHandled();

  /// Ends every request this engine started (hot restart leaves them running).
  void stopAll();

  /// Logs native decisions (never coordinates) to logcat / the system log.
  void setDebugLogging(bool enabled);

  /// Opens this app's page in system settings. True when it opened.
  bool openAppSettings();

  /// Opens the location settings (iOS: app settings). True when it opened.
  bool openLocationSettings();

  /// Android: opens the battery optimisation list. False elsewhere.
  bool openBatteryOptimizationSettings();
}
