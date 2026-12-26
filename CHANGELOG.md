## Unreleased

### Removed

- **GitHub Actions and Dependabot:** the `ci`, `publish` and `scorecard` workflows
  and `.github/dependabot.yml`. Nothing runs on GitHub any more: run `tool/check.sh`
  before a pull request or release, and publish to pub.dev by hand (see
  CONTRIBUTING.md). No change to the package or for apps that use it.

## 0.3.1

### Fixed

- **Android build failed in apps that keep AGP's old DSL** (`android.newDsl=false`,
  for example because the `com.google.protobuf` Gradle plugin needs it): Gradle
  stopped in `android/build.gradle.kts` with `DefaultAndroidSourceSet_Decorated
  cannot be cast to ... AndroidLibrarySourceSet`. The plugin no longer sets
  `sourceSets`; AGP's built-in Kotlin already compiles `src/main/kotlin` and
  `src/test/kotlin`. Nothing to change in your app: update to 0.3.1.

## 0.3.0

Background tracking after the app is closed, geofences, compass, macOS and web,
test helpers, and open-source release files.

### Breaking changes

- **Renamed from `location_coordinates` to `locate_now`** (never published under
  the old name). Update the dependency and imports:

  | Before | After |
  |---|---|
  | `location_coordinates: ^0.2.0` | `locate_now: ^0.3.0` |
  | `import 'package:location_coordinates/location_coordinates.dart';` | `import 'package:locate_now/locate_now.dart';` |
  | `LocationCoordinates()` | `LocateNow()` |
  | `LocationCoordinatesPlatform`, `FakeLocationCoordinatesPlatform` | `LocateNowPlatform`, `FakeLocateNowPlatform` |
  | Android package `com.hovr.location_coordinates` | `com.hovr.locate_now` |

Most apps need no other change. Code that builds the package's types itself (test
fakes, custom platforms) or switches exhaustively over its enums does.

| Before (0.2.0) | After (0.3.0) | What to do |
|---|---|---|
| `LocationFailure` had 13 values; `LocationRecovery` 6 | New `backgroundPermissionDenied`, `sensorUnavailable`, `limitReached`; new `LocationRecovery.reduceUsage` | Exhaustive `switch`: add the cases, e.g. `LocationRecovery.reduceUsage => 'Remove an old geofence'`. |
| `LocationStatus(permission: …, backgroundDeclared: …)` | Also requires `notificationsAllowed`, `batteryOptimized`, `locationButtonOnly` | Pass them, or use `FakeLocateNowPlatform.grantedStatus()` from `package:locate_now/testing.dart`. |
| `Position(…, isMocked: false)` | Also requires `source: PositionSource.…` | Pass `source:` (e.g. `PositionSource.gps`). |
| `StreamSettings(…)` | Also requires `mode: LocationMode.…` | Pass `mode: LocationMode.continuous`. |
| Platform interface `getCurrentPosition(accuracy, timeout)` | `getCurrentPosition(accuracy, timeout, {Duration maxAge = Duration.zero, double? desiredAccuracyM})` | Custom platforms: add the named parameters. |
| Swift sources in `ios/locate_now/` | `darwin/locate_now/`, shared by iOS and macOS | Nothing; run `flutter clean` once if Xcode looks for the old path. |

See [doc/migration.md](doc/migration.md).

### Added

- **API reference** (`doc/api_reference.md`): every function, the values it
  returns on each platform, its errors, and an example of each call.
- **Background tracking that survives the app being closed:**
  `startBackgroundTracking`, `stopBackgroundTracking`, `isBackgroundTracking`.
  Fixes go to a Dart handler registered with
  `LocateNow.registerBackgroundHandler`. On Android it runs in a
  headless engine after the process is killed (the service restarts itself).
  Events wait on the device, at most 1000, until handled.
- **Stop reason:** when tracking ends on its own (switch off, permission
  removed), the handler gets one event with `trackingStopped`.
- **Geofences:** `addGeofence`, `removeGeofence`, `getGeofences`; enter and exit
  events, also when the app is closed; restored after reboot, app update and
  force stop. Android `GeofencingClient`; Apple `CLMonitor` (iOS 17 / macOS 14).
- **Low-power modes:** `LocationMode.significantChanges` (all platforms) and
  `LocationMode.visits` (iOS).
- **Compass:** `getHeadingStream` (magnetic and true north, calibration hint).
- `getCurrentPosition(maxAge:, desiredAccuracyM:)`: reuse a recent fix; wait for
  a target accuracy and return the best fix at the timeout.
- `requestNotificationPermission()` (Android 13+), `openBatteryOptimizationSettings()`.
- Notification options: `notificationIcon`, `notificationStopLabel` (adds a Stop button).
- `LocationStatus.notificationsAllowed`, `batteryOptimized` (Android battery
  optimization, iOS Low Power Mode), `locationButtonOnly` (Android 17).
- `Position.source`, `satellites`, `floor`, `visitArrivalMs`, `visitDepartureMs`.
- Helpers: `distanceBetween`, `bearingBetween`, `Position.distanceTo`,
  `bearingTo`, `rounded(meters:)`, and the `PositionFilter` stream transformer.
- **macOS** and **web** support.
- `package:locate_now/testing.dart`: `FakeLocateNowPlatform`
  and `parseGpx` / `replayGpx` for widget tests.
- `setDebugLogging`: native decisions to logcat / Console, never coordinates.
- Docs: getting started, usage guide, recipes, troubleshooting (vendor battery
  savers), architecture, migration. Example app with one page per kind of app.
- Open-source files: BSD-3-Clause license, contributing guide, code of conduct,
  security policy, CI (with a 90 % coverage gate and workflow lint), tag-based
  publishing to pub.dev, OpenSSF Scorecard, Dependabot.

### Changed

- All `statusChanges` listeners share one native subscription; a late listener
  gets the latest status at once.
- Requests left running by a hot restart are stopped on the first call.
- Pigeon (31.1.0) and JNIgen (1.1.1) are pinned exactly.

### Fixed

- Android without Google Play services: `balanced` and `low` accuracy picked a
  provider that never delivers a fix without a network provider; GPS is used
  now when precise permission is granted.
- Apple: background events now keep `Position.satellites`.

## 0.2.0

Rebuild for any app category, the 2026 store policies, and safety rules.

### Breaking changes

| Before (0.1.0) | After (0.2.0) | What to do |
|---|---|---|
| Plugin manifest declared `ACCESS_FINE_LOCATION` and `ACCESS_COARSE_LOCATION` | Plugin declares nothing | Add `ACCESS_COARSE_LOCATION` (and `ACCESS_FINE_LOCATION` only if needed) to your `AndroidManifest.xml`. Google Play now requires a declaration for every app shipping `ACCESS_FINE_LOCATION`. |
| `getCurrentPosition()` returned `Position?` (`null` on timeout) | Returns `Position`; throws `LocationException(LocationFailure.timeout)` | `final p = await getCurrentPosition(); if (p == null) …` → `try { final p = await getCurrentPosition(); } on LocationException catch (e) { if (e.reason == LocationFailure.timeout) … }` |
| `LocationPermissionDeniedException`, `LocationServiceDisabledException`, `LocationException(code, message)` | One `LocationException(reason, message)` with `reason: LocationFailure` | `on LocationPermissionDeniedException` → `on LocationException catch (e) { if (e.reason == LocationFailure.permissionDenied) … }` |
| `LocationException.code` (String) | `LocationException.reason.code` | Switch on `reason` instead of comparing strings. |
| `Position.altitudeM` was ellipsoid (Android) or sea level (iOS) | `altitudeM` is always sea level; `ellipsoidalAltitudeM` added | Use `ellipsoidalAltitudeM` for GPS height on both platforms. |
| `getPositionStream(accuracy, distanceFilterM, interval)` | Same, plus `maxUpdateDelay`, `background`, `activityType`, `pauseAutomatically`, `notificationTitle`, `notificationText` | No change needed unless you want the new options. |
| `checkPermission()` / `isLocationServiceEnabled()` were native calls | Read `getStatus()` | No change needed. |
| `defaultTimeout` 10 s | 15 s | Pass `timeout:` to keep 10 s. |

### Added

- `getStatus()` and `statusChanges`: permission, precise/approximate, location
  switch, Play services, rationale hint, background declared. Updates on settings
  changes, the location switch, and app resume.
- `LocationStatus.blocker` / `canGetLocation`: the reason a fix would fail, before trying.
- `LocationFailure` (13 reasons) with `LocationRecovery` (next step for the app).
- `requestPrecise()` (Android re-request, iOS temporary full accuracy) and
  `requestServiceEnable()` (Android Google Play in-app dialog).
- `getLastKnownPosition(maxAge:)`; `Position.ageMs` / `age` (monotonic on Android).
- Opt-in background tracking: Android foreground service (`LocationTrackingService`,
  declared by the app); iOS background updates with `CLBackgroundActivitySession`
  (iOS 17+) and `CLServiceSession` (iOS 18+).
- Android fallback to `LocationManager` without Google Play services.
- Checks for missing manifest, Info.plist and service entries (`missingPermissionDeclaration`).
- Streams end with an error when permission or the location switch is lost.
- `LocateNow.onError` hook for logging (no coordinates in errors).
- Store policy guide: `doc/store_compliance.md`.

### Changed

- Android Kotlin is called directly from Dart over JNI (Pigeon native interop,
  `jni` ^1.3.0). iOS stays on Pigeon platform channels. Bridge uses Kotlin
  `suspend`/`Flow` and Swift `async`/`AsyncThrowingStream`.
- Safety limits: at most 8 native requests (`tooManyRequests`); Dart-side time
  limits on calls that do not wait for the user; invalid fixes dropped on both platforms.
- Zero warnings: Kotlin `allWarningsAsErrors`; strict Dart analysis.
- Dependencies: `kotlinx-coroutines-android` / `-play-services` 1.11.0,
  `play-services-base` 18.11.1.
- `tool/regenerate.sh`, `tool/check.sh` and a GitHub Actions workflow.

## 0.1.0

First release.

- `LocateNow` API: `checkPermission`, `requestPermission({always})`,
  `isLocationServiceEnabled`, `getLastKnownPosition`, `getCurrentPosition`,
  `getPositionStream`, `openAppSettings`, `openLocationSettings`.
- `Position` carries latitude, longitude, accuracy, altitude (+ accuracy), speed
  (+ accuracy), heading (+ accuracy), timestamp and a mock flag.
- Position calls never prompt: they throw `LocationPermissionDeniedException`
  without permission and `LocationServiceDisabledException` when location is off.
- Android: Kotlin, Fused Location Provider (`play-services-location` 21.4.0), minSdk 24.
- iOS: Swift, Core Location, iOS 15+, Swift Package Manager only (no podspec).
- Dart ↔ native bridge generated by Pigeon 31 from `pigeon/messages.dart`.
- Requires Flutter 3.50 or later (Dart 3.14).
