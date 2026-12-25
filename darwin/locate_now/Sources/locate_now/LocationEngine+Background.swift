import CoreLocation

/// Background tracking, geofences and saved events.
extension LocationEngine {
  /// After a relaunch (Apple restarts the app for significant changes, visits
  /// and geofences), resumes saved tracking and reopens geofence monitoring.
  func resumeBackgroundWork() {
    if let saved = prefs.trackingSettings, isAuthorized(manager.authorizationStatus) {
      DebugLog.d("Resuming saved background tracking")
      _ = startTrackingRequest(saved)
    }
    if !prefs.geofences.isEmpty, #available(iOS 17.0, macOS 14.0, *) {
      Task { _ = await self.geofences().open() }
    }
  }

  // MARK: Tracking

  func startTracking(_ settings: StreamSettings, _ completion: @escaping (Result<Void, Error>) -> Void) {
    if let problem = backgroundProblem(settings) { return completion(.failure(problem)) }
    whenReady(requireService: true) { [weak self] error in
      guard let self else { return }
      if let error { return completion(.failure(error)) }
      self.prefs.trackingSettings = settings
      _ = self.startTrackingRequest(settings)
      completion(.success(()))
    }
  }

  func stopTracking() {
    prefs.trackingSettings = nil
    tracking?.finish(nil)
    tracking = nil
  }

  var isTracking: Bool { prefs.trackingSettings != nil }

  /// Starts the native request that saves each fix. Not counted by the limiter.
  private func startTrackingRequest(_ settings: StreamSettings) -> FixRequest {
    tracking?.finish(nil)
    var background = settings
    background.background = true
    let request = FixRequest(
      mode: .stream(
        onFix: { [weak self] fix in self?.publish(BackgroundEvent(position: fix)) },
        onEnd: { [weak self] error in
          guard let error else { return }
          NSLog("LocateNow: background tracking ended: \(error.code)")
          self?.prefs.trackingSettings = nil
          // Tell the app's handler why, so it can ask the user to fix it.
          self?.publish(BackgroundEvent(trackingStoppedCode: error.code))
        }),
      classifyLoss: { [weak self] in self?.classifyLoss($0) },
      onFinish: { [weak self] done in if self?.tracking === done { self?.tracking = nil } })
    tracking = request
    request.configure(background)
    request.start()
    return request
  }

  // MARK: Geofences

  @available(iOS 17.0, macOS 14.0, *)
  func geofences() -> GeofenceMonitor {
    if let monitor = geofenceMonitor as? GeofenceMonitor { return monitor }
    let monitor = GeofenceMonitor(prefs: prefs) { [weak self] event in
      self?.publish(BackgroundEvent(geofence: event))
    }
    geofenceMonitor = monitor
    return monitor
  }

  /// Null when geofences can be added, else the reason.
  func geofenceProblem(for geofence: Geofence) -> PigeonError? {
    guard #available(iOS 17.0, macOS 14.0, *) else {
      return failure(Codes.unsupportedPlatform, "Geofencing needs iOS 17 or macOS 14.")
    }
    if let problem = locate_now.geofenceProblem(geofence) {
      return failure(Codes.locationUnavailable, "Invalid geofence: \(problem)")
    }
    switch manager.authorizationStatus {
    case .authorizedAlways: return nil
    case .notDetermined, .denied, .restricted:
      return failure(Codes.permissionDenied, "Grant location permission first.")
    default:
      return failure(
        Codes.backgroundPermissionDenied,
        "Geofencing needs \"Always\" permission: call requestPermission(always: true).")
    }
  }

  // MARK: Saved events

  /// Saves [event] and tells Dart listeners. With no listener it stays saved
  /// until the app's handler runs (Apple relaunches the app, so `main()` runs).
  func publish(_ event: BackgroundEvent) {
    dispatchPrecondition(condition: .onQueue(.main))
    guard let store else {
      NSLog("LocateNow: no event storage; background event dropped")
      return
    }
    store.append(event)
    let count = Int64(store.count)
    signalListeners.values.forEach { $0.yield(count) }
  }

  func addSignalListener(_ continuation: AsyncThrowingStream<Int64, Error>.Continuation) -> UUID? {
    guard limiter.tryAcquire() else {
      continuation.finish(throwing: failure(Codes.tooManyRequests, "Too many location requests are running."))
      return nil
    }
    let id = UUID()
    signalListeners[id] = continuation
    let waiting = store?.count ?? 0
    if waiting > 0 { continuation.yield(Int64(waiting)) }
    return id
  }

  func removeSignalListener(_ id: UUID) {
    guard signalListeners.removeValue(forKey: id) != nil else { return }
    limiter.release()
  }

  func takeEvents(_ max: Int) -> [BackgroundEvent] {
    precondition((1...maxEventsPerTake).contains(max), "max must be 1...\(maxEventsPerTake)")
    return store?.take(max) ?? []
  }
}
