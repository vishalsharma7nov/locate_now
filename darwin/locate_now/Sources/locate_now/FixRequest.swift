import CoreLocation

/// The part of `CLLocationManager` a fix request uses, so tests can pass a fake.
protocol LocationManaging: AnyObject {
  var delegate: CLLocationManagerDelegate? { get set }
  var desiredAccuracy: CLLocationAccuracy { get set }
  var distanceFilter: CLLocationDistance { get set }
  var activityType: CLActivityType { get set }
  var pausesLocationUpdatesAutomatically: Bool { get set }
  var allowsBackgroundLocationUpdates: Bool { get set }
  func requestLocation()
  func startUpdatingLocation()
  func stopUpdatingLocation()
  func startMonitoringSignificantLocationChanges()
  func stopMonitoringSignificantLocationChanges()
  #if os(iOS)
    var showsBackgroundLocationIndicator: Bool { get set }
    func startMonitoringVisits()
    func stopMonitoringVisits()
  #endif
}

extension CLLocationManager: LocationManaging {}

/// One native location request with its own manager, so requests with
/// different settings can run at once. Main thread only.
// @unchecked Sendable: used only on the main thread (checked by dispatchPrecondition).
final class FixRequest: NSObject, CLLocationManagerDelegate, @unchecked Sendable {
  enum Mode {
    /// One fix, or TIMEOUT after `timeout` seconds. With `desiredAccuracyM`,
    /// waits for that accuracy and returns the best fix at the timeout.
    case single(timeout: TimeInterval, desiredAccuracyM: Double?, completion: (Result<Position, Error>) -> Void)
    /// Fixes until stopped; `onEnd` receives the error, or nil for a clean end.
    case stream(onFix: (Position) -> Void, onEnd: (PigeonError?) -> Void)
  }

  private let manager: LocationManaging
  private let mode: Mode
  /// Turns a lost permission or switch into the error that ends the request.
  private let classifyLoss: (@escaping (PigeonError) -> Void) -> Void
  private let onFinish: (FixRequest) -> Void
  private var locationMode = LocationMode.continuous
  private var timeoutWork: DispatchWorkItem?
  private var sessions: [AnyObject] = []
  private var best: Position?
  private var finished = false

  init(
    mode: Mode, manager: LocationManaging = CLLocationManager(),
    classifyLoss: @escaping (@escaping (PigeonError) -> Void) -> Void,
    onFinish: @escaping (FixRequest) -> Void
  ) {
    self.mode = mode
    self.manager = manager
    self.classifyLoss = classifyLoss
    self.onFinish = onFinish
    super.init()
    manager.delegate = self
  }

  var isFinished: Bool { finished }

  /// Applies stream settings; call before [start].
  func configure(_ settings: StreamSettings) {
    dispatchPrecondition(condition: .onQueue(.main))
    locationMode = settings.mode
    manager.desiredAccuracy = settings.accuracy.coreLocation
    manager.distanceFilter = settings.distanceFilterM > 0 ? settings.distanceFilterM : kCLDistanceFilterNone
    manager.activityType = settings.activityType.coreLocation
    manager.pausesLocationUpdatesAutomatically = settings.pauseAutomatically
    guard settings.background else { return }
    manager.allowsBackgroundLocationUpdates = true
    #if os(iOS)
      manager.showsBackgroundLocationIndicator = true
    #endif
    holdBackgroundSessions()
  }

  func configureSingle(_ accuracy: LocationAccuracy) {
    manager.desiredAccuracy = accuracy.coreLocation
  }

  func start() {
    dispatchPrecondition(condition: .onQueue(.main))
    guard !finished else { return }
    switch mode {
    case .single(let timeout, let desired, _):
      assert(timeout > 0, "timeout must be positive")
      let work = DispatchWorkItem { [weak self] in self?.timedOut(timeout) }
      timeoutWork = work
      DispatchQueue.main.asyncAfter(deadline: .now() + timeout, execute: work)
      // requestLocation stops after one fix; a target accuracy needs several.
      if desired == nil { manager.requestLocation() } else { manager.startUpdatingLocation() }
    case .stream:
      startStream()
    }
  }

  private func startStream() {
    switch locationMode {
    case .continuous: manager.startUpdatingLocation()
    case .significantChanges: manager.startMonitoringSignificantLocationChanges()
    case .visits:
      #if os(iOS)
        manager.startMonitoringVisits()
      #else
        finish(failure(Codes.unsupportedPlatform, "Visits mode is only available on iOS."))
      #endif
    }
  }

  private func stopAll() {
    manager.stopUpdatingLocation()
    manager.stopMonitoringSignificantLocationChanges()
    #if os(iOS)
      manager.stopMonitoringVisits()
    #endif
  }

  private func timedOut(_ timeout: TimeInterval) {
    guard let best else {
      finish(failure(Codes.timeout, "No fix within \(Int(timeout * 1000)) ms."))
      return
    }
    deliver(best, final: true)
  }

  /// Ends the request. A single fix receives [error]; a stream ends with it,
  /// or finishes cleanly when [error] is nil.
  func finish(_ error: PigeonError?) {
    dispatchPrecondition(condition: .onQueue(.main))
    guard close() else { return }
    switch mode {
    case .single(_, _, let completion):
      completion(.failure(error ?? failure(Codes.locationUnavailable, "Request was cancelled.")))
    case .stream(_, let onEnd):
      onEnd(error)
    }
    onFinish(self)
  }

  /// Stops native work once; false when already finished.
  private func close() -> Bool {
    guard !finished else { return false }
    finished = true
    timeoutWork?.cancel()
    stopAll()
    manager.delegate = nil
    releaseBackgroundSessions()
    return true
  }

  private func deliver(_ position: Position, final: Bool) {
    guard !finished else { return }
    switch mode {
    case .single(_, _, let completion):
      guard final else { return }
      _ = close()
      completion(.success(position))
      onFinish(self)
    case .stream(let onFix, _):
      onFix(position)
    }
  }

  // iOS 17+ keeps background updates alive with a session; iOS 18 requires one.
  private func holdBackgroundSessions() {
    #if os(iOS)
      if #available(iOS 17.0, *) { sessions.append(CLBackgroundActivitySession()) }
      if #available(iOS 18.0, *) { sessions.append(CLServiceSession(authorization: .whenInUse)) }
    #endif
  }

  private func releaseBackgroundSessions() {
    #if os(iOS)
      if #available(iOS 18.0, *) { sessions.compactMap { $0 as? CLServiceSession }.forEach { $0.invalidate() } }
      if #available(iOS 17.0, *) {
        sessions.compactMap { $0 as? CLBackgroundActivitySession }.forEach { $0.invalidate() }
      }
    #endif
    sessions.removeAll()
  }

  // MARK: Event handling (called by the delegate methods below, and by tests)

  func handle(locations: [CLLocation], now: Date) {
    switch mode {
    case .single(_, let desired, _):
      let fixes = locations.compactMap { $0.position(now: now) }
      fixes.forEach { best = moreAccurate(best, $0) }
      if let desired {
        if let best, best.accuracyM <= desired { deliver(best, final: true) }
      } else if let last = fixes.last {
        deliver(last, final: true)  // requestLocation reports the most accurate fix last.
      }
    case .stream:
      for case let fix? in locations.map({ $0.position(now: now) }) { deliver(fix, final: false) }
    }
  }

  func handle(error: Error) {
    let code = (error as? CLError)?.code
    if code == .denied {
      // Denied covers both a removed permission and Location Services turned off.
      classifyLoss { [weak self] reason in self?.finish(reason) }
      return
    }
    // locationUnknown is temporary: Core Location keeps trying (until the timeout for one fix).
    if code == .locationUnknown {
      if case .stream = mode { return }
      if case .single(_, let desired, _) = mode, desired != nil { return }
    }
    finish(failure(Codes.locationUnavailable, error.localizedDescription))
  }

  func handle(authorization status: CLAuthorizationStatus) {
    // Also fires once at creation; only a lost authorization ends the request.
    guard !isAuthorized(status), status != .notDetermined else { return }
    classifyLoss { [weak self] reason in self?.finish(reason) }
  }

  // MARK: CLLocationManagerDelegate (called on the main thread, where the manager was created)

  func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
    handle(locations: locations, now: Date())
  }

  func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
    handle(error: error)
  }

  func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
    handle(authorization: manager.authorizationStatus)
  }

  #if os(iOS)
    func locationManager(_ manager: CLLocationManager, didVisit visit: CLVisit) {
      guard let fix = visit.position(now: Date()) else { return }
      deliver(fix, final: false)
    }
  #endif
}
