import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:locate_now/locate_now.dart';

/// Runs on a device or simulator. The coordinate tests need location granted
/// beforehand (see example/README.md); without it they check the failure.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  final LocateNow location = LocateNow();

  testWidgets('status answers without prompting', (_) async {
    final LocationStatus status = await location.getStatus();
    expect(LocationPermission.values, contains(status.permission));
    expect(await location.statusChanges.first, status);
  });

  testWidgets('getCurrentPosition gives coordinates or a reason', (_) async {
    final LocationStatus status = await location.getStatus();
    final LocationFailure? blocker = status.blocker;
    if (blocker != null) {
      await expectLater(
        location.getCurrentPosition(),
        throwsA(
          isA<LocationException>().having(
            (LocationException e) => e.reason,
            'reason',
            blocker,
          ),
        ),
      );
      return;
    }
    final Position p = await location.getCurrentPosition(
      timeout: const Duration(seconds: 30),
    );
    expect(p.latitude, inInclusiveRange(-90, 90));
    expect(p.longitude, inInclusiveRange(-180, 180));
    expect(p.accuracyM, greaterThanOrEqualTo(0));
    expect(p.ageMs, greaterThanOrEqualTo(0));
  });

  testWidgets('a stream delivers fixes when allowed', (_) async {
    final LocationStatus status = await location.getStatus();
    if (!status.canGetLocation) {
      markTestSkipped('Location not allowed: ${status.blocker}');
      return;
    }
    final Position p = await location.getPositionStream().first.timeout(
      const Duration(seconds: 30),
    );
    expect(p.latitude, inInclusiveRange(-90, 90));
  });

  testWidgets('background stream needs the app declarations', (_) async {
    final LocationStatus status = await location.getStatus();
    if (!status.canGetLocation) {
      markTestSkipped('Location not allowed: ${status.blocker}');
      return;
    }
    // The example app declares background support, so it must start.
    expect(status.backgroundDeclared, isTrue);
    final Position p = await location
        .getPositionStream(background: true)
        .first
        .timeout(const Duration(seconds: 30));
    expect(p.longitude, inInclusiveRange(-180, 180));
  });

  testWidgets('more than the request cap fails with tooManyRequests', (
    _,
  ) async {
    if (!(await location.getStatus()).canGetLocation) {
      markTestSkipped('Location not allowed.');
      return;
    }
    // Handle every future at once so rejected ones are not unhandled errors.
    final List<Object> results = await Future.wait(
      List<Future<Object>>.generate(
        12,
        (_) => location
            .getCurrentPosition(timeout: const Duration(seconds: 30))
            .then<Object>((Position p) => p, onError: (Object e) => e),
      ),
    );
    final Iterable<LocationFailure> reasons = results
        .whereType<LocationException>()
        .map((LocationException e) => e.reason);
    expect(reasons, contains(LocationFailure.tooManyRequests));
    expect(results.whereType<Position>(), isNotEmpty);
  });

  testWidgets('maxAge reuses a recent fix', (_) async {
    if (!(await location.getStatus()).canGetLocation) {
      markTestSkipped('Location not allowed.');
      return;
    }
    await location.getCurrentPosition(timeout: const Duration(seconds: 30));
    final Position cached = await location.getCurrentPosition(
      maxAge: const Duration(minutes: 5),
      timeout: const Duration(seconds: 30),
    );
    expect(cached.age, lessThanOrEqualTo(const Duration(minutes: 5)));
  });

  testWidgets('the compass gives a heading or says why not', (_) async {
    try {
      final Heading h = await location.getHeadingStream().first.timeout(
        const Duration(seconds: 10),
      );
      expect(h.magneticHeadingDeg, inInclusiveRange(0, 360));
    } on LocationException catch (e) {
      expect(e.reason, LocationFailure.sensorUnavailable);
    } on TimeoutException {
      // Emulators often have a rotation sensor that never moves.
      markTestSkipped('No heading change within 10 s.');
    }
  });

  testWidgets('geofences add and remove, or give the reason', (_) async {
    final Geofence fence = Geofence(
      id: 'integration',
      latitude: 28.6139,
      longitude: 77.2090,
      radiusM: 200,
      notifyOnEntry: true,
      notifyOnExit: true,
    );
    try {
      await location.addGeofence(fence);
    } on LocationException catch (e) {
      expect(<LocationFailure>[
        LocationFailure.backgroundPermissionDenied,
        LocationFailure.permissionDenied,
        LocationFailure.unsupportedPlatform,
      ], contains(e.reason));
      return;
    }
    expect(
      (await location.getGeofences()).map((Geofence g) => g.id),
      contains('integration'),
    );
    await location.removeGeofence('integration');
    expect(await location.getGeofences(), isEmpty);
  });

  testWidgets('background tracking starts and stops', (_) async {
    if (!(await location.getStatus()).canGetLocation) {
      markTestSkipped('Location not allowed.');
      return;
    }
    await location.startBackgroundTracking();
    expect(await location.isBackgroundTracking(), isTrue);
    await location.stopBackgroundTracking();
    expect(await location.isBackgroundTracking(), isFalse);
  });

  testWidgets('background fixes reach the registered handler', (_) async {
    if (!(await location.getStatus()).canGetLocation) {
      markTestSkipped('Location not allowed.');
      return;
    }
    received.clear();
    await LocateNow.registerBackgroundHandler(collectEvents);
    await location.startBackgroundTracking(
      interval: const Duration(seconds: 1),
    );
    try {
      // Bounded wait: 30 checks of 1 s. Events from earlier tests (a geofence
      // entry) may arrive first, so wait for a fix.
      for (int i = 0; i < 30 && !received.any(_isFix); i++) {
        await Future<void>.delayed(const Duration(seconds: 1));
      }
    } finally {
      await location.stopBackgroundTracking();
      await LocateNow.clearBackgroundHandler();
    }
    expect(received.where(_isFix), isNotEmpty);
  });
}

bool _isFix(BackgroundEvent e) => e.position != null;

final List<BackgroundEvent> received = <BackgroundEvent>[];

@pragma('vm:entry-point')
Future<void> collectEvents(List<BackgroundEvent> events) async {
  received.addAll(events);
}
