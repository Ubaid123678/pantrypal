import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:pantrypal/local_store.dart';
import 'package:pantrypal/models.dart';

import 'local_workflow_test.dart' show eggs, MemoryPreferences;

class SharedDocument implements PantryDocument {
  Json? data;
  final updates = StreamController<Json>.broadcast();
  bool failAfterCommit = false;

  @override
  Stream<({Json data, bool cached})> watch() async* {
    yield (data: data!, cached: false);
    yield* updates.stream.map((value) => (data: value, cached: false));
  }

  @override
  Future<void> transact(Json? Function(Json? current) change) async {
    final next = change(data);
    if (next == null) return;
    expect(next['revision'], (data?['revision'] ?? 0) + 1);
    data = jsonDecode(jsonEncode(next)) as Json;
    updates.add(data!);
    if (failAfterCommit) throw TimeoutException('No acknowledgment');
  }
}

void main() {
  late SharedDocument doc;
  const account = 'project.uid';
  SyncedStore device(MemoryPreferences preferences) => SyncedStore(
    preferences,
    accountId: account,
    timeZone: 'UTC',
    document: doc,
  );

  setUp(() {
    doc = SharedDocument();
    addTearDown(doc.updates.close);
  });

  test(
    'devices merge once, preserve newer stock and do not import guest data',
    () async {
      final a = MemoryPreferences();
      final b = MemoryPreferences();
      await LocalStore(a, accountId: account).saveItem(eggs);
      final phone = LocalStore(b, accountId: account);
      await phone.saveItem(eggs);
      await phone.addRecipeShopping('abc', ['Rice']);
      await LocalStore(b).addRecipeShopping('guest', ['Milk']);
      final first = device(a);
      final second = device(b);
      await first.prepare();
      final stock = (await first.watchInventory().first).single;
      await first.recordActivity(
        'use',
        [StockChange(stock, 1000)],
        ActivityKind.used,
        null,
      );
      doc.failAfterCommit = true;
      await expectLater(second.prepare(), throwsA(isA<TimeoutException>()));
      doc.failAfterCommit = false;
      final rice = (await first.watchShopping().first).single;
      expect(rice.name, 'Rice');
      await first.updateShopping(rice, remove: true);
      await device(b).prepare();
      expect(await second.watchShopping().first, isEmpty);
      expect((await second.watchInventory().first).single.amount, 3000);
      expect((await second.watchActivity(null).first).single.amount, 1000);
      await expectLater(
        second.removeItem(stock),
        throwsA(isA<PantryFailure>()),
      );
    },
  );

  test(
    'two installations share recipes, purchases, activity and preferences',
    () async {
      final a = device(MemoryPreferences());
      final b = device(MemoryPreferences());
      await a.prepare();
      await b.prepare();
      final stream = StreamIterator(b.watchInventory());
      await stream.moveNext();
      expect(stream.current, isEmpty);
      final next = stream.moveNext();
      await Future<void>.delayed(Duration.zero);
      await a.saveItem(eggs);
      expect(await next.timeout(const Duration(seconds: 2)), isTrue);
      final item = stream.current.single;
      await stream.cancel();
      expect((await b.currentKitchen()).items.single.id, item.id);
      await b.addRecipeShopping('list', ['Rice']);
      final rice = (await a.watchShopping().first).single;
      await a.updateShopping(rice.copyWith(checked: true));
      expect((await b.watchShopping().first).single.checked, isTrue);
      await b.recordActivity(
        'waste',
        [StockChange(item, 1000)],
        ActivityKind.wasted,
        'Spoiled',
      );
      expect(
        (await a.watchActivity(null).first).single.kind,
        ActivityKind.wasted,
      );
      expect((await a.watchInventory().first).single.amount, 3000);
      await a.updatePreferences(
        const PantryPreferences(timeZone: 'Asia/Karachi'),
      );
      expect((await b.watchPreferences().first).timeZone, 'Asia/Karachi');
    },
  );
}
