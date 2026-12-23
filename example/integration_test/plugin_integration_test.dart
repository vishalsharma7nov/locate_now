import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:location_coordinates/location_coordinates.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('checkPermission answers without prompting', (_) async {
    final LocationPermission permission = await LocationCoordinates()
        .checkPermission();
    expect(LocationPermission.values, contains(permission));
  });

  coordinatesTest();
}

/// Runs only when the device already granted access, for example after
/// `xcrun simctl privacy <device> grant location <bundle id>`.
void coordinatesTest() {
  testWidgets('getCurrentPosition returns coordinates when allowed', (_) async {
    final LocationCoordinates location = LocationCoordinates();
    final LocationPermission permission = await location.checkPermission();
    if (!permission.isGranted) {
      markTestSkipped('Location permission not granted on this device.');
      return;
    }
    final Position? p = await location.getCurrentPosition(
      timeout: const Duration(seconds: 20),
    );
    expect(p, isNotNull);
    expect(p!.latitude, inInclusiveRange(-90, 90));
    expect(p.longitude, inInclusiveRange(-180, 180));
    expect(p.accuracyM, greaterThanOrEqualTo(0));

    final Position streamed = await location.getPositionStream().first.timeout(
      const Duration(seconds: 20),
    );
    expect(streamed.latitude, inInclusiveRange(-90, 90));
  });
}
