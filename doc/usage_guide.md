# Usage guide

What each call returns, field by field and per platform, is in the
[API reference](api_reference.md).

```dart
final location = LocateNow();
```

## Status and permission

`getStatus()` never shows a prompt. `LocationStatus` has:

| Field | Meaning |
|---|---|
| `permission` | `denied`, `deniedForever`, `restricted`, `whileInUse`, `always` |
| `precise` | Precise (true) or approximate location |
| `serviceEnabled` | The device location switch |
| `playServicesAvailable` | Android: Google Play services present |
| `shouldShowRationale` | Android: show your explanation before asking again |
| `backgroundDeclared` | The app declared background support |
| `notificationsAllowed` | The tracking notification can be shown (Android 13+) |
| `batteryOptimized` | Android: battery optimization may stop background work; iOS: Low Power Mode |
| `locationButtonOnly` | Android 17+: fine location is declared only for the system location button |

`status.blocker` is the `LocationFailure` a fix would fail with right now, or
`null`; `status.canGetLocation` is `blocker == null`.

`statusChanges` emits the current status, then every change (settings changed,
switch toggled, app resumed). All listeners share one native subscription, and a
late listener gets the latest status at once.

```dart
location.statusChanges.listen((s) => setState(() => status = s));
```

Ask with `requestPermission()` ("while in use") or `requestPermission(always: true)`.
Ask for "always" only after the user turns on a feature that needs it, and
after your own explanation (Google Play requires a prominent disclosure).

## One fix

```dart
final p = await location.getCurrentPosition(
  accuracy: LocationAccuracy.high,     // default
  timeout: const Duration(seconds: 15), // default; up to 2 minutes
  maxAge: const Duration(seconds: 30),  // reuse a fix up to 30 s old (default 0: always fresh)
  desiredAccuracyM: 50,                 // wait for ±50 m; returns the best fix at the timeout
);
```

`getLastKnownPosition(maxAge: …)` returns the cached fix at once, or `null`.

`accuracy`: `best` and `high` use GPS. `balanced` and `low` save battery but
need Wi-Fi or cell signal: they time out on emulators and on devices with
neither.

## Streams

```dart
final sub = location
    .getPositionStream(distanceFilterM: 10, interval: const Duration(seconds: 2))
    .transform(PositionFilter(maxAccuracyM: 30)) // drop jumps and bad fixes
    .listen(onFix, onError: onError);
// Cancel to stop the GPS:
await sub.cancel();
```

Each listen starts its own native request; at most 8 run at once
(`tooManyRequests`). Use `asBroadcastStream()` to share one.

`mode`:
- `continuous` (default): every fix that passes the filters.
- `significantChanges`: about every 500 m or 5 minutes; much less battery.
- `visits` (iOS only): arrivals and departures (`visitArrivalMs`, `visitDepartureMs`).

`background: true` keeps the stream alive while the app is in the background
(Android shows a notification; iOS shows the blue indicator). It still ends
when the app process ends; for that, use background tracking.

A stream ends with an error when permission or the location switch is lost.

## Background tracking (also after the app is closed)

```dart
await location.requestNotificationPermission(); // Android 13+
await location.startBackgroundTracking(
  distanceFilterM: 20,
  interval: const Duration(seconds: 10),
  notificationTitle: 'Delivery in progress',
  notificationStopLabel: 'End delivery', // adds a Stop button to the notification
);
// later
await location.stopBackgroundTracking();
```

Fixes go to your [background handler](getting_started.md#6-background-handler-only-for-background-tracking-or-geofences),
not to a stream. Tracking survives the app being closed and the process being
killed (Android restarts the service and runs the handler in a headless engine).
It stops when the user taps the Stop action, when you call `stopBackgroundTracking`,
or when location becomes impossible: your handler then gets one event with
`trackingStopped` set to the reason.

iOS: tracking continues while the app is in the background. If iOS ends the
app, tracking resumes the next time the app starts; use
`mode: LocationMode.significantChanges` with "Always" permission to let iOS
relaunch the app when the user moves. A user who swipes the app away has
stopped it on purpose; iOS does not relaunch it for continuous tracking.

## Geofences

```dart
await location.requestPermission(always: true);
await location.addGeofence(Geofence(
  id: 'office',
  latitude: 28.6139, longitude: 77.2090,
  radiusM: 200,              // use 100 m or more for reliable events
  notifyOnEntry: true, notifyOnExit: true,
));
```

Events (`GeofenceEvent`: `geofenceId`, `transition`, `timestampMs`) go to your
background handler, also when the app is closed. A device already inside
reports an entry. Same id replaces. Limits: 100 per app on Android, 20 on iOS
and macOS (`limitReached`). Needs "Always" / "Allow all the time"
(`backgroundPermissionDenied`), precise location, Google Play services on
Android and iOS 17 / macOS 14 on Apple. Geofences survive reboots and app updates.

Transitions can take a few minutes, depending on how often the device gets a fix.

## Compass

```dart
location.getHeadingStream(filterDeg: 2).listen((h) {
  final north = h.trueHeadingDeg ?? h.magneticHeadingDeg; // true north needs a location fix
  if (h.needsCalibration) showFigureEightHint();
});
```

No permission needed. Fails with `sensorUnavailable` on devices without a
compass (and on Macs).

## Distance, bearing and privacy helpers

```dart
final metres = a.distanceTo(b);              // great-circle (haversine)
final degrees = a.bearingTo(b);              // 0..360, from north
final coarse = p.rounded(meters: 1000);      // snap to a ~1 km grid before sending
distanceBetween(lat1, lon1, lat2, lon2);     // the same, without Position
```

`PositionFilter` drops fixes worse than `maxAccuracyM` (default 100 m), jumps
faster than `maxSpeedMps` (default 85 m/s) and, with `dropMocked: true`, mock
locations.

## Errors

Every failure is a `LocationException` with a `reason` (`LocationFailure`) and a
`message`. `reason.recovery` (`LocationRecovery`) is the next step:
`requestPermission`, `openAppSettings`, `enableLocationService`,
`fixAppConfiguration`, `reduceUsage`, `retry` or `none`.

Send them to your logger in one place (they never contain coordinates):

```dart
LocateNow.onError = (e) => logger.warn(e.toString());
```

## Debug logging

`location.setDebugLogging(true)` writes native decisions (provider chosen,
request started, fix rejected) to logcat (tag `LocateNow`) or the
Apple system log. Never coordinates. Off by default.

## Testing your app

`package:locate_now/testing.dart` has `FakeLocateNowPlatform`:

```dart
final fake = FakeLocateNowPlatform()
  ..status = FakeLocateNowPlatform.deniedStatus()
  ..permissionAfterRequest = LocationPermission.whileInUse
  ..replayGpx(gpxText, speed: 10);
LocateNowPlatform.instance = fake;

fake.emitStatus(FakeLocateNowPlatform.grantedStatus());
fake.deliverBackgroundEvents([BackgroundEvent(trackingStoppedCode: 'SERVICE_DISABLED')]);
expect(fake.calls, contains('requestPermission'));
```

`parseGpx(text)` reads `<trkpt>`, `<rtept>` and `<wpt>` points (up to 100 000).
