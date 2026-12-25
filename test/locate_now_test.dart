import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:locate_now/locate_now.dart';
import 'package:locate_now/locate_now_pigeon.dart';
import 'package:locate_now/testing.dart';

LocationStatus status({
  LocationPermission permission = LocationPermission.whileInUse,
  bool precise = true,
  bool serviceEnabled = true,
}) => LocationStatus(
  permission: permission,
  precise: precise,
  serviceEnabled: serviceEnabled,
  playServicesAvailable: true,
  shouldShowRationale: false,
  backgroundDeclared: false,
  notificationsAllowed: true,
  batteryOptimized: false,
  locationButtonOnly: false,
);

Position position({int ageMs = 0}) => Position(
  latitude: 28.6139,
  longitude: 77.2090,
  accuracyM: 5,
  timestampMs: 1766400000000,
  ageMs: ageMs,
  isMocked: false,
  source: PositionSource.fused,
);

/// Records the last arguments and returns pre-set answers.
class FakePlatform extends LocateNowPlatform {
  LocationStatus current = status();
  Position? last = position();
  Object? error;
  Object? lastArgs;
  // Broadcast: like the real platform, every open gets a fresh subscription.
  // ignore: close_sinks, closed in tearDown().
  final StreamController<LocationStatus> statuses =
      StreamController<LocationStatus>.broadcast();

  Future<T> _answer<T>(T value) async {
    final Object? e = error;
    if (e != null) throw e;
    return value;
  }

  @override
  Future<LocationStatus> getStatus() => _answer(current);

  @override
  Stream<LocationStatus> statusChanges() {
    statusOpens++;
    return statuses.stream;
  }

  @override
  Future<LocationPermission> requestPermission({required bool always}) {
    lastArgs = always;
    return _answer(current.permission);
  }

  @override
  Future<bool> requestPrecise(String purposeKey) {
    lastArgs = purposeKey;
    return _answer(true);
  }

  @override
  Future<bool> requestServiceEnable() => _answer(true);

  @override
  Future<Position?> getLastKnownPosition() => _answer(last);

  @override
  Future<Position> getCurrentPosition(
    LocationAccuracy accuracy,
    Duration timeout, {
    Duration maxAge = Duration.zero,
    double? desiredAccuracyM,
  }) {
    lastArgs = (accuracy, timeout);
    lastExtras = (maxAge, desiredAccuracyM);
    return _answer(position());
  }

  (Duration, double?)? lastExtras;
  int statusOpens = 0;
  Heading? heading;
  final List<Geofence> geofences = <Geofence>[];

  @override
  Stream<Heading> getHeadingStream(double filterDeg) {
    lastArgs = filterDeg;
    final Heading? h = heading;
    return h == null ? super.getHeadingStream(filterDeg) : Stream.value(h);
  }

  @override
  Future<void> startBackgroundTracking(StreamSettings settings) {
    lastArgs = settings;
    return _answer(null);
  }

  @override
  Future<void> addGeofence(Geofence geofence) {
    geofences.add(geofence);
    return _answer(null);
  }

  @override
  Future<bool> requestNotificationPermission() => _answer(true);

  @override
  Stream<Position> getPositionStream(StreamSettings settings) {
    lastArgs = settings;
    return Stream<Position>.value(position());
  }

  @override
  Future<bool> openAppSettings() => _answer(true);

  @override
  Future<bool> openLocationSettings() => _answer(false);
}

void main() {
  final LocateNowPlatform initial = LocateNowPlatform.instance;
  late FakePlatform fake;
  late LocateNow location;

  // close() only completes once a listener saw "done"; do not wait for it.
  tearDown(() => unawaited(fake.statuses.close()));

  setUp(() {
    fake = FakePlatform();
    LocateNowPlatform.instance = fake;
    location = LocateNow();
    LocateNow.onError = null;
  });

  test('PigeonLocateNow is the default instance', () {
    expect(initial, isA<PigeonLocateNow>());
  });

  group('status', () {
    test(
      'checkPermission and isLocationServiceEnabled read the status',
      () async {
        fake.current = status(
          permission: LocationPermission.deniedForever,
          serviceEnabled: false,
        );
        expect(
          await location.checkPermission(),
          LocationPermission.deniedForever,
        );
        expect(await location.isLocationServiceEnabled(), isFalse);
      },
    );

    test('statusChanges drops repeated statuses', () async {
      final Future<List<LocationStatus>> seen = location.statusChanges
          .take(2)
          .toList();
      fake.statuses
        ..add(status())
        ..add(status())
        ..add(status(serviceEnabled: false));
      expect(await seen, <LocationStatus>[
        status(),
        status(serviceEnabled: false),
      ]);
    });

    test('blocker explains why no fix can be fetched', () {
      expect(status().blocker, isNull);
      expect(status().canGetLocation, isTrue);
      expect(
        status(permission: LocationPermission.denied).blocker,
        LocationFailure.permissionDenied,
      );
      expect(
        status(permission: LocationPermission.deniedForever).blocker,
        LocationFailure.permissionDeniedForever,
      );
      expect(
        status(permission: LocationPermission.restricted).blocker,
        LocationFailure.permissionRestricted,
      );
      expect(
        status(serviceEnabled: false).blocker,
        LocationFailure.serviceDisabled,
      );
      expect(status(serviceEnabled: false).canGetLocation, isFalse);
    });

    test('a missing permission is reported before a disabled switch', () {
      expect(
        status(
          permission: LocationPermission.denied,
          serviceEnabled: false,
        ).blocker,
        LocationFailure.permissionDenied,
      );
    });
  });

  group('permission', () {
    test('requestPermission defaults to while-in-use', () async {
      await location.requestPermission();
      expect(fake.lastArgs, false);
      await location.requestPermission(always: true);
      expect(fake.lastArgs, true);
    });

    test(
      'requestPrecise passes the purpose key and rejects bad keys',
      () async {
        expect(await location.requestPrecise(purposeKey: 'Navigation'), isTrue);
        expect(fake.lastArgs, 'Navigation');
        expect(
          () => location.requestPrecise(purposeKey: ''),
          throwsArgumentError,
        );
        expect(
          () => location.requestPrecise(purposeKey: 'x' * 201),
          throwsArgumentError,
        );
      },
    );

    test('isGranted is true only for granted values', () {
      expect(LocationPermission.whileInUse.isGranted, isTrue);
      expect(LocationPermission.always.isGranted, isTrue);
      expect(LocationPermission.denied.isGranted, isFalse);
      expect(LocationPermission.deniedForever.isGranted, isFalse);
      expect(LocationPermission.restricted.isGranted, isFalse);
    });
  });

  group('positions', () {
    test(
      'getCurrentPosition passes defaults and returns coordinates',
      () async {
        final Position p = await location.getCurrentPosition();
        expect((p.latitude, p.longitude), (28.6139, 77.2090));
        expect(fake.lastArgs, (
          LocationAccuracy.high,
          LocateNow.defaultTimeout,
        ));
      },
    );

    test('getCurrentPosition rejects timeouts outside the range', () {
      expect(
        () => location.getCurrentPosition(timeout: Duration.zero),
        throwsRangeError,
      );
      expect(
        () => location.getCurrentPosition(
          timeout: LocateNow.maxTimeout + const Duration(seconds: 1),
        ),
        throwsRangeError,
      );
    });

    test('getLastKnownPosition drops fixes older than maxAge', () async {
      fake.last = position(ageMs: 60000);
      expect(await location.getLastKnownPosition(), isNotNull);
      expect(
        await location.getLastKnownPosition(
          maxAge: const Duration(seconds: 30),
        ),
        isNull,
      );
      expect(
        await location.getLastKnownPosition(maxAge: const Duration(minutes: 2)),
        isNotNull,
      );
      expect(
        () =>
            location.getLastKnownPosition(maxAge: const Duration(seconds: -1)),
        throwsRangeError,
      );
    });

    test('getPositionStream sends settings and emits fixes', () async {
      final Position first = await location
          .getPositionStream(
            accuracy: LocationAccuracy.balanced,
            distanceFilterM: 25,
            interval: const Duration(seconds: 5),
            maxUpdateDelay: const Duration(seconds: 30),
            background: true,
            activityType: ActivityType.automotive,
            notificationTitle: 'Trip in progress',
          )
          .first;
      expect(first.accuracyM, 5);
      final StreamSettings s = fake.lastArgs! as StreamSettings;
      expect(s.accuracy, LocationAccuracy.balanced);
      expect(s.distanceFilterM, 25);
      expect(s.intervalMs, 5000);
      expect(s.maxUpdateDelayMs, 30000);
      expect(s.background, isTrue);
      expect(s.activityType, ActivityType.automotive);
      expect(s.pauseAutomatically, isFalse);
      expect(s.notificationTitle, 'Trip in progress');
      expect(s.notificationText, isNull);
    });

    test('getPositionStream rejects bad arguments', () {
      expect(
        () => location.getPositionStream(distanceFilterM: -1),
        throwsRangeError,
      );
      expect(
        () => location.getPositionStream(distanceFilterM: double.nan),
        throwsArgumentError,
      );
      expect(
        () => location.getPositionStream(
          distanceFilterM: LocateNow.maxDistanceFilterM + 1,
        ),
        throwsRangeError,
      );
      expect(
        () => location.getPositionStream(
          interval: const Duration(milliseconds: -1),
        ),
        throwsRangeError,
      );
      expect(
        () => location.getPositionStream(
          maxUpdateDelay: LocateNow.maxInterval + const Duration(seconds: 1),
        ),
        throwsRangeError,
      );
      expect(
        () => location.getPositionStream(notificationText: 'x' * 201),
        throwsArgumentError,
      );
    });

    test('Position.timestamp and age convert milliseconds', () {
      final Position p = position(ageMs: 1500);
      expect(
        p.timestamp,
        DateTime.fromMillisecondsSinceEpoch(1766400000000, isUtc: true),
      );
      expect(p.age, const Duration(milliseconds: 1500));
    });
  });

  group('errors', () {
    test(
      'onError sees every LocationException, which is still thrown',
      () async {
        final List<LocationException> reported = <LocationException>[];
        LocateNow.onError = reported.add;
        fake.error = const LocationException(LocationFailure.serviceDisabled);
        await expectLater(
          location.getCurrentPosition(),
          throwsA(isA<LocationException>()),
        );
        expect(reported.single.reason, LocationFailure.serviceDisabled);
      },
    );

    test('onError sees stream errors', () async {
      final List<LocationException> reported = <LocationException>[];
      LocateNow.onError = reported.add;
      final StreamController<LocationStatus> c = fake.statuses;
      final Future<void> done = location.statusChanges.drain<void>().catchError(
        (Object _) {},
      );
      c.addError(const LocationException(LocationFailure.unknown));
      await c.close();
      await done;
      expect(reported.single.reason, LocationFailure.unknown);
    });

    test('a failing onError does not hide the original error', () async {
      LocateNow.onError = (_) => throw StateError('logger broke');
      fake.error = const LocationException(LocationFailure.timeout);
      await expectLater(
        location.getStatus(),
        throwsA(
          isA<LocationException>().having(
            (LocationException e) => e.reason,
            'reason',
            LocationFailure.timeout,
          ),
        ),
      );
    });

    test('settings helpers return the platform result', () async {
      expect(await location.openAppSettings(), isTrue);
      expect(await location.openLocationSettings(), isFalse);
      expect(await location.requestServiceEnable(), isTrue);
    });
  });

  group('new options', () {
    test('getCurrentPosition passes maxAge and target accuracy', () async {
      await location.getCurrentPosition(
        maxAge: const Duration(seconds: 10),
        desiredAccuracyM: 25,
      );
      expect(fake.lastExtras, (const Duration(seconds: 10), 25.0));
      await location.getCurrentPosition();
      expect(fake.lastExtras, (Duration.zero, null));
    });

    test('getCurrentPosition rejects bad maxAge and target accuracy', () {
      expect(
        () => location.getCurrentPosition(maxAge: const Duration(hours: 2)),
        throwsRangeError,
      );
      expect(
        () => location.getCurrentPosition(desiredAccuracyM: 0),
        throwsRangeError,
      );
      expect(
        () => location.getCurrentPosition(desiredAccuracyM: double.nan),
        throwsArgumentError,
      );
    });

    test('stream options reach the platform', () async {
      await location
          .getPositionStream(
            mode: LocationMode.significantChanges,
            notificationIcon: 'ic_stat_location',
            notificationStopLabel: 'Stop',
          )
          .drain<void>();
      final StreamSettings s = fake.lastArgs! as StreamSettings;
      expect(s.mode, LocationMode.significantChanges);
      expect(s.notificationIcon, 'ic_stat_location');
      expect(s.notificationStopLabel, 'Stop');
    });

    test('notification icon must be a drawable name', () {
      for (final String bad in <String>['Icon', '1icon', 'ic-stat', '']) {
        expect(
          () => location.getPositionStream(notificationIcon: bad),
          throwsArgumentError,
          reason: bad,
        );
      }
      expect(
        () => location.getPositionStream(notificationStopLabel: ''),
        throwsArgumentError,
      );
    });

    test('background tracking always sends background = true', () async {
      await location.startBackgroundTracking(interval: Duration.zero);
      expect((fake.lastArgs! as StreamSettings).background, isTrue);
    });

    test('heading filter is checked and defaults to unsupported', () async {
      expect(() => location.getHeadingStream(filterDeg: -1), throwsRangeError);
      expect(() => location.getHeadingStream(filterDeg: 181), throwsRangeError);
      await expectLater(
        location.getHeadingStream(),
        emitsError(
          isA<LocationException>().having(
            (LocationException e) => e.reason,
            'reason',
            LocationFailure.unsupportedPlatform,
          ),
        ),
      );
      fake.heading = Heading(
        magneticHeadingDeg: 10,
        needsCalibration: false,
        timestampMs: 0,
      );
      expect((await location.getHeadingStream().first).magneticHeadingDeg, 10);
    });

    test('geofences are validated before reaching native code', () async {
      Geofence fence({
        String id = 'home',
        double lat = 28.6,
        double radius = 100,
        bool entry = true,
        bool exit = true,
      }) => Geofence(
        id: id,
        latitude: lat,
        longitude: 77.2,
        radiusM: radius,
        notifyOnEntry: entry,
        notifyOnExit: exit,
      );
      expect(() => location.addGeofence(fence(id: '')), throwsArgumentError);
      expect(
        () => location.addGeofence(fence(id: 'x' * 101)),
        throwsArgumentError,
      );
      expect(() => location.addGeofence(fence(lat: 91)), throwsArgumentError);
      expect(() => location.addGeofence(fence(radius: 0)), throwsRangeError);
      expect(
        () => location.addGeofence(fence(entry: false, exit: false)),
        throwsArgumentError,
      );
      await location.addGeofence(fence());
      expect(fake.geofences.single.id, 'home');
      expect(() => location.removeGeofence(''), throwsArgumentError);
    });

    test(
      'defaults: notification permission granted, no battery screen',
      () async {
        expect(await location.requestNotificationPermission(), isTrue);
        expect(await location.openBatteryOptimizationSettings(), isFalse);
        expect(await location.isBackgroundTracking(), isFalse);
        expect(await location.getGeofences(), isEmpty);
      },
    );
  });

  group('shared status subscription', () {
    test('many listeners open the native stream once', () async {
      final List<LocationStatus> a = <LocationStatus>[];
      final List<LocationStatus> b = <LocationStatus>[];
      final StreamSubscription<LocationStatus> sa = location.statusChanges
          .listen(a.add);
      final StreamSubscription<LocationStatus> sb = location.statusChanges
          .listen(b.add);
      fake.statuses.add(status());
      await pumpEventQueue();
      expect(fake.statusOpens, 1);
      expect(a, hasLength(1));
      expect(b, hasLength(1));

      // A late listener gets the latest status at once.
      final List<LocationStatus> c = <LocationStatus>[];
      final StreamSubscription<LocationStatus> sc = location.statusChanges
          .listen(c.add);
      await pumpEventQueue();
      expect(c, hasLength(1));
      await Future.wait(<Future<void>>[sa.cancel(), sb.cancel(), sc.cancel()]);
    });

    test('the native stream reopens after all listeners left', () async {
      final StreamSubscription<LocationStatus> s1 = location.statusChanges
          .listen(null);
      await s1.cancel();
      final StreamSubscription<LocationStatus> s2 = location.statusChanges
          .listen(null);
      await pumpEventQueue();
      expect(fake.statusOpens, 2);
      await s2.cancel();
    });
  });

  group('background handler', () {
    test('rejects closures', () {
      expect(
        () => LocateNow.registerBackgroundHandler((_) async {}),
        throwsArgumentError,
      );
    });

    test('hands saved events to the handler in batches', () async {
      final FakeLocateNowPlatform events = FakeLocateNowPlatform();
      LocateNowPlatform.instance = events;
      for (int i = 0; i < 150; i++) {
        events.pendingEvents.add(BackgroundEvent(position: position(ageMs: i)));
      }
      handled.clear();
      await LocateNow.registerBackgroundHandler(recordEvents);
      await pumpEventQueue();
      expect(handled.map((List<BackgroundEvent> b) => b.length), <int>[
        100,
        50,
      ]);
      expect(events.calls, contains('setBackgroundHandles'));
      await LocateNow.clearBackgroundHandler();
    });
  });
}

final List<List<BackgroundEvent>> handled = <List<BackgroundEvent>>[];

Future<void> recordEvents(List<BackgroundEvent> events) async {
  handled.add(events);
}
