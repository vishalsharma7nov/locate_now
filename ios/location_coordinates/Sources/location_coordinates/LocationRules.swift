import CoreLocation

/// Permission seen by Dart. iOS never shows the dialog again after a denial, so
/// `.denied` maps to `deniedForever`. iOS also reports `.denied` when Location
/// Services are off for the whole device.
func permission(from status: CLAuthorizationStatus) -> LocationPermission {
  switch status {
  case .authorizedAlways: return .always
  case .authorizedWhenInUse: return .whileInUse
  case .restricted: return .restricted
  case .denied: return .deniedForever
  case .notDetermined: return .denied
  @unknown default: return .denied
  }
}

extension LocationAccuracy {
  /// Core Location desired accuracy for this level.
  var coreLocation: CLLocationAccuracy {
    switch self {
    case .lowest: return kCLLocationAccuracyThreeKilometers
    case .low: return kCLLocationAccuracyKilometer
    case .balanced: return kCLLocationAccuracyHundredMeters
    case .high: return kCLLocationAccuracyNearestTenMeters
    case .best: return kCLLocationAccuracyBest
    }
  }
}

extension CLLocation {
  /// Bridge value for this fix, or nil when the fix has no valid coordinates.
  /// Core Location marks unmeasured values with a negative accuracy or value.
  var position: Position? {
    guard horizontalAccuracy >= 0, CLLocationCoordinate2DIsValid(coordinate) else { return nil }
    let hasAltitude = verticalAccuracy >= 0
    return Position(
      latitude: coordinate.latitude,
      longitude: coordinate.longitude,
      accuracyM: horizontalAccuracy,
      altitudeM: hasAltitude ? altitude : nil,
      altitudeAccuracyM: hasAltitude ? verticalAccuracy : nil,
      speedMps: speed >= 0 ? speed : nil,
      speedAccuracyMps: speedAccuracy >= 0 ? speedAccuracy : nil,
      headingDeg: course >= 0 ? course : nil,
      headingAccuracyDeg: courseAccuracy >= 0 ? courseAccuracy : nil,
      timestampMs: Int64((timestamp.timeIntervalSince1970 * 1000).rounded()),
      isMocked: sourceInformation?.isSimulatedBySoftware ?? false
    )
  }
}

/// Bridge errors, with the codes the Dart side maps to typed exceptions.
enum LocationError {
  static let permissionDenied = PigeonError(
    code: "PERMISSION_DENIED", message: "Location permission not granted.", details: nil)
  static let serviceDisabled = PigeonError(
    code: "SERVICE_DISABLED", message: "Location Services are turned off.", details: nil)

  static func failed(_ error: Error) -> PigeonError {
    PigeonError(code: "LOCATION_ERROR", message: error.localizedDescription, details: nil)
  }
}
