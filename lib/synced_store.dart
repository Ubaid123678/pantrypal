part of 'local_store.dart';

abstract interface class PantryDocument {
  Stream<({Json data, bool cached})> watch();
  // A null result means the existing document needs no write.
  Future<void> transact(Json? Function(Json? current) change);
}

/// Reuse the same stock, recipe and shopping operations as the guest pantry.
/// Only the persistence boundary differs. Every change runs against the latest
/// server revision, including when Firestore retries a concurrent transaction.
class SyncedStore extends LocalStore {
  SyncedStore(
    super.preferences, {
    required String accountId,
    required super.timeZone,
    required this.document,
  }) : super(accountId: accountId);

  final PantryDocument document;
  Future<({List<PantryItem> items, PantryPreferences prefs})>
  currentKitchen() async {
    final fresh = await document
        .watch()
        .firstWhere((event) => !event.cached)
        .timeout(
          const Duration(seconds: 12),
          onTimeout: () => throw const PantryFailure(
            'Connect to the internet to refresh your pantry before asking for recipes.',
          ),
        );
    final data = _decode(fresh.data);
    return (
      items: orderInventory(data.inventory.values.where((e) => e.active)),
      prefs: data.preferences ?? _defaults,
    );
  }

  bool _cached = true;

  @override
  bool get inventoryFromCache => _cached;

  Future<void> prepare() async {
    final marker = '$_key.firestore.v1';
    final previous = await _preferences.getString(marker);
    if (previous == 'done') return;
    final legacy = await super._load();
    final hasData =
        legacy.inventory.isNotEmpty ||
        legacy.shopping.isNotEmpty ||
        legacy.activity.isNotEmpty ||
        legacy.preferences != null;
    // Persist before upload so a crash between commit and acknowledgement
    // cannot resurrect deleted shopping entries on the next launch.
    final importId = previous ?? const Uuid().v4();
    if (hasData && previous == null) {
      await _preferences.setString(marker, importId);
    }
    await document.transact((current) {
      if (current == null) {
        return _encode(legacy, null, {if (hasData) importId: true});
      }
      final imports = Map<String, dynamic>.from(current['imports'] as Map);
      if (!hasData || imports.containsKey(importId)) return null;
      final data = _decode(current);
      // Server versions take precedence if two installations share IDs.
      data.inventory.addEntries(
        legacy.inventory.entries.where(
          (e) => !data.inventory.containsKey(e.key),
        ),
      );
      data.shopping.addEntries(
        legacy.shopping.entries.where((e) => !data.shopping.containsKey(e.key)),
      );
      data.activity.addEntries(
        legacy.activity.entries.where((e) => !data.activity.containsKey(e.key)),
      );
      imports[importId] = true;
      return _encode(data, current, imports);
    });
    await _preferences.setString(marker, 'done');
  }

  Json _encode(_LocalData data, Json? current, Map imports) {
    data.preferences ??= _defaults;
    final result = <String, dynamic>{
      ...data.toJson(),
      'schema': 1,
      'revision': (current?['revision'] as int? ?? 0) + 1,
      'imports': imports,
    };
    if (utf8.encode(jsonEncode(result)).length > 900000) {
      throw const PantryFailure(
        'This pantry is too large to sync. No changes were saved.',
      );
    }
    return result;
  }

  @override
  Stream<T> _watch<T>(T Function(_LocalData) select) =>
      document.watch().map((snapshot) {
        _cached = snapshot.cached;
        return select(_decode(snapshot.data));
      });

  @override
  Future<_LocalData> _load() => _watch((data) => data).first;

  @override
  Future<void> _edit(void Function(_LocalData) change) => document.transact((
    current,
  ) {
    if (current == null) {
      throw const PantryFailure('Pantry unavailable. Please sign in again.');
    }
    final data = _decode(current);
    change(data);
    return _encode(data, current, current['imports'] as Map);
  });
}
