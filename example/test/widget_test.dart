import 'package:flutter_test/flutter_test.dart';
import 'package:locate_now/testing.dart';
import 'package:locate_now_example/main.dart';

void main() {
  late FakeLocateNowPlatform fake;

  setUp(() {
    fake = FakeLocateNowPlatform();
    LocateNowPlatform.instance = fake;
  });

  testWidgets('a denied status explains the blocker and offers a fallback', (
    WidgetTester tester,
  ) async {
    fake.status = FakeLocateNowPlatform.deniedStatus();
    await tester.pumpWidget(const ExampleApp());
    await tester.pump();
    expect(find.text('Blocked: permissionDenied'), findsOneWidget);
    expect(find.text('Allow location'), findsOneWidget);
    expect(find.text('Or enter your address'), findsOneWidget);
  });

  testWidgets('Find me shows the fix', (WidgetTester tester) async {
    fake.currentPosition = parseGpx(
      '<gpx><trkpt lat="28.6139" lon="77.2090"/></gpx>',
    ).single;
    await tester.pumpWidget(const ExampleApp());
    await tester.pump();
    expect(find.text('Ready'), findsOneWidget);
    await tester.tap(find.text('Find me'));
    await tester.pump();
    expect(find.text('28.613900, 77.209000'), findsOneWidget);
  });

  testWidgets('every page opens; the compass page explains a missing compass', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const ExampleApp());
    for (final String page in <String>['Track', 'Background', 'Compass']) {
      await tester.tap(find.text(page));
      await tester.pump();
    }
    await tester.pump();
    expect(find.text('Waiting for the compass…'), findsOneWidget);
    expect(
      find.text('unsupportedPlatform: Not available on this device.'),
      findsOneWidget,
    );
  });
}
