# locate_now

[![pub package](https://img.shields.io/pub/v/locate_now.svg)](https://pub.dev/packages/locate_now)
[![ci](https://github.com/vishalsharma7nov/locate_now/actions/workflows/ci.yml/badge.svg)](https://github.com/vishalsharma7nov/locate_now/actions/workflows/ci.yml)
[![OpenSSF Scorecard](https://api.securityscorecards.dev/projects/github.com/vishalsharma7nov/locate_now/badge)](https://securityscorecards.dev/viewer/?uri=github.com/vishalsharma7nov/locate_now)
[![License: BSD-3-Clause](https://img.shields.io/badge/license-BSD--3--Clause-blue.svg)](LICENSE)

Device location for Flutter, from native code: one-off fixes, live tracking,
tracking after the app is closed, geofences and the compass. It returns
coordinates only when the user allowed location, and **every failure says why
and what to do next**.

| | Android | iOS | macOS | Web |
|---|:-:|:-:|:-:|:-:|
| Status, permission, one-off and streamed fixes | ✅ | ✅ | ✅ | ✅ |
| Background tracking (also after the app is closed) | ✅ | ✅ | ✅ ¹ | – |
| Low-power mode (significant changes) | ✅ | ✅ | ✅ | – |
| Visits (arrivals and departures) | – | ✅ | – | – |
| Geofences | ✅ ² | ✅ iOS 17+ | ✅ macOS 14+ | – |
| Compass heading | ✅ | ✅ | – ³ | – |

¹ while the app runs · ² needs Google Play services · ³ Macs have no compass

- **Android:** Kotlin, called **directly from Dart over JNI** (no platform
  channel). Fused Location Provider, with a fallback to `LocationManager` on
  devices without Google Play services.
- **iOS / macOS:** Swift and Core Location, **Swift Package Manager**, iOS 15+ / macOS 12+.
- **Web:** the browser Geolocation API (HTTPS only).
- **Store-ready:** declares no permissions itself, so your app asks only for what
  it needs. See [store compliance](doc/store_compliance.md).
- **Testable:** a fake platform and GPX track replay for your widget tests.

<p>
  <img src="doc/images/example_status.png" width="240" alt="Status card and a precise fix">
  <img src="doc/images/example_tracking.png" width="240" alt="A run being recorded with distance">
  <img src="doc/images/example_denied.png" width="240" alt="Location denied, with the reason and a manual address field">
</p>

## Install

```sh
flutter pub add locate_now
```

Requires Flutter 3.50+ (Dart 3.14). Then do the [platform setup](doc/getting_started.md):
a few manifest and Info.plist lines.

## Quick start

```dart
import 'package:locate_now/locate_now.dart';

final location = LocateNow();

Future<Position?> whereAmI() async {
  final status = await location.getStatus();
  if (status.permission == LocationPermission.denied) {
    await location.requestPermission();
  }
  try {
    return await location.getCurrentPosition();
  } on LocationException catch (e) {
    // e.reason says why; e.reason.recovery says what to do.
    switch (e.reason.recovery) {
      case LocationRecovery.openAppSettings:
        await location.openAppSettings();
      case LocationRecovery.enableLocationService:
        await location.requestServiceEnable();
      default:
        break;
    }
    return null; // for example, let the user type an address
  }
}
```

More in the [usage guide](doc/usage_guide.md), the [API reference](doc/api_reference.md) and [recipes](doc/recipes.md):
store finder, live map, fitness run, delivery tracking, geofenced check-in, compass.

## API at a glance

| Method | Returns | Notes |
|---|---|---|
| `getStatus()` / `statusChanges` | `LocationStatus` / stream | Never prompts. Permission, precise, location switch, notifications, battery saving. One shared native subscription. |
| `requestPermission({always})` | `LocationPermission` | Asks only for what the app declared. |
| `requestPrecise({purposeKey})` | `bool` | Approximate → precise (iOS: temporary full accuracy). |
| `requestServiceEnable()` | `bool` | Android: in-app "turn on location" dialog. |
| `requestNotificationPermission()` | `bool` | Android 13+: for the tracking notification. |
| `getLastKnownPosition({maxAge})` | `Position?` | Cached, instant. |
| `getCurrentPosition({accuracy, timeout, maxAge, desiredAccuracyM})` | `Position` | Fresh fix; reuses a fix up to `maxAge` old; waits for `desiredAccuracyM` and returns the best fix at the timeout. |
| `getPositionStream({...mode, background, ...})` | `Stream<Position>` | Continuous, `significantChanges` (low power) or `visits` (iOS). |
| `startBackgroundTracking({...})` / `stopBackgroundTracking()` | – | Keeps tracking after the app is closed; fixes go to your background handler. |
| `addGeofence` / `removeGeofence` / `getGeofences` | – | Enter and exit events, also when the app is closed. |
| `LocateNow.registerBackgroundHandler(fn)` | – | Top-level function that receives background fixes, geofence events and stop reasons. |
| `getHeadingStream({filterDeg})` | `Stream<Heading>` | Magnetic and true north, with a calibration hint. |
| `openAppSettings` / `openLocationSettings` / `openBatteryOptimizationSettings` | `bool` | |
| `setDebugLogging(bool)` | – | Native decisions to logcat / Console. Never logs coordinates. |

Helpers: `distanceBetween`, `bearingBetween`, `position.distanceTo(other)`,
`position.rounded(meters: 1000)` (privacy), `PositionFilter` (drops GPS jumps,
inaccurate and mocked fixes). Full reference: [API docs](https://pub.dev/documentation/locate_now/latest/).

## Every failure has a reason

| `LocationFailure` | When | `recovery` |
|---|---|---|
| `permissionDenied` | Not granted yet | `requestPermission` |
| `permissionDeniedForever` | Denied; the system will not ask again | `openAppSettings` |
| `permissionRestricted` | Parental controls or device management | `none` |
| `backgroundPermissionDenied` | Geofences need "Allow all the time" / "Always" | `requestPermission` |
| `missingPermissionDeclaration` | A manifest, Info.plist or service entry is missing (the message names it) | `fixAppConfiguration` |
| `serviceDisabled` | Location switch off | `enableLocationService` |
| `timeout` | No fix in time | `retry` |
| `locationUnavailable` | No signal, no provider | `retry` |
| `sensorUnavailable` | No compass | `none` |
| `backgroundNotAllowed` | Android refused to start the service (app not visible) | `retry` |
| `noActivity` / `requestInProgress` / `tooManyRequests` | Temporary | `retry` |
| `limitReached` | Too many geofences (100 Android, 20 Apple) | `reduceUsage` |
| `unsupportedPlatform` | Feature not on this platform | `none` |
| `unknown` | Anything else (the message has the native code) | `retry` |

Bad arguments throw `ArgumentError` / `RangeError` before anything reaches native code.
When background tracking stops on its own (switch off, permission removed),
your handler gets one last event: `event.trackingStopped` gives the reason.

## Testing your app

```dart
import 'package:locate_now/testing.dart';

final fake = FakeLocateNowPlatform()
  ..replayGpx(File('test/run.gpx').readAsStringSync(), speed: 20);
LocateNowPlatform.instance = fake;
// Your widget now gets the recorded track from getPositionStream().
```

## Documentation

- [Getting started](doc/getting_started.md): install and platform setup
- [Usage guide](doc/usage_guide.md): every feature, explained
- [API reference](doc/api_reference.md): every function, what it returns on each platform, with examples
- [Recipes](doc/recipes.md): complete examples per kind of app
- [Troubleshooting](doc/troubleshooting.md): no fix, background killed, vendor battery savers
- [Store compliance](doc/store_compliance.md): Google Play and App Store rules
- [Architecture](doc/architecture.md): how it works inside
- [Migration](doc/migration.md): upgrading from 0.2
- [Example app](example/): one page per kind of app

## Related

- Android 17's system location button (one tap, one session of precise
  location) is in the separate package
  [`locate_now_button`](packages/locate_now_button/), so apps
  that do not use it do not need compileSdk 37.

## Contributing

Issues and pull requests are welcome: see [CONTRIBUTING.md](CONTRIBUTING.md).
Security problems: [SECURITY.md](SECURITY.md). Licensed under [BSD-3-Clause](LICENSE).
