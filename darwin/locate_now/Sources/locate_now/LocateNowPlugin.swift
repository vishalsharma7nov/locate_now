#if os(iOS)
  import Flutter
  import UIKit
#else
  import FlutterMacOS
  import AppKit
#endif

/// iOS and macOS side of the plugin, over Pigeon platform channels. Each call
/// hops to the main thread, where `LocationEngine` lives.
public final class LocateNowPlugin: NSObject, FlutterPlugin, LocateNowHostApi {
  private let engine: LocationEngine

  public static func register(with registrar: FlutterPluginRegistrar) {
    let instance = LocateNowPlugin()
    #if os(iOS)
      let messenger = registrar.messenger()
    #else
      let messenger = registrar.messenger
    #endif
    LocateNowHostApiSetup.setUp(binaryMessenger: messenger, api: instance)
  }

  override init() {
    dispatchPrecondition(condition: .onQueue(.main))
    engine = LocationEngine(info: Bundle.main.infoDictionary ?? [:])
    super.init()
  }

  // MARK: Status and permission

  func getStatus() async throws -> LocationStatus {
    await withCheckedContinuation { cont in onMain { $0.status { cont.resume(returning: $0) } } }
  }

  func statusStream() -> AsyncThrowingStream<LocationStatus, Error> {
    AsyncThrowingStream { continuation in
      onMain { engine in
        guard let id = engine.addStatusListener(continuation) else { return }
        continuation.onTermination = { [weak engine] _ in
          DispatchQueue.main.async { engine?.removeStatusListener(id) }
        }
      }
    }
  }

  func requestPermission(always: Bool) async throws -> LocationPermission {
    try await withCheckedThrowingContinuation { cont in
      onMain { $0.requestPermission(always: always) { cont.resume(with: $0) } }
    }
  }

  func requestPrecise(purposeKey: String) async throws -> Bool {
    try await withCheckedThrowingContinuation { cont in
      onMain { $0.requestPrecise(purposeKey: purposeKey) { cont.resume(with: $0) } }
    }
  }

  /// No "turn on location" dialog exists here; answers whether Location Services are on.
  func requestServiceEnable() async throws -> Bool {
    await withCheckedContinuation { cont in onMain { $0.servicesEnabled { cont.resume(returning: $0) } } }
  }

  /// Location features need no notification permission here.
  func requestNotificationPermission() async throws -> Bool { true }

  // MARK: Fixes

  func getLastKnownPosition() async throws -> Position? {
    try await withCheckedThrowingContinuation { cont in onMain { $0.lastKnown { cont.resume(with: $0) } } }
  }

  func getCurrentPosition(
    accuracy: LocationAccuracy, timeoutMs: Int64, maxAgeMs: Int64, desiredAccuracyM: Double?
  ) async throws -> Position {
    try await withCheckedThrowingContinuation { cont in
      onMain {
        $0.current(accuracy: accuracy, timeoutMs: timeoutMs, maxAgeMs: maxAgeMs, desiredAccuracyM: desiredAccuracyM) {
          cont.resume(with: $0)
        }
      }
    }
  }

  func positionStream(settings: StreamSettings) -> AsyncThrowingStream<Position, Error> {
    AsyncThrowingStream { continuation in
      onMain { engine in
        let request = engine.stream(
          settings, onFix: { continuation.yield($0) }, onEnd: { continuation.finish(throwing: $0) })
        guard let request else { return }
        continuation.onTermination = { [weak request] _ in
          DispatchQueue.main.async { request?.finish(nil) }
        }
      }
    }
  }

  func headingStream(filterDeg: Double) -> AsyncThrowingStream<Heading, Error> {
    AsyncThrowingStream { continuation in
      onMain { engine in
        let request = engine.heading(
          filterDeg: filterDeg, onHeading: { continuation.yield($0) }, onEnd: { continuation.finish(throwing: $0) })
        guard let request else { return }
        continuation.onTermination = { [weak request] _ in
          DispatchQueue.main.async { request?.finish(nil) }
        }
      }
    }
  }

  // MARK: Background tracking

  func startBackgroundTracking(settings: StreamSettings) async throws {
    try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
      onMain { $0.startTracking(settings) { cont.resume(with: $0) } }
    }
  }

  func stopBackgroundTracking() async throws {
    await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
      onMain {
        $0.stopTracking()
        cont.resume()
      }
    }
  }

  func isBackgroundTracking() throws -> Bool { engine.isTracking }

  // MARK: Geofences

  func addGeofence(geofence: Geofence) async throws {
    let engine = self.engine
    let problem = await MainActor.run { engine.geofenceProblem(for: geofence) }
    if let problem { throw problem }
    guard #available(iOS 17.0, macOS 14.0, *) else { return }
    let monitor = await MainActor.run { engine.geofences() }
    try await monitor.add(geofence)
  }

  func removeGeofence(id: String) async throws {
    guard #available(iOS 17.0, macOS 14.0, *) else { return }
    let engine = self.engine
    let monitor = await MainActor.run { engine.geofences() }
    await monitor.remove(id)
  }

  func getGeofences() throws -> [Geofence] { engine.prefs.geofences }

  // MARK: Background events

  func setBackgroundHandles(dispatcherHandle: Int64, handlerHandle: Int64) throws {
    engine.prefs.dispatcherHandle = dispatcherHandle
    engine.prefs.handlerHandle = handlerHandle
  }

  func getHandlerHandle() throws -> Int64 { engine.prefs.handlerHandle }

  func backgroundEventSignals() -> AsyncThrowingStream<Int64, Error> {
    AsyncThrowingStream { continuation in
      onMain { engine in
        guard let id = engine.addSignalListener(continuation) else { return }
        continuation.onTermination = { [weak engine] _ in
          DispatchQueue.main.async { engine?.removeSignalListener(id) }
        }
      }
    }
  }

  func takeBackgroundEvents(max: Int64) throws -> [BackgroundEvent] {
    guard (1...Int64(maxEventsPerTake)).contains(max) else {
      throw failure(Codes.limitReached, "max must be 1...\(maxEventsPerTake)")
    }
    return engine.takeEvents(Int(max))
  }

  /// Apple has no separate background engine: the app's own isolate handles events.
  func backgroundHandled() throws {}

  // MARK: Housekeeping

  func stopAll() throws { engine.stopAll() }

  func setDebugLogging(enabled: Bool) throws { DebugLog.enabled = enabled }

  func openAppSettings() throws -> Bool {
    #if os(iOS)
      return open(UIApplication.openSettingsURLString)
    #else
      return open("x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices")
    #endif
  }

  /// iOS has no public link to the Location Services page, so this opens app settings.
  func openLocationSettings() throws -> Bool {
    try openAppSettings()
  }

  /// No battery optimisation list exists here.
  func openBatteryOptimizationSettings() throws -> Bool { false }

  private func open(_ link: String) -> Bool {
    guard let url = URL(string: link) else { return false }
    #if os(iOS)
      guard UIApplication.shared.canOpenURL(url) else { return false }
      UIApplication.shared.open(url) { opened in
        if !opened { NSLog("LocateNow: settings did not open") }
      }
      return true
    #else
      return NSWorkspace.shared.open(url)
    #endif
  }

  private func onMain(_ body: @escaping (LocationEngine) -> Void) {
    let engine = self.engine
    if Thread.isMainThread { return body(engine) }
    // body holds Pigeon completions (not Sendable); it runs only once, on the main queue.
    nonisolated(unsafe) let body = body
    DispatchQueue.main.async { body(engine) }
  }
}
