import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:locate_now/locate_now.dart';

Position fix(
  double lat,
  double lon, {
  double accuracyM = 5,
  int timestampMs = 0,
  bool isMocked = false,
}) => Position(
  latitude: lat,
  longitude: lon,
  accuracyM: accuracyM,
  timestampMs: timestampMs,
  ageMs: 0,
  isMocked: isMocked,
  source: PositionSource.gps,
);

void main() {
  group('distance and bearing', () {
    test('one degree of latitude is about 111.2 km', () {
      expect(distanceBetween(0, 0, 1, 0), closeTo(111195, 1));
    });

    test('London to Paris matches the published great-circle distance', () {
      final double d = fix(51.5074, -0.1278).distanceTo(fix(48.8566, 2.3522));
      expect(d, closeTo(343556, 500)); // 0.15% of the haversine reference.
    });

    test('same point is 0 m away', () {
      expect(distanceBetween(28.6, 77.2, 28.6, 77.2), 0);
    });

    test('antimeridian is crossed the short way', () {
      expect(distanceBetween(0, 179.9, 0, -179.9), closeTo(22239, 1));
    });

    test('bearing points north, east, south and west', () {
      expect(bearingBetween(0, 0, 1, 0), closeTo(0, 1e-9));
      expect(bearingBetween(0, 0, 0, 1), closeTo(90, 1e-9));
      expect(bearingBetween(1, 0, 0, 0), closeTo(180, 1e-9));
      expect(fix(0, 1).bearingTo(fix(0, 0)), closeTo(270, 1e-9));
    });

    test('rejects coordinates out of range', () {
      expect(() => distanceBetween(91, 0, 0, 0), throwsRangeError);
      expect(() => bearingBetween(0, 181, 0, 0), throwsRangeError);
      expect(() => distanceBetween(double.nan, 0, 0, 0), throwsArgumentError);
    });
  });

  group('rounded', () {
    test('snaps to the grid and widens accuracy', () {
      final Position p = fix(28.61394, 77.20902, accuracyM: 4);
      final Position r = p.rounded(meters: 1000);
      expect(r.latitude, isNot(p.latitude));
      expect((r.latitude - p.latitude).abs(), lessThan(0.01));
      expect(r.accuracyM, 1000);
      // Two fixes in the same 1 km cell become identical.
      expect(
        fix(28.61395, 77.20903).rounded(meters: 1000).latitude,
        r.latitude,
      );
    });

    test('keeps accuracy when it is already worse than the grid', () {
      expect(fix(1, 1, accuracyM: 5000).rounded(meters: 100).accuracyM, 5000);
    });

    test('rejects a non-positive grid', () {
      expect(() => fix(0, 0).rounded(meters: 0), throwsRangeError);
    });
  });

  group('PositionFilter', () {
    Future<List<Position>> run(PositionFilter f, List<Position> input) =>
        Stream<Position>.fromIterable(input).transform(f).toList();

    test('drops inaccurate fixes', () async {
      final List<Position> out = await run(PositionFilter(maxAccuracyM: 50), [
        fix(0, 0, accuracyM: 10, timestampMs: 0),
        fix(0, 0, accuracyM: 500, timestampMs: 1000),
      ]);
      expect(out.length, 1);
    });

    test('drops a jump faster than maxSpeedMps, keeps normal movement', () {
      return run(PositionFilter(maxSpeedMps: 50), [
        fix(0, 0, timestampMs: 0),
        fix(0.01, 0, timestampMs: 1000), // 1.1 km in 1 s: a jump.
        fix(0.0001, 0, timestampMs: 2000), // 11 m in 2 s: walking.
      ]).then((List<Position> out) {
        expect(out.map((p) => p.timestampMs), <int>[0, 2000]);
      });
    });

    test('drops duplicates and fixes older than the last one', () async {
      final List<Position> out = await run(PositionFilter(), [
        fix(0, 0, timestampMs: 1000),
        fix(0, 0, timestampMs: 1000),
        fix(0, 0, timestampMs: 500),
      ]);
      expect(out.length, 1);
    });

    test('drops mocked fixes only when asked', () async {
      final List<Position> input = [fix(0, 0, isMocked: true)];
      expect(await run(PositionFilter(), input), hasLength(1));
      expect(await run(PositionFilter(dropMocked: true), input), isEmpty);
    });

    test('passes errors through', () async {
      final StreamController<Position> c = StreamController<Position>();
      final Future<void> check = expectLater(
        c.stream.transform(PositionFilter()),
        emitsInOrder(<Object>[emitsError(isA<LocationException>()), emitsDone]),
      );
      c.addError(const LocationException(LocationFailure.timeout));
      await c.close();
      await check;
    });

    test('rejects bad limits', () {
      expect(() => PositionFilter(maxAccuracyM: 0), throwsRangeError);
      expect(() => PositionFilter(maxSpeedMps: -1), throwsRangeError);
    });
  });
}
