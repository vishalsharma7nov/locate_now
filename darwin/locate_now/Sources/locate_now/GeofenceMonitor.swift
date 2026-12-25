import CoreLocation

private let monitorName = "locate_now"

/// Geofences through `CLMonitor` (iOS 17, macOS 14), which survives app
/// relaunches: the monitor is reopened at launch so pending events arrive.
/// The geofence list is also saved by the plugin, because `CLMonitor` does not
/// keep the entry/exit choices. Called on the main thread.
@available(iOS 17.0, macOS 14.0, *)
// @unchecked Sendable: state is touched on the main thread only (MainActor.run hops).
final class GeofenceMonitor: @unchecked Sendable {
  private let prefs: BackgroundPrefs
  private let onEvent: (GeofenceEvent) -> Void
  private var monitor: CLMonitor?
  private var eventsTask: Task<Void, Never>?

  init(prefs: BackgroundPrefs, onEvent: @escaping (GeofenceEvent) -> Void) {
    self.prefs = prefs
    self.onEvent = onEvent
  }

  deinit { eventsTask?.cancel() }

  /// Opens the monitor and starts reading its events (only once).
  func open() async -> CLMonitor {
    if let monitor { return monitor }
    let opened = await CLMonitor(monitorName)
    await MainActor.run { self.monitor = self.monitor ?? opened }
    startEvents(opened)
    return opened
  }

  func add(_ geofence: Geofence) async throws {
    let current = prefs.geofences.filter { $0.id != geofence.id }
    guard current.count < maxGeofences else {
      throw failure(Codes.limitReached, "At most \(maxGeofences) geofences; remove one first.")
    }
    let monitor = await open()
    let condition = CLMonitor.CircularGeographicCondition(
      center: CLLocationCoordinate2D(latitude: geofence.latitude, longitude: geofence.longitude),
      radius: geofence.radiusM)
    // Assumed outside, so a device already inside reports an entry (like Android's initial trigger).
    await monitor.add(condition, identifier: geofence.id, assuming: .unsatisfied)
    await MainActor.run { prefs.geofences = current + [geofence] }
    DebugLog.d("Geofence added (\(current.count + 1) active)")
  }

  func remove(_ id: String) async {
    let monitor = await open()
    await monitor.remove(id)
    await MainActor.run { prefs.geofences = prefs.geofences.filter { $0.id != id } }
  }

  private func startEvents(_ monitor: CLMonitor) {
    guard eventsTask == nil else { return }
    // Runs for the life of the plugin, on purpose: CLMonitor delivers events only to a reader.
    eventsTask = Task { [weak self] in
      do {
        for try await event in await monitor.events {
          guard let self else { return }
          await MainActor.run { self.deliver(event) }
        }
      } catch {
        NSLog("LocateNow: geofence events stopped: \(error.localizedDescription)")
      }
    }
  }

  @MainActor
  private func deliver(_ event: CLMonitor.Event) {
    let transition: GeofenceTransition
    switch event.state {
    case .satisfied: transition = .enter
    case .unsatisfied: transition = .exit
    default: return
    }
    guard let fence = prefs.geofences.first(where: { $0.id == event.identifier }) else { return }
    let wanted = transition == .enter ? fence.notifyOnEntry : fence.notifyOnExit
    guard wanted else { return }
    onEvent(GeofenceEvent(geofenceId: fence.id, transition: transition, timestampMs: millis(event.date)))
  }
}
