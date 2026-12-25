import 'dart:async';
import 'dart:js_interop';

import 'package:flutter_web_plugins/flutter_web_plugins.dart';
import 'package:web/web.dart' as web;

import 'locate_now_platform_interface.dart';
import 'src/exceptions.dart';
import 'src/geo.dart';
import 'src/messages.g.dart';

/// Browser error codes of `GeolocationPositionError`.
const int _permissionDenied = 1;
const int _positionUnavailable = 2;
const int _timedOut = 3;

/// Time limit for the fix that triggers the browser permission prompt.
const Duration _promptFixTimeout = Duration(minutes: 2);

/// [LocateNowPlatform] for web, on the browser Geolocation API.
///
/// Needs a secure context (HTTPS or localhost). The browser decides accuracy;
/// background tracking, geofences, compass and visits are not available and
/// fail with [LocationFailure.unsupportedPlatform].
class LocateNowWeb extends LocateNowPlatform {
  /// Registers this class as the web implementation.
  static void registerWith(Registrar registrar) {
    LocateNowPlatform.instance = LocateNowWeb();
  }

  web.Geolocation get _geo => web.window.navigator.geolocation;

  void _checkSecure() {
    if (!web.window.isSecureContext) {
      throw const LocationException(
        LocationFailure.unsupportedPlatform,
        'Browsers allow location only on HTTPS or localhost.',
      );
    }
  }

  @override
  Future<LocationStatus> getStatus() async => _status(await _permissionState());

  @override
  Stream<LocationStatus> statusChanges() {
    late final StreamController<LocationStatus> controller;
    web.PermissionStatus? watched;
    controller = StreamController<LocationStatus>(
      onListen: () async {
        try {
          final web.PermissionStatus status = await _queryPermission();
          watched = status;
          controller.add(_status(status.state));
          status.onchange = ((web.Event _) {
            if (!controller.isClosed) controller.add(_status(status.state));
          }).toJS;
        } on LocationException catch (e, st) {
          controller.addError(e, st);
        }
      },
      onCancel: () {
        watched?.onchange = null;
        return controller.close();
      },
    );
    return controller.stream;
  }

  @override
  Future<LocationPermission> requestPermission({required bool always}) async {
    _checkSecure();
    // Browsers have no "ask" call: asking for a fix shows the prompt.
    try {
      await _fix(highAccuracy: false, timeout: _promptFixTimeout, maxAge: null);
    } on LocationException {
      // Denied, timed out or no signal: the prompt is over either way, and the
      // permission state read below says what the user chose.
    }
    return _permissionFrom(await _permissionState());
  }

  @override
  Future<bool> requestPrecise(String purposeKey) async =>
      (await _permissionState()) == 'granted';

  @override
  Future<bool> requestServiceEnable() async => true;

  @override
  Future<Position?> getLastKnownPosition() async {
    if (await _permissionState() != 'granted') {
      throw const LocationException(
        LocationFailure.permissionDenied,
        'Location permission not granted.',
      );
    }
    try {
      // Infinite maximum age with zero timeout answers from the cache only.
      return await _fix(
        highAccuracy: false,
        timeout: Duration.zero,
        maxAge: const Duration(days: 365),
      );
    } on LocationException catch (e) {
      if (e.reason == LocationFailure.timeout) return null;
      rethrow;
    }
  }

  @override
  Future<Position> getCurrentPosition(
    LocationAccuracy accuracy,
    Duration timeout, {
    Duration maxAge = Duration.zero,
    double? desiredAccuracyM,
  }) {
    _checkSecure();
    return _fix(
      highAccuracy: accuracy.index >= LocationAccuracy.high.index,
      timeout: timeout,
      maxAge: maxAge,
    );
  }

  @override
  Stream<Position> getPositionStream(StreamSettings settings) {
    if (settings.background || settings.mode != LocationMode.continuous) {
      return Stream<Position>.error(
        const LocationException(
          LocationFailure.unsupportedPlatform,
          'Browsers track only while the page is open, in continuous mode.',
        ),
      );
    }
    late final StreamController<Position> controller;
    int? watchId;
    Position? lastSent;
    controller = StreamController<Position>(
      onListen: () {
        try {
          _checkSecure();
        } on LocationException catch (e, st) {
          controller.addError(e, st);
          unawaited(controller.close());
          return;
        }
        watchId = _geo.watchPosition(
          ((web.GeolocationPosition p) {
            final Position? fix = _toPosition(p);
            if (fix == null) return;
            if (!_farEnough(lastSent, fix, settings.distanceFilterM)) return;
            lastSent = fix;
            controller.add(fix);
          }).toJS,
          ((web.GeolocationPositionError e) {
            controller.addError(_toException(e));
            // Permission loss is final; other errors are temporary.
            if (e.code == _permissionDenied) unawaited(controller.close());
          }).toJS,
          web.PositionOptions(
            enableHighAccuracy:
                settings.accuracy.index >= LocationAccuracy.high.index,
          ),
        );
      },
      onCancel: () {
        final int? id = watchId;
        if (id != null) _geo.clearWatch(id);
      },
    );
    return controller.stream;
  }

  static bool _farEnough(Position? last, Position fix, double filterM) {
    if (filterM <= 0 || last == null) return true;
    return distanceBetween(
          last.latitude,
          last.longitude,
          fix.latitude,
          fix.longitude,
        ) >=
        filterM;
  }

  @override
  Future<bool> openAppSettings() async => false;

  @override
  Future<bool> openLocationSettings() async => false;

  // ---- Helpers ----

  Future<Position> _fix({
    required bool highAccuracy,
    required Duration timeout,
    required Duration? maxAge,
  }) {
    final Completer<Position> done = Completer<Position>();
    _geo.getCurrentPosition(
      ((web.GeolocationPosition p) {
        final Position? fix = _toPosition(p);
        if (done.isCompleted) return;
        if (fix == null) {
          done.completeError(
            const LocationException(
              LocationFailure.locationUnavailable,
              'The browser returned an invalid fix.',
            ),
          );
        } else {
          done.complete(fix);
        }
      }).toJS,
      ((web.GeolocationPositionError e) {
        if (!done.isCompleted) done.completeError(_toException(e));
      }).toJS,
      web.PositionOptions(
        enableHighAccuracy: highAccuracy,
        timeout: timeout.inMilliseconds,
        maximumAge: maxAge?.inMilliseconds ?? 0,
      ),
    );
    return done.future;
  }

  Future<web.PermissionStatus> _queryPermission() async {
    try {
      final JSObject query =
          <String, String>{'name': 'geolocation'}.jsify()! as JSObject;
      return await web.window.navigator.permissions.query(query).toDart;
    } catch (e) {
      throw LocationException(
        LocationFailure.unsupportedPlatform,
        'This browser cannot report location permission: $e',
      );
    }
  }

  /// 'granted', 'denied' or 'prompt'; 'prompt' when the browser cannot tell.
  Future<String> _permissionState() async {
    try {
      return (await _queryPermission()).state;
    } on LocationException {
      return 'prompt';
    }
  }

  LocationStatus _status(String state) {
    final LocationPermission permission = _permissionFrom(state);
    final bool granted = permission == LocationPermission.whileInUse;
    return LocationStatus(
      permission: permission,
      precise: granted,
      serviceEnabled: true,
      playServicesAvailable: true,
      shouldShowRationale: false,
      backgroundDeclared: false,
      notificationsAllowed: true,
      batteryOptimized: false,
      locationButtonOnly: false,
    );
  }

  // A denied site permission is not asked again by the browser.
  static LocationPermission _permissionFrom(String state) => switch (state) {
    'granted' => LocationPermission.whileInUse,
    'denied' => LocationPermission.deniedForever,
    _ => LocationPermission.denied,
  };

  static Position? _toPosition(web.GeolocationPosition p) {
    final web.GeolocationCoordinates c = p.coords;
    if (!c.latitude.isFinite || !c.longitude.isFinite || !(c.accuracy >= 0)) {
      return null;
    }
    final int now = DateTime.now().millisecondsSinceEpoch;
    return Position(
      latitude: c.latitude,
      longitude: c.longitude,
      accuracyM: c.accuracy,
      // The browser reports height above the WGS84 ellipsoid, not sea level.
      ellipsoidalAltitudeM: c.altitude,
      altitudeAccuracyM: c.altitudeAccuracy,
      speedMps: c.speed,
      headingDeg: c.heading?.isNaN ?? true ? null : c.heading,
      timestampMs: p.timestamp,
      ageMs: (now - p.timestamp).clamp(0, 1 << 31),
      isMocked: false,
      source: PositionSource.unknown,
    );
  }

  static LocationException _toException(web.GeolocationPositionError e) =>
      switch (e.code) {
        _permissionDenied => LocationException(
          LocationFailure.permissionDeniedForever,
          e.message,
        ),
        _positionUnavailable => LocationException(
          LocationFailure.locationUnavailable,
          e.message,
        ),
        _timedOut => LocationException(LocationFailure.timeout, e.message),
        _ => LocationException(LocationFailure.unknown, e.message),
      };
}
