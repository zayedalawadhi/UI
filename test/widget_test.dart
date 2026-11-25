import 'package:ai_core/main.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('AICoreApp initializes and renders ChatScreen', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const AICoreApp());
    await tester.pump();

    expect(find.text('AI Core'), findsOneWidget);
  });
}
