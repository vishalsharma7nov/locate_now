import CoreLocation
import Flutter
import UIKit

/// How long to wait for the app to lose focus after asking for permission.
/// When it does not, iOS showed no dialog (for example the one-time "Always"
/// upgrade was already used), and no authorization callback will come.
private let promptAppearTimeout: TimeInterval = 1.0

/// iOS side of the plugin: permission and fixes from Core Location.
public final class LocationCoordinatesPlugin: NSObject, FlutterPlugin, LocationCoordinatesHostApi,
  CLLocationManagerDelegate
{
  /// Used for permission and the cached fix only; fixes use `FixRequest`.
  private let manager = CLLocationManager()
  private var active: [ObjectIdentifier: FixRequest] = [:]
  private var pendingPermission: ((Result<LocationPermission, Error>) -> Void)?
  private var promptShown = false
  private var observers: [NSObjectProtocol] = []

  public static func register(with registrar: FlutterPluginRegistrar) {
    let instance = LocationCoordinatesPlugin()
    LocationCoordinatesHostApiSetup.setUp(binaryMessenger: registrar.messenger(), api: instance)
  }

  override init() {
    super.init()
    manager.delegate = self
  }

  // MARK: Permission

  func checkPermission() throws -> LocationPermission {
    permission(from: manager.authorizationStatus)
  }

  func requestPermission(always: Bool, completion: @escaping (Result<LocationPermission, Error>) -> Void) {
    guard pendingPermission == nil else {
      completion(.failure(PigeonError(
        code: "PERMISSION_REQUEST_IN_PROGRESS", message: "A permission request is already open.", details: nil)))
      return
    }
    let status = manager.authorizationStatus
    let canAsk = status == .notDetermined || (always && status == .authorizedWhenInUse)
    guard canAsk else {
      completion(.success(permission(from: status)))
      return
    }
    pendingPermission = completion
    promptShown = false
    watchAppFocus()
    if always {
      manager.requestAlwaysAuthorization()
    } else {
      manager.requestWhenInUseAuthorization()
    }
  }

  public func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
    // Also fires once when the manager is created; only a decided status answers a request.
    guard manager.authorizationStatus != .notDetermined else { return }
    finishPermissionRequest()
  }

  /// Answers the request when the dialog closes, or when it never appeared.
  private func watchAppFocus() {
    let center = NotificationCenter.default
    observers.append(center.addObserver(
      forName: UIApplication.willResignActiveNotification, object: nil, queue: .main
    ) { [weak self] _ in self?.promptShown = true })
    observers.append(center.addObserver(
      forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main
    ) { [weak self] _ in self?.finishPermissionRequest() })
    DispatchQueue.main.asyncAfter(deadline: .now() + promptAppearTimeout) { [weak self] in
      guard let self, !self.promptShown else { return }
      self.finishPermissionRequest()
    }
  }

  private func finishPermissionRequest() {
    guard let completion = pendingPermission else { return }
    pendingPermission = nil
    observers.forEach(NotificationCenter.default.removeObserver)
    observers.removeAll()
    completion(.success(permission(from: manager.authorizationStatus)))
  }

  // MARK: Location

  func isLocationServiceEnabled(completion: @escaping (Result<Bool, Error>) -> Void) {
    servicesEnabled { completion(.success($0)) }
  }

  func getLastKnownPosition(completion: @escaping (Result<Position?, Error>) -> Void) {
    guard isGranted else {
      completion(.failure(LocationError.permissionDenied))
      return
    }
    completion(.success(manager.location?.position))
  }

  func getCurrentPosition(
    accuracy: LocationAccuracy, timeoutMs: Int64, completion: @escaping (Result<Position?, Error>) -> Void
  ) {
    let request = makeRequest(
      .single(timeout: TimeInterval(timeoutMs) / 1000, completion: completion), accuracy: accuracy, distanceFilterM: 0)
    startWhenReady(request)
  }

  func positionStream(
    accuracy: LocationAccuracy, distanceFilterM: Double, intervalMs: Int64, sink: MessagesPigeonEventSink<Position>
  ) -> (() -> Void)? {
    // intervalMs is Android only: Core Location has no time-based interval.
    let request = makeRequest(.stream(sink: sink), accuracy: accuracy, distanceFilterM: distanceFilterM)
    startWhenReady(request)
    return { [weak request] in DispatchQueue.main.async { request?.finish(.success(nil)) } }
  }

  private func makeRequest(_ mode: FixRequest.Mode, accuracy: LocationAccuracy, distanceFilterM: Double) -> FixRequest {
    let request = FixRequest(mode: mode, accuracy: accuracy, distanceFilterM: distanceFilterM) { [weak self] done in
      self?.active[ObjectIdentifier(done)] = nil
    }
    active[ObjectIdentifier(request)] = request
    return request
  }

  /// Starts [request] when permission and Location Services allow, else ends it with the error.
  private func startWhenReady(_ request: FixRequest) {
    guard isGranted else {
      request.finish(.failure(LocationError.permissionDenied))
      return
    }
    servicesEnabled { enabled in
      if enabled {
        request.start()
      } else {
        request.finish(.failure(LocationError.serviceDisabled))
      }
    }
  }

  private var isGranted: Bool {
    let status = manager.authorizationStatus
    return status == .authorizedWhenInUse || status == .authorizedAlways
  }

  /// Reads the Location Services switch off the main thread, where iOS warns it
  /// can block the UI, and answers on the main thread.
  private func servicesEnabled(_ completion: @escaping (Bool) -> Void) {
    DispatchQueue.global(qos: .userInitiated).async {
      let enabled = CLLocationManager.locationServicesEnabled()
      DispatchQueue.main.async { completion(enabled) }
    }
  }

  // MARK: Settings

  func openAppSettings() throws -> Bool {
    guard let url = URL(string: UIApplication.openSettingsURLString) else { return false }
    UIApplication.shared.open(url)
    return true
  }

  /// iOS has no public link to the Location Services page, so this opens app settings.
  func openLocationSettings() throws -> Bool {
    try openAppSettings()
  }
}
