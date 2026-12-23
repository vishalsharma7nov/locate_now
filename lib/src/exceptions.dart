/// Base error for location calls. [code] is the native error code, for example
/// `NO_ACTIVITY`, `PERMISSION_REQUEST_IN_PROGRESS` or `LOCATION_ERROR`.
class LocationException implements Exception {
  /// Creates an error with a native [code] and an optional [message].
  const LocationException(this.code, [this.message]);

  /// Native error code.
  final String code;

  /// Human-readable detail from the device, may be null.
  final String? message;

  @override
  String toString() =>
      '$runtimeType($code${message == null ? '' : ': $message'})';
}

/// The user has not allowed location access. Call `requestPermission`, or
/// `openAppSettings` when the permission is `deniedForever`.
class LocationPermissionDeniedException extends LocationException {
  /// Creates the error with an optional [message].
  const LocationPermissionDeniedException([String? message])
    : super('PERMISSION_DENIED', message);
}

/// The device location switch is off. Call `openLocationSettings`.
class LocationServiceDisabledException extends LocationException {
  /// Creates the error with an optional [message].
  const LocationServiceDisabledException([String? message])
    : super('SERVICE_DISABLED', message);
}
