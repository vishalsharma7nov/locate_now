import 'package:flutter_test/flutter_test.dart';
import 'package:locate_now/locate_now.dart';

void main() {
  test('a stop event gives the typed reason', () {
    final BackgroundEvent e = BackgroundEvent(
      trackingStoppedCode: 'SERVICE_DISABLED',
    );
    expect(e.trackingStopped, LocationFailure.serviceDisabled);
    expect(
      BackgroundEvent(trackingStoppedCode: 'SOMETHING_NEW').trackingStopped,
      LocationFailure.unknown,
    );
  });

  test('fix and geofence events have no stop reason', () {
    expect(BackgroundEvent().trackingStopped, isNull);
  });
}
