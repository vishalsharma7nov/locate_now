import CoreLocation

/// One native location request: a single fix (`requestLocation`) or a stream
/// (`startUpdatingLocation`). Owns its own `CLLocationManager` so that several
/// requests with different settings can run at once. Main thread only.
final class FixRequest: NSObject, CLLocationManagerDelegate {
  enum Mode {
    /// Sends one fix, or nil after the timeout.
    case single(timeout: TimeInterval, completion: (Result<Position?, Error>) -> Void)
    /// Sends fixes until stopped.
    case stream(sink: MessagesPigeonEventSink<Position>)
  }

  private let manager = CLLocationManager()
  private let mode: Mode
  private let onFinish: (FixRequest) -> Void
  private var timeoutWork: DispatchWorkItem?
  private var finished = false

  /// [onFinish] runs once, when the request ends for any reason.
  init(mode: Mode, accuracy: LocationAccuracy, distanceFilterM: Double, onFinish: @escaping (FixRequest) -> Void) {
    self.mode = mode
    self.onFinish = onFinish
    super.init()
    manager.delegate = self
    manager.desiredAccuracy = accuracy.coreLocation
    manager.distanceFilter = distanceFilterM > 0 ? distanceFilterM : kCLDistanceFilterNone
  }

  func start() {
    guard !finished else { return }
    switch mode {
    case .single(let timeout, _):
      let work = DispatchWorkItem { [weak self] in self?.finish(.success(nil)) }
      timeoutWork = work
      DispatchQueue.main.asyncAfter(deadline: .now() + timeout, execute: work)
      manager.requestLocation()
    case .stream:
      manager.startUpdatingLocation()
    }
  }

  /// Ends the request; for a single fix, the completion receives [result].
  func finish(_ result: Result<Position?, Error>) {
    guard !finished else { return }
    finished = true
    timeoutWork?.cancel()
    manager.stopUpdatingLocation()
    manager.delegate = nil
    switch mode {
    case .single(_, let completion):
      completion(result)
    case .stream(let sink):
      if case .failure(let error) = result, let pigeonError = error as? PigeonError {
        sink.error(code: pigeonError.code, message: pigeonError.message, details: nil)
      }
    }
    onFinish(self)
  }

  func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
    switch mode {
    case .single:
      // requestLocation reports the most accurate fix last.
      guard let position = locations.last?.position else { return }
      finish(.success(position))
    case .stream(let sink):
      for case let position? in locations.map(\.position) { sink.success(position) }
    }
  }

  func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
    let code = (error as? CLError)?.code
    if code == .denied {
      finish(.failure(LocationError.permissionDenied))
      return
    }
    // locationUnknown is temporary while streaming: Core Location keeps trying.
    if case .stream = mode, code == .locationUnknown { return }
    finish(.failure(LocationError.failed(error)))
  }
}
