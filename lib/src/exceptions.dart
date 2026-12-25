/// What the app should do next after a [LocationFailure].
enum LocationRecovery {
  /// Call `requestPermission` (show your own explanation first when
  /// `LocationStatus.shouldShowRationale` is true).
  requestPermission,

  /// The system will not ask again: call `openAppSettings`.
  openAppSettings,

  /// Call `requestServiceEnable` (Android dialog) or `openLocationSettings`.
  enableLocationService,

  /// A developer error: add the missing manifest or Info.plist entry.
  fixAppConfiguration,

  /// Temporary: try again later, or when the app is in the foreground.
  retry,

  /// A limit was reached (for example geofences): remove an old one first.
  reduceUsage,

  /// Nothing the app or user can do on this device.
  none,
}

/// Why location could not be fetched. [code] is the code sent by native code.
enum LocationFailure {
  /// Permission not granted; asking again may show the dialog.
  permissionDenied('PERMISSION_DENIED', LocationRecovery.requestPermission),

  /// Permission denied and the system will not ask again.
  permissionDeniedForever(
    'PERMISSION_DENIED_FOREVER',
    LocationRecovery.openAppSettings,
  ),

  /// iOS and macOS: blocked by parental controls or device management.
  permissionRestricted('PERMISSION_RESTRICTED', LocationRecovery.none),

  /// The feature needs "Allow all the time" / "Always" (geofencing). Call
  /// `requestPermission(always: true)` after explaining why.
  backgroundPermissionDenied(
    'BACKGROUND_PERMISSION_DENIED',
    LocationRecovery.requestPermission,
  ),

  /// The app lacks a required manifest permission, Info.plist key or service
  /// declaration. The message names what is missing.
  missingPermissionDeclaration(
    'MISSING_PERMISSION_DECLARATION',
    LocationRecovery.fixAppConfiguration,
  ),

  /// The device location switch is off.
  serviceDisabled('SERVICE_DISABLED', LocationRecovery.enableLocationService),

  /// No fix, or no answer from the device, within the time limit.
  timeout('TIMEOUT', LocationRecovery.retry),

  /// The device could not compute a fix (no signal, provider error).
  locationUnavailable('LOCATION_UNAVAILABLE', LocationRecovery.retry),

  /// The device has no compass or the sensor failed.
  sensorUnavailable('SENSOR_UNAVAILABLE', LocationRecovery.none),

  /// Background tracking could not start, e.g. Android refuses to start the
  /// foreground service while the app is in the background.
  backgroundNotAllowed('BACKGROUND_NOT_ALLOWED', LocationRecovery.retry),

  /// Android: no visible activity to show a dialog.
  noActivity('NO_ACTIVITY', LocationRecovery.retry),

  /// Another permission or settings dialog is already open.
  requestInProgress('REQUEST_IN_PROGRESS', LocationRecovery.retry),

  /// Too many location requests are running at once.
  tooManyRequests('TOO_MANY_REQUESTS', LocationRecovery.retry),

  /// A system limit was reached: at most 100 geofences on Android, 20 on
  /// iOS and macOS.
  limitReached('LIMIT_REACHED', LocationRecovery.reduceUsage),

  /// This platform, OS version or device does not support the feature (for
  /// example geofencing before iOS 17, visits outside iOS, or anything on
  /// Windows and Linux). The message says what is missing.
  unsupportedPlatform('UNSUPPORTED_PLATFORM', LocationRecovery.none),

  /// Anything else; the message has details.
  unknown('UNKNOWN', LocationRecovery.retry);

  const LocationFailure(this.code, this.recovery);

  /// Code used by native code for this reason.
  final String code;

  /// What the app should do next.
  final LocationRecovery recovery;

  /// Reason for a native [code]; [unknown] for codes this version does not know.
  static LocationFailure fromCode(String code) {
    for (final LocationFailure failure in values) {
      if (failure.code == code) return failure;
    }
    return unknown;
  }
}

/// The only error type thrown by this package (besides argument errors).
class LocationException implements Exception {
  /// Creates an error for [reason] with an optional developer-facing [message].
  const LocationException(this.reason, [this.message]);

  /// Why it failed. Switch on it to decide what to show the user.
  final LocationFailure reason;

  /// Detail for logs, in English. Do not show it to users as is.
  final String? message;

  @override
  String toString() =>
      'LocationException(${reason.code}${message == null ? '' : ': $message'})';
}
