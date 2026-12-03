import 'package:flutter_test/flutter_test.dart';
import 'package:unn_campus_navigation/main.dart';

void main() {
  testWidgets('UNN Campus Navigation app loads smoke test', (WidgetTester tester) async {
    await tester.pumpWidget(const UNNCampusNavigationApp());
    expect(find.text('Welcome to UNN!'), findsOneWidget);
  });
}
