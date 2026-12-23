# location_coordinates_example

Shows the permission state, a one-shot fix, the last known fix and a live
stream of fixes.

```sh
fvm flutter run
```

Integration test (grants location on an iOS simulator first):

```sh
xcrun simctl install booted build/ios/iphonesimulator/Runner.app
xcrun simctl privacy booted grant location-always com.hovr.locationCoordinatesExample
xcrun simctl location booted set 28.6139,77.2090
fvm flutter test integration_test
```
