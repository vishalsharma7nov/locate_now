import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'location_coordinates_platform_interface.dart';
import 'src/exceptions.dart';
import 'src/messages.g.dart';

/// [LocationCoordinatesPlatform] for Android and iOS, over the Pigeon bridge.
///
/// Turns native `PlatformException`s into [LocationException] subtypes.
class PigeonLocationCoordinates extends LocationCoordinatesPlatform {
  /// Creates a new plugin implementation instance. [api] is for tests.
  PigeonLocationCoordinates({
    @visibleForTesting LocationCoordinatesHostApi? api,
  }) : _hostApi = api ?? LocationCoordinatesHostApi();

  final LocationCoordinatesHostApi _hostApi;

  @override
  Future<LocationPermission> checkPermission() =>
      _mapErrors(_hostApi.checkPermission());

  @override
  Future<LocationPermission> requestPermission({required bool always}) =>
      _mapErrors(_hostApi.requestPermission(always));

  @override
  Future<bool> isLocationServiceEnabled() =>
      _mapErrors(_hostApi.isLocationServiceEnabled());

  @override
  Future<Position?> getLastKnownPosition() =>
      _mapErrors(_hostApi.getLastKnownPosition());

  @override
  Future<Position?> getCurrentPosition(
    LocationAccuracy accuracy,
    Duration timeout,
  ) =>
      _mapErrors(_hostApi.getCurrentPosition(accuracy, timeout.inMilliseconds));

  @override
  Stream<Position> getPositionStream(
    LocationAccuracy accuracy,
    double distanceFilterM,
    Duration interval,
  ) {
    return _hostApi
        .positionStream(accuracy, distanceFilterM, interval.inMilliseconds)
        .transform(
          StreamTransformer<Position, Position>.fromHandlers(
            handleError: (Object e, StackTrace st, EventSink<Position> sink) =>
                sink.addError(_toLocationError(e), st),
          ),
        );
  }

  @override
  Future<bool> openAppSettings() => _mapErrors(_hostApi.openAppSettings());

  @override
  Future<bool> openLocationSettings() =>
      _mapErrors(_hostApi.openLocationSettings());
}

Future<T> _mapErrors<T>(Future<T> call) async {
  try {
    return await call;
  } on PlatformException catch (e, st) {
    Error.throwWithStackTrace(_toLocationError(e), st);
  }
}

/// Maps native error codes to typed exceptions; other errors pass through.
Object _toLocationError(Object error) {
  if (error is! PlatformException) return error;
  return switch (error.code) {
    'PERMISSION_DENIED' => LocationPermissionDeniedException(error.message),
    'SERVICE_DISABLED' => LocationServiceDisabledException(error.message),
    _ => LocationException(error.code, error.message),
  };
}
