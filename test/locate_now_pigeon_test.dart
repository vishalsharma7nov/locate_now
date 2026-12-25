import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:locate_now/locate_now.dart';
import 'package:locate_now/locate_now_pigeon.dart';
import 'package:locate_now/src/messages.g.dart';

final Position _fix = Position(
  latitude: 1,
  longitude: 2,
  accuracyM: 3,
  timestampMs: 4,
  ageMs: 0,
  isMocked: false,
  source: PositionSource.gps,
);

/// Fake host API: throws [error] when set, never answers when [hang] is set.
class FakeHostApi implements LocateNowHostApi {
  Object? error;
  bool hang = false;
  Object? lastArgs;
  // ignore: close_sinks, closed in tearDown().
  final StreamController<Position> positions = StreamController<Position>();

  Future<T> _answer<T>(T value) async {
    if (hang) return Completer<T>().future;
    final Object? e = error;
    if (e != null) throw e;
    return value;
  }

  @override
  Future<LocationStatus> getStatus() => _answer(
    LocationStatus(
      permission: LocationPermission.always,
      precise: true,
      serviceEnabled: true,
      playServicesAvailable: true,
      shouldShowRationale: false,
      backgroundDeclared: true,
      notificationsAllowed: true,
      batteryOptimized: false,
      locationButtonOnly: false,
    ),
  );

  @override
  Stream<LocationStatus> statusStream() => const Stream<LocationStatus>.empty();

  @override
  Future<LocationPermission> requestPermission(bool always) {
    lastArgs = always;
    return _answer(LocationPermission.whileInUse);
  }

  @override
  Future<bool> requestPrecise(String purposeKey) => _answer(true);

  @override
  Future<bool> requestServiceEnable() => _answer(true);

  @override
  Future<Position?> getLastKnownPosition() => _answer(null);

  @override
  Future<Position> getCurrentPosition(
    LocationAccuracy accuracy,
    int timeoutMs,
    int maxAgeMs,
    double? desiredAccuracyM,
  ) {
    lastArgs = (accuracy, timeoutMs, maxAgeMs, desiredAccuracyM);
    return _answer(_fix);
  }

  int stopAllCalls = 0;

  @override
  Future<void> stopAll() async => stopAllCalls++;

  @override
  Future<bool> requestNotificationPermission() => _answer(true);

  @override
  Stream<Heading> headingStream(double filterDeg) {
    lastArgs = filterDeg;
    return const Stream<Heading>.empty();
  }

  @override
  Future<void> startBackgroundTracking(StreamSettings settings) {
    lastArgs = settings;
    return _answer(null);
  }

  @override
  Future<void> stopBackgroundTracking() => _answer(null);

  @override
  Future<bool> isBackgroundTracking() => _answer(false);

  @override
  Future<void> addGeofence(Geofence geofence) {
    lastArgs = geofence;
    return _answer(null);
  }

  @override
  Future<void> removeGeofence(String id) => _answer(null);

  @override
  Future<List<Geofence>> getGeofences() => _answer(<Geofence>[]);

  @override
  Future<void> setBackgroundHandles(int dispatcherHandle, int handlerHandle) {
    lastArgs = (dispatcherHandle, handlerHandle);
    return _answer(null);
  }

  @override
  Future<int> getHandlerHandle() => _answer(0);

  @override
  Stream<int> backgroundEventSignals() => const Stream<int>.empty();

  @override
  Future<List<BackgroundEvent>> takeBackgroundEvents(int max) {
    lastArgs = max;
    return _answer(<BackgroundEvent>[]);
  }

  @override
  Future<void> backgroundHandled() => _answer(null);

  @override
  Future<void> setDebugLogging(bool enabled) {
    lastArgs = enabled;
    return _answer(null);
  }

  @override
  Future<bool> openBatteryOptimizationSettings() => _answer(true);

  @override
  Stream<Position> positionStream(StreamSettings settings) {
    lastArgs = settings;
    return positions.stream;
  }

  @override
  Future<bool> openAppSettings() => _answer(true);

  @override
  Future<bool> openLocationSettings() => _answer(true);

  @override
  // ignore: non_constant_identifier_names
  BinaryMessenger? get pigeonVar_binaryMessenger => null;

  @override
  // ignore: non_constant_identifier_names
  String get pigeonVar_messageChannelSuffix => '';
}

Matcher _failsWith(LocationFailure reason) => throwsA(
  isA<LocationException>().having(
    (LocationException e) => e.reason,
    'reason',
    reason,
  ),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeHostApi api;
  late PigeonLocateNow plugin;

  // close() only completes once a listener saw "done"; do not wait for it.
  tearDown(() => unawaited(api.positions.close()));

  setUp(() {
    api = FakeHostApi();
    plugin = PigeonLocateNow(
      api: api,
      callTimeout: const Duration(milliseconds: 50),
      fixGrace: const Duration(milliseconds: 50),
    );
  });

  test('converts the timeout to milliseconds', () async {
    await plugin.getCurrentPosition(
      LocationAccuracy.best,
      const Duration(seconds: 3),
    );
    expect(api.lastArgs, (LocationAccuracy.best, 3000, 0, null));
    await plugin.getCurrentPosition(
      LocationAccuracy.low,
      const Duration(seconds: 1),
      maxAge: const Duration(seconds: 30),
      desiredAccuracyM: 20,
    );
    expect(api.lastArgs, (LocationAccuracy.low, 1000, 30000, 20.0));
  });

  test('ends requests left by a hot restart once, on first use', () async {
    await plugin.getStatus();
    await plugin.getStatus();
    expect(api.stopAllCalls, 1);
  });

  test('passes new calls through unchanged', () async {
    plugin.getHeadingStream(5).listen(null);
    expect(api.lastArgs, 5.0);
    await plugin.setDebugLogging(true);
    expect(api.lastArgs, true);
    await plugin.takeBackgroundEvents(100);
    expect(api.lastArgs, 100);
    await plugin.setBackgroundHandles(7, 9);
    expect(api.lastArgs, (7, 9));
    final Geofence g = Geofence(
      id: 'home',
      latitude: 1,
      longitude: 2,
      radiusM: 100,
      notifyOnEntry: true,
      notifyOnExit: false,
    );
    await plugin.addGeofence(g);
    expect(api.lastArgs, g);
    expect(await plugin.openBatteryOptimizationSettings(), isTrue);
    expect(await plugin.isBackgroundTracking(), isFalse);
  });

  test('background tracking maps native refusal to a reason', () {
    api.error = PlatformException(code: 'BACKGROUND_NOT_ALLOWED');
    expect(
      plugin.startBackgroundTracking(
        StreamSettings(
          accuracy: LocationAccuracy.high,
          distanceFilterM: 0,
          intervalMs: 0,
          maxUpdateDelayMs: 0,
          background: true,
          activityType: ActivityType.other,
          pauseAutomatically: false,
          mode: LocationMode.continuous,
        ),
      ),
      _failsWith(LocationFailure.backgroundNotAllowed),
    );
  });

  test('passes the always flag', () async {
    expect(
      await plugin.requestPermission(always: true),
      LocationPermission.whileInUse,
    );
    expect(api.lastArgs, true);
  });

  test('native error codes become typed reasons', () {
    api.error = PlatformException(
      code: 'PERMISSION_DENIED_FOREVER',
      message: 'Denied in settings.',
    );
    expect(
      plugin.getLastKnownPosition(),
      throwsA(
        isA<LocationException>()
            .having(
              (LocationException e) => e.reason,
              'reason',
              LocationFailure.permissionDeniedForever,
            )
            .having(
              (LocationException e) => e.message,
              'message',
              'Denied in settings.',
            ),
      ),
    );
  });

  test('unknown native codes keep their code in the message', () {
    api.error = PlatformException(code: 'WEIRD', message: 'boom');
    expect(
      plugin.getStatus(),
      throwsA(
        isA<LocationException>()
            .having(
              (LocationException e) => e.reason,
              'reason',
              LocationFailure.unknown,
            )
            .having(
              (LocationException e) => e.message,
              'message',
              'WEIRD: boom',
            ),
      ),
    );
  });

  test('a missing native side means an unsupported platform', () {
    api.error = MissingPluginException('no impl');
    expect(
      plugin.openAppSettings(),
      _failsWith(LocationFailure.unsupportedPlatform),
    );
  });

  test('a native call that never answers times out', () {
    api.hang = true;
    expect(plugin.getStatus(), _failsWith(LocationFailure.timeout));
    expect(
      plugin.getCurrentPosition(
        LocationAccuracy.high,
        const Duration(milliseconds: 10),
      ),
      _failsWith(LocationFailure.timeout),
    );
  });

  test('user-driven requests have no safety timeout', () async {
    api.hang = true;
    bool done = false;
    unawaited(plugin.requestPermission(always: false).then((_) => done = true));
    await Future<void>.delayed(const Duration(milliseconds: 150));
    expect(done, isFalse);
  });

  test('stream errors are mapped', () async {
    final Stream<Position> s = plugin.getPositionStream(
      StreamSettings(
        accuracy: LocationAccuracy.high,
        distanceFilterM: 0,
        intervalMs: 0,
        maxUpdateDelayMs: 0,
        background: false,
        activityType: ActivityType.other,
        pauseAutomatically: false,
        mode: LocationMode.continuous,
      ),
    );
    api.positions.addError(PlatformException(code: 'SERVICE_DISABLED'));
    await expectLater(
      s,
      emitsError(
        isA<LocationException>().having(
          (LocationException e) => e.reason,
          'reason',
          LocationFailure.serviceDisabled,
        ),
      ),
    );
  });

  test('platforms other than Android and iOS are unsupported', () {
    final PigeonLocateNow desktop = PigeonLocateNow(
      platform: TargetPlatform.windows,
    );
    expect(
      desktop.getStatus(),
      _failsWith(LocationFailure.unsupportedPlatform),
    );
    expect(
      desktop.getPositionStream(
        StreamSettings(
          accuracy: LocationAccuracy.high,
          distanceFilterM: 0,
          intervalMs: 0,
          maxUpdateDelayMs: 0,
          background: false,
          activityType: ActivityType.other,
          pauseAutomatically: false,
          mode: LocationMode.continuous,
        ),
      ),
      emitsError(isA<LocationException>()),
    );
  });

  test('every other call reaches the host API', () async {
    expect(await plugin.requestPrecise('Navigation'), isTrue);
    expect(await plugin.requestServiceEnable(), isTrue);
    expect(await plugin.requestNotificationPermission(), isTrue);
    await plugin.stopBackgroundTracking();
    await plugin.removeGeofence('a');
    expect(await plugin.getGeofences(), isEmpty);
    expect(await plugin.getHandlerHandle(), 0);
    await plugin.backgroundHandled();
    expect(await plugin.openAppSettings(), isTrue);
    expect(await plugin.openLocationSettings(), isTrue);
    expect(await plugin.statusChanges().isEmpty, isTrue);
    expect(await plugin.backgroundEventSignals().isEmpty, isTrue);
  });

  test('unknown errors keep their text', () {
    api.error = StateError('odd');
    expect(
      plugin.getLastKnownPosition(),
      throwsA(
        isA<LocationException>()
            .having(
              (LocationException e) => e.reason,
              'reason',
              LocationFailure.unknown,
            )
            .having(
              (LocationException e) => e.message,
              'message',
              contains('odd'),
            ),
      ),
    );
  });
}
