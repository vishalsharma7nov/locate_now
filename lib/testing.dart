/// Test helpers: a fake platform for unit and widget tests, and GPX replay
/// for trying tracking features at a desk.
///
/// ```dart
/// final fake = FakeLocateNowPlatform()..replayGpx(gpxText);
/// LocateNowPlatform.instance = fake;
/// ```
library;

import 'dart:async';

import 'locate_now.dart';

export 'locate_now_platform_interface.dart' show LocateNowPlatform;

/// Most track points read from one GPX file.
const int maxGpxPoints = 100000;

/// Time between points that have no `<time>` element, milliseconds.
const int _defaultStepMs = 1000;

final RegExp _trackPoint = RegExp(
  r'<trkpt\b([^>]*?)(?:/>|>([\s\S]*?)</trkpt>)',
);
final RegExp _latAttr = RegExp(r'''\blat\s*=\s*["']([^"']+)["']''');
final RegExp _lonAttr = RegExp(r'''\blon\s*=\s*["']([^"']+)["']''');
final RegExp _ele = RegExp(r'<ele>\s*([^<]+?)\s*</ele>');
final RegExp _time = RegExp(r'<time>\s*([^<]+?)\s*</time>');

/// Reads the track points of a GPX 1.1 file as positions (accuracy 5 m,
/// source GPS). Points without a time follow the previous one by one second.
/// Throws [FormatException] when there are no valid points.
List<Position> parseGpx(String gpx) {
  final List<Position> points = <Position>[];
  int lastMs = 0;
  for (final RegExpMatch m in _trackPoint.allMatches(gpx).take(maxGpxPoints)) {
    final double? lat = double.tryParse(_latAttr.firstMatch(m[1]!)?[1] ?? '');
    final double? lon = double.tryParse(_lonAttr.firstMatch(m[1]!)?[1] ?? '');
    if (lat == null || lon == null || lat.abs() > 90 || lon.abs() > 180) {
      continue;
    }
    final String body = m[2] ?? '';
    final DateTime? time = DateTime.tryParse(_time.firstMatch(body)?[1] ?? '');
    final int ms = time?.millisecondsSinceEpoch ?? lastMs + _defaultStepMs;
    lastMs = ms;
    points.add(
      Position(
        latitude: lat,
        longitude: lon,
        accuracyM: 5,
        ellipsoidalAltitudeM: double.tryParse(_ele.firstMatch(body)?[1] ?? ''),
        timestampMs: ms,
        ageMs: 0,
        isMocked: true,
        source: PositionSource.gps,
      ),
    );
  }
  if (points.isEmpty) throw const FormatException('No valid <trkpt> in GPX.');
  return points;
}

/// A [LocateNowPlatform] whose answers tests control. Every method
/// name called is added to [calls].
class FakeLocateNowPlatform extends LocateNowPlatform {
  /// Status returned by [getStatus] and checked before fixes.
  LocationStatus status = grantedStatus();

  /// Fix returned by [getCurrentPosition] and [getLastKnownPosition].
  Position? currentPosition;

  /// Permission [requestPermission] grants.
  LocationPermission permissionAfterRequest = LocationPermission.whileInUse;

  /// Positions sent by [getPositionStream] (see [replayGpx]).
  List<Position> streamPositions = <Position>[];

  /// Time between streamed positions.
  Duration streamStep = Duration.zero;

  /// Geofences added.
  final Map<String, Geofence> geofences = <String, Geofence>{};

  /// Method names in call order.
  final List<String> calls = <String>[];

  /// Background events returned by [takeBackgroundEvents].
  final List<BackgroundEvent> pendingEvents = <BackgroundEvent>[];

  final StreamController<LocationStatus> _statuses =
      StreamController<LocationStatus>.broadcast();

  /// A granted, precise, location-on status.
  static LocationStatus grantedStatus() => LocationStatus(
    permission: LocationPermission.whileInUse,
    precise: true,
    serviceEnabled: true,
    playServicesAvailable: true,
    shouldShowRationale: false,
    backgroundDeclared: true,
    notificationsAllowed: true,
    batteryOptimized: false,
    locationButtonOnly: false,
  );

  /// A not-yet-granted status.
  static LocationStatus deniedStatus() => LocationStatus(
    permission: LocationPermission.denied,
    precise: false,
    serviceEnabled: true,
    playServicesAvailable: true,
    shouldShowRationale: false,
    backgroundDeclared: true,
    notificationsAllowed: true,
    batteryOptimized: false,
    locationButtonOnly: false,
  );

  /// Streams the track of [gpx] from [getPositionStream], spacing points by
  /// their recorded time divided by [speed] (for example 10 = ten times faster).
  void replayGpx(String gpx, {double speed = 1}) {
    if (!(speed > 0)) throw RangeError.value(speed.round(), 'speed');
    streamPositions = parseGpx(gpx);
    final int first = streamPositions.first.timestampMs;
    final int last = streamPositions.last.timestampMs;
    final int steps = streamPositions.length - 1;
    streamStep = steps == 0
        ? Duration.zero
        : Duration(
            microseconds: ((last - first) * 1000 / steps / speed).round(),
          );
  }

  /// Sends [next] to status listeners and makes it the current status.
  void emitStatus(LocationStatus next) {
    status = next;
    _statuses.add(next);
  }

  LocationException? _blocked() => switch (status.permission) {
    LocationPermission.denied => const LocationException(
      LocationFailure.permissionDenied,
    ),
    LocationPermission.deniedForever => const LocationException(
      LocationFailure.permissionDeniedForever,
    ),
    LocationPermission.restricted => const LocationException(
      LocationFailure.permissionRestricted,
    ),
    _ =>
      status.serviceEnabled
          ? null
          : const LocationException(LocationFailure.serviceDisabled),
  };

  @override
  Future<LocationStatus> getStatus() async {
    calls.add('getStatus');
    return status;
  }

  @override
  Stream<LocationStatus> statusChanges() async* {
    calls.add('statusChanges');
    yield status;
    yield* _statuses.stream;
  }

  @override
  Future<LocationPermission> requestPermission({required bool always}) async {
    calls.add('requestPermission');
    status = LocationStatus(
      permission: permissionAfterRequest,
      precise: status.precise,
      serviceEnabled: status.serviceEnabled,
      playServicesAvailable: true,
      shouldShowRationale: false,
      backgroundDeclared: status.backgroundDeclared,
      notificationsAllowed: true,
      batteryOptimized: false,
      locationButtonOnly: false,
    );
    return permissionAfterRequest;
  }

  @override
  Future<bool> requestPrecise(String purposeKey) async {
    calls.add('requestPrecise');
    return status.precise;
  }

  @override
  Future<bool> requestServiceEnable() async {
    calls.add('requestServiceEnable');
    return status.serviceEnabled;
  }

  @override
  Future<Position?> getLastKnownPosition() async {
    calls.add('getLastKnownPosition');
    final LocationException? blocked = _blocked();
    if (blocked != null && blocked.reason != LocationFailure.serviceDisabled) {
      throw blocked;
    }
    return currentPosition;
  }

  @override
  Future<Position> getCurrentPosition(
    LocationAccuracy accuracy,
    Duration timeout, {
    Duration maxAge = Duration.zero,
    double? desiredAccuracyM,
  }) async {
    calls.add('getCurrentPosition');
    final LocationException? blocked = _blocked();
    if (blocked != null) throw blocked;
    return currentPosition ??
        (throw const LocationException(LocationFailure.timeout));
  }

  @override
  Stream<Position> getPositionStream(StreamSettings settings) async* {
    calls.add('getPositionStream');
    final LocationException? blocked = _blocked();
    if (blocked != null) throw blocked;
    for (final Position p in streamPositions) {
      if (streamStep > Duration.zero) await Future<void>.delayed(streamStep);
      yield p;
    }
  }

  @override
  Future<void> addGeofence(Geofence geofence) async {
    calls.add('addGeofence');
    geofences[geofence.id] = geofence;
  }

  @override
  Future<void> removeGeofence(String id) async {
    calls.add('removeGeofence');
    geofences.remove(id);
  }

  @override
  Future<List<Geofence>> getGeofences() async => geofences.values.toList();

  /// True between [startBackgroundTracking] and [stopBackgroundTracking].
  bool tracking = false;

  /// The handler handle saved by `registerBackgroundHandler`, or 0.
  int handlerHandle = 0;

  // ignore: close_sinks, lives as long as the fake.
  final StreamController<int> _signals = StreamController<int>.broadcast();

  /// Queues [events] and signals the registered background handler, as native
  /// code does when a fix or geofence event arrives.
  void deliverBackgroundEvents(List<BackgroundEvent> events) {
    pendingEvents.addAll(events);
    _signals.add(pendingEvents.length);
  }

  @override
  Future<void> startBackgroundTracking(StreamSettings settings) async {
    calls.add('startBackgroundTracking');
    final LocationException? blocked = _blocked();
    if (blocked != null) throw blocked;
    tracking = true;
  }

  @override
  Future<void> stopBackgroundTracking() async {
    calls.add('stopBackgroundTracking');
    tracking = false;
  }

  @override
  Future<bool> isBackgroundTracking() async => tracking;

  @override
  Future<void> setBackgroundHandles(
    int dispatcherHandle,
    int handlerHandle,
  ) async {
    calls.add('setBackgroundHandles');
    this.handlerHandle = handlerHandle;
  }

  @override
  Future<int> getHandlerHandle() async => handlerHandle;

  @override
  Stream<int> backgroundEventSignals() => _signals.stream;

  @override
  Future<void> backgroundHandled() async {
    calls.add('backgroundHandled');
  }

  @override
  Future<List<BackgroundEvent>> takeBackgroundEvents(int max) async {
    final List<BackgroundEvent> taken = pendingEvents.take(max).toList();
    pendingEvents.removeRange(0, taken.length);
    return taken;
  }

  @override
  Future<bool> openAppSettings() async {
    calls.add('openAppSettings');
    return true;
  }

  @override
  Future<bool> openLocationSettings() async {
    calls.add('openLocationSettings');
    return true;
  }
}
