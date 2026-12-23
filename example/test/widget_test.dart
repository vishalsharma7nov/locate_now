import 'package:flutter_test/flutter_test.dart';
import 'package:location_coordinates_example/main.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('shows the location actions', (WidgetTester tester) async {
    await tester.pumpWidget(const MaterialApp(home: LocationPage()));
    expect(find.text('Request permission'), findsOneWidget);
    expect(find.text('Get current position'), findsOneWidget);
    expect(find.text('Start stream'), findsOneWidget);
  });
}
