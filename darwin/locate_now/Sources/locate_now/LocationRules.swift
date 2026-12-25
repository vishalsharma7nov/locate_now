import CoreLocation
import os

/// Most location requests (fixes, streams, status and heading streams) running at once.
let maxActiveRequests = 8

/// Core Location monitors at most 20 conditions per app.
let maxGeofences = 20

/// Largest geofence radius accepted, metres.
let maxGeofenceRadiusM = 100_000.0

/// Background events kept on the device before the oldest are dropped.
let maxQueuedEvents = 1000

/// Most events handed to Dart in one call.
let maxEventsPerTake = 500

/// Heading accuracy (degrees) above which the compass counts as needing calibration.
let calibrationThresholdDeg = 25.0

/// Error codes; must match `LocationFailure.code` in lib/src/exceptions.dart.
enum Codes {
  static let permissionDenied = "PERMISSION_DENIED"
  static let permissionDeniedForever = "PERMISSION_DENIED_FOREVER"
  static let permissionRestricted = "PERMISSION_RESTRICTED"
  static let backgroundPermissionDenied = "BACKGROUND_PERMISSION_DENIED"
  static let missingPermissionDeclaration = "MISSING_PERMISSION_DECLARATION"
  static let serviceDisabled = "SERVICE_DISABLED"
  static let timeout = "TIMEOUT"
  static let locationUnavailable = "LOCATION_UNAVAILABLE"
  static let sensorUnavailable = "SENSOR_UNAVAILABLE"
  static let requestInProgress = "REQUEST_IN_PROGRESS"
  static let tooManyRequests = "TOO_MANY_REQUESTS"
  static let limitReached = "LIMIT_REACHED"
  static let unsupportedPlatform = "UNSUPPORTED_PLATFORM"
}

/// Error that reaches Dart as a `LocationException` with [code].
func failure(_ code: String, _ message: String) -> PigeonError {
  PigeonError(code: code, message: message, details: nil)
}

/// Debug log switched on from Dart. Never logs coordinates.
enum DebugLog {
  private static let logger = Logger(subsystem: "locate_now", category: "plugin")
  // Written and read on the main thread only.
  nonisolated(unsafe) static var enabled = false

  static func d(_ message: String) {
    guard enabled else { return }
    logger.debug("\(message, privacy: .public)")
  }
}

/// Human-readable reason for each readiness code.
func readinessMessage(_ code: String) -> String {
  switch code {
  case Codes.permissionDeniedForever: return "Location access was denied; it can only be changed in Settings."
  case Codes.permissionRestricted: return "Location access is restricted on this device."
  case Codes.serviceDisabled: return "Location Services are turned off."
  default: return "Location permission not granted."
  }
}

/// Permission seen by Dart. Apple never shows the dialog again after a denial,
/// so `.denied` maps to `deniedForever`.
func permission(from status: CLAuthorizationStatus) -> LocationPermission {
  switch status {
  case .authorizedAlways: return .always
  #if os(iOS)
    case .authorizedWhenInUse: return .whileInUse
  #endif
  case .restricted: return .restricted
  case .denied: return .deniedForever
  case .notDetermined: return .denied
  @unknown default: return .denied
  }
}

func isAuthorized(_ status: CLAuthorizationStatus) -> Bool {
  #if os(iOS)
    return status == .authorizedWhenInUse || status == .authorizedAlways
  #else
    return status == .authorizedAlways
  #endif
}

/// Status for Dart. Android-only fields have fixed values here.
func makeStatus(
  _ status: CLAuthorizationStatus, _ accuracy: CLAccuracyAuthorization, servicesEnabled: Bool,
  backgroundDeclared: Bool, lowPowerMode: Bool
) -> LocationStatus {
  LocationStatus(
    permission: permission(from: status),
    precise: isAuthorized(status) && accuracy == .fullAccuracy,
    serviceEnabled: servicesEnabled,
    playServicesAvailable: true,
    shouldShowRationale: false,
    backgroundDeclared: backgroundDeclared,
    notificationsAllowed: true,
    batteryOptimized: lowPowerMode,
    locationButtonOnly: false)
}

/// Code of the first thing that blocks a fix, or nil when a fix can be fetched.
/// Apple reports `.denied` for all apps while Location Services are off, so the
/// switch is checked before calling a denial permanent.
func readinessError(_ status: CLAuthorizationStatus, servicesEnabled: Bool, requireService: Bool) -> String? {
  if isAuthorized(status) { return requireService && !servicesEnabled ? Codes.serviceDisabled : nil }
  switch status {
  case .denied: return servicesEnabled ? Codes.permissionDeniedForever : Codes.serviceDisabled
  case .restricted: return Codes.permissionRestricted
  default: return Codes.permissionDenied
  }
}

/// Null when [geofence] is valid, else why not.
func geofenceProblem(_ geofence: Geofence) -> String? {
  if geofence.id.isEmpty { return "id must not be empty" }
  let center = CLLocationCoordinate2D(latitude: geofence.latitude, longitude: geofence.longitude)
  if !CLLocationCoordinate2DIsValid(center) { return "coordinates out of range" }
  if !(geofence.radiusM > 0 && geofence.radiusM <= maxGeofenceRadiusM) { return "radiusM must be in (0, 100000]" }
  if !geofence.notifyOnEntry && !geofence.notifyOnExit { return "notifyOnEntry or notifyOnExit must be true" }
  return nil
}

/// The more accurate of two fixes; [candidate] wins ties because it is newer.
func moreAccurate(_ best: Position?, _ candidate: Position) -> Position {
  guard let best else { return candidate }
  return candidate.accuracyM <= best.accuracyM ? candidate : best
}

// MARK: Info.plist checks (Apple ignores a request silently when a key is missing)

private let whenInUseKey = "NSLocationWhenInUseUsageDescription"
private let alwaysKey = "NSLocationAlwaysAndWhenInUseUsageDescription"
private let macUsageKey = "NSLocationUsageDescription"

/// The purpose-string key the request needs but Info.plist lacks, or nil.
func missingUsageKey(always: Bool, info: [String: Any], macOS: Bool) -> String? {
  if macOS {
    // macOS reads either key; NSLocationUsageDescription is the documented one.
    let present = [macUsageKey, whenInUseKey].contains { !((info[$0] as? String) ?? "").isEmpty }
    return present ? nil : macUsageKey
  }
  let required = always ? [whenInUseKey, alwaysKey] : [whenInUseKey]
  return required.first { key in ((info[key] as? String) ?? "").isEmpty }
}

func backgroundModeDeclared(_ info: [String: Any]) -> Bool {
  ((info["UIBackgroundModes"] as? [String]) ?? []).contains("location")
}

func temporaryPurposeDeclared(_ key: String, info: [String: Any]) -> Bool {
  let purposes = info["NSLocationTemporaryUsageDescriptionDictionary"] as? [String: Any]
  return purposes?[key] != nil
}

// MARK: Conversions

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

extension ActivityType {
  var coreLocation: CLActivityType {
    switch self {
    case .other: return .other
    case .automotive: return .automotiveNavigation
    case .fitness: return .fitness
    case .otherNavigation: return .otherNavigation
    case .airborne: return .airborne
    }
  }
}

func millis(_ date: Date) -> Int64 { Int64((date.timeIntervalSince1970 * 1000).rounded()) }

extension CLLocation {
  /// Bridge value for this fix, or nil when it has no valid coordinates.
  /// Core Location marks unmeasured values with a negative accuracy or value.
  func position(now: Date) -> Position? {
    guard horizontalAccuracy >= 0, CLLocationCoordinate2DIsValid(coordinate) else { return nil }
    let hasAltitude = verticalAccuracy >= 0
    // Apple gives no monotonic time per fix; the wall clock is the best available.
    let age = max(0, now.timeIntervalSince(timestamp) * 1000)
    return Position(
      latitude: coordinate.latitude,
      longitude: coordinate.longitude,
      accuracyM: horizontalAccuracy,
      altitudeM: hasAltitude ? altitude : nil,
      ellipsoidalAltitudeM: hasAltitude ? ellipsoidalAltitude : nil,
      altitudeAccuracyM: hasAltitude ? verticalAccuracy : nil,
      speedMps: speed >= 0 ? speed : nil,
      speedAccuracyMps: speedAccuracy >= 0 ? speedAccuracy : nil,
      headingDeg: course >= 0 ? course : nil,
      headingAccuracyDeg: courseAccuracy >= 0 ? courseAccuracy : nil,
      timestampMs: millis(timestamp),
      ageMs: Int64(age.rounded()),
      isMocked: sourceInformation?.isSimulatedBySoftware ?? false,
      source: .fused,
      satellites: nil,
      floor: floor.map { Int64($0.level) },
      visitArrivalMs: nil,
      visitDepartureMs: nil
    )
  }
}

#if os(iOS)
  extension CLVisit {
    /// A visit as a fix: the place, timed at departure when known, else arrival.
    func position(now: Date) -> Position? {
      guard horizontalAccuracy >= 0, CLLocationCoordinate2DIsValid(coordinate) else { return nil }
      let arrival = arrivalDate == .distantPast ? nil : arrivalDate
      let departure = departureDate == .distantFuture ? nil : departureDate
      let time = departure ?? arrival ?? now
      return Position(
        latitude: coordinate.latitude, longitude: coordinate.longitude, accuracyM: horizontalAccuracy,
        timestampMs: millis(time), ageMs: Int64(max(0, now.timeIntervalSince(time) * 1000).rounded()),
        isMocked: false, source: .fused,
        visitArrivalMs: arrival.map(millis), visitDepartureMs: departure.map(millis))
    }
  }
#endif

/// A compass reading for Dart; negative values mean "not available" in Core Location.
func makeHeading(magnetic: Double, trueHeading: Double, accuracy: Double, at date: Date) -> Heading {
  Heading(
    magneticHeadingDeg: magnetic,
    trueHeadingDeg: trueHeading >= 0 ? trueHeading : nil,
    accuracyDeg: accuracy >= 0 ? accuracy : nil,
    needsCalibration: accuracy < 0 || accuracy > calibrationThresholdDeg,
    timestampMs: millis(date))
}

/// Counts running requests and refuses more than [max]. Main thread only.
final class RequestLimiter {
  private let max: Int
  private var active = 0

  init(max: Int) {
    precondition(max > 0, "max must be positive")
    self.max = max
  }

  func tryAcquire() -> Bool {
    guard active < max else { return false }
    active += 1
    return true
  }

  func release() {
    assert(active > 0, "release() without tryAcquire()")
    active = Swift.max(0, active - 1)
  }
}
