# Architecture

```
Dart app
  └─ LocateNow            lib/locate_now.dart (checks arguments, reports errors)
       └─ LocateNowPlatform   lib/locate_now_platform_interface.dart
            ├─ PigeonLocateNow   lib/locate_now_pigeon.dart
            │    ├─ Android: Pigeon native interop over JNI → Kotlin (android/)
            │    └─ iOS / macOS: Pigeon platform channels → Swift (darwin/)
            ├─ LocateNowWeb      lib/locate_now_web.dart (browser Geolocation API)
            └─ FakeLocateNowPlatform   lib/testing.dart (tests)
```

## One API definition

`pigeon/messages.dart` defines every type and call once. `tool/regenerate.sh`
generates the Dart, Kotlin, Swift and JNI binding code. On Android the Dart side
calls Kotlin **directly over JNI** (`useJni`), so there is no platform channel
and no message encoding. The generated Dart picks the JNI path only where
`dart:ffi` exists, so web builds stay clean.

Why not a federated package (one package per platform)? The types would be
duplicated in every package, and the JNI and channel code is generated from one
file anyway. Other platforms (Windows, Linux, …) can still be added by
extending the public `LocateNowPlatform`: every optional method has a
default that fails with `unsupportedPlatform`.

## Android (Kotlin)

| File | Job |
|---|---|
| `LocateNowPlugin.kt` | Host API: status, permission, fixes, streams, background, geofences. Caps running requests at 8. |
| `DeviceState.kt` | Reads permission, switch, Play services, notifications, battery optimization, declared permissions. |
| `PermissionController.kt` | Runtime permission dialogs and the Play services "turn on location" dialog. |
| `LocationSources.kt` | Fused Location Provider, with `LocationManager` as the fallback. |
| `LocationTrackingService.kt` | Foreground service of type `location`; Stop action; restarts after process death (`START_STICKY`). |
| `BackgroundStore.kt` | Saved events (JSON lines in `noBackupFilesDir`, at most 1000) and saved settings. |
| `BackgroundEngine.kt` | Signals the app's isolate, or starts a headless Flutter engine to run the Dart handler. |
| `Geofencing.kt` | `GeofencingClient`, the event receiver, and re-registration after boot or update. |
| `HeadingSource.kt` | Rotation-vector compass with `GeomagneticField` declination. |
| `LocationRules.kt` | Pure rules (permission mapping, request shape, providers): unit-tested on the JVM. |

## iOS and macOS (Swift, shared `darwin/` source)

| File | Job |
|---|---|
| `LocateNowPlugin.swift` | Host API over Pigeon channels. |
| `LocationEngine.swift` | Authorization, status listeners, single fixes and streams. |
| `FixRequest.swift` | One `CLLocationManager` per request (single, continuous, significant changes, visits). Takes a protocol, so tests drive it with a fake. |
| `LocationEngine+Background.swift` | Saved tracking, resume after relaunch, events. |
| `GeofenceMonitor.swift` | `CLMonitor` (iOS 17 / macOS 14). |
| `HeadingRequest.swift` | Compass. |
| `BackgroundStore.swift` | Saved events (Application Support, excluded from backup) and settings. |

## Background events

Native code writes every background fix, geofence event and stop reason to an
on-device queue first, then signals Dart. If the app's isolate is listening, it
drains the queue in batches of 100 (at most 10 batches per signal). If not
(Android, app closed), a headless engine starts `locateNowBackgroundMain`,
which looks up the handler from its saved callback handle. Nothing is lost when
the handler is missing: events stay saved until one is registered.

## Safety rules

The code follows NASA/JPL's "Power of 10", adapted: no recursion; every loop,
wait and retry bounded by a named constant; at most 8 native requests, 1000
saved events, 100 geofences; asserts on inputs; every result checked; Kotlin
compiles with warnings as errors and the Dart analyzer is clean.
