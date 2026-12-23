import 'package:flutter_test/flutter_test.dart';
import 'package:location_coordinates/location_coordinates.dart';
import 'package:location_coordinates/location_coordinates_pigeon.dart';
import 'package:location_coordinates/location_coordinates_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

/// Records the arguments of the last call and returns pre-set answers.
class FakePlatform
    with MockPlatformInterfaceMixin
    implements LocationCoordinatesPlatform {
  LocationPermission permission = LocationPermission.whileInUse;
  Position? position = _position;
  Object? lastArgs;

  @override
  Future<LocationPermission> checkPermission() async => permission;

  @override
  Future<LocationPermission> requestPermission({required bool always}) async {
    lastArgs = always;
    return permission;
  }

  @override
  Future<bool> isLocationServiceEnabled() async => true;

  @override
  Future<Position?> getLastKnownPosition() async => position;

  @override
  Future<Position?> getCurrentPosition(
    LocationAccuracy accuracy,
    Duration timeout,
  ) async {
    lastArgs = (accuracy, timeout);
    return position;
  }

  @override
  Stream<Position> getPositionStream(
    LocationAccuracy accuracy,
    double distanceFilterM,
    Duration interval,
  ) {
    lastArgs = (accuracy, distanceFilterM, interval);
    return Stream<Position>.value(position!);
  }

  @override
  Future<bool> openAppSettings() async => true;

  @override
  Future<bool> openLocationSettings() async => false;
}

final Position _position = Position(
  latitude: 28.6139,
  longitude: 77.2090,
  accuracyM: 5,
  timestampMs: 1766400000000,
  isMocked: false,
);

void main() {
  final LocationCoordinatesPlatform initial =
      LocationCoordinatesPlatform.instance;
  late FakePlatform fake;
  late LocationCoordinates location;

  setUp(() {
    fake = FakePlatform();
    LocationCoordinatesPlatform.instance = fake;
    location = LocationCoordinates();
  });

  test('PigeonLocationCoordinates is the default instance', () {
    expect(initial, isA<PigeonLocationCoordinates>());
  });

  test('checkPermission returns the platform value', () async {
    fake.permission = LocationPermission.deniedForever;
    expect(await location.checkPermission(), LocationPermission.deniedForever);
  });

  test('requestPermission defaults to while-in-use', () async {
    await location.requestPermission();
    expect(fake.lastArgs, false);
    await location.requestPermission(always: true);
    expect(fake.lastArgs, true);
  });

  test('getCurrentPosition passes defaults and returns coordinates', () async {
    final Position? p = await location.getCurrentPosition();
    expect(p?.latitude, 28.6139);
    expect(p?.longitude, 77.2090);
    expect(fake.lastArgs, (
      LocationAccuracy.high,
      LocationCoordinates.defaultTimeout,
    ));
  });

  test('getCurrentPosition rejects timeouts outside the allowed range', () {
    expect(
      () => location.getCurrentPosition(timeout: Duration.zero),
      throwsRangeError,
    );
    expect(
      () => location.getCurrentPosition(
        timeout: LocationCoordinates.maxTimeout + const Duration(seconds: 1),
      ),
      throwsRangeError,
    );
  });

  test('getLastKnownPosition may return null', () async {
    fake.position = null;
    expect(await location.getLastKnownPosition(), isNull);
  });

  test('getPositionStream passes settings and emits fixes', () async {
    final Position first = await location
        .getPositionStream(
          accuracy: LocationAccuracy.balanced,
          distanceFilterM: 25,
          interval: const Duration(seconds: 5),
        )
        .first;
    expect(first.accuracyM, 5);
    expect(fake.lastArgs, (
      LocationAccuracy.balanced,
      25.0,
      const Duration(seconds: 5),
    ));
  });

  test('getPositionStream rejects bad distance and interval', () {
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
        interval: const Duration(milliseconds: -1),
      ),
      throwsRangeError,
    );
  });

  test('settings helpers return the platform result', () async {
    expect(await location.openAppSettings(), isTrue);
    expect(await location.openLocationSettings(), isFalse);
  });

  test('Position.timestamp converts epoch milliseconds to UTC', () {
    expect(
      _position.timestamp,
      DateTime.fromMillisecondsSinceEpoch(1766400000000, isUtc: true),
    );
  });

  test('LocationPermission.isGranted is true only for granted values', () {
    expect(LocationPermission.whileInUse.isGranted, isTrue);
    expect(LocationPermission.always.isGranted, isTrue);
    expect(LocationPermission.denied.isGranted, isFalse);
    expect(LocationPermission.deniedForever.isGranted, isFalse);
    expect(LocationPermission.restricted.isGranted, isFalse);
  });
}
