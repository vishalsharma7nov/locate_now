import 'package:flutter_test/flutter_test.dart';
import 'package:locate_now/locate_now.dart';

void main() {
  test('every failure code maps back to its reason', () {
    for (final LocationFailure f in LocationFailure.values) {
      expect(LocationFailure.fromCode(f.code), f);
    }
  });

  test('failure codes are unique', () {
    final Set<String> codes = LocationFailure.values.map((f) => f.code).toSet();
    expect(codes.length, LocationFailure.values.length);
  });

  test('unknown codes map to unknown', () {
    expect(LocationFailure.fromCode('SOMETHING_NEW'), LocationFailure.unknown);
    expect(LocationFailure.fromCode(''), LocationFailure.unknown);
  });

  test('each reason names the next step for the app', () {
    const Map<LocationFailure, LocationRecovery>
    expected = <LocationFailure, LocationRecovery>{
      LocationFailure.permissionDenied: LocationRecovery.requestPermission,
      LocationFailure.permissionDeniedForever: LocationRecovery.openAppSettings,
      LocationFailure.permissionRestricted: LocationRecovery.none,
      LocationFailure.backgroundPermissionDenied:
          LocationRecovery.requestPermission,
      LocationFailure.missingPermissionDeclaration:
          LocationRecovery.fixAppConfiguration,
      LocationFailure.serviceDisabled: LocationRecovery.enableLocationService,
      LocationFailure.timeout: LocationRecovery.retry,
      LocationFailure.locationUnavailable: LocationRecovery.retry,
      LocationFailure.sensorUnavailable: LocationRecovery.none,
      LocationFailure.backgroundNotAllowed: LocationRecovery.retry,
      LocationFailure.noActivity: LocationRecovery.retry,
      LocationFailure.requestInProgress: LocationRecovery.retry,
      LocationFailure.tooManyRequests: LocationRecovery.retry,
      LocationFailure.limitReached: LocationRecovery.reduceUsage,
      LocationFailure.unsupportedPlatform: LocationRecovery.none,
      LocationFailure.unknown: LocationRecovery.retry,
    };
    expect(expected.keys.toSet(), LocationFailure.values.toSet());
    expected.forEach((LocationFailure f, LocationRecovery r) {
      expect(f.recovery, r, reason: f.name);
    });
  });

  test('toString names the reason and message', () {
    const LocationException e = LocationException(
      LocationFailure.timeout,
      'No fix in 10 s.',
    );
    expect(e.toString(), 'LocationException(TIMEOUT: No fix in 10 s.)');
    expect(
      const LocationException(LocationFailure.unknown).toString(),
      'LocationException(UNKNOWN)',
    );
  });
}
