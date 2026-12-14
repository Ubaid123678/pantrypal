import 'package:flutter_test/flutter_test.dart';
import 'package:pantrypal/main.dart';

void main() {
  testWidgets('Home and pantry navigation open', (tester) async {
    await tester.pumpWidget(const PantryPalApp());
    await tester.tap(find.text('Open local pantry'));
    await tester.pumpAndSettle();
    expect(find.text('What needs using?'), findsOneWidget);

    await tester.tap(find.text('Pantry'));
    await tester.pumpAndSettle();
    expect(find.text('What needs using?'), findsNothing);
    expect(find.text('Pantry'), findsNWidgets(2));
  });
}
