import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:locate_now/locate_now.dart';
import 'package:locate_now/src/background.dart';
import 'package:locate_now/testing.dart';

final List<List<BackgroundEvent>> batches = <List<BackgroundEvent>>[];
bool throwInHandler = false;

@pragma('vm:entry-point')
Future<void> handler(List<BackgroundEvent> events) async {
  batches.add(events);
  if (throwInHandler) throw StateError('app bug');
}

BackgroundEvent stopped(String code) =>
    BackgroundEvent(trackingStoppedCode: code);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeLocateNowPlatform fake;
  final List<LocationException> reported = <LocationException>[];

  setUp(() {
    fake = FakeLocateNowPlatform();
    LocateNowPlatform.instance = fake;
    batches.clear();
    reported.clear();
    throwInHandler = false;
    LocateNow.onError = reported.add;
  });

  tearDown(LocateNow.clearBackgroundHandler);

  test('a signal delivers newly saved events', () async {
    await LocateNow.registerBackgroundHandler(handler);
    await pumpEventQueue();
    expect(batches, isEmpty);
    fake.deliverBackgroundEvents(<BackgroundEvent>[stopped('TIMEOUT')]);
    await pumpEventQueue();
    expect(batches.single.single.trackingStopped, LocationFailure.timeout);
    expect(fake.pendingEvents, isEmpty);
  });

  test(
    'a throwing handler is reported and later events still arrive',
    () async {
      throwInHandler = true;
      await LocateNow.registerBackgroundHandler(handler);
      fake.deliverBackgroundEvents(<BackgroundEvent>[stopped('TIMEOUT')]);
      await pumpEventQueue();
      expect(reported.single.reason, LocationFailure.unknown);
      expect(reported.single.message, contains('1 events skipped'));
      throwInHandler = false;
      fake.deliverBackgroundEvents(<BackgroundEvent>[
        stopped('SERVICE_DISABLED'),
      ]);
      await pumpEventQueue();
      expect(batches, hasLength(2));
    },
  );

  test('clearing the handler stops delivery and clears the handles', () async {
    await LocateNow.registerBackgroundHandler(handler);
    await LocateNow.clearBackgroundHandler();
    expect(fake.handlerHandle, 0);
    fake.deliverBackgroundEvents(<BackgroundEvent>[stopped('TIMEOUT')]);
    await pumpEventQueue();
    expect(batches, isEmpty);
    expect(fake.pendingEvents, hasLength(1));
  });

  test('the background entry point runs the saved handler', () async {
    fake.handlerHandle = PluginUtilities.getCallbackHandle(handler)!
        .toRawHandle();
    fake.pendingEvents.add(stopped('TIMEOUT'));
    await locateNowBackgroundMain();
    await pumpEventQueue();
    expect(batches.single, hasLength(1));
    expect(fake.calls, contains('backgroundHandled'));
  });

  test('the background entry point without a handler keeps events', () async {
    fake.pendingEvents.add(stopped('TIMEOUT'));
    await locateNowBackgroundMain();
    expect(fake.pendingEvents, hasLength(1));
    expect(fake.calls, contains('backgroundHandled'));
  });
}
