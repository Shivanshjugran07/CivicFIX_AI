import 'package:flutter_test/flutter_test.dart';
import 'package:civicfix_app/main.dart';

void main() {
  testWidgets('CivicFixApp loads smoke test', (WidgetTester tester) async {
    // Build CivicFixApp and trigger a frame.
    await tester.pumpWidget(const CivicFixApp());
    expect(find.byType(CivicFixApp), findsOneWidget);
  });
}

