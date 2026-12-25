import Foundation

private let trackingKey = "locate_now.tracking"
private let geofencesKey = "locate_now.geofences"
private let dispatcherKey = "locate_now.dispatcher"
private let handlerKey = "locate_now.handler"

/// Background events saved on the device (Application Support, excluded from
/// backups) until Dart takes them. At most `maxQueuedEvents`; the oldest are
/// dropped. Main thread only.
final class EventStore {
  private let url: URL
  private var cache: [[String: Any]]?

  init(directory: URL) {
    url = directory.appendingPathComponent("locate_now_events.json")
  }

  /// Store in the app's Application Support folder; nil when it cannot be created.
  static func appDefault() -> EventStore? {
    let fm = FileManager.default
    guard var dir = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
    dir.appendPathComponent("locate_now", isDirectory: true)
    do {
      try fm.createDirectory(at: dir, withIntermediateDirectories: true)
      var values = URLResourceValues()
      values.isExcludedFromBackup = true
      try dir.setResourceValues(values)
    } catch {
      NSLog("LocateNow: cannot create event folder: \(error.localizedDescription)")
      return nil
    }
    return EventStore(directory: dir)
  }

  var count: Int { load().count }

  func append(_ event: BackgroundEvent) {
    var all = load()
    all.append(encodeEvent(event))
    if all.count > maxQueuedEvents { all.removeFirst(all.count - maxQueuedEvents) }
    save(all)
  }

  /// Removes and returns up to [max] events, oldest first.
  func take(_ max: Int) -> [BackgroundEvent] {
    precondition(max > 0, "max must be positive")
    let all = load()
    guard !all.isEmpty else { return [] }
    let taken = Array(all.prefix(max))
    save(Array(all.dropFirst(taken.count)))
    return taken.compactMap(decodeEvent)
  }

  private func load() -> [[String: Any]] {
    if let cache { return cache }
    guard let data = try? Data(contentsOf: url) else {
      cache = []
      return []
    }
    let decoded = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]]
    if decoded == nil { NSLog("LocateNow: saved events unreadable; starting empty") }
    cache = decoded ?? []
    return cache ?? []
  }

  private func save(_ all: [[String: Any]]) {
    cache = all
    do {
      let data = try JSONSerialization.data(withJSONObject: all)
      try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    } catch {
      NSLog("LocateNow: cannot save background events: \(error.localizedDescription)")
    }
  }
}

/// Small settings saved across launches. Main thread only.
struct BackgroundPrefs {
  let defaults: UserDefaults

  var trackingSettings: StreamSettings? {
    get { (defaults.dictionary(forKey: trackingKey)).flatMap(decodeSettings) }
    nonmutating set {
      if let newValue { defaults.set(encodeSettings(newValue), forKey: trackingKey) } else {
        defaults.removeObject(forKey: trackingKey)
      }
    }
  }

  var geofences: [Geofence] {
    get { ((defaults.array(forKey: geofencesKey) as? [[String: Any]]) ?? []).prefix(maxGeofences).compactMap(decodeGeofence) }
    nonmutating set {
      precondition(newValue.count <= maxGeofences, "at most \(maxGeofences) geofences")
      defaults.set(newValue.map(encodeGeofence), forKey: geofencesKey)
    }
  }

  var dispatcherHandle: Int64 {
    get { (defaults.object(forKey: dispatcherKey) as? NSNumber)?.int64Value ?? 0 }
    nonmutating set { defaults.set(NSNumber(value: newValue), forKey: dispatcherKey) }
  }

  var handlerHandle: Int64 {
    get { (defaults.object(forKey: handlerKey) as? NSNumber)?.int64Value ?? 0 }
    nonmutating set { defaults.set(NSNumber(value: newValue), forKey: handlerKey) }
  }
}

// MARK: Codecs (property-list and JSON compatible; keys named like the Dart fields)

func encodeEvent(_ e: BackgroundEvent) -> [String: Any] {
  var d: [String: Any] = [:]
  if let p = e.position { d["position"] = encodePosition(p) }
  if let g = e.geofence { d["geofence"] = encodeGeofenceEvent(g) }
  if let c = e.trackingStoppedCode { d["trackingStoppedCode"] = c }
  return d
}

func decodeEvent(_ d: [String: Any]) -> BackgroundEvent? {
  let position = (d["position"] as? [String: Any]).flatMap(decodePosition)
  let geofence = (d["geofence"] as? [String: Any]).flatMap(decodeGeofenceEvent)
  let stopped = d["trackingStoppedCode"] as? String
  guard position != nil || geofence != nil || stopped != nil else { return nil }
  return BackgroundEvent(position: position, geofence: geofence, trackingStoppedCode: stopped)
}

func encodePosition(_ p: Position) -> [String: Any] {
  var d: [String: Any] = [
    "latitude": p.latitude, "longitude": p.longitude, "accuracyM": p.accuracyM,
    "timestampMs": p.timestampMs, "ageMs": p.ageMs, "isMocked": p.isMocked, "source": p.source.rawValue,
  ]
  d["altitudeM"] = p.altitudeM
  d["ellipsoidalAltitudeM"] = p.ellipsoidalAltitudeM
  d["altitudeAccuracyM"] = p.altitudeAccuracyM
  d["speedMps"] = p.speedMps
  d["speedAccuracyMps"] = p.speedAccuracyMps
  d["headingDeg"] = p.headingDeg
  d["headingAccuracyDeg"] = p.headingAccuracyDeg
  d["satellites"] = p.satellites
  d["floor"] = p.floor
  d["visitArrivalMs"] = p.visitArrivalMs
  d["visitDepartureMs"] = p.visitDepartureMs
  return d
}

func decodePosition(_ d: [String: Any]) -> Position? {
  guard let lat = d["latitude"] as? Double, let lon = d["longitude"] as? Double,
    let acc = d["accuracyM"] as? Double, let time = (d["timestampMs"] as? NSNumber)?.int64Value
  else { return nil }
  return Position(
    latitude: lat, longitude: lon, accuracyM: acc,
    altitudeM: d["altitudeM"] as? Double, ellipsoidalAltitudeM: d["ellipsoidalAltitudeM"] as? Double,
    altitudeAccuracyM: d["altitudeAccuracyM"] as? Double, speedMps: d["speedMps"] as? Double,
    speedAccuracyMps: d["speedAccuracyMps"] as? Double, headingDeg: d["headingDeg"] as? Double,
    headingAccuracyDeg: d["headingAccuracyDeg"] as? Double, timestampMs: time,
    ageMs: (d["ageMs"] as? NSNumber)?.int64Value ?? 0, isMocked: d["isMocked"] as? Bool ?? false,
    source: (d["source"] as? Int).flatMap(PositionSource.init(rawValue:)) ?? .unknown,
    satellites: (d["satellites"] as? NSNumber)?.int64Value, floor: (d["floor"] as? NSNumber)?.int64Value,
    visitArrivalMs: (d["visitArrivalMs"] as? NSNumber)?.int64Value,
    visitDepartureMs: (d["visitDepartureMs"] as? NSNumber)?.int64Value)
}

func encodeGeofenceEvent(_ e: GeofenceEvent) -> [String: Any] {
  var d: [String: Any] = ["geofenceId": e.geofenceId, "transition": e.transition.rawValue, "timestampMs": e.timestampMs]
  if let p = e.position { d["position"] = encodePosition(p) }
  return d
}

func decodeGeofenceEvent(_ d: [String: Any]) -> GeofenceEvent? {
  guard let id = d["geofenceId"] as? String,
    let transition = (d["transition"] as? Int).flatMap(GeofenceTransition.init(rawValue:)),
    let time = (d["timestampMs"] as? NSNumber)?.int64Value
  else { return nil }
  return GeofenceEvent(
    geofenceId: id, transition: transition, timestampMs: time,
    position: (d["position"] as? [String: Any]).flatMap(decodePosition))
}

func encodeGeofence(_ g: Geofence) -> [String: Any] {
  [
    "id": g.id, "latitude": g.latitude, "longitude": g.longitude, "radiusM": g.radiusM,
    "notifyOnEntry": g.notifyOnEntry, "notifyOnExit": g.notifyOnExit,
  ]
}

func decodeGeofence(_ d: [String: Any]) -> Geofence? {
  guard let id = d["id"] as? String, let lat = d["latitude"] as? Double, let lon = d["longitude"] as? Double,
    let radius = d["radiusM"] as? Double, let entry = d["notifyOnEntry"] as? Bool, let exit = d["notifyOnExit"] as? Bool
  else { return nil }
  return Geofence(id: id, latitude: lat, longitude: lon, radiusM: radius, notifyOnEntry: entry, notifyOnExit: exit)
}

func encodeSettings(_ s: StreamSettings) -> [String: Any] {
  var d: [String: Any] = [
    "accuracy": s.accuracy.rawValue, "distanceFilterM": s.distanceFilterM, "intervalMs": s.intervalMs,
    "maxUpdateDelayMs": s.maxUpdateDelayMs, "background": s.background, "activityType": s.activityType.rawValue,
    "pauseAutomatically": s.pauseAutomatically, "mode": s.mode.rawValue,
  ]
  d["notificationTitle"] = s.notificationTitle
  d["notificationText"] = s.notificationText
  return d
}

func decodeSettings(_ d: [String: Any]) -> StreamSettings? {
  guard let accuracy = (d["accuracy"] as? Int).flatMap(LocationAccuracy.init(rawValue:)),
    let distance = d["distanceFilterM"] as? Double,
    let activity = (d["activityType"] as? Int).flatMap(ActivityType.init(rawValue:)),
    let mode = (d["mode"] as? Int).flatMap(LocationMode.init(rawValue:))
  else { return nil }
  return StreamSettings(
    accuracy: accuracy, distanceFilterM: distance, intervalMs: (d["intervalMs"] as? NSNumber)?.int64Value ?? 0,
    maxUpdateDelayMs: (d["maxUpdateDelayMs"] as? NSNumber)?.int64Value ?? 0, background: d["background"] as? Bool ?? true,
    activityType: activity, pauseAutomatically: d["pauseAutomatically"] as? Bool ?? false, mode: mode,
    notificationTitle: d["notificationTitle"] as? String, notificationText: d["notificationText"] as? String)
}
