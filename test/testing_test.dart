import 'package:flutter_test/flutter_test.dart';
import 'package:locate_now/locate_now.dart';
import 'package:locate_now/testing.dart';

const String gpx = '''
<?xml version="1.0"?>
<gpx version="1.1" creator="test"><trk><trkseg>
  <trkpt lat="28.6139" lon="77.2090"><ele>216</ele><time>2026-01-01T10:00:00Z</time></trkpt>
  <trkpt lon="77.2100" lat="28.6149"><time>2026-01-01T10:00:10Z</time></trkpt>
  <trkpt lat="28.6159" lon="77.2110"/>
</trkseg></trk></gpx>
''';

void main() {
  test('parseGpx reads points, elevation and time in order', () {
    final List<Position> points = parseGpx(gpx);
    expect(points, hasLength(3));
    expect(points.first.latitude, 28.6139);
    expect(points.first.ellipsoidalAltitudeM, 216);
    expect(points[1].longitude, 77.2100); // Attribute order does not matter.
    expect(points[1].timestampMs - points[0].timestampMs, 10000);
    // A point without time follows the previous one by one second.
    expect(points[2].timestampMs - points[1].timestampMs, 1000);
  });

  test('parseGpx rejects files without track points', () {
    expect(() => parseGpx('<gpx></gpx>'), throwsFormatException);
  });

  test('replay emits the track through the public API', () async {
    final FakeLocateNowPlatform fake = FakeLocateNowPlatform();
    fake.replayGpx(gpx, speed: 1000);
    LocateNowPlatform.instance = fake;
    final List<Position> got = await LocateNow()
        .getPositionStream()
        .take(3)
        .toList();
    expect(got.map((p) => p.latitude), <double>[28.6139, 28.6149, 28.6159]);
  });

  test('fake status drives blocker and errors', () async {
    final FakeLocateNowPlatform fake = FakeLocateNowPlatform()
      ..status = FakeLocateNowPlatform.deniedStatus();
    LocateNowPlatform.instance = fake;
    final LocateNow location = LocateNow();
    expect(
      (await location.getStatus()).blocker,
      LocationFailure.permissionDenied,
    );
    await expectLater(
      location.getCurrentPosition(),
      throwsA(
        isA<LocationException>().having(
          (e) => e.reason,
          'reason',
          LocationFailure.permissionDenied,
        ),
      ),
    );
    fake.status = FakeLocateNowPlatform.grantedStatus();
    fake.currentPosition = parseGpx(gpx).first;
    expect((await location.getCurrentPosition()).latitude, 28.6139);
    expect(fake.calls, contains('getCurrentPosition'));
  });

  test('fake background tracking follows permission', () async {
    final FakeLocateNowPlatform fake = FakeLocateNowPlatform();
    LocateNowPlatform.instance = fake;
    final LocateNow location = LocateNow();
    await location.startBackgroundTracking();
    expect(await location.isBackgroundTracking(), isTrue);
    await location.stopBackgroundTracking();
    expect(await location.isBackgroundTracking(), isFalse);
    fake.status = FakeLocateNowPlatform.deniedStatus();
    await expectLater(
      location.startBackgroundTracking(),
      throwsA(isA<LocationException>()),
    );
  });

  test('fake requests, settings and geofences are recorded', () async {
    final FakeLocateNowPlatform fake = FakeLocateNowPlatform()
      ..status = FakeLocateNowPlatform.deniedStatus()
      ..permissionAfterRequest = LocationPermission.whileInUse;
    LocateNowPlatform.instance = fake;
    final LocateNow location = LocateNow();
    expect(await location.requestPermission(), LocationPermission.whileInUse);
    expect(
      (await location.getStatus()).permission,
      LocationPermission.whileInUse,
    );
    // Precision stays as the status says (the denied status is approximate).
    expect(await location.requestPrecise(purposeKey: 'Navigation'), isFalse);
    expect(await location.requestServiceEnable(), isTrue);
    expect(await location.openAppSettings(), isTrue);
    expect(await location.openLocationSettings(), isTrue);
    await location.addGeofence(
      Geofence(
        id: 'a',
        latitude: 1,
        longitude: 2,
        radiusM: 50,
        notifyOnEntry: true,
        notifyOnExit: true,
      ),
    );
    expect((await location.getGeofences()).single.id, 'a');
    await location.removeGeofence('a');
    expect(await location.getGeofences(), isEmpty);
    expect(
      fake.calls,
      containsAll(<String>[
        'requestPermission',
        'addGeofence',
        'removeGeofence',
      ]),
    );
  });

  test('fake blocks fixes with the matching reason', () async {
    final FakeLocateNowPlatform fake = FakeLocateNowPlatform();
    LocateNowPlatform.instance = fake;
    final LocateNow location = LocateNow();
    final Map<LocationStatus, LocationFailure> cases =
        <LocationStatus, LocationFailure>{
          _with(LocationPermission.deniedForever):
              LocationFailure.permissionDeniedForever,
          _with(LocationPermission.restricted):
              LocationFailure.permissionRestricted,
          _with(LocationPermission.whileInUse, serviceEnabled: false):
              LocationFailure.serviceDisabled,
        };
    for (final MapEntry<LocationStatus, LocationFailure> c in cases.entries) {
      fake.status = c.key;
      await expectLater(
        location.getCurrentPosition(),
        throwsA(
          isA<LocationException>().having(
            (LocationException e) => e.reason,
            'reason',
            c.value,
          ),
        ),
      );
    }
    // The last known fix is still readable with the location switch off.
    fake.currentPosition = null;
    expect(await location.getLastKnownPosition(), isNull);
    fake.status = _with(LocationPermission.deniedForever);
    await expectLater(
      location.getLastKnownPosition(),
      throwsA(isA<LocationException>()),
    );
    expect(
      () => fake.replayGpx('<trkpt lat="1" lon="2"/>', speed: 0),
      throwsRangeError,
    );
  });
}

LocationStatus _with(
  LocationPermission permission, {
  bool serviceEnabled = true,
}) => LocationStatus(
  permission: permission,
  precise: true,
  serviceEnabled: serviceEnabled,
  playServicesAvailable: true,
  shouldShowRationale: false,
  backgroundDeclared: true,
  notificationsAllowed: true,
  batteryOptimized: false,
  locationButtonOnly: false,
);
