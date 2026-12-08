
import 'package:flutter_test/flutter_test.dart';
import 'package:new_zone_timer/main.dart';

void main() {
  testWidgets('New Zone app starts', (WidgetTester tester) async {
    await tester.pumpWidget(const NewZoneApp());

    expect(find.text('NEW ZONE'), findsWidgets);
  });
}
