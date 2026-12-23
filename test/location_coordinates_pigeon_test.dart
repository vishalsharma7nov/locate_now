import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:location_coordinates/location_coordinates.dart';
import 'package:location_coordinates/location_coordinates_pigeon.dart';
import 'package:location_coordinates/src/messages.g.dart';

/// Fake Pigeon host API: throws [error] when set, else returns pre-set values.
class FakeHostApi implements LocationCoordinatesHostApi {
  PlatformException? error;
  Object? lastArgs;
  final StreamController<Position> stream = StreamController<Position>();

  Future<T> _answer<T>(T value) async {
    final PlatformException? e = error;
    if (e != null) throw e;
    return value;
  }

  @override
  Future<LocationPermission> checkPermission() =>
      _answer(LocationPermission.always);

  @override
  Future<LocationPermission> requestPermission(bool always) {
    lastArgs = always;
    return _answer(LocationPermission.whileInUse);
  }

  @override
  Future<bool> isLocationServiceEnabled() => _answer(true);

  @override
  Future<Position?> getLastKnownPosition() => _answer(null);

  @override
  Future<Position?> getCurrentPosition(
    LocationAccuracy accuracy,
    int timeoutMs,
  ) {
    lastArgs = (accuracy, timeoutMs);
    return _answer(null);
  }

  @override
  Stream<Position> positionStream(
    LocationAccuracy accuracy,
    double distanceFilterM,
    int intervalMs,
  ) {
    lastArgs = (accuracy, distanceFilterM, intervalMs);
    return stream.stream;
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeHostApi api;
  late PigeonLocationCoordinates plugin;

  setUp(() {
    api = FakeHostApi();
    plugin = PigeonLocationCoordinates(api: api);
  });

  test('converts Durations to milliseconds for the host', () async {
    await plugin.getCurrentPosition(
      LocationAccuracy.best,
      const Duration(seconds: 3),
    );
    expect(api.lastArgs, (LocationAccuracy.best, 3000));
    plugin.getPositionStream(
      LocationAccuracy.low,
      10,
      const Duration(milliseconds: 1500),
    );
    expect(api.lastArgs, (LocationAccuracy.low, 10.0, 1500));
  });

  test('passes the always flag', () async {
    expect(
      await plugin.requestPermission(always: true),
      LocationPermission.whileInUse,
    );
    expect(api.lastArgs, true);
  });

  test('PERMISSION_DENIED becomes LocationPermissionDeniedException', () {
    api.error = PlatformException(code: 'PERMISSION_DENIED', message: 'no');
    expect(
      plugin.getLastKnownPosition(),
      throwsA(isA<LocationPermissionDeniedException>()),
    );
  });

  test('SERVICE_DISABLED becomes LocationServiceDisabledException', () {
    api.error = PlatformException(code: 'SERVICE_DISABLED');
    expect(
      plugin.getCurrentPosition(
        LocationAccuracy.high,
        const Duration(seconds: 1),
      ),
      throwsA(isA<LocationServiceDisabledException>()),
    );
  });

  test('other codes become LocationException with the code and message', () {
    api.error = PlatformException(code: 'NO_ACTIVITY', message: 'detached');
    expect(
      plugin.requestPermission(always: false),
      throwsA(
        isA<LocationException>()
            .having((LocationException e) => e.code, 'code', 'NO_ACTIVITY')
            .having((LocationException e) => e.message, 'message', 'detached'),
      ),
    );
  });

  test('stream errors are mapped too', () async {
    final Stream<Position> s = plugin.getPositionStream(
      LocationAccuracy.high,
      0,
      Duration.zero,
    );
    api.stream.addError(PlatformException(code: 'PERMISSION_DENIED'));
    await expectLater(s, emitsError(isA<LocationPermissionDeniedException>()));
  });
}
