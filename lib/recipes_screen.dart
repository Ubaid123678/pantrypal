import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import 'activity_screen.dart';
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
    this.local = false,
  });
  final PantryStore store;
  final List<PantryItem> items;
  final DateTime today;
  final Set<String> preselect;
  final bool local;

  @override
  State<RecipesScreen> createState() => _RecipesScreenState();
}

class _RecipesScreenState extends State<RecipesScreen> {
  late final _selection = widget.preselect.toSet();
  String? _operationId;
  String? _lastSelection;
  String? _error;
  bool _busy = false;
  List<Recipe>? _lastResult;

  List<PantryItem> get _eligible => widget.items
      .where(
        (item) =>
            item.active &&
            expiryStatus(item.expiryDate, widget.today) != ExpiryStatus.expired,
      )
      .toList();

  Future<void> _generate(List<PantryItem> selected) async {
    if (_busy) return;
    final ids = selected.map((item) => item.id).join(',');
    if (_lastSelection != ids || _lastResult != null) {
      _lastSelection = ids;
      _operationId = const Uuid().v4();
    }
    final operationId = _operationId ??= const Uuid().v4();
    setState(() {
      _busy = true;
      _error = null;
      _lastResult = null;
    });
    try {
      final result = await widget.store.suggestRecipes(operationId, selected);
      if (!mounted) return;
      setState(() => _lastResult = result);
      await _openResults(result);
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = error is PantryFailure
              ? error.message
              : 'Recipes could not load. Please try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openResults(List<Recipe> recipes) =>
      Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (context) => RecipeSuggestions(
            store: widget.store,
            recipes: recipes,
            inventory: widget.items,
            today: widget.today,
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final items = _eligible;
    final selected = items
        .where((item) => _selection.contains(item.id))
        .toList();
    return PageBody(
      children: [
        const PantryArtwork(asset: 'assets/recipe-table.jpg', height: 170),
        const SizedBox(height: 18),
        Text(
          'Cook with what you have',
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        const SizedBox(height: 8),
        Text(
          widget.local
              ? 'Choose ingredients to browse sample recipes.'
              : 'Select up to 12 pantry batches for Gemini recipe ideas.',
        ),
        const SizedBox(height: 16),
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
                    _busy ||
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
        if (_error case final error?)
          Semantics(liveRegion: true, child: Text(error)),
        if (items.isNotEmpty)
          FilledButton.icon(
            onPressed: selected.isEmpty || _busy
                ? null
                : () => _generate(selected),
            icon: const Icon(Icons.restaurant_menu),
            label: Text(
              _busy
                  ? 'Finding recipes…'
                  : (_error == null
                        ? 'Find recipes (${selected.length})'
                        : 'Try again'),
            ),
          ),
        if (_lastResult case final recipes?)
          TextButton(
            onPressed: _busy ? null : () => _openResults(recipes),
            child: const Text('View last suggestions'),
          ),
      ],
    );
  }
}

class RecipeSuggestions extends StatelessWidget {
  const RecipeSuggestions({
    super.key,
    required this.store,
    required this.recipes,
    required this.inventory,
    required this.today,
  });
  final PantryStore store;
  final List<Recipe> recipes;
  final List<PantryItem> inventory;
  final DateTime today;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Recipe suggestions')),
    body: PageBody(
      children: [
        if (recipes.isEmpty)
          const Text(
            'No ideas for this selection. Try a different combination of ingredients.',
          ),
        for (final recipe in recipes) ...[
          Card(
            child: ListTile(
              leading: const PantryIcon(Icons.restaurant_menu),
              title: Text(recipe.title),
              subtitle: Text(
                '${recipe.minutes} min · ${recipe.servings} servings\n'
                '${recipe.ingredients.where((item) => item.batchId != null).map((item) => item.name).join(', ')}'
                ' · ${recipe.ingredients.where((item) => item.missing).length} missing',
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push<void>(
                context,
                MaterialPageRoute(
                  builder: (context) => RecipeDetail(
                    store: store,
                    recipe: recipe,
                    inventory: inventory,
                    today: today,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
        ],
      ],
    ),
  );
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
