import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:locate_now_button/locate_now_button.dart';

void main() {
  testWidgets('other platforms show the fallback', (WidgetTester tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: LocationButton(
          onResult: (_) {},
          fallback: const Text('Use location'),
        ),
      ),
    );
    expect(find.text('Use location'), findsOneWidget);
    expect(find.byType(PlatformViewLink), findsNothing);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('Android hosts the native view', (WidgetTester tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Center(child: LocationButton(onResult: (_) {}, height: 56)),
      ),
    );
    expect(find.byType(PlatformViewLink), findsOneWidget);
    expect(tester.getSize(find.byType(LocationButton)).height, 56);
    debugDefaultTargetPlatformOverride = null;
  });

  test('creation params carry text and colors as ARGB', () {
    final Map<String, Object?> p = creationParams(
      LocationButton(
        onResult: (_) {},
        text: LocationButtonText.sharePreciseLocation,
        backgroundColor: const Color(0xFF00796B),
        strokeWidth: 2,
      ),
    );
    expect(p['textType'], LocationButtonText.sharePreciseLocation.index);
    expect(p['backgroundColor'], 0xFF00796B);
    expect(p['textColor'], isNull);
    expect(p['strokeWidth'], 2);
  });

  test('native calls reach the callbacks', () {
    final List<Object> seen = <Object>[];
    void dispatch(MethodCall c) => dispatchButtonCall(c, seen.add, seen.add);
    dispatch(const MethodCall('onPermissionResult', true));
    dispatch(const MethodCall('onPermissionResult', false));
    dispatch(const MethodCall('onError', 'Use FlutterFragmentActivity'));
    dispatch(const MethodCall('onError', 42));
    dispatch(const MethodCall('somethingNew'));
    expect(seen, <Object>[
      true,
      false,
      'Use FlutterFragmentActivity',
      'Unknown error',
    ]);
  });

  test('text order matches the Android constants mapping', () {
    // Kotlin maps by index (LocationButtonPlugin.kt textTypeFor); keep in sync.
    expect(
      LocationButtonText.values.map((LocationButtonText t) => t.name),
      <String>[
        'none',
        'preciseLocation',
        'usePreciseLocation',
        'sharePreciseLocation',
        'nearMyPreciseLocation',
        'nearYourPreciseLocation',
      ],
    );
  });
}
