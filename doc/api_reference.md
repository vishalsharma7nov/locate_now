# API reference: which call gives which values

Every public function of `locate_now`, what it returns, which
values are filled on each platform, and which errors it can throw. For
step-by-step use see the [usage guide](usage_guide.md); for whole features see
the [recipes](recipes.md).

```dart
import 'package:locate_now/locate_now.dart';

final location = LocateNow(); // cheap; all instances share one native plugin
```

Platforms: **A** = Android, **i** = iOS, **m** = macOS, **W** = web.

## 1. Quick map

| I want… | Call | You get |
|---|---|---|
| Whether I can get a fix now, and if not why | `getStatus()` | [`LocationStatus`](#41-locationstatus), then `.blocker` / `.canGetLocation` |
| To react when the user changes permission or the switch | `statusChanges` | `Stream<LocationStatus>` |
| Only the permission | `checkPermission()` | `LocationPermission` |
| Only the location switch | `isLocationServiceEnabled()` | `bool` |
| To ask for permission | `requestPermission({always})` | `LocationPermission` after the dialog |
| Precise instead of approximate | `requestPrecise(purposeKey:)` | `bool` precise now |
| The user to turn location on | `requestServiceEnable()` | `bool` switch on now |
| The tracking notification to be visible (Android 13+) | `requestNotificationPermission()` | `bool` |
| A fast, free, maybe old fix | `getLastKnownPosition({maxAge})` | [`Position?`](#42-position) |
| One fresh fix | `getCurrentPosition(...)` | [`Position`](#42-position) |
| Live fixes while the app is open | `getPositionStream(...)` | `Stream<Position>` |
| Fixes after the app is closed | `startBackgroundTracking(...)` + `registerBackgroundHandler` | [`BackgroundEvent`](#45-backgroundevent) batches |
| Enter/leave alerts for a place | `addGeofence(Geofence)` + `registerBackgroundHandler` | [`GeofenceEvent`](#44-geofence-and-geofenceevent) in `BackgroundEvent` |
| Compass direction | `getHeadingStream({filterDeg})` | [`Stream<Heading>`](#43-heading) |
| Distance or direction between two points | `distanceBetween`, `bearingBetween`, `p.distanceTo(q)`, `p.bearingTo(q)` | `double` metres / degrees |
| To store or share only an approximate location | `p.rounded(meters:)` | `Position` on a grid |
| To drop GPS jumps and bad fixes | `stream.transform(PositionFilter(...))` | filtered `Stream<Position>` |
| Why a call failed | `on LocationException catch (e)` | `e.reason` ([`LocationFailure`](#5-errors)), `e.reason.recovery` |

## 2. Status and permission

None of these show a dialog unless the name says *request*.

| Function | Returns | Notes | Errors |
|---|---|---|---|
| `getStatus()` | `Future<LocationStatus>` | Everything that decides whether a fix works (see [4.1](#41-locationstatus)). | rarely `unknown` |
| `statusChanges` (getter) | `Stream<LocationStatus>` | Current status on listen, then every change (settings, switch, app resumed). Equal statuses dropped. All listeners share one native subscription. Runs until cancelled. | – |
| `checkPermission()` | `Future<LocationPermission>` | `getStatus().permission`. | – |
| `isLocationServiceEnabled()` | `Future<bool>` | `getStatus().serviceEnabled`. W: always `true`. | – |
| `requestPermission({bool always = false})` | `Future<LocationPermission>` | Shows the system dialog when allowed. `always: true` also asks for background (A 11+: opens settings; i: upgrade prompt at most once). W: asks the browser by requesting one fix. Waits for the user without a limit. | `missingPermissionDeclaration`, `noActivity`, `requestInProgress` |
| `requestPrecise({required String purposeKey})` | `Future<bool>` | `true` when precise afterwards. i/m: temporary full accuracy; `purposeKey` must be a key of `NSLocationTemporaryUsageDescriptionDictionary`. A: asks for `ACCESS_FINE_LOCATION` again, key ignored. | `ArgumentError` for an empty key |
| `requestServiceEnable()` | `Future<bool>` | `true` when the switch is on. A: Google Play dialog (settings without Play services). i/m/W: no dialog, returns the current state. | `noActivity`, `requestInProgress` |
| `requestNotificationPermission()` | `Future<bool>` | A 13+: asks for `POST_NOTIFICATIONS`. Always `true` elsewhere. | `missingPermissionDeclaration`, `noActivity`, `requestInProgress` |

`LocationPermission` values: `denied`, `deniedForever`, `whileInUse`, `always`,
`restricted` (i/m only). Use `permission.isGranted` for "whileInUse or always".

**Examples**

```dart
// Read the status. Never shows a dialog.
final LocationStatus status = await location.getStatus();
status.permission;     // LocationPermission.whileInUse
status.precise;        // true (false = approximate only)
status.serviceEnabled; // true
status.canGetLocation; // true
status.blocker;        // null, or e.g. LocationFailure.serviceDisabled

// Only one fact.
final LocationPermission permission = await location.checkPermission();
permission.isGranted;  // true for whileInUse and always
final bool switchOn = await location.isLocationServiceEnabled(); // true

// React to changes (settings, the location switch, app resumed).
final StreamSubscription<LocationStatus> sub =
    location.statusChanges.listen((LocationStatus s) {
  // First event: the current status. Then one per change.
  s.blocker; // e.g. LocationFailure.permissionDenied after the user revoked it
});
await sub.cancel(); // when the screen closes

// Ask for permission.
final LocationPermission after = await location.requestPermission();
// whileInUse / always: granted; denied: ask later;
// deniedForever: only openAppSettings() helps now.
final LocationPermission background =
    await location.requestPermission(always: true); // always, or unchanged

// Approximate -> precise.
final bool precise = await location.requestPrecise(
  purposeKey: 'NearbyStores', // key in NSLocationTemporaryUsageDescriptionDictionary
); // true when precise is allowed now

// Location switch and notifications.
final bool on = await location.requestServiceEnable(); // true when switched on
final bool notify = await location.requestNotificationPermission(); // true when allowed
```

## 3. Fixes, streams, compass, background

### `getLastKnownPosition({Duration? maxAge})` → `Future<Position?>`

The fix the device already has. No GPS use, returns at once. `null` when there
is none, or when it is older than `maxAge` (default: any age).
W: the browser's cached fix, if any.

```dart
// A cached fix: fast, no GPS. Null when there is none or it is too old.
final Position? cached =
    await location.getLastKnownPosition(maxAge: const Duration(minutes: 5));
if (cached != null) {
  cached.latitude;  // 28.6139
  cached.longitude; // 77.2090
  cached.age;       // Duration, e.g. 0:02:10.000000
}
```

### `getCurrentPosition(...)` → `Future<Position>`

| Parameter | Default | Range / meaning |
|---|---|---|
| `accuracy` | `LocationAccuracy.high` | `lowest`, `low`, `balanced`, `high`, `best`. W: `high` and `best` ask for high accuracy, the rest don't. |
| `timeout` | 15 s | 1 ms to 2 min |
| `maxAge` | `Duration.zero` | Accept a cached fix up to this old (max 1 h). |
| `desiredAccuracyM` | `null` | Keep listening until a fix is this accurate; at `timeout` return the best one seen. |

Errors: `permissionDenied`, `permissionDeniedForever`, `permissionRestricted`,
`serviceDisabled`, `timeout`, `locationUnavailable`, `tooManyRequests`.

> Android emulators: `balanced` and lower need Wi-Fi/cell location and
> usually time out. Use `high` there.

```dart
// One fresh fix.
final Position p = await location.getCurrentPosition();
p.latitude;    // 28.6139
p.longitude;   // 77.2090
p.accuracyM;   // 5.0 (metres, 68% confidence)
p.altitudeM;   // 216.4, or null when not measured
p.speedMps;    // 0.0, or null
p.source;      // PositionSource.fused / gps / network / passive / unknown
p.isMocked;    // false
p.timestamp;   // DateTime (UTC) of the fix

// Accept a 30 s old fix, and wait (up to 20 s) for one within 25 m.
final Position good = await location.getCurrentPosition(
  maxAge: const Duration(seconds: 30),
  desiredAccuracyM: 25,
  timeout: const Duration(seconds: 20),
); // the most accurate fix seen; throws timeout only when none arrived

// Failure: the reason says why and what to do next.
try {
  await location.getCurrentPosition(timeout: const Duration(seconds: 10));
} on LocationException catch (e) {
  e.reason;          // e.g. LocationFailure.serviceDisabled
  e.reason.recovery; // LocationRecovery.enableLocationService
}
```

### `getPositionStream(...)` → `Stream<Position>`

Fixes until you cancel. Each listen starts its own native request.

| Parameter | Default | Platforms | Meaning |
|---|---|---|---|
| `accuracy` | `high` | all | As above. |
| `distanceFilterM` | 0 | all | Minimum metres between fixes (0 to 100 000). |
| `interval` | 1 s | A | Target time between fixes. |
| `maxUpdateDelay` | 0 | A | Batch fixes to save battery. |
| `mode` | `continuous` | all | `significantChanges` (~500 m, low power; A/i/m), `visits` (i only). W: only `continuous`. |
| `background` | `false` | A/i | Keep running while the app is hidden. A: shows a notification. |
| `activityType` | `other` | i/m | Battery hint: `automotive`, `fitness`, `otherNavigation`, `airborne`. |
| `pauseAutomatically` | `false` | i/m | Let the system pause updates when still. |
| `notificationTitle`, `notificationText`, `notificationIcon`, `notificationStopLabel` | `null` | A | Background notification text, small icon (drawable name), and an optional "Stop" action. |

The stream emits `LocationException` errors and ends when permission or the
location switch is lost. W: `background` or a non-continuous mode fails with
`unsupportedPlatform`.

```dart
// Live fixes, at least 10 m apart, with GPS jumps removed.
final StreamSubscription<Position> track = location
    .getPositionStream(distanceFilterM: 10)
    .transform(PositionFilter(maxAccuracyM: 30))
    .listen(
      (Position p) {
        p.latitude; // one value per fix, until cancelled
      },
      onError: (Object e) {
        // LocationException, e.g. permissionDenied when access was removed
      },
    );
await track.cancel(); // stops GPS use

// Android, also while the app is hidden (shows a notification).
final Stream<Position> hidden = location.getPositionStream(
  background: true,
  notificationTitle: 'Recording your run',
  notificationStopLabel: 'Stop',
);
```

### `getHeadingStream({double filterDeg = 1})` → `Stream<Heading>`

Compass readings that changed by at least `filterDeg` (0 to 180). Needs no
location permission (true north needs a known location).
A, i only. m and W fail with `sensorUnavailable` / `unsupportedPlatform`.

```dart
final StreamSubscription<Heading> compass =
    location.getHeadingStream(filterDeg: 2).listen((Heading h) {
  h.magneticHeadingDeg; // 87.0 (0 = north, 90 = east)
  h.trueHeadingDeg;     // 88.1, or null until a location is known
  h.accuracyDeg;        // 5.0, or null
  h.needsCalibration;   // true: ask the user to move the phone in a figure 8
});
await compass.cancel();
```

### Background tracking

| Function | Returns | Notes |
|---|---|---|
| `startBackgroundTracking(...)` | `Future<void>` | Same options as `getPositionStream` (interval default 5 s). Native code owns it: it keeps running when the app is closed (A: foreground service, restarted after the system kills it; i: until the app is terminated, or across relaunches in `significantChanges`/`visits`). Fixes are saved on the device and delivered as `BackgroundEvent`s. Start it while the app is visible. Errors: `missingPermissionDeclaration`, `backgroundNotAllowed`, `permissionDenied*`, `serviceDisabled`. W: `unsupportedPlatform`. |
| `stopBackgroundTracking()` | `Future<void>` | Saved events stay until handled. |
| `isBackgroundTracking()` | `Future<bool>` | Survives app restarts. W: `false`. |
| `static registerBackgroundHandler(handler)` | `Future<void>` | `handler` is a **top-level or static** `Future<void> Function(List<BackgroundEvent>)`. Call it in `main()` before `runApp`. Gets batches of up to 100 events, oldest first; at most 1000 are kept (the oldest are dropped). A: also runs in a background engine when the app is closed. |
| `static clearBackgroundHandler()` | `Future<void>` | Saved events wait for the next registration. |

```dart
// 1. A top-level handler, registered in main() before runApp.
@pragma('vm:entry-point')
Future<void> onBackgroundEvents(List<BackgroundEvent> events) async {
  for (final BackgroundEvent e in events) {
    final Position? fix = e.position;          // a background fix, or null
    final GeofenceEvent? fence = e.geofence;   // a geofence event, or null
    final LocationFailure? stopped = e.trackingStopped; // why tracking ended, or null
    if (fix != null) {
      fix.latitude; // save or upload it
    } else if (fence != null) {
      fence.geofenceId; // 'office'
      fence.transition; // GeofenceTransition.enter / exit
    } else if (stopped != null) {
      stopped; // e.g. LocationFailure.serviceDisabled; start again after fixing it
    }
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await LocateNow.registerBackgroundHandler(onBackgroundEvents);
  runApp(const MyApp());
}

// 2. Start and stop, while the app is visible.
await location.startBackgroundTracking(
  distanceFilterM: 50,
  notificationTitle: 'Delivery in progress',
  notificationStopLabel: 'Stop',
);
final bool running = await location.isBackgroundTracking(); // true, also after a restart
await location.stopBackgroundTracking();
```

### Geofences

| Function | Returns | Notes |
|---|---|---|
| `addGeofence(Geofence)` | `Future<void>` | Watches entering and leaving, also when the app is closed. Replaces one with the same id; a device already inside reports `enter`. Needs precise location and "Allow all the time" / "Always"; i 17+ / m 14+. Max 100 (A) / 20 (i/m), then `limitReached`. A without Play services: `unsupportedPlatform`. |
| `removeGeofence(String id)` | `Future<void>` | No error when there is none. |
| `getGeofences()` | `Future<List<Geofence>>` | The ones being watched. A: restored after a force stop on the next app start. |

```dart
await location.addGeofence(Geofence(
  id: 'office',
  latitude: 28.6139,
  longitude: 77.2090,
  radiusM: 200,
  notifyOnEntry: true,
  notifyOnExit: true,
)); // events arrive in onBackgroundEvents above

final List<Geofence> fences = await location.getGeofences();
fences.map((Geofence g) => g.id); // ('office')

await location.removeGeofence('office');
```

### Settings and diagnostics

| Function | Returns | Notes |
|---|---|---|
| `openAppSettings()` | `Future<bool>` | The app's settings page (fix `deniedForever`). W: `false`. |
| `openLocationSettings()` | `Future<bool>` | System location settings. i: opens app settings instead. W: `false`. |
| `openBatteryOptimizationSettings()` | `Future<bool>` | A: battery optimisation list. `false` elsewhere. |
| `setDebugLogging(bool)` | `Future<void>` | Logs native decisions to logcat / the system log. Never coordinates. |
| `static onError` | `void Function(LocationException)?` | Sees every `LocationException` before your code does (for logging). |

```dart
final bool opened = await location.openAppSettings(); // true when the page opened
await location.openLocationSettings();                // iOS: opens app settings
await location.openBatteryOptimizationSettings();     // Android only; false elsewhere

await location.setDebugLogging(true); // native decisions in logcat / Console

// See every error once, for crash reporting.
LocateNow.onError = (LocationException e) {
  e.reason.code; // 'SERVICE_DISABLED' (never contains coordinates)
};
```

## 4. Values returned

### 4.1 `LocationStatus`

| Field | Type | A | i | m | W |
|---|---|---|---|---|---|
| `permission` | `LocationPermission` | ✓ | ✓ | ✓ | ✓ (`denied` = prompt, `deniedForever` = blocked) |
| `precise` | `bool` | fine vs coarse | full vs reduced accuracy | full vs reduced | = granted |
| `serviceEnabled` | `bool` | location switch | Location Services | Location Services | always `true` |
| `playServicesAvailable` | `bool` | Google Play services usable | `true` | `true` | `true` |
| `shouldShowRationale` | `bool` | show your explanation first | `false` | `false` | `false` |
| `backgroundDeclared` | `bool` | foreground service declared | `UIBackgroundModes` has `location` | ✓ | `false` |
| `notificationsAllowed` | `bool` | A 13+ notifications on | `true` | `true` | `true` |
| `batteryOptimized` | `bool` | battery optimisation applies | Low Power Mode on | `false` | `false` |
| `locationButtonOnly` | `bool` | A 17+: fine location only through the location button | `false` | `false` | `false` |

Extensions: `status.blocker` → `LocationFailure?` (why a fix would fail now;
permission is reported before the switch), `status.canGetLocation` → `bool`.

### 4.2 `Position`

Returned by `getLastKnownPosition`, `getCurrentPosition`, `getPositionStream`,
and inside `BackgroundEvent` / `GeofenceEvent`. A `null` field means the
device did not measure it.

| Field | Type, unit | A | i / m | W |
|---|---|---|---|---|
| `latitude`, `longitude` | `double`, degrees WGS84 | ✓ | ✓ | ✓ |
| `accuracyM` | `double`, m (68%) | ✓ | ✓ | ✓ |
| `altitudeM` | `double?`, m above sea level | A 14+, when the provider reports it | when altitude is valid | `null` |
| `ellipsoidalAltitudeM` | `double?`, m above WGS84 ellipsoid | when altitude is reported | when altitude is valid | when the browser reports it |
| `altitudeAccuracyM` | `double?`, m | A 8+ | when altitude is valid | when reported |
| `speedMps` | `double?`, m/s | when reported | when valid | when reported |
| `speedAccuracyMps` | `double?`, m/s | A 8+ | when valid | `null` |
| `headingDeg` | `double?`, ° from true north (direction of travel, not the compass) | when reported | when valid | when moving |
| `headingAccuracyDeg` | `double?`, ° | A 8+ | when valid | `null` |
| `timestampMs` | `int`, ms since epoch (UTC) | ✓ | ✓ | ✓ |
| `ageMs` | `int`, ms old when it reached Dart | ✓ (monotonic clock) | ✓ | ✓ |
| `isMocked` | `bool` | mock provider | simulated by software | always `false` |
| `source` | `PositionSource` | `gps`, `network`, `fused`, `passive` by provider | always `fused` | always `unknown` |
| `satellites` | `int?` | GPS provider only | `null` | `null` |
| `floor` | `int?` | `null` | when the venue supports it | `null` |
| `visitArrivalMs`, `visitDepartureMs` | `int?`, ms since epoch | `null` | i, `visits` mode only (departure `null` while still there) | `null` |

Extensions: `p.timestamp` → UTC `DateTime`, `p.age` → `Duration`,
`p.distanceTo(q)` (m), `p.bearingTo(q)` (°), `p.rounded(meters:)` (privacy grid;
`accuracyM` becomes at least `meters`, other fields are kept).

### 4.3 `Heading`

| Field | Type | Meaning |
|---|---|---|
| `magneticHeadingDeg` | `double` | Degrees clockwise from magnetic north, top of the device (portrait). |
| `trueHeadingDeg` | `double?` | From true north; `null` until a location is known. |
| `accuracyDeg` | `double?` | Expected error; `null` when unknown. |
| `needsCalibration` | `bool` | Ask the user to move the phone in a figure 8. |
| `timestampMs` | `int` | ms since epoch. |

### 4.4 `Geofence` and `GeofenceEvent`

`Geofence` (you create it; `getGeofences` returns it): `id` (unique, up to 200
characters), `latitude`, `longitude`, `radiusM`, `notifyOnEntry`,
`notifyOnExit`.

`GeofenceEvent` (delivered to the background handler): `geofenceId`,
`transition` (`enter` / `exit`), `timestampMs`, `position` (A: the fix that
triggered it, when known; otherwise `null`).

### 4.5 `BackgroundEvent`

Exactly one of these is set:

| Field | Set when |
|---|---|
| `position` | A fix from `startBackgroundTracking`. |
| `geofence` | A geofence was entered or left. |
| `trackingStoppedCode` | Background tracking ended on its own (location switched off, permission removed). Read it as `event.trackingStopped` → `LocationFailure?`. Tracking is not restarted. |

## 5. Errors

Every failure is a `LocationException`:
`e.reason` (`LocationFailure`), `e.reason.code` (native code string),
`e.reason.recovery` (`LocationRecovery`, what to do next), and `e.message`
(English detail for logs, never coordinates). Bad arguments throw
`ArgumentError` / `RangeError` instead.

| `LocationFailure` | Recovery | Typical source |
|---|---|---|
| `permissionDenied` | `requestPermission` | any fix call |
| `permissionDeniedForever` | `openAppSettings` | any fix call; W when the browser blocks |
| `permissionRestricted` | `none` | i/m parental controls, device management |
| `backgroundPermissionDenied` | `requestPermission` | `addGeofence`, background tracking without "Always" |
| `missingPermissionDeclaration` | `fixAppConfiguration` | manifest / Info.plist entry missing; message names it |
| `serviceDisabled` | `enableLocationService` | location switch off |
| `timeout` | `retry` | `getCurrentPosition` |
| `locationUnavailable` | `retry` | no signal, provider error |
| `sensorUnavailable` | `none` | `getHeadingStream` without a compass |
| `backgroundNotAllowed` | `retry` | A refused to start the service from the background |
| `noActivity` | `retry` | A dialog with no visible activity |
| `requestInProgress` | `retry` | another dialog already open |
| `tooManyRequests` | `retry` | too many requests at once |
| `limitReached` | `reduceUsage` | geofence limit |
| `unsupportedPlatform` | `none` | feature missing on this platform or OS version |
| `unknown` | `retry` | anything else; see `message` |

**Example: one place that turns any failure into the next step**

```dart
Future<void> recover(LocationException e) async {
  switch (e.reason.recovery) {
    case LocationRecovery.requestPermission:
      await location.requestPermission();
    case LocationRecovery.openAppSettings:
      await location.openAppSettings();
    case LocationRecovery.enableLocationService:
      await location.requestServiceEnable();
    case LocationRecovery.retry:
      // Show "Try again".
      break;
    case LocationRecovery.fixAppConfiguration:
      // A developer error: e.message names the missing manifest/Info.plist entry.
      break;
    case LocationRecovery.reduceUsage:
      // Remove an old geofence first.
      break;
    case LocationRecovery.none:
      // Offer a typed address instead.
      break;
  }
}
```

## 6. Helpers and limits

| Name | Gives |
|---|---|
| `distanceBetween(lat1, lon1, lat2, lon2)` | Great-circle distance in metres. |
| `bearingBetween(lat1, lon1, lat2, lon2)` | Initial bearing, 0–360°. |
| `PositionFilter({maxAccuracyM = 100, maxSpeedMps = 85, dropMocked = false})` | Stream transformer that drops inaccurate, out-of-order, impossible-speed (GPS jump) and optionally mocked fixes. Errors pass through. |
| `LocateNow.defaultTimeout` / `maxTimeout` | 15 s / 2 min |
| `LocateNow.maxInterval` | 1 h (interval, batching delay, `maxAge`) |
| `LocateNow.maxDistanceFilterM` | 100 000 m |
| `LocateNow.maxTextLength` | 200 characters (purpose key, notification text, geofence id) |
| `LocateNow.maxGeofencesAndroid` / `maxGeofencesApple` | 100 / 20 |

```dart
final double metres = distanceBetween(28.6139, 77.2090, 28.6200, 77.2100); // ~685
final double degrees = bearingBetween(28.6139, 77.2090, 28.6200, 77.2100); // ~8.2

final Position here = await location.getCurrentPosition();
final Position shop = Position(
  latitude: 28.62, longitude: 77.21, accuracyM: 0,
  timestampMs: 0, ageMs: 0, isMocked: false, source: PositionSource.unknown,
);
here.distanceTo(shop); // metres
here.bearingTo(shop);  // degrees from north

// Share only a ~1 km area.
final Position approx = here.rounded(meters: 1000);
approx.accuracyM; // >= 1000
```

## 7. Related packages and testing

- **`locate_now_button`**: `LocationButton(onResult: (bool granted) {...}, onError: (String message) {...}, text:, colors, fallback:)`, Android 17's system location button. `onResult` gets `true` when precise location is granted for this session; then call `getCurrentPosition()`.
- **`package:locate_now/testing.dart`**: `FakeLocateNowPlatform` returns the statuses, fixes, GPX replays and background events you give it, so widget tests need no device. See [Testing your app](usage_guide.md#testing-your-app).

**Location button (Android 17)**

```dart
LocationButton(
  text: LocationButtonText.nearMyPreciseLocation,
  onResult: (bool granted) async {
    if (!granted) return;                               // user said no
    final Position p = await location.getCurrentPosition(); // precise for this session
  },
  onError: (String message) {
    // e.g. 'Unable to bind location button service.': show your own button
  },
  fallback: FilledButton(onPressed: askNormally, child: const Text('Use my location')),
)
```

**Widget test with the fake**

```dart
import 'package:locate_now/testing.dart';

testWidgets('shows the fix', (WidgetTester tester) async {
  final FakeLocateNowPlatform fake = FakeLocateNowPlatform()
    ..currentPosition = Position(
      latitude: 28.6139, longitude: 77.2090, accuracyM: 5,
      timestampMs: 0, ageMs: 0, isMocked: false, source: PositionSource.gps,
    );
  LocateNowPlatform.instance = fake;

  final Position p = await LocateNow().getCurrentPosition();
  expect(p.latitude, 28.6139);                 // what you set
  expect(fake.calls, contains('getCurrentPosition'));

  fake.status = FakeLocateNowPlatform.deniedStatus();
  // Now getCurrentPosition() throws LocationFailure.permissionDenied.
});
```
