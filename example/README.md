# locate_now example

One page per kind of app:

| Page | Shows | Code |
|---|---|---|
| **Nearby** | Status with the reason a fix would fail, every permission step, one fix with `maxAge` and a target accuracy, and a typed address when location is not allowed (Apple 5.1.1(iv)) | [nearby_page.dart](lib/pages/nearby_page.dart) |
| **Track** | A fitness run: filtered stream, distance, low-power mode, background notification with a Stop action | [track_page.dart](lib/pages/track_page.dart) |
| **Background** | Delivery / attendance: tracking after the app is closed, a geofence around where you are, battery settings, and the events the background handler received | [background_page.dart](lib/pages/background_page.dart) |
| **Compass** | Heading with true north and a calibration hint | [compass_page.dart](lib/pages/compass_page.dart) |

The background handler is registered in [main.dart](lib/main.dart).

```sh
fvm flutter run            # Android, iOS, macOS
fvm flutter run -d chrome  # web (no background, geofences or compass)
```

## Simulated locations

```sh
adb emu geo fix 77.2090 28.6139                        # Android emulator: longitude first
xcrun simctl location booted set 28.6139,77.2090       # iOS simulator
```

Emulators have no Wi-Fi or cell location, so `balanced` and `low` accuracy
time out there; the example uses `high`.

## Tests

Widget tests use the package's fake platform:

```sh
fvm flutter test
```

Integration tests run on a device and need permission. `flutter test`
reinstalls the app, which clears permissions, so grant them as soon as it is
installed.

Android emulator or device:

```sh
fvm flutter test integration_test -d <device-id> &
# when the app is installed:
for p in ACCESS_FINE_LOCATION ACCESS_COARSE_LOCATION ACCESS_BACKGROUND_LOCATION POST_NOTIFICATIONS; do
  adb shell pm grant com.hovr.locate_now_example android.permission.$p
done
adb emu geo fix 77.2090 28.6139
```

iOS simulator:

```sh
xcrun simctl location <simulator-id> set 28.6139,77.2090
fvm flutter test integration_test -d <simulator-id> &
# when the app is installed:
xcrun simctl privacy <simulator-id> grant location-always com.hovr.locateNowExample
```

Without permission the tests check that each failure has the right reason, and
the tests that need a fix are skipped.

## Trying background delivery by hand (Android)

1. Background page → **Start tracking**.
2. Kill the process as the system would: `adb shell am crash com.hovr.locate_now_example`.
3. The service restarts and the handler keeps running in a headless engine:
   `adb logcat -s flutter` shows `Background events: …`.
4. Tap **End delivery** in the notification to stop.
