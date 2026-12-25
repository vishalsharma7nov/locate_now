import 'package:flutter_test/flutter_test.dart';
import 'package:locate_now_button_example/main.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('shows the prompt text', (WidgetTester tester) async {
    await tester.pumpWidget(const MaterialApp(home: NearMePage()));
    expect(find.text('Tap the button to search near you.'), findsOneWidget);
  });
}
