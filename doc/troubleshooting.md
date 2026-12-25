# Troubleshooting

Turn on native logs first: `location.setDebugLogging(true)`, then read logcat
(`adb logcat -s LocateNow`) or Console.app (process = your app). Logs
never contain coordinates.

## The call failed: read the reason

`LocationException.reason` says why and `reason.recovery` what to do. The
common ones:

| Reason | Usual cause | Fix |
|---|---|---|
| `missingPermissionDeclaration` | Manifest permission, Info.plist key or `<service>` missing | The message names the entry; see [getting started](getting_started.md). |
| `permissionDeniedForever` | User chose "Don't allow" twice (Android) or "Don't Allow" (iOS) | `openAppSettings()`, after explaining why. |
| `serviceDisabled` | Location switch off | `requestServiceEnable()` (Android in-app dialog) or `openLocationSettings()`. |
| `timeout` | No fix in time | Outdoors, or a longer `timeout`; see "No fix" below. |
| `backgroundNotAllowed` | Android 12+ refused to start the service because the app was not visible | Start background work only from a user action while the app is on screen. |
| `backgroundPermissionDenied` | Geofences without "Allow all the time" / "Always" | `requestPermission(always: true)`. |

## No fix (timeouts)

- **Emulators and simulators:** set a location first.
  Android: `adb emu geo fix <longitude> <latitude>` (longitude first). iOS:
  `xcrun simctl location <device> set <lat>,<lon>`.
- **`balanced` and `low` accuracy need Wi-Fi or cell signal.** On an emulator,
  or a phone with neither, they never get a fix: use `high`.
- **Indoors** GPS may take minutes. Use `getLastKnownPosition()` first, a larger
  `desiredAccuracyM`, or `maxAge` to reuse a recent fix.
- **Approximate permission** (`status.precise == false`): fixes are about 1–3 km
  off on purpose. Ask with `requestPrecise()` if the feature needs more.
- **No Google Play services** (Huawei, some Android TV, custom ROMs): the plugin
  uses Android's `LocationManager` (GPS when precise permission is granted).
  Geofencing is not available there (`unsupportedPlatform`).

## Background tracking stops

Android phone makers add their own battery savers on top of Android's. They
can kill a foreground service, even with the notification showing.

1. Check `status.batteryOptimized`. If true, explain and call
   `openBatteryOptimizationSettings()`, then ask the user to choose
   "Unrestricted" / "Don't optimize".
2. Vendor settings (names vary by version):
   - **Samsung:** Settings → Battery → Background usage limits → remove the app
     from "Sleeping apps" and "Deep sleeping apps"; set the app's battery to "Unrestricted".
   - **Xiaomi / Redmi / POCO (HyperOS, MIUI):** App info → Battery saver → "No
     restrictions"; Security app → Autostart → on.
   - **OnePlus / OPPO / realme (ColorOS):** App info → Battery → "Allow background activity"; disable "Optimize battery use".
   - **Huawei / Honor:** Battery → App launch → the app → "Manage manually", all three on.
   - **Vivo:** Battery → Background power consumption → allow.
   <https://dontkillmyapp.com> keeps an up-to-date list.
3. **Force stop** (Settings → Force stop, or swiping the app away on some
   vendor phones) stops everything, and Android removes the app's geofences and
   blocks its alarms until the user opens it again. The plugin restores
   geofences and tracking the next time the app starts. This is how Android
   works; no app can avoid it.
4. When tracking ends because location became impossible, the handler gets a
   `trackingStopped` event with the reason. Show it next time the app opens.

iOS: the user can turn off Background App Refresh or choose "While Using" in
Settings; swiping the app away ends continuous tracking until the next launch.
Use `significantChanges` with "Always" if the app must relaunch on movement.

## Geofence events are late or missing

- Use a radius of at least 100–150 m.
- Transitions depend on the device getting fixes; with nothing else using
  location, Android may take several minutes.
- Check `getGeofences()`: after a force stop they come back when the app starts.
- Android without Google Play services: not supported. iOS 16 and older: not supported.

## Status does not update after granting from adb

Android sends no broadcast when a permission is granted from outside the app.
The plugin re-reads the status when the app resumes and after its own
permission dialog, which covers real users. In scripts, send the app to the
background and back.

## iOS: the permission dialog never appears

The Info.plist key is missing (you get `missingPermissionDeclaration`), or the
user already answered: iOS asks only once. `requestPermission(always: true)`
after "While Using" shows the upgrade dialog once; after that, only Settings
can change it.

## Web

Location works only on HTTPS pages (and `localhost`). A denied permission can
only be changed in the browser's site settings.

## Still stuck?

Open an issue with the reason, message, versions and debug logs (replace any
coordinates).
