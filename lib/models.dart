import 'package:timezone/timezone.dart' as tz;

import 'recipe_models.dart';

enum FoodUnit {
  pieces('pcs'),
  grams('g'),
  kilograms('kg'),
  milliliters('ml'),
  liters('L');

  const FoodUnit(this.label);
  final String label;
}

const categories = [
  'Produce',
  'Dairy & eggs',
  'Meat & fish',
  'Grains',
  'Other',
];
const locations = ['Pantry', 'Fridge', 'Freezer', 'Other'];

int? parseAmount(String input, FoodUnit unit) {
  final match = RegExp(r'^([0-9]{1,6})(?:\.([0-9]{1,3}))?$')
      .firstMatch(input.trim());
  if (match == null) return null;
  final whole = int.parse(match[1]!);
  final fraction = int.parse((match[2] ?? '').padRight(3, '0'));
  if (unit == FoodUnit.pieces && fraction != 0) return null;
  final amount = whole * 1000 + fraction;
  return amount > 0 ? amount : null;
}

String amountText(int amount) {
  final whole = amount ~/ 1000;
  final fraction = amount % 1000;
  if (fraction == 0) return '$whole';
  return '$whole.${fraction.toString().padLeft(3, '0').replaceFirst(RegExp(r'0+$'), '')}';
}

String dateKey(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

enum ExpiryStatus { fresh, soon, today, expired, unknown }

int? daysUntilExpiry(String? expiryDate, DateTime today) {
  if (expiryDate == null) return null;
  final date = DateTime.parse('${expiryDate}T00:00:00Z');
  return date
      .difference(DateTime.utc(today.year, today.month, today.day))
      .inDays;
}

ExpiryStatus expiryStatus(String? expiryDate, DateTime today) {
  final days = daysUntilExpiry(expiryDate, today);
  if (days == null) return ExpiryStatus.unknown;
  if (days < 0) return ExpiryStatus.expired;
  if (days == 0) return ExpiryStatus.today;
  if (days <= 3) return ExpiryStatus.soon;
  return ExpiryStatus.fresh;
}

class PantryItem {
  const PantryItem({
    required this.id,
    required this.name,
    required this.amount,
    required this.unit,
    required this.category,
    required this.location,
    this.expiryDate,
    this.version = 0,
    this.state = 'active',
  });

  final String id;
  final String name;
  final int amount;
  final FoodUnit unit;
  final String category;
  final String location;
  final String? expiryDate;
  final int version;
  final String state;

  String get quantity => '${amountText(amount)} ${unit.label}';
  bool get active => state == 'active' && amount > 0;

  PantryItem withStock({required int amount, required String state}) =>
      PantryItem(
        id: id,
        name: name,
        amount: amount,
        unit: unit,
        category: category,
        location: location,
        expiryDate: expiryDate,
        version: version + 1,
        state: state,
      );

  Json toJson() => {
    'name': name,
    'remainingMilliUnits': amount,
    'unit': unit.name,
    'category': category,
    'location': location,
    'expiryDate': expiryDate,
    'version': version,
    'state': state,
  };

  factory PantryItem.fromJson(String id, Json value) => PantryItem(
    id: id,
    name: value['name'] as String,
    amount: value['remainingMilliUnits'] as int,
    unit: FoodUnit.values.byName(value['unit'] as String),
    category: value['category'] as String,
    location: value['location'] as String,
    expiryDate: value['expiryDate'] as String?,
    version: value['version'] as int,
    state: value['state'] as String,
  );
}

typedef Json = Map<String, dynamic>;

class PantryFailure implements Exception {
  const PantryFailure(this.message);
  final String message;
}

abstract class PantryStore {
  Stream<List<PantryItem>> watchInventory();
  Stream<PantryPreferences> watchPreferences();
  Future<void> updatePreferences(PantryPreferences preferences);
  bool get inventoryFromCache;
  Future<List<Recipe>> suggestRecipes(
    String operationId,
    List<PantryItem> selected,
  );
  Future<void> addRecipeShopping(String operationId, List<String> names);
  Future<void> saveItem(PantryItem item);
  Future<void> removeItem(PantryItem item);
  Stream<List<ShoppingItem>> watchShopping();
  Future<void> updateShopping(ShoppingItem item, {bool remove = false});
  Future<void> transferShopping(ShoppingItem item, PantryItem batch);
  Stream<List<ActivityEvent>> watchActivity(DateTime? since, {int limit = 100});
  Future<void> recordActivity(
    String operationId,
    List<StockChange> changes,
    ActivityKind kind,
    String? reason,
  );
}

List<PantryItem> orderInventory(Iterable<PantryItem> items) =>
    items.toList()..sort((a, b) {
      final expiry = (a.expiryDate ?? '9999').compareTo(b.expiryDate ?? '9999');
      return expiry == 0
          ? a.name.toLowerCase().compareTo(b.name.toLowerCase())
          : expiry;
    });

class ShoppingItem {
  const ShoppingItem({
    required this.id,
    required this.name,
    this.amount,
    this.unit,
    this.checked = false,
    this.linkedBatchId,
    this.version = 0,
  });

  final String id;
  final String name;
  final int? amount;
  final FoodUnit? unit;
  final bool checked;
  final String? linkedBatchId;
  final int version;

  ShoppingItem copyWith({bool? checked, String? linkedBatchId, int? version}) =>
      ShoppingItem(
        id: id,
        name: name,
        amount: amount,
        unit: unit,
        checked: checked ?? this.checked,
        linkedBatchId: linkedBatchId ?? this.linkedBatchId,
        version: version ?? this.version,
      );

  Json toJson() => {
    'name': name,
    'amountMilliUnits': amount,
    'unit': unit?.name,
    'checked': checked,
    'linkedBatchId': linkedBatchId,
    'version': version,
  };

  factory ShoppingItem.fromJson(String id, Json value) {
    final unit = value['unit'] as String?;
    return ShoppingItem(
      id: id,
      name: value['name'] as String,
      amount: value['amountMilliUnits'] as int?,
      unit: unit == null ? null : FoodUnit.values.byName(unit),
      checked: value['checked'] as bool,
      linkedBatchId: value['linkedBatchId'] as String?,
      version: value['version'] as int,
    );
  }
}

enum ActivityKind { used, wasted }

class StockChange {
  const StockChange(this.item, this.amount);
  final PantryItem item;
  final int amount;

  Json toJson() => {
    'batchId': item.id,
    'version': item.version,
    'amount': amount,
  };
}

class ActivityEvent {
  const ActivityEvent({
    required this.id,
    required this.name,
    required this.category,
    required this.kind,
    required this.amount,
    required this.unit,
    required this.occurredAt,
    this.reason,
    this.batchId = '',
  });

  final String id;
  final String name;
  final String category;
  final ActivityKind kind;
  final int amount;
  final FoodUnit unit;
  final DateTime occurredAt;
  final String? reason;
  final String batchId;

  Json toJson() => {
    'name': name,
    'category': category,
    'kind': kind.name,
    'amountMilliUnits': amount,
    'unit': unit.name,
    'occurredAt': occurredAt.toUtc().toIso8601String(),
    'reason': reason,
    'batchId': batchId,
  };

  factory ActivityEvent.fromJson(String id, Json value, {DateTime? date}) =>
      ActivityEvent(
        id: id,
        name: value['name'] as String,
        category: value['category'] as String,
        kind: ActivityKind.values.byName(value['kind'] as String),
        amount: value['amountMilliUnits'] as int,
        unit: FoodUnit.values.byName(value['unit'] as String),
        occurredAt: date ?? DateTime.parse(value['occurredAt'] as String),
        reason: value['reason'] as String?,
        batchId: value['batchId'] as String? ?? '',
      );
}

class PantryPreferences {
  const PantryPreferences({
    this.timeZone = 'UTC',
    this.remindersEnabled = false,
    this.leadDays = 3,
  });
  final String timeZone;
  final bool remindersEnabled;
  final int leadDays;

  Json toJson() => {
    'timeZone': timeZone,
    'remindersEnabled': remindersEnabled,
    'reminderLeadDays': leadDays,
  };

  factory PantryPreferences.fromJson(Json data) => PantryPreferences(
    timeZone: data['timeZone'] as String? ?? 'UTC',
    remindersEnabled: data['remindersEnabled'] == true,
    leadDays: data['reminderLeadDays'] as int? ?? 3,
  );
}

DateTime pantryTime(String timeZone, DateTime date) {
  final location = tz.timeZoneDatabase.locations[timeZone];
  return location == null ? date.toLocal() : tz.TZDateTime.from(date, location);
}
