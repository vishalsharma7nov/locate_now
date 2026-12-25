# Migration

## 0.2 → 0.3

Most apps need no changes. Check these:

| Change | Before (0.2) | After (0.3) | What to do |
|---|---|---|---|
| Package name | `location_coordinates`, `LocationCoordinates()` | `locate_now`, `LocateNow()` | Change the dependency and imports to `package:locate_now/locate_now.dart`, and the class names (`LocateNowPlatform`, `FakeLocateNowPlatform`). |
| New `LocationFailure` values | 13 values | Adds `backgroundPermissionDenied`, `sensorUnavailable`, `limitReached`, and `LocationRecovery.reduceUsage` | An exhaustive `switch` on these enums needs the new cases. |
| `LocationStatus` fields | 6 fields | Adds `notificationsAllowed`, `batteryOptimized`, `locationButtonOnly` | Only code that **constructs** `LocationStatus` (test fakes) must pass them. Consider `FakeLocateNowPlatform`. |
| `Position` fields | – | Adds required `source`; optional `satellites`, `floor`, `visitArrivalMs`, `visitDepartureMs` | Only code that constructs `Position` must pass `source`. |
| `StreamSettings` | – | Adds required `mode` | Only code that constructs `StreamSettings` (platform implementations, fakes). |
| Platform interface | `getCurrentPosition(accuracy, timeout)` | `getCurrentPosition(accuracy, timeout, {maxAge, desiredAccuracyM})`, plus new optional methods with defaults | Custom platform implementations: add the named parameters. |
| Swift sources | `ios/locate_now/` | `darwin/locate_now/` (shared with macOS) | Nothing, unless you referenced the path. Run `flutter clean` once if Xcode still looks for the old folder. |

Example of an exhaustive switch:

```dart
// Before
final text = switch (e.reason.recovery) {
  LocationRecovery.requestPermission => 'Allow location',
  // ...
  LocationRecovery.none => 'Not available',
};

// After: add the new case
  LocationRecovery.reduceUsage => 'Remove an old geofence',
```

## 0.1 → 0.2

See the 0.2.0 entry in the [CHANGELOG](../CHANGELOG.md).
