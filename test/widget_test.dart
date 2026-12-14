import 'package:flutter_test/flutter_test.dart';
import 'package:pantrypal/main.dart';
import 'package:pantrypal/models.dart';
import 'package:pantrypal/recipe_models.dart';

class EmptyStore implements PantryStore {
  @override
  Stream<List<PantryItem>> watchInventory() => Stream.value(const []);
  @override
  Future<void> saveItem(PantryItem item) async {}
  @override
  Future<void> removeItem(PantryItem item) async {}
  @override
  bool get inventoryFromCache => false;
  @override
  Stream<PantryPreferences> watchPreferences() =>
      Stream.value(const PantryPreferences());
  @override
  Future<void> updatePreferences(PantryPreferences preferences) async {}
  @override
  Future<List<Recipe>> suggestRecipes(
    String operationId,
    List<PantryItem> selected,
  ) async => [];
  @override
  Future<void> addRecipeShopping(
    String operationId,
    List<String> names,
  ) async {}
  @override
  Stream<List<ActivityEvent>> watchActivity(
    DateTime? since, {
    int limit = 100,
  }) => Stream.value(const []);
  @override
  Future<void> recordActivity(
    String operationId,
    List<StockChange> changes,
    ActivityKind kind,
    String? reason,
  ) async {}
  @override
  Stream<List<ShoppingItem>> watchShopping() => Stream.value(const []);
  @override
  Future<void> updateShopping(ShoppingItem item, {bool remove = false}) async {}
  @override
  Future<void> transferShopping(ShoppingItem item, PantryItem batch) async {}
}

void main() {
  testWidgets('Local pantry opens with an add-item form', (tester) async {
    await tester.pumpWidget(PantryPalApp(localStore: EmptyStore()));
    await tester.tap(find.text('Open local pantry'));
    await tester.pumpAndSettle();
    expect(find.text('What needs using?'), findsOneWidget);
    await tester.tap(find.text('Pantry'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add item'));
    await tester.pumpAndSettle();
    expect(find.text('Item name'), findsOneWidget);
  });

  test('Expiry and quantities use calendar days and fixed precision', () {
    expect(
      expiryStatus('2026-12-16', DateTime(2026, 12, 14)),
      ExpiryStatus.soon,
    );
    expect(
      expiryStatus('2026-12-13', DateTime(2026, 12, 14)),
      ExpiryStatus.expired,
    );
    expect(parseAmount('1.25', FoodUnit.kilograms), 1250);
    expect(parseAmount('1.25', FoodUnit.pieces), isNull);
  });
}
