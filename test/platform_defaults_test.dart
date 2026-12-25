import 'package:flutter_test/flutter_test.dart';
import 'package:locate_now/locate_now.dart';

/// A platform that implements only the required methods, like a new
/// third-party platform would at first.
class MinimalPlatform extends LocateNowPlatform {
  @override
  Future<LocationStatus> getStatus() => throw UnimplementedError();
  @override
  Stream<LocationStatus> statusChanges() =>
      const Stream<LocationStatus>.empty();
  @override
  Future<LocationPermission> requestPermission({required bool always}) =>
      throw UnimplementedError();
  @override
  Future<bool> requestPrecise(String purposeKey) => throw UnimplementedError();
  @override
  Future<bool> requestServiceEnable() => throw UnimplementedError();
  @override
  Future<Position?> getLastKnownPosition() => throw UnimplementedError();
  @override
  Future<Position> getCurrentPosition(
    LocationAccuracy accuracy,
    Duration timeout, {
    Duration maxAge = Duration.zero,
    double? desiredAccuracyM,
  }) => throw UnimplementedError();
  @override
  Stream<Position> getPositionStream(StreamSettings settings) =>
      const Stream<Position>.empty();
  @override
  Future<bool> openAppSettings() async => false;
  @override
  Future<bool> openLocationSettings() async => false;
}

Matcher get _unsupported => throwsA(
  isA<LocationException>().having(
    (LocationException e) => e.reason,
    'reason',
    LocationFailure.unsupportedPlatform,
  ),
);

void main() {
  final MinimalPlatform p = MinimalPlatform();
  final StreamSettings settings = StreamSettings(
    accuracy: LocationAccuracy.high,
    distanceFilterM: 0,
    intervalMs: 0,
    maxUpdateDelayMs: 0,
    background: true,
    activityType: ActivityType.other,
    pauseAutomatically: false,
    mode: LocationMode.continuous,
  );

  test('optional features fail with unsupportedPlatform', () {
    expect(p.startBackgroundTracking(settings), _unsupported);
    expect(
      p.addGeofence(
        Geofence(
          id: 'a',
          latitude: 0,
          longitude: 0,
          radiusM: 100,
          notifyOnEntry: true,
          notifyOnExit: true,
        ),
      ),
      _unsupported,
    );
    expect(p.setBackgroundHandles(1, 2), _unsupported);
    expect(p.getHeadingStream(0).first, _unsupported);
  });

  test('harmless calls have safe defaults', () async {
    expect(await p.requestNotificationPermission(), isTrue);
    expect(await p.isBackgroundTracking(), isFalse);
    expect(await p.getGeofences(), isEmpty);
    expect(await p.getHandlerHandle(), 0);
    expect(await p.takeBackgroundEvents(10), isEmpty);
    expect(await p.backgroundEventSignals().isEmpty, isTrue);
    expect(await p.openBatteryOptimizationSettings(), isFalse);
    await p.stopBackgroundTracking();
    await p.removeGeofence('a');
    await p.backgroundHandled();
    await p.setDebugLogging(true);
  });
}
