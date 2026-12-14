import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';

import 'models.dart';
import 'recipe_models.dart';

class CloudStore implements PantryStore {
  CloudStore({
    required this.uid,
    required this.firestore,
    required this.functions,
  });

  final String uid;
  final FirebaseFirestore firestore;
  final FirebaseFunctions functions;
  bool _inventoryFromCache = false;

  @override
  bool get inventoryFromCache => _inventoryFromCache;

  @override
  Stream<PantryPreferences> watchPreferences() => _user
      .snapshots()
      .where((doc) => doc.exists)
      .map((doc) => PantryPreferences.fromJson(doc.data() ?? {}));

  @override
  Future<void> updatePreferences(PantryPreferences preferences) async =>
      call('updatePreferences', preferences.toJson());

  Future<void> prepare(String timeZone) async {
    try {
      await functions
          .httpsCallable('ensureProfile')
          .call({'timeZone': timeZone})
          .timeout(const Duration(seconds: 8));
    } on TimeoutException {
      await _requireCachedProfile();
    } on FirebaseFunctionsException catch (error) {
      if (error.code != 'unavailable' && error.code != 'deadline-exceeded') {
        rethrow;
      }
      await _requireCachedProfile();
    }
  }

  Future<void> _requireCachedProfile() async {
    final cached = await _user.get(const GetOptions(source: Source.cache));
    if (!cached.exists || cached.data()?['accountState'] != 'active') {
      throw const PantryFailure('Connect to open this pantry.');
    }
  }

  DocumentReference<Map<String, dynamic>> get _user =>
      firestore.collection('users').doc(uid);

  @override
  Stream<List<PantryItem>> watchInventory() => _user
      .collection('inventory')
      .where('state', isEqualTo: 'active')
      .snapshots(includeMetadataChanges: true)
      .map((snapshot) {
        _inventoryFromCache = snapshot.metadata.isFromCache;
        return orderInventory(
          snapshot.docs.map((doc) => PantryItem.fromJson(doc.id, doc.data())),
        );
      });

  Future<dynamic> call(String name, Json data) async {
    try {
      return (await functions.httpsCallable(name).call(data)).data;
    } on FirebaseFunctionsException catch (error) {
      throw PantryFailure(
        error.message ?? 'This request failed. Please try again.',
      );
    }
  }

  @override
  Future<void> saveItem(PantryItem item) async =>
      call('saveInventory', {'batchId': item.id, ...item.toJson()});

  @override
  Future<void> removeItem(PantryItem item) async =>
      call('removeInventory', {'batchId': item.id, 'version': item.version});

  @override
  Stream<List<ShoppingItem>> watchShopping() => _user
      .collection('shopping')
      .snapshots()
      .map(
        (snapshot) =>
            snapshot.docs
                .map((doc) => ShoppingItem.fromJson(doc.id, doc.data()))
                .toList()
              ..sort(
                (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
              ),
      );

  @override
  Future<void> updateShopping(ShoppingItem item, {bool remove = false}) async =>
      call('updateShopping', {
        'itemId': item.id,
        ...item.toJson(),
        'remove': remove,
      });

  @override
  Future<void> transferShopping(ShoppingItem item, PantryItem batch) async =>
      call('transferShoppingItem', {
        'itemId': item.id,
        'batchId': batch.id,
        'shoppingVersion': item.version,
        ...batch.toJson(),
      });

  @override
  Stream<List<ActivityEvent>> watchActivity(
    DateTime? since, {
    int limit = 100,
  }) {
    Query<Json> query = _user
        .collection('activity')
        .orderBy('occurredAt', descending: true);
    if (since != null) {
      query = query.where(
        'occurredAt',
        isGreaterThanOrEqualTo: Timestamp.fromDate(since),
      );
    } else {
      query = query.limit(limit);
    }
    return query.snapshots().map(
      (snapshot) => snapshot.docs
          .map(
            (doc) => ActivityEvent.fromJson(
              doc.id,
              doc.data(),
              date: (doc.get('occurredAt') as Timestamp).toDate(),
            ),
          )
          .toList(),
    );
  }

  @override
  Future<void> recordActivity(
    String operationId,
    List<StockChange> changes,
    ActivityKind kind,
    String? reason,
  ) async => call('recordUsage', {
    'operationId': operationId,
    'changes': changes.map((change) => change.toJson()).toList(),
    'kind': kind.name,
    'reason': reason == '' ? null : reason,
  });

  @override
  Future<List<Recipe>> suggestRecipes(
    String operationId,
    List<PantryItem> selected,
  ) async {
    final result = await call('generateRecipes', {
      'operationId': operationId,
      'batchIds': selected.map((item) => item.id).toList(),
    }) as Map;
    return (result['recipes'] as List)
        .map(
          (recipe) => Recipe.fromJson(Map<String, dynamic>.from(recipe as Map)),
        )
        .toList();
  }

  @override
  Future<void> addRecipeShopping(
    String operationId,
    List<String> names,
  ) async =>
      call('addRecipeShopping', {'operationId': operationId, 'names': names});
}
