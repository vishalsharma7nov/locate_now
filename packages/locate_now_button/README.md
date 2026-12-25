# locate_now_button

Android 17's **system location button** for Flutter. One tap grants precise
location for the current session, with no permission dialog. From target API
37, Google Play requires it for features that need location once: search near
me, share my location, address pickers.

Companion to [`locate_now`](https://pub.dev/packages/locate_now),
which gets the fix after the tap. It is a separate package because it needs
**compileSdk 37**; apps that do not use the button keep their current setup.

> The Jetpack library behind it (`androidx.core.locationbutton`) is **alpha**.
> Expect changes until Google ships a stable release.

| Android 17+ | Android 16 and older | iOS, macOS, web |
|---|---|---|
| System-drawn button; one session of precise location | Look-alike button that opens the normal permission dialog | Your `fallback` widget |

## Setup (Android)

1. `android/app/build.gradle.kts`: `compileSdk = 37` (Android Gradle Plugin 9.1 or later).
2. `MainActivity` must extend **`FlutterFragmentActivity`** (the button returns
   its result through the activity-result API):
   ```kotlin
   class MainActivity : FlutterFragmentActivity()
   ```
3. `AndroidManifest.xml`. When precise location is used **only** through the button:
   ```xml
   <uses-permission android:name="android.permission.ACCESS_COARSE_LOCATION" />
   <uses-permission
       android:name="android.permission.ACCESS_FINE_LOCATION"
       android:usesPermissionFlags="onlyForLocationButton" />
   ```
   `LocationStatus.locationButtonOnly` in `locate_now` then reports it.

## Use

```dart
LocationButton(
  text: LocationButtonText.nearMyPreciseLocation,
  onResult: (granted) async {
    if (granted) showNearby(await LocateNow().getCurrentPosition());
  },
  onError: (message) => useTheNormalDialogInstead(message),
  fallback: FilledButton(onPressed: askNormally, child: const Text('Use my location')),
)
```

| Parameter | Default | Notes |
|---|---|---|
| `onResult` | required | `true` when precise location is granted for this session. |
| `onError` | `null` | The button cannot work: not a `FlutterFragmentActivity`, or the system service is unavailable. Show your own button then (see the example). |
| `text` | `usePreciseLocation` | `none`, `preciseLocation`, `usePreciseLocation`, `sharePreciseLocation`, `nearMyPreciseLocation`, `nearYourPreciseLocation`. The system draws and translates it. |
| `backgroundColor`, `textColor`, `iconTint`, `strokeColor` | system | The system may adjust colors that contrast too little. |
| `strokeWidth`, `cornerRadius` | system | Logical pixels, 0–200. |
| `height` | 48 | |
| `fallback` | nothing | Shown on iOS, macOS and web. |

The button is a real Android view (Hybrid Composition), which the system needs
to draw its secure surface.

## Known limits

- Some Android 17 emulator images cannot bind the system button service yet;
  `onError` then reports "Unable to bind location button service." and the
  button does nothing when tapped. Show your own button in that case, as the
  example does.
- Text and colors are limited to what the system allows, so users can trust the button.

## License

BSD-3-Clause, see [LICENSE](LICENSE).
