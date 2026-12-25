/// Device location for Flutter on Android (Kotlin, direct JNI calls), iOS and
/// macOS (Swift, Swift Package Manager) and web. Coordinates are given only
/// when the user has allowed location access; every failure says why.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

import 'locate_now_platform_interface.dart';
import 'src/background.dart';
import 'src/exceptions.dart';
import 'src/messages.g.dart';
import 'src/status_hub.dart';
import 'src/validation.dart';

export 'locate_now_platform_interface.dart' show LocateNowPlatform;
export 'src/background.dart' show BackgroundEventHandler;
export 'src/exceptions.dart';
export 'src/geo.dart';
export 'src/messages.g.dart'
    show
        ActivityType,
        BackgroundEvent,
        Geofence,
        GeofenceEvent,
        GeofenceTransition,
        Heading,
        LocationAccuracy,
        LocationMode,
        LocationPermission,
        LocationStatus,
        Position,
        PositionSource,
        StreamSettings;

/// Entry point. Cheap to create; all instances share the same native plugin.
///
/// Position calls never show the permission dialog. Errors are always a
/// [LocationException] whose [LocationException.reason] says why and whose
/// [LocationFailure.recovery] says what to do next. Bad arguments throw
/// [ArgumentError] or [RangeError].
class LocateNow {
  /// Timeout used by [getCurrentPosition] when none is given.
  static const Duration defaultTimeout = Duration(seconds: 15);

  /// Longest timeout [getCurrentPosition] accepts.
  static const Duration maxTimeout = Duration(minutes: 2);

  /// Longest interval, batching delay or `maxAge` accepted.
  static const Duration maxInterval = Duration(hours: 1);

  /// Largest distance filter or target accuracy accepted, metres.
  static const double maxDistanceFilterM = 100000;

  /// Longest purpose key, notification text or geofence id accepted.
  static const int maxTextLength = 200;

  /// Most geofences per app on Android (Google Play services limit).
  static const int maxGeofencesAndroid = 100;

  /// Most geofences per app on iOS and macOS (Core Location limit).
  static const int maxGeofencesApple = 20;

  /// Called with every [LocationException] before it reaches your code, for
  /// logging or crash reporting. Errors never contain coordinates. An error
  /// thrown by the callback is ignored so it cannot hide the original one.
  static void Function(LocationException error)? onError;

  static final StatusHub _statusHub = StatusHub(
    () => LocateNowPlatform.instance.statusChanges(),
  );

  LocateNowPlatform get _platform => LocateNowPlatform.instance;

  // ---- Status and permission ----

  /// Permission, precise/approximate, location switch and other facts that
  /// decide whether a fix can be fetched. Never prompts. See
  /// [LocationStatusReasons.blocker] for the reason a fix would fail.
  Future<LocationStatus> getStatus() => _report(_platform.getStatus());

  /// Current status on listen, then every change: permission changed in
  /// settings, precise switched off, location switch toggled, app resumed.
  /// Repeated equal statuses are dropped. Runs until cancelled. All listeners
  /// share one native subscription.
  Stream<LocationStatus> get statusChanges =>
      _reportStream(_statusHub.stream()).distinct();

  /// Current permission, without prompting.
  Future<LocationPermission> checkPermission() async =>
      (await getStatus()).permission;

  /// Whether the device location switch is on.
  Future<bool> isLocationServiceEnabled() async =>
      (await getStatus()).serviceEnabled;

  /// Shows the system permission dialog when the system allows it, and
  /// returns the permission afterwards.
  ///
  /// Asks for what the app declared: approximate only when the Android
  /// manifest has only `ACCESS_COARSE_LOCATION`. With [always] (default
  /// false) it also asks for background access, which needs
  /// `ACCESS_BACKGROUND_LOCATION` (Android) or
  /// `NSLocationAlwaysAndWhenInUseUsageDescription` (iOS). Android 11+ opens
  /// the settings page for it; iOS shows the upgrade prompt at most once.
  /// Web: triggers the browser prompt by asking for one fix.
  ///
  /// Throws [LocationException] with `missingPermissionDeclaration`,
  /// `noActivity` or `requestInProgress`. Waits for the user without a limit.
  Future<LocationPermission> requestPermission({bool always = false}) =>
      _report(_platform.requestPermission(always: always));

  /// Asks to upgrade approximate location to precise; true when precise is
  /// allowed afterwards.
  ///
  /// iOS and macOS: temporary full accuracy for this app session;
  /// [purposeKey] must be a key of
  /// `NSLocationTemporaryUsageDescriptionDictionary` in Info.plist. Android:
  /// asks for `ACCESS_FINE_LOCATION` again; [purposeKey] is ignored.
  Future<bool> requestPrecise({required String purposeKey}) {
    checkText(purposeKey, 'purposeKey', allowEmpty: false);
    return _report(_platform.requestPrecise(purposeKey));
  }

  /// Asks the user to turn on the device location switch. Android shows the
  /// Google Play in-app dialog (needs Play services, else it opens settings);
  /// elsewhere there is no dialog and it only returns the current state.
  /// True when on.
  Future<bool> requestServiceEnable() =>
      _report(_platform.requestServiceEnable());

  /// Android 13+: asks to show notifications, so the background tracking
  /// notification is visible (needs `POST_NOTIFICATIONS` in the manifest).
  /// True when allowed afterwards; always true on other platforms.
  Future<bool> requestNotificationPermission() =>
      _report(_platform.requestNotificationPermission());

  // ---- Fixes ----

  /// The last fix the device cached, or null when there is none or it is
  /// older than [maxAge] (default: any age). Fast and battery-free.
  Future<Position?> getLastKnownPosition({Duration? maxAge}) async {
    if (maxAge != null) {
      RangeError.checkNotNegative(maxAge.inMilliseconds, 'maxAge');
    }
    final Position? fix = await _report(_platform.getLastKnownPosition());
    if (fix == null || maxAge == null) return fix;
    return fix.age <= maxAge ? fix : null;
  }

  /// A fix at [accuracy] (default [LocationAccuracy.high]) within [timeout]
  /// (default [defaultTimeout], 1 ms to [maxTimeout]).
  ///
  /// - [maxAge]: a cached fix up to this old is accepted (default zero: always
  ///   a fresh fix; at most [maxInterval]).
  /// - [desiredAccuracyM]: keep listening until a fix is at least this
  ///   accurate, and return the most accurate one seen when [timeout] ends.
  ///   It then throws `timeout` only when no fix arrived at all.
  ///
  /// Throws [LocationException]: `permissionDenied*`, `serviceDisabled`,
  /// `timeout`, `locationUnavailable`, `tooManyRequests`, ...
  Future<Position> getCurrentPosition({
    LocationAccuracy accuracy = LocationAccuracy.high,
    Duration timeout = defaultTimeout,
    Duration maxAge = Duration.zero,
    double? desiredAccuracyM,
  }) {
    RangeError.checkValueInInterval(
      timeout.inMilliseconds,
      1,
      maxTimeout.inMilliseconds,
      'timeout',
      'milliseconds',
    );
    checkDuration(maxAge, 'maxAge');
    if (desiredAccuracyM != null) {
      checkMetres(desiredAccuracyM, 'desiredAccuracyM', allowZero: false);
    }
    return _report(
      _platform.getCurrentPosition(
        accuracy,
        timeout,
        maxAge: maxAge,
        desiredAccuracyM: desiredAccuracyM,
      ),
    );
  }

  /// Fixes until the subscription is cancelled. Each listen starts its own
  /// native request; cancel to stop GPS use.
  ///
  /// - [accuracy]: default [LocationAccuracy.high].
  /// - [distanceFilterM]: minimum metres between fixes, 0 (default) to
  ///   [maxDistanceFilterM].
  /// - [interval]: Android target time between fixes, default 1 s.
  /// - [maxUpdateDelay]: Android batching to save battery, default 0 (off).
  /// - [mode]: [LocationMode.continuous] (default), or the battery-saving
  ///   [LocationMode.significantChanges] / [LocationMode.visits] (iOS).
  /// - [background]: keep tracking when the app is not visible (default
  ///   false). Needs the app's background declarations (see README); Android
  ///   shows a notification and must start it while the app is visible.
  /// - [notificationTitle], [notificationText]: Android notification text.
  /// - [notificationIcon]: Android drawable name for the small icon (lower
  ///   case letters, digits and `_`).
  /// - [notificationStopLabel]: adds a "Stop" action to the Android
  ///   notification; tapping it ends the stream normally.
  /// - [activityType], [pauseAutomatically]: iOS and macOS battery hints.
  ///
  /// The stream emits [LocationException]s and ends when permission or the
  /// location switch is lost.
  Stream<Position> getPositionStream({
    LocationAccuracy accuracy = LocationAccuracy.high,
    double distanceFilterM = 0,
    Duration interval = const Duration(seconds: 1),
    Duration maxUpdateDelay = Duration.zero,
    LocationMode mode = LocationMode.continuous,
    bool background = false,
    ActivityType activityType = ActivityType.other,
    bool pauseAutomatically = false,
    String? notificationTitle,
    String? notificationText,
    String? notificationIcon,
    String? notificationStopLabel,
  }) {
    final StreamSettings settings = buildSettings(
      accuracy: accuracy,
      distanceFilterM: distanceFilterM,
      interval: interval,
      maxUpdateDelay: maxUpdateDelay,
      mode: mode,
      background: background,
      activityType: activityType,
      pauseAutomatically: pauseAutomatically,
      notificationTitle: notificationTitle,
      notificationText: notificationText,
      notificationIcon: notificationIcon,
      notificationStopLabel: notificationStopLabel,
    );
    return _reportStream(_platform.getPositionStream(settings));
  }

  /// Device compass: readings that changed by at least [filterDeg] (default
  /// 1, 0 to 180). Needs no location permission; true north also needs a
  /// known location. Fails with `sensorUnavailable` without a compass.
  Stream<Heading> getHeadingStream({double filterDeg = 1}) {
    if (!filterDeg.isFinite || filterDeg < 0 || filterDeg > 180) {
      throw RangeError.range(
        filterDeg.isFinite ? filterDeg.round() : -1,
        0,
        180,
        'filterDeg',
      );
    }
    return _reportStream(_platform.getHeadingStream(filterDeg));
  }

  // ---- Background tracking and geofences ----

  /// Starts tracking that native code owns: it keeps running when the app is
  /// closed (Android: foreground service, restarted after the system kills
  /// it; iOS: until the app is terminated, or across relaunches in
  /// [LocationMode.significantChanges] / [LocationMode.visits]). Fixes are
  /// saved on the device and given to the handler from
  /// [registerBackgroundHandler]. Replaces earlier tracking.
  ///
  /// Same options as [getPositionStream]. Start it while the app is visible.
  /// Throws `missingPermissionDeclaration`, `backgroundNotAllowed`,
  /// `permissionDenied*`, `serviceDisabled`.
  Future<void> startBackgroundTracking({
    LocationAccuracy accuracy = LocationAccuracy.high,
    double distanceFilterM = 0,
    Duration interval = const Duration(seconds: 5),
    Duration maxUpdateDelay = Duration.zero,
    LocationMode mode = LocationMode.continuous,
    ActivityType activityType = ActivityType.other,
    bool pauseAutomatically = false,
    String? notificationTitle,
    String? notificationText,
    String? notificationIcon,
    String? notificationStopLabel,
  }) {
    final StreamSettings settings = buildSettings(
      accuracy: accuracy,
      distanceFilterM: distanceFilterM,
      interval: interval,
      maxUpdateDelay: maxUpdateDelay,
      mode: mode,
      background: true,
      activityType: activityType,
      pauseAutomatically: pauseAutomatically,
      notificationTitle: notificationTitle,
      notificationText: notificationText,
      notificationIcon: notificationIcon,
      notificationStopLabel: notificationStopLabel,
    );
    return _report(_platform.startBackgroundTracking(settings));
  }

  /// Stops [startBackgroundTracking]. Saved fixes stay until handled.
  Future<void> stopBackgroundTracking() =>
      _report(_platform.stopBackgroundTracking());

  /// Whether native background tracking is on (it survives app restarts).
  Future<bool> isBackgroundTracking() =>
      _report(_platform.isBackgroundTracking());

  /// Watches [geofence] for entering and leaving, also when the app is
  /// closed; events go to the handler from [registerBackgroundHandler].
  /// Replaces a geofence with the same id. A device already inside reports
  /// an entry. Needs precise location and "Allow all the time" / "Always";
  /// iOS 17+ / macOS 14+. At most [maxGeofencesAndroid] (Android) or
  /// [maxGeofencesApple] (iOS, macOS); then `limitReached`.
  Future<void> addGeofence(Geofence geofence) {
    checkGeofence(geofence);
    return _report(_platform.addGeofence(geofence));
  }

  /// Stops watching the geofence with [id]; no error when there is none.
  Future<void> removeGeofence(String id) {
    checkText(id, 'id', allowEmpty: false);
    return _report(_platform.removeGeofence(id));
  }

  /// Geofences being watched.
  Future<List<Geofence>> getGeofences() => _report(_platform.getGeofences());

  /// Runs [handler] for every fix from [startBackgroundTracking] and every
  /// geofence event, in batches, oldest first. Call it in `main()` before
  /// `runApp`, on every start.
  ///
  /// [handler] must be a top-level or static function: on Android it also
  /// runs in a background Flutter engine when the app is closed. On iOS and
  /// macOS the system relaunches the app for these events, so it runs in the
  /// app itself. Events stay saved until handled (at most 1000; the oldest
  /// are dropped). An exception thrown by [handler] is reported to [onError]
  /// and that batch is not retried.
  ///
  /// Not available on web (`unsupportedPlatform`).
  static Future<void> registerBackgroundHandler(
    BackgroundEventHandler handler,
  ) => registerHandler(handler, _notify);

  /// Stops calling the handler; saved events wait for the next registration.
  static Future<void> clearBackgroundHandler() => clearHandler();

  // ---- Diagnostics and settings ----

  /// Logs native decisions (request started, provider chosen, fix rejected)
  /// to logcat / the system log. Never logs coordinates. Off by default.
  Future<void> setDebugLogging(bool enabled) =>
      _report(_platform.setDebugLogging(enabled));

  /// Opens this app's page in system settings, where the user can change a
  /// [LocationPermission.deniedForever] permission. True when it opened.
  Future<bool> openAppSettings() => _report(_platform.openAppSettings());

  /// Opens the system location settings. iOS does not allow this and opens
  /// app settings. True when it opened.
  Future<bool> openLocationSettings() =>
      _report(_platform.openLocationSettings());

  /// Android: opens the battery optimisation list, where the user can exempt
  /// the app so background tracking is not stopped. False elsewhere.
  Future<bool> openBatteryOptimizationSettings() =>
      _report(_platform.openBatteryOptimizationSettings());
}

/// Passes every [LocationException] from [future] to `onError`, then rethrows.
Future<T> _report<T>(Future<T> future) =>
    future.catchError((Object e, StackTrace st) {
      _notify(e as LocationException);
      Error.throwWithStackTrace(e, st);
    }, test: (Object e) => e is LocationException);

Stream<T> _reportStream<T>(Stream<T> stream) => stream.transform(
  StreamTransformer<T, T>.fromHandlers(
    handleError: (Object e, StackTrace st, EventSink<T> sink) {
      if (e is LocationException) _notify(e);
      sink.addError(e, st);
    },
  ),
);

void _notify(LocationException error) {
  final void Function(LocationException)? hook = LocateNow.onError;
  if (hook == null) return;
  try {
    hook(error);
  } catch (e) {
    // A broken logger must not replace the real error.
    debugPrint('LocateNow.onError threw: $e');
  }
}

/// Time helpers on [Position].
extension PositionTime on Position {
  /// [Position.timestampMs] as a UTC [DateTime] (wall clock).
  DateTime get timestamp =>
      DateTime.fromMillisecondsSinceEpoch(timestampMs, isUtc: true);

  /// How old the fix was when it reached Dart.
  Duration get age => Duration(milliseconds: ageMs);
}

/// Permission helpers.
extension LocationPermissionGranted on LocationPermission {
  /// True for [LocationPermission.whileInUse] and [LocationPermission.always].
  bool get isGranted =>
      this == LocationPermission.whileInUse ||
      this == LocationPermission.always;
}

/// Explains a [LocationStatus].
/// Reads the reason from a [BackgroundEvent] that reports stopped tracking.
extension BackgroundEventReason on BackgroundEvent {
  /// Why background tracking stopped on its own, or null for a fix or a
  /// geofence event. Tracking is not restarted: fix the cause (see
  /// [LocationFailure.recovery]), then call `startBackgroundTracking`.
  LocationFailure? get trackingStopped {
    final String? code = trackingStoppedCode;
    return code == null ? null : LocationFailure.fromCode(code);
  }
}

extension LocationStatusReasons on LocationStatus {
  /// Why a fix would fail right now, or null when one can be fetched.
  /// A missing permission is reported before a disabled switch, because the
  /// permission dialog comes first.
  LocationFailure? get blocker => switch (permission) {
    LocationPermission.denied => LocationFailure.permissionDenied,
    LocationPermission.deniedForever => LocationFailure.permissionDeniedForever,
    LocationPermission.restricted => LocationFailure.permissionRestricted,
    LocationPermission.whileInUse || LocationPermission.always =>
      serviceEnabled ? null : LocationFailure.serviceDisabled,
  };

  /// True when nothing blocks fetching a fix.
  bool get canGetLocation => blocker == null;
}
