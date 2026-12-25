import 'dart:async';
import 'dart:math' as math;

import 'messages.g.dart';

/// Mean Earth radius in metres (IUGG), used by the great-circle formulas.
const double earthRadiusM = 6371008.8;

/// Metres per degree of latitude on the mean-radius sphere.
const double _metresPerDegree = earthRadiusM * math.pi / 180;

/// Great-circle distance in metres between two points (haversine on the mean
/// Earth radius). Within about 0.5% of the WGS84 ellipsoid distance; good for
/// tracking, geofence checks and "how far" labels, not for surveying.
///
/// Throws [ArgumentError] for NaN or infinite values and [RangeError] for
/// latitudes outside -90..90 or longitudes outside -180..180.
double distanceBetween(double lat1, double lon1, double lat2, double lon2) {
  _checkPoint(lat1, lon1);
  _checkPoint(lat2, lon2);
  final double p1 = _rad(lat1);
  final double p2 = _rad(lat2);
  final double dp = _rad(lat2 - lat1);
  final double dl = _rad(lon2 - lon1);
  final double a =
      math.pow(math.sin(dp / 2), 2) +
      math.cos(p1) * math.cos(p2) * math.pow(math.sin(dl / 2), 2);
  // min() guards against rounding pushing a just above 1.
  return 2 * earthRadiusM * math.asin(math.sqrt(math.min(1.0, a)));
}

/// Initial bearing from point 1 to point 2, degrees clockwise from true north,
/// 0 (inclusive) to 360 (exclusive). Same argument checks as [distanceBetween].
double bearingBetween(double lat1, double lon1, double lat2, double lon2) {
  _checkPoint(lat1, lon1);
  _checkPoint(lat2, lon2);
  final double p1 = _rad(lat1);
  final double p2 = _rad(lat2);
  final double dl = _rad(lon2 - lon1);
  final double y = math.sin(dl) * math.cos(p2);
  final double x =
      math.cos(p1) * math.sin(p2) - math.sin(p1) * math.cos(p2) * math.cos(dl);
  final double degrees = math.atan2(y, x) * 180 / math.pi;
  return (degrees + 360) % 360;
}

double _rad(double degrees) => degrees * math.pi / 180;

void _checkPoint(double lat, double lon) {
  if (!lat.isFinite || !lon.isFinite) {
    throw ArgumentError('Coordinates must be finite: ($lat, $lon)');
  }
  if (lat < -90 || lat > 90) {
    throw RangeError.range(lat.round(), -90, 90, 'lat');
  }
  if (lon < -180 || lon > 180) {
    throw RangeError.range(lon.round(), -180, 180, 'lon');
  }
}

/// Distance, bearing and privacy helpers on [Position].
extension PositionGeo on Position {
  /// Great-circle distance to [other] in metres; see [distanceBetween].
  double distanceTo(Position other) =>
      distanceBetween(latitude, longitude, other.latitude, other.longitude);

  /// Initial bearing to [other] in degrees; see [bearingBetween].
  double bearingTo(Position other) =>
      bearingBetween(latitude, longitude, other.latitude, other.longitude);

  /// A copy snapped to a grid of about [meters] (positive), for storing or
  /// sending approximate location only. All fixes in the same cell get the
  /// same coordinates; [Position.accuracyM] becomes at least [meters]. Other
  /// values are kept, so drop speed or altitude yourself if they are private.
  Position rounded({required double meters}) {
    if (!(meters > 0) || !meters.isFinite) {
      throw RangeError.value(meters.isFinite ? meters.round() : 0, 'meters');
    }
    final double latStep = meters / _metresPerDegree;
    final double lat = ((latitude / latStep).round() * latStep).clamp(-90, 90);
    // Longitude degrees shrink towards the poles; keep cells about square.
    final double cosLat = math.max(math.cos(_rad(lat)), 0.01);
    final double lonStep = latStep / cosLat;
    final double lon = ((longitude / lonStep).round() * lonStep).clamp(
      -180,
      180,
    );
    return Position(
      latitude: lat,
      longitude: lon,
      accuracyM: math.max(accuracyM, meters),
      altitudeM: altitudeM,
      ellipsoidalAltitudeM: ellipsoidalAltitudeM,
      altitudeAccuracyM: altitudeAccuracyM,
      speedMps: speedMps,
      speedAccuracyMps: speedAccuracyMps,
      headingDeg: headingDeg,
      headingAccuracyDeg: headingAccuracyDeg,
      timestampMs: timestampMs,
      ageMs: ageMs,
      isMocked: isMocked,
      source: source,
      satellites: satellites,
      floor: floor,
      visitArrivalMs: visitArrivalMs,
      visitDepartureMs: visitDepartureMs,
    );
  }
}

/// Drops bad fixes from a position stream: worse than [maxAccuracyM], older
/// than or equal in time to the last kept fix, implying a speed above
/// [maxSpeedMps] from the last kept fix (a GPS jump), and mocked fixes when
/// [dropMocked]. Errors pass through unchanged.
///
/// ```dart
/// location.getPositionStream().transform(PositionFilter(maxAccuracyM: 30))
/// ```
class PositionFilter extends StreamTransformerBase<Position, Position> {
  /// Creates a filter. [maxAccuracyM] (default 100 m) and [maxSpeedMps]
  /// (default 85 m/s, about 300 km/h) must be positive.
  PositionFilter({
    this.maxAccuracyM = 100,
    this.maxSpeedMps = 85,
    this.dropMocked = false,
  }) {
    if (!(maxAccuracyM > 0)) {
      throw RangeError.value(maxAccuracyM.round(), 'maxAccuracyM');
    }
    if (!(maxSpeedMps > 0)) {
      throw RangeError.value(maxSpeedMps.round(), 'maxSpeedMps');
    }
  }

  /// Largest accepted accuracy radius, metres.
  final double maxAccuracyM;

  /// Largest believable speed between two kept fixes, metres per second.
  final double maxSpeedMps;

  /// Drop fixes from mock providers or simulation.
  final bool dropMocked;

  @override
  Stream<Position> bind(Stream<Position> stream) {
    Position? last;
    return stream.where((Position fix) {
      if (!_keeps(last, fix)) return false;
      last = fix;
      return true;
    });
  }

  bool _keeps(Position? last, Position fix) {
    if (fix.accuracyM > maxAccuracyM) return false;
    if (dropMocked && fix.isMocked) return false;
    if (last == null) return true;
    final int dtMs = fix.timestampMs - last.timestampMs;
    if (dtMs <= 0) return false;
    final double speed = last.distanceTo(fix) / (dtMs / 1000);
    return speed <= maxSpeedMps;
  }
}
