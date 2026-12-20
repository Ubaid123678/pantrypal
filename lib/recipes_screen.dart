import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import 'activity_screen.dart';
import 'local_store.dart';
import 'kitchen_chat.dart';
import 'kitchen_ai.dart';
import 'models.dart';
import 'pantry_screen.dart';
import 'recipe_models.dart';
import 'theme.dart';

class RecipesScreen extends StatefulWidget {
  const RecipesScreen({
    super.key,
    required this.store,
    required this.items,
    required this.today,
    this.preselect = const {},
  });
  final PantryStore store;
  final List<PantryItem> items;
  final DateTime today;
  final Set<String> preselect;

  @override
  State<RecipesScreen> createState() => _RecipesScreenState();
}

class _RecipesScreenState extends State<RecipesScreen> {
  late final _selection = widget.preselect.toSet();
  List<PantryItem> get _eligible => widget.items
      .where(
        (item) =>
            item.active &&
            expiryStatus(item.expiryDate, widget.today) != ExpiryStatus.expired,
      )
      .toList();

  @override
  Widget build(BuildContext context) {
    final items = _eligible;
    final live = widget.store is SyncedStore && KitchenAI.enabled;
    final selected = items
        .where((item) => _selection.contains(item.id))
        .toList();
    return Stack(
      fit: StackFit.expand,
      children: [
        PageBody(
          bottomPadding: 100,
          children: [
            const PantryArtwork(asset: 'assets/recipe-table.jpg', height: 170),
            const SizedBox(height: 18),
            Text(
              'Cook with what you have',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 8),
            Text(
              live
                  ? 'Choose up to 12 ingredients. PantryPal AI checks the latest quantities before planning your meal.'
                  : 'Sign in with a verified account to generate recipes from your pantry.',
            ),
            const SizedBox(height: 16),
            if (live && items.isNotEmpty) ...[
              FilledButton.icon(
                onPressed: () => openKitchen(
                  context,
                  widget.store,
                  selection: (selected.isEmpty ? items.take(12) : selected)
                      .map((e) => e.id)
                      .toSet(),
                  generate: true,
                ),
                icon: const Icon(Icons.auto_awesome),
                label: Text(
                  selected.isEmpty
                      ? 'Plan with PantryPal AI'
                      : 'Plan with ${selected.length} selected',
                ),
              ),
              const SizedBox(height: 16),
            ],
            if (items.isNotEmpty)
              SectionHeading(
                'Choose ingredients',
                description: '${selected.length} of 12 selected',
              ),
            if (items.isEmpty)
              const Card(
                child: ListTile(
                  leading: Icon(Icons.inventory_2_outlined, color: gardenColor),
                  title: Text('No ingredients available'),
                  subtitle: Text(
                    'Add ingredients to your pantry to see recipe ideas.',
                  ),
                ),
              ),
            for (final item in items)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Card(
                  child: CheckboxListTile(
                    title: Text(item.name),
                    subtitle: Text(item.quantity),
                    secondary: ExpiryLabel(
                      date: item.expiryDate,
                      today: widget.today,
                    ),
                    value: _selection.contains(item.id),
                    onChanged:
                        (selected.length >= 12 && !_selection.contains(item.id))
                        ? null
                        : (chosen) => setState(() {
                            if (chosen == true) {
                              _selection.add(item.id);
                            } else {
                              _selection.remove(item.id);
                            }
                          }),
                  ),
                ),
              ),
          ],
        ),
        PositionedDirectional(
          end: 16,
          bottom: 16,
          child: SafeArea(
            child: FloatingActionButton.extended(
              tooltip: 'PantryPal AI',
              onPressed: () => openKitchen(
                context,
                widget.store,
                selection: selected.isEmpty
                    ? null
                    : selected.map((i) => i.id).toSet(),
              ),
              icon: const Icon(Icons.auto_awesome),
              label: const Text('AI chat'),
            ),
          ),
        ),
      ],
    );
  }
}

class RecipeDetail extends StatefulWidget {
  const RecipeDetail({
    super.key,
    required this.store,
    required this.recipe,
    required this.inventory,
    required this.today,
  });
  final PantryStore store;
  final Recipe recipe;
  final List<PantryItem> inventory;
  final DateTime today;

  @override
  State<RecipeDetail> createState() => _RecipeDetailState();
}

class _RecipeDetailState extends State<RecipeDetail> {
  final _operationId = const Uuid().v4();
  late final _inventory = widget.store.watchInventory();
  late final _shopping = widget.store.watchShopping();
  bool _adding = false;
  bool _recorded = false;
  bool _added = false;

  String _normalize(String value) => value.trim().toLowerCase();

  Future<void> _add(List<RecipeIngredient> missing) async {
    if (_adding) return;
    setState(() => _adding = true);
    var names = missing.map((item) => item.name).toSet();
    try {
      final current = await _shopping.first.timeout(const Duration(seconds: 6));
      if (!mounted) return;
      final existing = current
          .where((item) => !item.checked)
          .map((item) => _normalize(item.name))
          .toSet();
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Add to shopping list?'),
          content: SingleChildScrollView(
            child: Text(
              names
                  .map(
                    (name) => existing.contains(_normalize(name))
                        ? '$name · already on list'
                        : name,
                  )
                  .join('\n'),
            ),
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
      if (confirmed != true || !mounted) return;
      names = names
          .where((name) => !existing.contains(_normalize(name)))
          .toSet();
      final added =
          names.isEmpty ||
          await saveAction(
            context,
            () => widget.store.addRecipeShopping(_operationId, names.toList()),
          );
      if (mounted && added) {
        setState(() => _added = true);
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Shopping list updated.')));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not load your shopping list.')),
        );
      }
    } finally {
      if (mounted) setState(() => _adding = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final recipe = widget.recipe;
    return Scaffold(
      appBar: AppBar(title: Text(recipe.title)),
      body: StreamBuilder(
        stream: _inventory,
        initialData: widget.inventory,
        builder: (context, snapshot) {
          final eligible = (snapshot.data ?? const <PantryItem>[])
              .where(
                (item) =>
                    item.active &&
                    expiryStatus(item.expiryDate, widget.today) !=
                        ExpiryStatus.expired,
              )
              .toList();
          final ids = recipe.ingredients
              .map((item) => item.batchId)
              .whereType<String>()
              .toSet();
          final used = eligible.where((item) => ids.contains(item.id)).toList();
          final availableNames = eligible
              .map((item) => _normalize(item.name))
              .toSet();
          final missing = recipe.ingredients
              .where((item) => !availableNames.contains(_normalize(item.name)))
              .toList();
          return PageBody(
            children: [
              Card(
                color: leafColor,
                child: ListTile(
                  leading: const PantryIcon(Icons.restaurant_menu),
                  title: Text(
                    '${recipe.minutes} minutes · ${recipe.servings} servings',
                  ),
                ),
              ),
              const SizedBox(height: 18),
              const SectionHeading('Ingredients'),
              for (final item in recipe.ingredients)
                ListTile(
                  leading: Icon(
                    missing.contains(item)
                        ? Icons.shopping_basket_outlined
                        : Icons.check_circle_outline,
                  ),
                  title: Text(item.name),
                  subtitle: Text(
                    missing.contains(item) ? 'Missing' : 'In pantry',
                  ),
                  trailing: Text(item.amount),
                ),
              if (missing.isNotEmpty)
                OutlinedButton(
                  onPressed: _adding || _added ? null : () => _add(missing),
                  child: Text(
                    _added
                        ? 'Shopping list updated'
                        : 'Add missing ingredients',
                  ),
                ),
              const SizedBox(height: 18),
              const SectionHeading('Steps'),
              for (final (index, step) in recipe.steps.indexed)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Card(
                    child: ListTile(
                      leading: CircleAvatar(
                        backgroundColor: leafColor,
                        foregroundColor: gardenColor,
                        child: Text('${index + 1}'),
                      ),
                      title: Text(step),
                    ),
                  ),
                ),
              if (used.isNotEmpty)
                FilledButton(
                  onPressed: _recorded
                      ? null
                      : () async {
                          final saved = await recordStock(
                            context,
                            widget.store,
                            used,
                            ActivityKind.used,
                          );
                          if (mounted && saved == true) {
                            setState(() => _recorded = true);
                          }
                        },
                  child: Text(
                    _recorded ? 'Use recorded' : 'Record ingredients used',
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
