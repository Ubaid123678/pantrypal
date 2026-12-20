import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'models.dart';
import 'recipe_models.dart';
import 'local_recipes.dart';

import 'package:uuid/uuid.dart';

part 'synced_store.dart';

class _LocalData {
  _LocalData({
    Map<String, PantryItem>? inventory,
    Map<String, ShoppingItem>? shopping,
    Map<String, ActivityEvent>? activity,
    this.preferences,
  }) : inventory = inventory ?? {},
       shopping = shopping ?? {},
       activity = activity ?? {};

  final Map<String, PantryItem> inventory;
  final Map<String, ShoppingItem> shopping;
  final Map<String, ActivityEvent> activity;
  PantryPreferences? preferences;

  Json toJson() => {
    'preferences': preferences?.toJson(),
    'activity': activity.map((id, item) => MapEntry(id, item.toJson())),
    'inventory': inventory.map((id, item) => MapEntry(id, item.toJson())),
    'shopping': shopping.map((id, item) => MapEntry(id, item.toJson())),
  };
}

class LocalStore implements PantryStore {
  LocalStore(this._preferences, {String timeZone = 'UTC', String? accountId})
    : _defaults = PantryPreferences(timeZone: timeZone),
      _key = accountId == null
          ? 'pantrypal.local.v2'
          : 'pantrypal.account.$accountId.v1',
      _inventoryKey = accountId == null ? 'pantrypal.local.inventory.v1' : null;
  final PantryPreferences _defaults;

  @override
  bool get inventoryFromCache => false;

  @override
  Stream<PantryPreferences> watchPreferences() =>
      _watch((data) => data.preferences ?? _defaults);

  @override
  Future<void> updatePreferences(PantryPreferences preferences) =>
      _edit((data) {
        data.preferences = preferences;
      });
  final SharedPreferencesAsync _preferences;
  final _events = StreamController<_LocalData>.broadcast();
  Future<void> _queue = Future.value();
  final String _key;
  final String? _inventoryKey;

  Future<_LocalData> _load() async {
    final raw = await _preferences.getString(_key);
    if (raw == null) {
      final legacyKey = _inventoryKey;
      if (legacyKey == null) return _LocalData();
      final legacy = await _preferences.getString(legacyKey);
      if (legacy == null) return _LocalData();
      return _LocalData(
        inventory: (jsonDecode(legacy) as Json).map(
          (id, value) => MapEntry(id, PantryItem.fromJson(id, value as Json)),
        ),
      );
    }
    return _decode(jsonDecode(raw) as Json);
  }

  _LocalData _decode(Json decoded) {
    return _LocalData(
      preferences: decoded['preferences'] is Json
          ? PantryPreferences.fromJson(decoded['preferences'] as Json)
          : null,
      inventory: (decoded['inventory'] as Json).map(
        (id, value) => MapEntry(id, PantryItem.fromJson(id, value as Json)),
      ),
      activity: (decoded['activity'] as Json? ?? {}).map(
        (id, value) => MapEntry(id, ActivityEvent.fromJson(id, value as Json)),
      ),
      shopping: (decoded['shopping'] as Json).map(
        (id, value) => MapEntry(id, ShoppingItem.fromJson(id, value as Json)),
      ),
    );
  }

  Stream<T> _watch<T>(T Function(_LocalData) select) => Stream.multi((output) {
    var receivedUpdate = false;
    final subscription = _events.stream.listen((data) {
      receivedUpdate = true;
      output.add(select(data));
    }, onError: output.addError);
    output.onCancel = subscription.cancel;
    _load().then((data) {
      if (!receivedUpdate) output.add(select(data));
    }, onError: output.addError);
  });

  @override
  Stream<List<PantryItem>> watchInventory() => _watch(
    (data) =>
        orderInventory(data.inventory.values.where((item) => item.active)),
  );

  @override
  Stream<List<ShoppingItem>> watchShopping() => _watch(
    (data) => data.shopping.values.toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase())),
  );

  Future<void> _edit(void Function(_LocalData) change) {
    final result = _queue.then((_) async {
      final data = await _load();
      change(data);
      await _preferences.setString(_key, jsonEncode(data.toJson()));
      _events.add(data);
    });
    _queue = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }

  @override
  Future<void> saveItem(PantryItem item) => _edit((data) {
    final current = data.inventory[item.id];
    if ((current?.version ?? 0) != item.version || current?.active == false) {
      throw const PantryFailure(
        'This item changed. Reopen it to edit the latest version.',
      );
    }
    if (current != null &&
        current.unit != item.unit &&
        data.activity.values.any((event) => event.batchId == item.id)) {
      throw const PantryFailure(
        'Remove the remainder and add a new batch to change its unit.',
      );
    }
    data.inventory[item.id] = item.withStock(
      amount: item.amount,
      state: 'active',
    );
  });

  @override
  Future<void> removeItem(PantryItem item) => _edit((data) {
    final current = data.inventory[item.id];
    if (current == null || current.version != item.version || !current.active) {
      throw const PantryFailure(
        'This item changed. Reopen it to see the latest version.',
      );
    }
    data.inventory[item.id] = current.withStock(
      amount: current.amount,
      state: 'removed',
    );
  });

  @override
  Future<void> updateShopping(ShoppingItem item, {bool remove = false}) =>
      _edit((data) {
        final current = data.shopping[item.id];
        if ((current?.version ?? 0) != item.version) {
          throw const PantryFailure('This shopping item changed. Try again.');
        }
        if (remove) {
          data.shopping.remove(item.id);
          return;
        }
        if (current?.linkedBatchId != null) {
          throw const PantryFailure('This purchase is already in your pantry.');
        }
        data.shopping[item.id] = item.copyWith(version: item.version + 1);
      });

  @override
  Future<void> transferShopping(ShoppingItem item, PantryItem batch) =>
      _edit((data) {
        final current = data.shopping[item.id];
        if (current?.linkedBatchId == batch.id &&
            data.inventory.containsKey(batch.id)) {
          return;
        }
        if (current == null ||
            current.version != item.version ||
            !current.checked ||
            current.linkedBatchId != null) {
          throw const PantryFailure(
            'Refresh the shopping list. This purchase may already be in your pantry.',
          );
        }
        if (data.inventory.containsKey(batch.id)) {
          throw const PantryFailure('This grocery batch already exists.');
        }
        data.inventory[batch.id] = batch.withStock(
          amount: batch.amount,
          state: 'active',
        );
        data.shopping[item.id] = item.copyWith(
          linkedBatchId: batch.id,
          version: item.version + 1,
        );
      });

  @override
  Stream<List<ActivityEvent>> watchActivity(
    DateTime? since, {
    int limit = 100,
  }) => _watch((data) {
    final events =
        data.activity.values
            .where(
              (event) => since == null || !event.occurredAt.isBefore(since),
            )
            .toList()
          ..sort((a, b) => b.occurredAt.compareTo(a.occurredAt));
    return since == null ? events.take(limit).toList() : events;
  });

  @override
  Future<void> recordActivity(
    String operationId,
    List<StockChange> changes,
    ActivityKind kind,
    String? reason,
  ) => _edit((data) {
    if (data.activity.containsKey('$operationId-0')) return;
    final occurredAt = DateTime.now();
    for (final (index, change) in changes.indexed) {
      final current = data.inventory[change.item.id];
      if (current == null ||
          current.version != change.item.version ||
          !current.active ||
          change.amount <= 0 ||
          change.amount > current.amount ||
          (current.unit == FoodUnit.pieces && change.amount % 1000 != 0)) {
        throw const PantryFailure(
          'Stock changed. Reopen the item and check the remaining amount.',
        );
      }
      final left = current.amount - change.amount;
      data.inventory[current.id] = current.withStock(
        amount: left,
        state: left == 0 ? 'depleted' : 'active',
      );
      final id = '$operationId-$index';
      data.activity[id] = ActivityEvent(
        id: id,
        name: current.name,
        category: current.category,
        kind: kind,
        amount: change.amount,
        unit: current.unit,
        occurredAt: occurredAt,
        batchId: current.id,
        reason: reason == '' ? null : reason,
      );
    }
  });

  @override
  Future<List<Recipe>> suggestRecipes(
    String operationId,
    List<PantryItem> selected,
  ) async {
    final data = await _load();
    final today = pantryTime(
      data.preferences?.timeZone ?? _defaults.timeZone,
      DateTime.now(),
    );
    final stock = data.inventory.values.where(
      (item) =>
          item.active &&
          expiryStatus(item.expiryDate, today) != ExpiryStatus.expired,
    );
    final byId = {for (final item in stock) item.id: item};
    final available = selected
        .map((item) => byId[item.id])
        .whereType<PantryItem>()
        .toList();
    if (available.length != selected.length) {
      throw const PantryFailure(
        'Some ingredients changed. Select your ingredients again.',
      );
    }
    return localRecipes(available, stock);
  }

  @override
  Future<void> addRecipeShopping(String operationId, List<String> names) =>
      _edit((data) {
        final open = data.shopping.values
            .where((item) => !item.checked)
            .map((item) => item.name.toLowerCase())
            .toSet();
        for (final name in names) {
          if (!open.add(name.toLowerCase())) continue;
          final id = const Uuid().v4();
          data.shopping[id] = ShoppingItem(id: id, name: name, version: 1);
        }
      });
}
