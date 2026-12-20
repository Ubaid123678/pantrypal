import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import 'models.dart';
import 'pantry_screen.dart';
import 'theme.dart';

class ShoppingScreen extends StatelessWidget {
  const ShoppingScreen({super.key, required this.store, required this.stream});
  final PantryStore store;
  final Stream<List<ShoppingItem>> stream;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder(
      stream: stream,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return const PageBody(
            children: [Text('Could not load the shopping list.')],
          );
        }
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final items = snapshot.data ?? const <ShoppingItem>[];
        final remaining = items.where((item) => !item.checked).length;
        return PageBody(
          bottomPadding: 102,
          children: [
            Card(
              color: leafColor,
              child: ListTile(
                leading: const PantryIcon(Icons.shopping_basket_outlined),
                title: Text(
                  '$remaining to buy',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                subtitle: Text('${items.length - remaining} purchased'),
              ),
            ),
            const SizedBox(height: 14),
            FilledButton.icon(
              onPressed: () => _edit(context),
              icon: const Icon(Icons.add),
              label: const Text('Add shopping item'),
            ),
            const SizedBox(height: 16),
            if (items.isEmpty)
              const Card(
                child: ListTile(
                  leading: Icon(
                    Icons.shopping_basket_outlined,
                    color: gardenColor,
                  ),
                  title: Text('Your shopping list is empty'),
                  subtitle: Text(
                    'Add something to bring home on your next shop.',
                  ),
                ),
              ),
            for (final checked in [false, true]) ...[
              if (items.any((item) => item.checked == checked))
                SectionHeading(checked ? 'Purchased' : 'To buy'),
              for (final item in items.where((item) => item.checked == checked))
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Card(
                    child: Column(
                      children: [
                        ListTile(
                          leading: Checkbox(
                            value: item.checked,
                            onChanged: item.linkedBatchId == null
                                ? (value) => saveAction(
                                    context,
                                    () => store.updateShopping(
                                      item.copyWith(checked: value),
                                    ),
                                  )
                                : null,
                          ),
                          title: Text(item.name),
                          subtitle: item.amount == null
                              ? null
                              : Text(
                                  '${amountText(item.amount!)} ${item.unit?.label ?? ''}',
                                ),
                          trailing: PopupMenuButton<String>(
                            tooltip: 'Shopping item actions',
                            onSelected: (action) {
                              if (action == 'edit') {
                                _edit(context, item);
                              } else {
                                saveAction(
                                  context,
                                  () =>
                                      store.updateShopping(item, remove: true),
                                );
                              }
                            },
                            itemBuilder: (context) => [
                              if (item.linkedBatchId == null)
                                const PopupMenuItem(
                                  value: 'edit',
                                  child: Text('Edit'),
                                ),
                              const PopupMenuItem(
                                value: 'remove',
                                child: Text('Remove'),
                              ),
                            ],
                          ),
                        ),
                        if (item.checked)
                          item.linkedBatchId != null
                              ? const Padding(
                                  padding: EdgeInsets.only(bottom: 12),
                                  child: Text('Added to pantry'),
                                )
                              : TextButton(
                                  onPressed: () => _transfer(context, item),
                                  child: const Text('Add to pantry'),
                                ),
                      ],
                    ),
                  ),
                ),
            ],
          ],
        );
      },
    );
  }

  Future<void> _transfer(BuildContext context, ShoppingItem item) async {
    final draft = PantryItem(
      id: const Uuid().v4(),
      name: item.name,
      amount: item.amount ?? 1000,
      unit: item.unit ?? FoodUnit.pieces,
      category: 'Other',
      location: 'Pantry',
    );
    await openItemForm(
      context,
      store,
      draft: draft,
      onSave: (batch) => store.transferShopping(item, batch),
    );
  }

  Future<void> _edit(BuildContext context, [ShoppingItem? item]) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) => ShoppingForm(store: store, item: item),
    );
  }
}

class ShoppingForm extends StatefulWidget {
  const ShoppingForm({super.key, required this.store, this.item});
  final PantryStore store;
  final ShoppingItem? item;

  @override
  State<ShoppingForm> createState() => _ShoppingFormState();
}

class _ShoppingFormState extends State<ShoppingForm> {
  final _form = GlobalKey<FormState>();
  late final _id = widget.item?.id ?? const Uuid().v4();
  late final _name = TextEditingController(text: widget.item?.name);
  late final _amount = TextEditingController(
    text: widget.item?.amount == null ? '' : amountText(widget.item!.amount!),
  );
  late FoodUnit _unit = widget.item?.unit ?? FoodUnit.pieces;
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    _amount.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy || !(_form.currentState?.validate() ?? false)) return;
    setState(() => _busy = true);
    final amount = parseAmount(_amount.text, _unit);
    final item = ShoppingItem(
      id: _id,
      name: _name.text.trim(),
      amount: amount,
      unit: amount == null ? null : _unit,
      checked: widget.item?.checked ?? false,
      version: widget.item?.version ?? 0,
    );
    final saved = await saveAction(
      context,
      () => widget.store.updateShopping(item),
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (saved) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Form(
          key: _form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                widget.item == null
                    ? 'Add shopping item'
                    : 'Edit shopping item',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _name,
                maxLength: 80,
                decoration: const InputDecoration(labelText: 'Item name'),
                validator: (value) => value == null || value.trim().isEmpty
                    ? 'Enter an item name.'
                    : null,
              ),
              TextFormField(
                controller: _amount,
                decoration: const InputDecoration(
                  labelText: 'Quantity (optional)',
                ),
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                validator: (value) =>
                    value == null ||
                        value.trim().isEmpty ||
                        parseAmount(value, _unit) != null
                    ? null
                    : 'Enter a positive quantity for this unit.',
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
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _busy ? null : _save,
                child: Text(_busy ? 'Saving…' : 'Save'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
