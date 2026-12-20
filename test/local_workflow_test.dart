import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pantrypal/local_store.dart';
import 'package:pantrypal/main.dart';
import 'package:pantrypal/models.dart';
import 'package:shared_preferences/shared_preferences.dart';

class MemoryPreferences implements SharedPreferencesAsync {
  final _values = <String, String>{};

  @override
  Future<String?> getString(String key) async => _values[key];

  @override
  Future<void> setString(String key, String value) async {
    _values[key] = value;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const eggs = PantryItem(
  id: 'eggs-1',
  name: 'Eggs',
  amount: 4000,
  unit: FoodUnit.pieces,
  location: 'Fridge',
  category: 'Dairy & eggs',
);

void main() {
  testWidgets(
    'Recipes floating chat opens and answers pantry questions locally',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 720);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final store = LocalStore(MemoryPreferences());
      await tester.pumpWidget(PantryPalApp(localStore: store));
      await tester.tap(find.text('Open local pantry'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Recipes').last);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FloatingActionButton, 'AI chat'));
      await tester.pumpAndSettle();
      expect(find.text('PantryPal AI'), findsOneWidget);
      await tester.ensureVisible(find.text('What do I have?'));
      await tester.tap(find.text('What do I have?'));
      await tester.pumpAndSettle();
      expect(find.text('Your pantry is empty.'), findsOneWidget);
      await tester.tap(find.byTooltip('New chat'));
      await tester.pumpAndSettle();
      expect(find.text('Your pantry is empty.'), findsNothing);
      await tester.tap(find.byTooltip('Chat history'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('What do I have?').last);
      await tester.pumpAndSettle();
      expect(find.text('Your pantry is empty.'), findsOneWidget);
      expect(find.text('Use PantryPal AI?'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('add food, record partial use, and see the activity record', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(412, 915);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final store = LocalStore(MemoryPreferences());

    await tester.pumpWidget(PantryPalApp(localStore: store));
    await tester.tap(find.text('Open local pantry'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add item'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).at(0), 'Eggs');
    await tester.enterText(find.byType(TextFormField).at(1), '4');
    await tester.ensureVisible(find.text('Save item'));
    await tester.tap(find.text('Save item'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Pantry'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Eggs'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Record use'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '2');
    await tester.pump();
    expect(
      find.text('Pantry · No date · 4 pcs → 2 pcs remaining'),
      findsOneWidget,
    );
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();
    expect(find.text('2 pcs · Pantry'), findsOneWidget);

    await tester.tap(find.text('Insights'));
    await tester.pumpAndSettle();
    expect(find.text('1 used · 0 wasted'), findsOneWidget);
    await tester.tap(find.text('View activity history'));
    await tester.pumpAndSettle();
    expect(find.text('Used · 2 pcs'), findsOneWidget);
  });

  test(
    'persist and retry a purchase transfer and consumption operation',
    () async {
      final preferences = MemoryPreferences();
      final first = LocalStore(preferences);
      const shopping = ShoppingItem(id: 'purchase-1', name: 'Eggs');
      await first.updateShopping(shopping);
      await first.updateShopping(shopping.copyWith(checked: true, version: 1));
      final checked = (await first.watchShopping().first).single;
      await Future.wait([
        first.transferShopping(checked, eggs),
        first.transferShopping(checked, eggs),
      ]);

      final second = LocalStore(preferences);
      final item = (await second.watchInventory().first).single;
      expect(item.amount, 4000);
      expect(
        (await second.watchShopping().first).single.linkedBatchId,
        item.id,
      );
      final changes = [StockChange(item, 1000)];
      await Future.wait([
        second.recordActivity('use-1', changes, ActivityKind.used, null),
        second.recordActivity('use-1', changes, ActivityKind.used, null),
      ]);
      expect((await second.watchInventory().first).single.amount, 3000);
      expect(await second.watchActivity(null).first, hasLength(1));
    },
  );

  test(
    'keep each signed-in pantry separate from guests and other accounts',
    () async {
      final preferences = MemoryPreferences();
      final guest = LocalStore(preferences);
      final first = LocalStore(preferences, accountId: 'project.user-first');
      final second = LocalStore(preferences, accountId: 'project.user-second');

      await guest.saveItem(eggs);
      expect(await first.watchInventory().first, isEmpty);
      await first.saveItem(eggs);
      expect(await second.watchInventory().first, isEmpty);
      expect((await guest.watchInventory().first).single.id, eggs.id);

      final restored = LocalStore(preferences, accountId: 'project.user-first');
      expect((await restored.watchInventory().first).single.id, eggs.id);
    },
  );

  test('history is isolated by account and persists across launches', () async {
    final disk = MemoryPreferences();
    final a = LocalStore(disk, accountId: 'account.a');
    await a.writeChats([
      for (int i = 0; i < 20; i++) {'id': 'chat-$i'},
    ]);
    expect(await LocalStore(disk, accountId: 'account.b').readChats(), isEmpty);
    expect(await LocalStore(disk).readChats(), isEmpty);
    final reopened = await LocalStore(disk, accountId: 'account.a').readChats();
    expect(reopened.length, 15);
    expect(reopened.first['id'], 'chat-0');
  });
  testWidgets(
    'home alerts and shopping map are reachable from the intended tabs',
    (tester) async {
      await tester.pumpWidget(
        PantryPalApp(localStore: LocalStore(MemoryPreferences())),
      );
      await tester.tap(find.text('Open local pantry'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Grocery map'), findsNothing);
      await tester.tap(find.byTooltip('Notifications'));
      await tester.pumpAndSettle();
      expect(find.text('Notifications'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Shopping').last);
      await tester.pumpAndSettle();
      expect(find.widgetWithText(FloatingActionButton, 'Map'), findsOneWidget);
    },
  );
}
