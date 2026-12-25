import CoreLocation

#if os(iOS)
  import UIKit
  private let resignActive = UIApplication.willResignActiveNotification
  private let becameActive = UIApplication.didBecomeActiveNotification
  let isMacOS = false
#else
  import AppKit
  private let resignActive = NSApplication.willResignActiveNotification
  private let becameActive = NSApplication.didBecomeActiveNotification
  let isMacOS = true
#endif

/// How long to wait for the app to lose focus after asking for permission.
/// When it does not, the system showed no dialog (for example the one-time
/// "Always" upgrade was already used) and no authorization callback will come.
private let promptAppearTimeout: TimeInterval = 1.0

/// All Core Location work. Main thread only; the plugin hops here.
// @unchecked Sendable: used only on the main thread (checked by dispatchPrecondition);
// other threads hand work over with DispatchQueue.main.
final class LocationEngine: NSObject, CLLocationManagerDelegate, @unchecked Sendable {
  /// For permission, status and the cached fix; fixes use `FixRequest`.
  let manager = CLLocationManager()
  let info: [String: Any]
  let prefs: BackgroundPrefs
  let store: EventStore?
  let limiter = RequestLimiter(max: maxActiveRequests)
  var active: [ObjectIdentifier: FixRequest] = [:]
  var headings: [ObjectIdentifier: HeadingRequest] = [:]
  var statusListeners: [UUID: AsyncThrowingStream<LocationStatus, Error>.Continuation] = [:]
  var signalListeners: [UUID: AsyncThrowingStream<Int64, Error>.Continuation] = [:]
  /// Native background tracking; not counted by the limiter and not ended by `stopAll`.
  var tracking: FixRequest?
  /// `GeofenceMonitor` on iOS 17 / macOS 14 and later.
  var geofenceMonitor: AnyObject?
  private var pendingDialog: ((Result<Void, Error>) -> Void)?
  private var promptShown = false
  private var observers: [NSObjectProtocol] = []

  init(info: [String: Any], defaults: UserDefaults = .standard, store: EventStore? = EventStore.appDefault()) {
    self.info = info
    self.prefs = BackgroundPrefs(defaults: defaults)
    self.store = store
    super.init()
    dispatchPrecondition(condition: .onQueue(.main))
    manager.delegate = self
    observe()
    resumeBackgroundWork()
  }

  deinit {
    observers.forEach(NotificationCenter.default.removeObserver)
  }

  private func observe() {
    let center = NotificationCenter.default
    observers.append(center.addObserver(forName: resignActive, object: nil, queue: .main) { [weak self] _ in
      self?.promptShown = true
    })
    observers.append(center.addObserver(forName: becameActive, object: nil, queue: .main) { [weak self] _ in
      self?.appBecameActive()
    })
    observers.append(center.addObserver(
      forName: Notification.Name.NSProcessInfoPowerStateDidChange, object: nil, queue: .main
    ) { [weak self] _ in self?.broadcastStatus() })
  }

  // MARK: Status

  func status(_ completion: @escaping (LocationStatus) -> Void) {
    servicesEnabled { [weak self] enabled in
      guard let self else { return }
      completion(makeStatus(
        self.manager.authorizationStatus, self.manager.accuracyAuthorization, servicesEnabled: enabled,
        backgroundDeclared: isMacOS || backgroundModeDeclared(self.info),
        lowPowerMode: ProcessInfo.processInfo.isLowPowerModeEnabled))
    }
  }

  func addStatusListener(_ continuation: AsyncThrowingStream<LocationStatus, Error>.Continuation) -> UUID? {
    guard limiter.tryAcquire() else {
      continuation.finish(throwing: failure(Codes.tooManyRequests, "Too many location requests are running."))
      return nil
    }
    let id = UUID()
    statusListeners[id] = continuation
    status { continuation.yield($0) }
    return id
  }

  func removeStatusListener(_ id: UUID) {
    guard statusListeners.removeValue(forKey: id) != nil else { return }
    limiter.release()
  }

  private func broadcastStatus() {
    guard !statusListeners.isEmpty else { return }
    status { [weak self] status in self?.statusListeners.values.forEach { $0.yield(status) } }
  }

  // MARK: Permission

  func requestPermission(always: Bool, _ completion: @escaping (Result<LocationPermission, Error>) -> Void) {
    if let key = missingUsageKey(always: always, info: info, macOS: isMacOS) {
      completion(.failure(failure(Codes.missingPermissionDeclaration, "Add \(key) to Info.plist.")))
      return
    }
    let status = manager.authorizationStatus
    var canAsk = status == .notDetermined
    #if os(iOS)
      canAsk = canAsk || (always && status == .authorizedWhenInUse)
    #endif
    guard canAsk else {
      completion(.success(permission(from: status)))
      return
    }
    showDialog({ always ? self.manager.requestAlwaysAuthorization() : self.manager.requestWhenInUseAuthorization() }) {
      [weak self] result in
      guard let self else { return }
      completion(result.map { permission(from: self.manager.authorizationStatus) })
    }
  }

  func requestPrecise(purposeKey: String, _ completion: @escaping (Result<Bool, Error>) -> Void) {
    guard isAuthorized(manager.authorizationStatus) else {
      completion(.failure(failure(Codes.permissionDenied, "Grant location permission first.")))
      return
    }
    if manager.accuracyAuthorization == .fullAccuracy {
      completion(.success(true))
      return
    }
    guard temporaryPurposeDeclared(purposeKey, info: info) else {
      completion(.failure(failure(
        Codes.missingPermissionDeclaration,
        "Add \"\(purposeKey)\" to NSLocationTemporaryUsageDescriptionDictionary in Info.plist.")))
      return
    }
    guard pendingDialog == nil else {
      completion(.failure(failure(Codes.requestInProgress, "Another location dialog is open.")))
      return
    }
    // Pigeon's completion is not Sendable; it is only ever called on the main queue below.
    nonisolated(unsafe) let completion = completion
    manager.requestTemporaryFullAccuracyAuthorization(withPurposeKey: purposeKey) { [weak self] _ in
      DispatchQueue.main.async { completion(.success(self?.manager.accuracyAuthorization == .fullAccuracy)) }
    }
  }

  /// Shows a dialog with [show] and answers once it closes or never appeared.
  private func showDialog(_ show: () -> Void, _ completion: @escaping (Result<Void, Error>) -> Void) {
    guard pendingDialog == nil else {
      completion(.failure(failure(Codes.requestInProgress, "Another location dialog is open.")))
      return
    }
    pendingDialog = completion
    promptShown = false
    show()
    DispatchQueue.main.asyncAfter(deadline: .now() + promptAppearTimeout) { [weak self] in
      guard let self, !self.promptShown else { return }
      self.finishDialog()
    }
  }

  private func finishDialog() {
    guard let completion = pendingDialog else { return }
    pendingDialog = nil
    completion(.success(()))
  }

  private func appBecameActive() {
    finishDialog()
    // Permission or precise location may have changed in Settings.
    broadcastStatus()
  }

  func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
    // Fires for permission, precise/approximate and the global Location Services switch.
    if manager.authorizationStatus != .notDetermined { finishDialog() }
    broadcastStatus()
  }

  // MARK: Fixes

  func lastKnown(_ completion: @escaping (Result<Position?, Error>) -> Void) {
    whenReady(requireService: false) { [weak self] error in
      if let error { return completion(.failure(error)) }
      completion(.success(self?.manager.location?.position(now: Date())))
    }
  }

  func current(
    accuracy: LocationAccuracy, timeoutMs: Int64, maxAgeMs: Int64, desiredAccuracyM: Double?,
    _ completion: @escaping (Result<Position, Error>) -> Void
  ) {
    assert(timeoutMs > 0, "timeoutMs must be positive")
    assert(maxAgeMs >= 0, "maxAgeMs must not be negative")
    if let cached = cachedFix(maxAgeMs: maxAgeMs, desiredAccuracyM: desiredAccuracyM) {
      return completion(.success(cached))
    }
    let mode = FixRequest.Mode.single(
      timeout: TimeInterval(timeoutMs) / 1000, desiredAccuracyM: desiredAccuracyM, completion: completion)
    guard let request = makeRequest(mode) else {
      return completion(.failure(failure(Codes.tooManyRequests, "Too many location requests are running.")))
    }
    request.configureSingle(accuracy)
    startWhenReady(request)
  }

  /// The cached fix when it is young and accurate enough, and location is allowed.
  private func cachedFix(maxAgeMs: Int64, desiredAccuracyM: Double?) -> Position? {
    guard maxAgeMs > 0, isAuthorized(manager.authorizationStatus),
      let fix = manager.location?.position(now: Date()), fix.ageMs <= maxAgeMs
    else { return nil }
    if let desiredAccuracyM, fix.accuracyM > desiredAccuracyM { return nil }
    DebugLog.d("Current fix answered from the cache")
    return fix
  }

  func stream(
    _ settings: StreamSettings, onFix: @escaping (Position) -> Void, onEnd: @escaping (PigeonError?) -> Void
  ) -> FixRequest? {
    if let problem = backgroundProblem(settings) {
      onEnd(problem)
      return nil
    }
    guard let request = makeRequest(.stream(onFix: onFix, onEnd: onEnd)) else {
      onEnd(failure(Codes.tooManyRequests, "Too many location requests are running."))
      return nil
    }
    request.configure(settings)
    startWhenReady(request)
    return request
  }

  func backgroundProblem(_ settings: StreamSettings) -> PigeonError? {
    #if os(iOS)
      if settings.background && !backgroundModeDeclared(info) {
        return failure(
          Codes.missingPermissionDeclaration, "Background tracking needs UIBackgroundModes \"location\" in Info.plist.")
      }
    #else
      if settings.mode == .visits {
        return failure(Codes.unsupportedPlatform, "Visits mode is only available on iOS.")
      }
    #endif
    return nil
  }

  private func makeRequest(_ mode: FixRequest.Mode) -> FixRequest? {
    guard limiter.tryAcquire() else { return nil }
    let request = FixRequest(mode: mode, classifyLoss: { [weak self] in self?.classifyLoss($0) }) {
      [weak self] done in
      guard let self, self.active.removeValue(forKey: ObjectIdentifier(done)) != nil else { return }
      self.limiter.release()
    }
    active[ObjectIdentifier(request)] = request
    return request
  }

  func startWhenReady(_ request: FixRequest) {
    whenReady(requireService: true) { error in
      if let error { request.finish(error) } else { request.start() }
    }
  }

  // MARK: Compass

  func heading(
    filterDeg: Double, onHeading: @escaping (Heading) -> Void, onEnd: @escaping (PigeonError?) -> Void
  ) -> HeadingRequest? {
    guard limiter.tryAcquire() else {
      onEnd(failure(Codes.tooManyRequests, "Too many location requests are running."))
      return nil
    }
    let request = HeadingRequest(onHeading: onHeading, onEnd: onEnd) { [weak self] done in
      guard let self, self.headings.removeValue(forKey: ObjectIdentifier(done)) != nil else { return }
      self.limiter.release()
    }
    headings[ObjectIdentifier(request)] = request
    request.start(filterDeg: filterDeg)
    return request
  }

  // MARK: Readiness

  /// Calls back with the error that blocks a fix, or nil.
  func whenReady(requireService: Bool, _ completion: @escaping (PigeonError?) -> Void) {
    servicesEnabled { [weak self] enabled in
      guard let self else { return }
      let code = readinessError(
        self.manager.authorizationStatus, servicesEnabled: enabled, requireService: requireService)
      completion(code.map { failure($0, readinessMessage($0)) })
    }
  }

  func classifyLoss(_ completion: @escaping (PigeonError) -> Void) {
    whenReady(requireService: true) { error in
      completion(error ?? failure(Codes.permissionDenied, readinessMessage(Codes.permissionDenied)))
    }
  }

  /// Reads the Location Services switch off the main thread, where Apple warns
  /// it can block the UI, and answers on the main thread.
  func servicesEnabled(_ completion: @escaping (Bool) -> Void) {
    // Created and called on the main queue; it only passes through the background read.
    nonisolated(unsafe) let completion = completion
    DispatchQueue.global(qos: .userInitiated).async {
      let enabled = CLLocationManager.locationServicesEnabled()
      DispatchQueue.main.async { completion(enabled) }
    }
  }

  // MARK: Hot restart

  /// Ends every request the Dart side started; background tracking and
  /// geofences keep running because they outlive Dart on purpose.
  func stopAll() {
    dispatchPrecondition(condition: .onQueue(.main))
    let requests = active.values.filter { $0 !== tracking }
    requests.forEach { $0.finish(nil) }
    Array(headings.values).forEach { $0.finish(nil) }
    for (id, continuation) in statusListeners {
      continuation.finish()
      removeStatusListener(id)
    }
    for (id, continuation) in signalListeners {
      continuation.finish()
      removeSignalListener(id)
    }
    DebugLog.d("Stopped requests left by a previous Dart run")
  }
}
