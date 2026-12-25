import CoreLocation

/// Compass readings from Core Location. Needs no permission for magnetic
/// heading; true heading also needs location access. Main thread only.
// @unchecked Sendable: used only on the main thread (checked by dispatchPrecondition).
final class HeadingRequest: NSObject, CLLocationManagerDelegate, @unchecked Sendable {
  private let manager = CLLocationManager()
  private let onHeading: (Heading) -> Void
  private let onEnd: (PigeonError?) -> Void
  private let onFinish: (HeadingRequest) -> Void
  private var finished = false

  init(
    onHeading: @escaping (Heading) -> Void, onEnd: @escaping (PigeonError?) -> Void,
    onFinish: @escaping (HeadingRequest) -> Void
  ) {
    self.onHeading = onHeading
    self.onEnd = onEnd
    self.onFinish = onFinish
    super.init()
    manager.delegate = self
  }

  func start(filterDeg: Double) {
    dispatchPrecondition(condition: .onQueue(.main))
    assert(filterDeg >= 0, "filterDeg must not be negative")
    #if os(iOS)
      guard CLLocationManager.headingAvailable() else {
        finish(failure(Codes.sensorUnavailable, "This device has no compass."))
        return
      }
      manager.headingFilter = filterDeg > 0 ? filterDeg : kCLHeadingFilterNone
      manager.headingOrientation = .portrait
      manager.startUpdatingHeading()
    #else
      // Macs have no compass, and macOS cannot stop heading updates once started.
      finish(failure(Codes.sensorUnavailable, "Macs have no compass."))
    #endif
  }

  func finish(_ error: PigeonError?) {
    dispatchPrecondition(condition: .onQueue(.main))
    guard !finished else { return }
    finished = true
    #if os(iOS)
      manager.stopUpdatingHeading()
    #endif
    manager.delegate = nil
    onEnd(error)
    onFinish(self)
  }

  func locationManager(_ manager: CLLocationManager, didUpdateHeading newHeading: CLHeading) {
    guard !finished else { return }
    onHeading(
      makeHeading(
        magnetic: newHeading.magneticHeading, trueHeading: newHeading.trueHeading,
        accuracy: newHeading.headingAccuracy, at: newHeading.timestamp))
  }

  // The app decides how to ask for calibration (`Heading.needsCalibration`).
  func locationManagerShouldDisplayHeadingCalibration(_ manager: CLLocationManager) -> Bool { false }

  func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
    // Interference from a magnet is temporary; Core Location keeps trying.
    if (error as? CLError)?.code == .headingFailure { return }
    finish(failure(Codes.sensorUnavailable, error.localizedDescription))
  }
}
