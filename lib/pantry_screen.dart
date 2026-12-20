import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import 'activity_screen.dart';
import 'models.dart';
import 'kitchen_chat.dart';
import 'theme.dart';

class PantryScreen extends StatefulWidget {
  const PantryScreen({
    super.key,
    required this.items,
    required this.store,
    required this.today,
    this.initialFilter = 'All',
    this.reminderDays = 3,
  });

  final List<PantryItem> items;
  final PantryStore store;
  final DateTime today;
  final String initialFilter;
  final int reminderDays;

  @override
  State<PantryScreen> createState() => _PantryScreenState();
}

class _PantryScreenState extends State<PantryScreen> {
  late String _filter = widget.initialFilter;
  String _search = '';
  final _searchField = TextEditingController();

  @override
  void dispose() {
    _searchField.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final items = widget.items.where((item) {
      if (!item.name.toLowerCase().contains(_search)) return false;
      final status = expiryStatus(item.expiryDate, widget.today);
      final days = daysUntilExpiry(item.expiryDate, widget.today);
      return switch (_filter) {
        'All' => true,
        'Use soon' =>
          status == ExpiryStatus.soon || status == ExpiryStatus.today,
        'Expired' => status == ExpiryStatus.expired,
        'Reminder window' =>
          days != null && days >= 0 && days <= widget.reminderDays,
        _ => item.location == _filter,
      };
    }).toList();
    return PageBody(
      bottomPadding: 92,
      children: [
        SectionHeading(
          'Grocery batches',
          description:
              '${widget.items.length} ${widget.items.length == 1 ? 'batch' : 'batches'} in your pantry',
        ),
        TextField(
          controller: _searchField,
          onChanged: (value) =>
              setState(() => _search = value.trim().toLowerCase()),
          decoration: const InputDecoration(
            labelText: 'Search pantry',
            prefixIcon: Icon(Icons.search),
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          children: [
            for (final filter in [
              'All',
              'Use soon',
              'Expired',
              if (widget.initialFilter == 'Reminder window') 'Reminder window',
              ...locations,
            ])
              FilterChip(
                label: Text(filter),
                selected: filter == _filter,
                onSelected: (_) => setState(() => _filter = filter),
              ),
          ],
        ),
        const SizedBox(height: 16),
        if (items.isEmpty)
          Card(
            child: ListTile(
              leading: Icon(
                widget.items.isEmpty
                    ? Icons.inventory_2_outlined
                    : Icons.search_off,
                color: gardenColor,
              ),
              title: Text(
                widget.items.isEmpty
                    ? 'Your pantry is empty'
                    : 'No matching items',
              ),
              subtitle: Text(
                widget.items.isEmpty
                    ? 'Add your first grocery item.'
                    : 'Try another search or clear your filters.',
              ),
            ),
          ),
        if (items.isEmpty && widget.items.isNotEmpty)
          TextButton(
            onPressed: () => setState(() {
              _searchField.clear();
              _search = '';
              _filter = 'All';
            }),
            child: const Text('Clear filters'),
          ),
        for (final item in items) ...[
          PantryRow(
            item: item,
            today: widget.today,
            onTap: () => openItem(context, widget.store, item, widget.today),
          ),
          const SizedBox(height: 8),
        ],
      ],
    );
  }
}

Future<void> openItem(
  BuildContext context,
  PantryStore store,
  PantryItem item,
  DateTime today,
) => Navigator.of(context).push<void>(
  MaterialPageRoute(
    builder: (context) => ItemDetail(store: store, item: item, today: today),
  ),
);

class PantryRow extends StatelessWidget {
  const PantryRow({
    super.key,
    required this.item,
    required this.today,
    this.onTap,
  });
  final PantryItem item;
  final DateTime today;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Card(
    child: ListTile(
      onTap: onTap,
      leading: PantryIcon(switch (item.category) {
        'Produce' => Icons.eco_outlined,
        'Dairy & eggs' => Icons.egg_outlined,
        'Meat & fish' => Icons.set_meal_outlined,
        'Grains' => Icons.grain,
        _ => Icons.inventory_2_outlined,
      }),
      title: Text(item.name),
      subtitle: Text('${item.quantity} · ${item.location}'),
      trailing: ExpiryLabel(date: item.expiryDate, today: today),
    ),
  );
}

class ExpiryLabel extends StatelessWidget {
  const ExpiryLabel({super.key, required this.date, required this.today});
  final String? date;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final (label, background, ink) = switch (expiryStatus(date, today)) {
      ExpiryStatus.today => (
        'Today',
        const Color(0xffffe6ae),
        const Color(0xff694200),
      ),
      ExpiryStatus.soon => (
        'Use soon',
        const Color(0xffffe6ae),
        const Color(0xff694200),
      ),
      ExpiryStatus.expired => (
        'Past date',
        const Color(0xffffdad0),
        const Color(0xff81260e),
      ),
      ExpiryStatus.unknown => (
        'Date unknown',
        const Color(0xffefede6),
        inkColor,
      ),
      ExpiryStatus.fresh => (date ?? '', const Color(0xffe3efdd), gardenColor),
    };
    return DecoratedBox(
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        child: Text(
          label,
          style: TextStyle(
            color: ink,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

Future<bool?> openItemForm(
  BuildContext context,
  PantryStore store, {
  PantryItem? item,
  PantryItem? draft,
  Future<void> Function(PantryItem)? onSave,
}) => Navigator.of(context).push<bool>(
  MaterialPageRoute(
    builder: (context) =>
        ItemForm(store: store, item: item, draft: draft, onSave: onSave),
  ),
);

class ItemDetail extends StatelessWidget {
  const ItemDetail({
    super.key,
    required this.store,
    required this.item,
    required this.today,
  });
  final PantryStore store;
  final PantryItem item;
  final DateTime today;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(item.name)),
    body: PageBody(
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const PantryIcon(Icons.inventory_2_outlined),
                const SizedBox(height: 12),
                Text(
                  item.quantity,
                  style: Theme.of(context).textTheme.headlineLarge,
                ),
                Text('${item.location} · ${item.category}'),
                const SizedBox(height: 12),
                ExpiryLabel(date: item.expiryDate, today: today),
                if (item.expiryDate case final date?)
                  Text('Recorded expiry · $date'),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        FilledButton.icon(
          icon: const Icon(Icons.edit_outlined),
          label: const Text('Edit item'),
          onPressed: () async {
            if (await openItemForm(context, store, item: item) == true &&
                context.mounted) {
              Navigator.of(context).pop();
            }
          },
        ),
        OutlinedButton.icon(
          onPressed: () => openKitchen(context, store, selection: {item.id}),
          icon: const Icon(Icons.chat_bubble_outline),
          label: const Text('PantryPal AI'),
        ),
        for (final kind in ActivityKind.values)
          OutlinedButton.icon(
            icon: Icon(
              kind == ActivityKind.used
                  ? Icons.restaurant_outlined
                  : Icons.delete_outline,
            ),
            label: Text(
              kind == ActivityKind.used ? 'Record use' : 'Record waste',
            ),
            onPressed: () async {
              final saved = await recordStock(context, store, [item], kind);
              if (saved == true && context.mounted) {
                Navigator.pop(context);
              }
            },
          ),
        TextButton(
          onPressed: () async {
            final confirmed = await showDialog<bool>(
              context: context,
              builder: (context) => AlertDialog(
                title: const Text('Remove this entry?'),
                content: const Text('The batch will leave your active pantry.'),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: const Text('Cancel'),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: const Text('Remove'),
                  ),
                ],
              ),
            );
            if (confirmed != true || !context.mounted) return;
            if (await saveAction(context, () => store.removeItem(item)) &&
                context.mounted) {
              Navigator.pop(context);
            }
          },
          child: const Text('Remove entry'),
        ),
      ],
    ),
  );
}

Future<bool> saveAction(
  BuildContext context,
  Future<void> Function() action,
) async {
  try {
    await action();
    return true;
  } catch (error) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            error is PantryFailure
                ? error.message
                : 'Could not save. Please try again.',
          ),
        ),
      );
    }
    return false;
  }
}

class ItemForm extends StatefulWidget {
  const ItemForm({
    super.key,
    required this.store,
    this.item,
    this.draft,
    this.onSave,
  });
  final PantryStore store;
  final PantryItem? item;
  final PantryItem? draft;
  final Future<void> Function(PantryItem)? onSave;

  @override
  State<ItemForm> createState() => _ItemFormState();
}

class _ItemFormState extends State<ItemForm> {
  final _form = GlobalKey<FormState>();
  late final _base = widget.item ?? widget.draft;
  late final _id = _base?.id ?? const Uuid().v4();
  late final _name = TextEditingController(text: _base?.name);
  late final _quantity = TextEditingController(
    text: _base == null ? '1' : amountText(_base.amount),
  );
  late FoodUnit _unit = _base?.unit ?? FoodUnit.pieces;
  late String _category = _base?.category ?? 'Other';
  late String _location = _base?.location ?? 'Pantry';
  late String? _date = _base?.expiryDate;
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    _quantity.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy || !(_form.currentState?.validate() ?? false)) return;
    final amount = parseAmount(_quantity.text, _unit);
    if (amount == null) return;
    final existing = widget.item;
    if (existing != null &&
        (existing.amount != amount || existing.unit != _unit)) {
      final confirm = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Correct stock quantity?'),
          content: Text(
            'Change the remaining stock to ${amountText(amount)} ${_unit.label}.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Confirm'),
            ),
          ],
        ),
      );
      if (confirm != true || !mounted) return;
    }
    setState(() => _busy = true);
    final item = PantryItem(
      id: _id,
      name: _name.text.trim(),
      amount: amount,
      unit: _unit,
      category: _category,
      location: _location,
      expiryDate: _date,
      version: _base?.version ?? 0,
    );
    final saved = await saveAction(
      context,
      () => (widget.onSave ?? widget.store.saveItem)(item),
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (saved) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        widget.item == null ? 'Add grocery item' : 'Edit grocery item',
      ),
    ),
    body: Form(
      key: _form,
      child: PageBody(
        children: [
          TextFormField(
            controller: _name,
            maxLength: 80,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(labelText: 'Item name'),
            validator: (value) => value == null || value.trim().isEmpty
                ? 'Enter an item name.'
                : null,
          ),
          TextFormField(
            controller: _quantity,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'Quantity'),
            validator: (value) => parseAmount(value ?? '', _unit) == null
                ? 'Enter a positive quantity for this unit.'
                : null,
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<FoodUnit>(
            initialValue: _unit,
            decoration: const InputDecoration(labelText: 'Unit'),
            items: [
              for (final unit in FoodUnit.values)
                DropdownMenuItem(value: unit, child: Text(unit.label)),
            ],
            onChanged: (unit) {
              if (unit != null) setState(() => _unit = unit);
            },
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: _location,
            decoration: const InputDecoration(labelText: 'Storage'),
            items: [
              for (final location in locations)
                DropdownMenuItem(value: location, child: Text(location)),
            ],
            onChanged: (location) {
              if (location != null) setState(() => _location = location);
            },
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: _category,
            decoration: const InputDecoration(labelText: 'Category'),
            items: [
              for (final category in categories)
                DropdownMenuItem(value: category, child: Text(category)),
            ],
            onChanged: (category) {
              if (category != null) setState(() => _category = category);
            },
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            icon: const Icon(Icons.calendar_today_outlined),
            label: Text(
              _date == null ? 'Expiry date · Unknown' : 'Expiry date · $_date',
            ),
            onPressed: () async {
              final date = await showDatePicker(
                context: context,
                initialDate: DateTime.tryParse(_date ?? '') ?? DateTime.now(),
                firstDate: DateTime(2000),
                lastDate: DateTime(2100, 12, 31),
              );
              if (date != null && mounted) {
                setState(() => _date = dateKey(date));
              }
            },
          ),
          if (_date != null)
            TextButton(
              onPressed: () => setState(() => _date = null),
              child: const Text('Set date to unknown'),
            ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: _busy ? null : _save,
            child: Text(_busy ? 'Saving…' : 'Save item'),
          ),
        ],
      ),
    ),
  );
}
