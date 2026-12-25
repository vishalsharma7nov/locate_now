import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:locate_now/locate_now.dart';
import 'package:locate_now/src/status_hub.dart';
import 'package:locate_now/testing.dart';

void main() {
  late StreamController<LocationStatus> native;
  late StatusHub hub;

  setUp(() {
    native = StreamController<LocationStatus>();
    hub = StatusHub(() => native.stream);
  });

  test('errors reach every listener', () async {
    final List<Object> errors = <Object>[];
    final StreamSubscription<LocationStatus> a = hub.stream().listen(
      null,
      onError: errors.add,
    );
    final StreamSubscription<LocationStatus> b = hub.stream().listen(
      null,
      onError: errors.add,
    );
    native.addError(const LocationException(LocationFailure.unknown));
    await pumpEventQueue();
    expect(errors, hasLength(2));
    expect(hub.listenerCount, 2);
    await a.cancel();
    await b.cancel();
    expect(hub.listenerCount, 0);
  });

  test('the native stream ending closes every listener', () async {
    final Future<List<LocationStatus>> a = hub.stream().toList();
    final Future<List<LocationStatus>> b = hub.stream().toList();
    native.add(FakeLocateNowPlatform.grantedStatus());
    await native.close();
    expect(await a, hasLength(1));
    expect(await b, hasLength(1));
    expect(hub.listenerCount, 0);
  });
}
