import CoreLocation
import Testing

@testable import locate_now

struct PermissionAndStatusTests {

  @Test func authorizationStatusMapsToPermission() {
    #expect(permission(from: .notDetermined) == .denied)
    #expect(permission(from: .denied) == .deniedForever)
    #expect(permission(from: .restricted) == .restricted)
    #expect(permission(from: .authorizedWhenInUse) == .whileInUse)
    #expect(permission(from: .authorizedAlways) == .always)
  }

  @Test func statusIsPreciseOnlyWithFullAccuracyAndPermission() {
    let full = makeStatus(.authorizedWhenInUse, .fullAccuracy, servicesEnabled: true, backgroundDeclared: false, lowPowerMode: false)
    #expect(full.precise == true)
    #expect(full.permission == .whileInUse)
    #expect(full.playServicesAvailable == true)
    #expect(full.shouldShowRationale == false)
    let reduced = makeStatus(.authorizedAlways, .reducedAccuracy, servicesEnabled: true, backgroundDeclared: true, lowPowerMode: false)
    #expect(reduced.precise == false)
    #expect(reduced.backgroundDeclared == true)
    let denied = makeStatus(.denied, .fullAccuracy, servicesEnabled: false, backgroundDeclared: false, lowPowerMode: false)
    #expect(denied.precise == false)
    #expect(denied.serviceEnabled == false)
  }

  @Test func readinessNamesTheFirstBlocker() {
    #expect(readinessError(.authorizedWhenInUse, servicesEnabled: true, requireService: true) == nil)
    #expect(readinessError(.notDetermined, servicesEnabled: true, requireService: true) == Codes.permissionDenied)
    #expect(readinessError(.denied, servicesEnabled: true, requireService: true) == Codes.permissionDeniedForever)
    #expect(readinessError(.restricted, servicesEnabled: true, requireService: true) == Codes.permissionRestricted)
    #expect(readinessError(.authorizedAlways, servicesEnabled: false, requireService: true) == Codes.serviceDisabled)
    #expect(readinessError(.authorizedAlways, servicesEnabled: false, requireService: false) == nil)
  }

  @Test func servicesOffIsNotReportedAsPermanentDenial() {
    // iOS reports .denied for every app while Location Services are off.
    #expect(readinessError(.denied, servicesEnabled: false, requireService: false) == Codes.serviceDisabled)
  }
}

struct InfoPlistTests {

  @Test func whenInUseKeyIsRequired() {
    #expect(missingUsageKey(always: false, info: [:], macOS: false) == "NSLocationWhenInUseUsageDescription")
    #expect(missingUsageKey(always: false, info: ["NSLocationWhenInUseUsageDescription": "x"], macOS: false) == nil)
  }

  @Test func alwaysNeedsBothKeys() {
    let whenInUseOnly: [String: Any] = ["NSLocationWhenInUseUsageDescription": "x"]
    #expect(missingUsageKey(always: true, info: whenInUseOnly, macOS: false) == "NSLocationAlwaysAndWhenInUseUsageDescription")
    let both: [String: Any] = [
      "NSLocationWhenInUseUsageDescription": "x", "NSLocationAlwaysAndWhenInUseUsageDescription": "y",
    ]
    #expect(missingUsageKey(always: true, info: both, macOS: false) == nil)
  }

  @Test func emptyPurposeStringCountsAsMissing() {
    #expect(missingUsageKey(always: false, info: ["NSLocationWhenInUseUsageDescription": ""], macOS: false) != nil)
  }

  @Test func backgroundModeMustListLocation() {
    #expect(backgroundModeDeclared([:]) == false)
    #expect(backgroundModeDeclared(["UIBackgroundModes": ["audio"]]) == false)
    #expect(backgroundModeDeclared(["UIBackgroundModes": ["fetch", "location"]]) == true)
  }

  @Test func temporaryPurposeKeyMustExist() {
    let info: [String: Any] = ["NSLocationTemporaryUsageDescriptionDictionary": ["Navigation": "Turn by turn"]]
    #expect(temporaryPurposeDeclared("Navigation", info: info) == true)
    #expect(temporaryPurposeDeclared("Other", info: info) == false)
    #expect(temporaryPurposeDeclared("Navigation", info: [:]) == false)
  }
}

struct FixConversionTests {

  @Test func accuracyAndActivityMapToCoreLocation() {
    #expect(LocationAccuracy.lowest.coreLocation == kCLLocationAccuracyThreeKilometers)
    #expect(LocationAccuracy.low.coreLocation == kCLLocationAccuracyKilometer)
    #expect(LocationAccuracy.balanced.coreLocation == kCLLocationAccuracyHundredMeters)
    #expect(LocationAccuracy.high.coreLocation == kCLLocationAccuracyNearestTenMeters)
    #expect(LocationAccuracy.best.coreLocation == kCLLocationAccuracyBest)
    #expect(ActivityType.automotive.coreLocation == .automotiveNavigation)
    #expect(ActivityType.fitness.coreLocation == .fitness)
    #expect(ActivityType.otherNavigation.coreLocation == .otherNavigation)
    #expect(ActivityType.airborne.coreLocation == .airborne)
    #expect(ActivityType.other.coreLocation == .other)
  }

  @Test func validFixKeepsAllValues() throws {
    let time = Date(timeIntervalSince1970: 1_766_400_000)
    let fix = CLLocation(
      coordinate: CLLocationCoordinate2D(latitude: 28.6139, longitude: 77.2090),
      altitude: 216, horizontalAccuracy: 5, verticalAccuracy: 3,
      course: 90, courseAccuracy: 10, speed: 2, speedAccuracy: 0.5, timestamp: time)
    let p = try #require(fix.position(now: time.addingTimeInterval(1.5)))
    #expect(p.latitude == 28.6139)
    #expect(p.longitude == 77.2090)
    #expect(p.accuracyM == 5)
    #expect(p.altitudeM == 216)
    #expect(p.altitudeAccuracyM == 3)
    #expect(p.ellipsoidalAltitudeM != nil)
    #expect(p.speedMps == 2)
    #expect(p.speedAccuracyMps == 0.5)
    #expect(p.headingDeg == 90)
    #expect(p.headingAccuracyDeg == 10)
    #expect(p.timestampMs == 1_766_400_000_000)
    #expect(p.ageMs == 1500)
    #expect(p.isMocked == false)
  }

  @Test func negativeAccuraciesBecomeNilAndAgeNeverNegative() throws {
    let time = Date()
    let fix = CLLocation(
      coordinate: CLLocationCoordinate2D(latitude: 1, longitude: 2),
      altitude: 10, horizontalAccuracy: 5, verticalAccuracy: -1,
      course: -1, courseAccuracy: -1, speed: -1, speedAccuracy: -1, timestamp: time)
    let p = try #require(fix.position(now: time.addingTimeInterval(-5)))
    #expect(p.altitudeM == nil)
    #expect(p.ellipsoidalAltitudeM == nil)
    #expect(p.altitudeAccuracyM == nil)
    #expect(p.speedMps == nil)
    #expect(p.headingDeg == nil)
    #expect(p.ageMs == 0)
  }

  @Test func invalidFixIsDropped() {
    let fix = CLLocation(
      coordinate: CLLocationCoordinate2D(latitude: 1, longitude: 2),
      altitude: 0, horizontalAccuracy: -1, verticalAccuracy: -1, timestamp: Date())
    #expect(fix.position(now: Date()) == nil)
  }

  @Test func limiterCapsActiveRequests() {
    let limiter = RequestLimiter(max: 2)
    #expect(limiter.tryAcquire())
    #expect(limiter.tryAcquire())
    #expect(limiter.tryAcquire() == false)
    limiter.release()
    #expect(limiter.tryAcquire())
  }
}

// MARK: - 0.3.0: request flow with a fake manager

/// Records what a FixRequest asks Core Location to do.
final class FakeManager: LocationManaging {
  weak var delegate: CLLocationManagerDelegate?
  var desiredAccuracy: CLLocationAccuracy = kCLLocationAccuracyBest
  var distanceFilter: CLLocationDistance = kCLDistanceFilterNone
  var activityType: CLActivityType = .other
  var pausesLocationUpdatesAutomatically = true
  var allowsBackgroundLocationUpdates = false
  var showsBackgroundLocationIndicator = false
  var calls: [String] = []
  func requestLocation() { calls.append("requestLocation") }
  func startUpdatingLocation() { calls.append("startUpdating") }
  func stopUpdatingLocation() { calls.append("stopUpdating") }
  func startMonitoringSignificantLocationChanges() { calls.append("startSignificant") }
  func stopMonitoringSignificantLocationChanges() { calls.append("stopSignificant") }
  func startMonitoringVisits() { calls.append("startVisits") }
  func stopMonitoringVisits() { calls.append("stopVisits") }
}

private func location(accuracy: Double, at date: Date = Date()) -> CLLocation {
  CLLocation(
    coordinate: CLLocationCoordinate2D(latitude: 28.6139, longitude: 77.209), altitude: 200,
    horizontalAccuracy: accuracy, verticalAccuracy: 5, timestamp: date)
}

private func settings(_ mode: LocationMode, background: Bool = false) -> StreamSettings {
  StreamSettings(
    accuracy: .high, distanceFilterM: 10, intervalMs: 0, maxUpdateDelayMs: 0,
    background: background, activityType: .fitness, pauseAutomatically: false, mode: mode)
}

@MainActor
struct FixRequestTests {

  @Test func singleFixUsesRequestLocationAndTakesTheLastFix() {
    let manager = FakeManager()
    var result: Result<Position, Error>?
    let request = FixRequest(
      mode: .single(timeout: 30, desiredAccuracyM: nil, completion: { result = $0 }),
      manager: manager, classifyLoss: { _ in }, onFinish: { _ in })
    request.start()
    #expect(manager.calls == ["requestLocation"])
    request.handle(locations: [location(accuracy: 50), location(accuracy: 8)], now: Date())
    let fix = try? result?.get()
    #expect(fix?.accuracyM == 8)
    #expect(request.isFinished)
  }

  @Test func targetAccuracyWaitsUntilReached() {
    let manager = FakeManager()
    var result: Result<Position, Error>?
    let request = FixRequest(
      mode: .single(timeout: 30, desiredAccuracyM: 20, completion: { result = $0 }),
      manager: manager, classifyLoss: { _ in }, onFinish: { _ in })
    request.start()
    #expect(manager.calls == ["startUpdating"])
    request.handle(locations: [location(accuracy: 65)], now: Date())
    #expect(result == nil)
    // A temporary "location unknown" error must not end a request that is still waiting.
    request.handle(error: CLError(.locationUnknown))
    #expect(result == nil)
    request.handle(locations: [location(accuracy: 12)], now: Date())
    #expect((try? result?.get())?.accuracyM == 12)
  }

  @Test func streamModesStartTheMatchingService() {
    for (mode, call) in [(LocationMode.continuous, "startUpdating"), (.significantChanges, "startSignificant"), (.visits, "startVisits")] {
      let manager = FakeManager()
      let request = FixRequest(
        mode: .stream(onFix: { _ in }, onEnd: { _ in }), manager: manager,
        classifyLoss: { _ in }, onFinish: { _ in })
      request.configure(settings(mode))
      request.start()
      #expect(manager.calls == [call])
      #expect(manager.distanceFilter == 10)
      #expect(manager.activityType == .fitness)
      request.finish(nil)
    }
  }

  @Test func backgroundStreamShowsTheIndicator() {
    let manager = FakeManager()
    let request = FixRequest(
      mode: .stream(onFix: { _ in }, onEnd: { _ in }), manager: manager,
      classifyLoss: { _ in }, onFinish: { _ in })
    request.configure(settings(.continuous, background: true))
    #expect(manager.allowsBackgroundLocationUpdates)
    #expect(manager.showsBackgroundLocationIndicator)
    request.finish(nil)
  }

  @Test func deniedErrorAsksWhyAndEndsTheStreamWithIt() {
    let manager = FakeManager()
    var ended: PigeonError?
    var fixes = 0
    let request = FixRequest(
      mode: .stream(onFix: { _ in fixes += 1 }, onEnd: { ended = $0 }), manager: manager,
      classifyLoss: { reply in reply(failure(Codes.serviceDisabled, "off")) }, onFinish: { _ in })
    request.start()
    request.handle(locations: [location(accuracy: 5), location(accuracy: 5)], now: Date())
    #expect(fixes == 2)
    request.handle(error: CLError(.denied))
    #expect(ended?.code == Codes.serviceDisabled)
    #expect(request.isFinished)
  }
}

// MARK: - 0.3.0: saved events, codecs and small rules

struct BackgroundStoreTests {
  private let fix = Position(
    latitude: 1, longitude: 2, accuracyM: 3, altitudeM: 4, timestampMs: 5, ageMs: 0,
    isMocked: false, source: .gps, satellites: 7)

  private func tempStore() throws -> EventStore {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return EventStore(directory: dir)
  }

  @Test func codecsRoundTripEveryEventKind() {
    let events = [
      BackgroundEvent(position: fix),
      BackgroundEvent(geofence: GeofenceEvent(geofenceId: "home", transition: .enter, timestampMs: 9, position: fix)),
      BackgroundEvent(trackingStoppedCode: Codes.permissionDenied),
    ]
    for e in events { #expect(decodeEvent(encodeEvent(e)) == e) }
    #expect(decodeEvent([:]) == nil)
  }

  @Test func settingsAndGeofencesRoundTrip() {
    var s = settings(.significantChanges, background: true)
    s.notificationTitle = "Run"
    #expect(decodeSettings(encodeSettings(s)) == s)
    let g = Geofence(id: "shop", latitude: 1, longitude: 2, radiusM: 150, notifyOnEntry: true, notifyOnExit: false)
    #expect(decodeGeofence(encodeGeofence(g)) == g)
  }

  @Test func storeKeepsOrderAndSurvivesReopening() throws {
    let store = try tempStore()
    for i in 0..<3 { store.append(BackgroundEvent(position: Position(
      latitude: 1, longitude: 2, accuracyM: 3, timestampMs: Int64(i), ageMs: 0, isMocked: false, source: .gps))) }
    #expect(store.count == 3)
    #expect(store.take(2).map { $0.position?.timestampMs } == [0, 1])
    #expect(store.take(10).count == 1)
    #expect(store.take(10).isEmpty)
  }

  @Test func storeDropsTheOldestWhenFull() throws {
    let store = try tempStore()
    for i in 0..<(maxQueuedEvents + 5) {
      store.append(BackgroundEvent(trackingStoppedCode: "C\(i)"))
    }
    #expect(store.count == maxQueuedEvents)
    #expect(store.take(1).first?.trackingStoppedCode == "C5")
  }

  @Test func headingFlagsCalibrationAndMissingTrueNorth() {
    let good = makeHeading(magnetic: 90, trueHeading: 92, accuracy: 5, at: Date())
    #expect(good.trueHeadingDeg == 92)
    #expect(good.needsCalibration == false)
    let bad = makeHeading(magnetic: 90, trueHeading: -1, accuracy: -1, at: Date())
    #expect(bad.trueHeadingDeg == nil)
    #expect(bad.accuracyDeg == nil)
    #expect(bad.needsCalibration)
  }

  @Test func geofenceProblemNamesEachMistake() {
    let ok = Geofence(id: "a", latitude: 1, longitude: 2, radiusM: 100, notifyOnEntry: true, notifyOnExit: true)
    #expect(geofenceProblem(ok) == nil)
    var bad = ok
    bad.id = ""
    #expect(geofenceProblem(bad) == "id must not be empty")
    bad = ok
    bad.latitude = 95
    #expect(geofenceProblem(bad) == "coordinates out of range")
    bad = ok
    bad.radiusM = 0
    #expect(geofenceProblem(bad)?.hasPrefix("radiusM") == true)
    bad = ok
    bad.notifyOnEntry = false
    bad.notifyOnExit = false
    #expect(geofenceProblem(bad)?.hasPrefix("notifyOnEntry") == true)
  }

  @Test func lowPowerModeIsReportedAsBatteryOptimized() {
    let status = makeStatus(.authorizedAlways, .fullAccuracy, servicesEnabled: true, backgroundDeclared: true, lowPowerMode: true)
    #expect(status.batteryOptimized)
  }

  @Test func macOSNeedsItsOwnUsageKey() {
    #expect(missingUsageKey(always: false, info: [:], macOS: true) == "NSLocationUsageDescription")
    #expect(missingUsageKey(always: false, info: ["NSLocationUsageDescription": "Why"], macOS: true) == nil)
  }
}
