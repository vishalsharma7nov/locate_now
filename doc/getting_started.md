# Getting started

## 1. Install

```sh
flutter pub add locate_now
```

Needs Flutter 3.50+ (Dart 3.14). Android minSdk 24, compileSdk 36. iOS 15+,
macOS 12+, built with Swift Package Manager (Flutter's default since 3.44).

## 2. Android

The plugin declares **no permissions**: your app declares only what it uses, so
Google Play reviews only what it needs. Add to `android/app/src/main/AndroidManifest.xml`:

```xml
<manifest ...>
    <!-- Required. Approximate location is enough for most features. -->
    <uses-permission android:name="android.permission.ACCESS_COARSE_LOCATION" />
    <!-- Only if a core feature needs precise location (Play Console declaration). -->
    <uses-permission android:name="android.permission.ACCESS_FINE_LOCATION" />
</manifest>
```

`requestPermission()` asks for exactly what you declared.

### Background tracking (optional)

For `getPositionStream(background: true)` and `startBackgroundTracking()`:

```xml
<uses-permission android:name="android.permission.FOREGROUND_SERVICE" />
<uses-permission android:name="android.permission.FOREGROUND_SERVICE_LOCATION" />
<uses-permission android:name="android.permission.POST_NOTIFICATIONS" />
<application ...>
    <service
        android:name="com.hovr.locate_now.LocationTrackingService"
        android:exported="false"
        android:foregroundServiceType="location" />
</application>
```

The service shows an ongoing notification. Starting it needs only "while in
use" permission, as long as your app is on screen when it starts. Tracking then
continues after the user leaves or closes the app, until the user taps the
notification's stop action or you call `stopBackgroundTracking()`.

### Geofences (optional)

Geofences fire when the app is closed, so Android needs "Allow all the time".
Geofencing also needs precise location and Google Play services.

```xml
<uses-permission android:name="android.permission.ACCESS_FINE_LOCATION" />
<uses-permission android:name="android.permission.ACCESS_BACKGROUND_LOCATION" />
<!-- Re-registers your geofences after a reboot. -->
<uses-permission android:name="android.permission.RECEIVE_BOOT_COMPLETED" />
```

The plugin declares its own two receivers (geofence events, and boot or app
update). They are not exported.

### Notification icon (optional)

Pass `notificationIcon: 'ic_stat_tracking'` to use your own drawable from
`android/app/src/main/res/drawable/`. White on transparent, 24 dp.

## 3. iOS

In `ios/Runner/Info.plist`:

```xml
<key>NSLocationWhenInUseUsageDescription</key>
<string>Shows stores near you.</string>

<!-- Only for requestPermission(always: true), geofences and tracking after the app closes: -->
<key>NSLocationAlwaysAndWhenInUseUsageDescription</key>
<string>Records your run while the app is closed.</string>

<!-- Only for background streams and startBackgroundTracking(): -->
<key>UIBackgroundModes</key>
<array><string>location</string></array>

<!-- Only for requestPrecise(purposeKey: 'Navigation'): -->
<key>NSLocationTemporaryUsageDescriptionDictionary</key>
<dict><key>Navigation</key><string>Precise location guides you turn by turn.</string></dict>
```

A missing key makes the call fail with `missingPermissionDeclaration`, and the
message names the key. (iOS itself would ignore the request without a word.)

## 4. macOS

In `macos/Runner/Info.plist`:

```xml
<key>NSLocationUsageDescription</key>
<string>Shows places near you.</string>
```

In both `macos/Runner/DebugProfile.entitlements` and `Release.entitlements`:

```xml
<key>com.apple.security.personal-information.location</key>
<true/>
```

Set the macOS deployment target to 12.0 or later (in Xcode, or
`MACOSX_DEPLOYMENT_TARGET` in the Runner project).

## 5. Web

Nothing to configure. Browsers allow location only on HTTPS pages (and
`localhost`). Background tracking, geofences and the compass are not available.

## 6. Background handler (only for background tracking or geofences)

Register a **top-level** function in `main()`. It runs for every batch of
background fixes and geofence events, also when the app was closed (Android
starts a headless Flutter engine; iOS relaunches the app).

```dart
@pragma('vm:entry-point')
Future<void> onLocationEvents(List<BackgroundEvent> events) async {
  for (final e in events) {
    if (e.trackingStopped case final reason?) {
      // Tracking ended on its own; tell the user next time the app opens.
    } else if (e.geofence case final g?) {
      // g.geofenceId, g.transition (enter / exit)
    } else if (e.position case final p?) {
      // Save or upload p.
    }
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await LocateNow.registerBackgroundHandler(onLocationEvents);
  runApp(const MyApp());
}
```

Events wait on the device (at most 1000, oldest dropped) until the handler takes them.

## Next

- [Usage guide](usage_guide.md)
- [Recipes](recipes.md)
- [Store compliance](store_compliance.md): read it before you submit.
