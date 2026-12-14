import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'models.dart';

class LocalStore implements PantryStore {
  LocalStore(this._preferences);
  final SharedPreferencesAsync _preferences;
  final _events = StreamController<List<PantryItem>>.broadcast();
  Future<void> _queue = Future.value();
  static const _key = 'pantrypal.local.inventory.v1';

  Future<Map<String, PantryItem>> _load() async {
    final raw = await _preferences.getString(_key);
    if (raw == null) return {};
    final decoded = jsonDecode(raw) as Json;
    return decoded.map(
      (id, value) => MapEntry(id, PantryItem.fromJson(id, value as Json)),
    );
  }

  @override
  Stream<List<PantryItem>> watchInventory() async* {
    yield orderInventory((await _load()).values.where((item) => item.active));
    yield* _events.stream;
  }

  Future<void> _edit(void Function(Map<String, PantryItem>) change) {
    final result = _queue.then((_) async {
      final items = await _load();
      change(items);
      await _preferences.setString(
        _key,
        jsonEncode(items.map((id, item) => MapEntry(id, item.toJson()))),
      );
      _events.add(orderInventory(items.values.where((item) => item.active)));
    });
    _queue = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }

  @override
  Future<void> saveItem(PantryItem item) => _edit((items) {
    final current = items[item.id];
    if ((current?.version ?? 0) != item.version || current?.active == false) {
      throw const PantryFailure(
        'This item changed. Reopen it to edit the latest version.',
      );
    }
    items[item.id] = item.withStock(amount: item.amount, state: 'active');
  });

  @override
  Future<void> removeItem(PantryItem item) => _edit((items) {
    final current = items[item.id];
    if (current == null || current.version != item.version || !current.active) {
      throw const PantryFailure(
        'This item changed. Reopen it to see the latest version.',
      );
    }
    items[item.id] = current.withStock(
      amount: current.amount,
      state: 'removed',
    );
  });
}
