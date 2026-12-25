# Recipes

Complete patterns for common kinds of apps. The [example app](../example/lib/pages/)
has one runnable page for each of the first four.

## Store finder / "near me" (one fix, approximate is fine)

Declare only `ACCESS_COARSE_LOCATION` (Android) and the when-in-use key (iOS).

```dart
Future<Position?> nearMe() async {
  final status = await location.getStatus();
  if (!status.permission.isGranted) {
    if (status.permission == LocationPermission.deniedForever) return null; // show address field
    await location.requestPermission();
  }
  try {
    return await location.getCurrentPosition(
      maxAge: const Duration(minutes: 1), // a recent fix is good enough
      desiredAccuracyM: 500,
    );
  } on LocationException {
    return null; // fall back to a typed address (Apple 5.1.1(iv))
  }
}
```

## Live map

```dart
final sub = location
    .getPositionStream(distanceFilterM: 5, activityType: ActivityType.automotive)
    .transform(PositionFilter(maxAccuracyM: 50))
    .listen(moveMarker, onError: showReason);
// dispose(): sub.cancel();
```

## Fitness run (distance, with a screen-off option)

```dart
double total = 0;
Position? last;
final sub = location
    .getPositionStream(
      background: runInBackground, // notification on Android, blue pill on iOS
      activityType: ActivityType.fitness,
      notificationTitle: 'Recording your run',
      notificationStopLabel: 'Stop',
    )
    .transform(PositionFilter(maxAccuracyM: 30, maxSpeedMps: 15))
    .listen((p) {
      if (last != null) total += last!.distanceTo(p);
      last = p;
    });
```

## Delivery / field team (keeps going after the app is closed)

```dart
// main(): await LocateNow.registerBackgroundHandler(uploadFixes);

@pragma('vm:entry-point')
Future<void> uploadFixes(List<BackgroundEvent> events) async {
  final fixes = [for (final e in events) if (e.position case final p?) p];
  if (fixes.isNotEmpty) await api.sendTrail(fixes); // your code
  for (final e in events) {
    if (e.trackingStopped case final reason?) await notifyDriverLater(reason);
  }
}

Future<void> startShift() async {
  await location.requestNotificationPermission();
  await location.startBackgroundTracking(
    distanceFilterM: 25,
    interval: const Duration(seconds: 15),
    notificationTitle: 'On shift',
    notificationText: 'Sharing your location with dispatch',
    notificationStopLabel: 'End shift',
  );
}
```

Ask users on Samsung, Xiaomi, OnePlus and similar phones to exclude the app from
battery saving: `location.openBatteryOptimizationSettings()` when
`status.batteryOptimized` is true. See [troubleshooting](troubleshooting.md#background-tracking-stops).

## Geofenced check-in (attendance, arrival reminders)

```dart
await location.requestPermission(always: true); // after your own explanation
await location.addGeofence(Geofence(
  id: 'site-42', latitude: lat, longitude: lon, radiusM: 150,
  notifyOnEntry: true, notifyOnExit: true,
));

@pragma('vm:entry-point')
Future<void> onEvents(List<BackgroundEvent> events) async {
  for (final e in events) {
    if (e.geofence case final g?) await api.checkIn(g.geofenceId, g.transition);
  }
}
```

## Compass / AR heading

```dart
location.getHeadingStream(filterDeg: 1).listen((h) {
  arrow.angle = -(h.trueHeadingDeg ?? h.magneticHeadingDeg) * pi / 180;
}, onError: (e) => hideCompass());
```

## Share an approximate location (privacy)

```dart
final p = await location.getCurrentPosition();
await api.share(p.rounded(meters: 2000)); // about 2 km grid; never the exact point
```

## Battery-friendly "where was I today" (iOS visits, Android significant changes)

```dart
final mode = Platform.isIOS ? LocationMode.visits : LocationMode.significantChanges;
await location.startBackgroundTracking(mode: mode);
```
