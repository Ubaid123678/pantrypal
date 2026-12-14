import 'models.dart';
import 'recipe_models.dart';

const _ideas = [
  (
    'Potato omelette',
    25,
    {'egg': '2 pcs', 'potato': '1 medium', 'onion': '1 small', 'oil': '1 tbsp'},
    [
      'Thinly slice the potato and onion and fry them in oil until tender.',
      'Beat the eggs and pour over the vegetables.',
      'Cook over low heat until the omelette is set.',
    ],
  ),
  (
    'Tomato egg skillet',
    20,
    {'egg': '2 pcs', 'tomato': '2 medium', 'onion': '1 small', 'oil': '1 tbsp'},
    [
      'Soften chopped onion in oil, then add chopped tomatoes and simmer until saucy.',
      'Make wells in the sauce and break in the eggs.',
      'Cover and cook until the eggs are set.',
    ],
  ),
  (
    'Potato and tomato hash',
    30,
    {
      'potato': '2 medium',
      'tomato': '1 medium',
      'egg': '2 pcs',
      'oil': '1 tbsp',
    },
    [
      'Dice the potatoes and pan-fry in oil until tender and golden.',
      'Stir in chopped tomato and cook for a few minutes.',
      'Add the eggs and cover until they are set.',
    ],
  ),
  (
    'Vegetable rice bowl',
    25,
    {
      'rice': '1 cup',
      'carrot': '1 medium',
      'onion': '1 small',
      'oil': '1 tbsp',
    },
    [
      'Cook the rice according to its package directions.',
      'Dice the vegetables and sauté them in oil until tender.',
      'Fold the vegetables into the rice and serve.',
    ],
  ),
  (
    'Tomato and bean toast',
    15,
    {
      'tomato': '2 medium',
      'beans': '1 cup cooked',
      'bread': '2 slices',
      'oil': '1 tbsp',
    },
    [
      'Toast the bread.',
      'Warm cooked beans and chopped tomatoes together in oil.',
      'Spoon the beans and tomatoes over the toast.',
    ],
  ),
];

List<Recipe> localRecipes(
  List<PantryItem> selected,
  Iterable<PantryItem> inventory,
) {
  String matchKey(String value) => switch (value.trim().toLowerCase()) {
    'eggs' => 'egg',
    'potatoes' => 'potato',
    'tomatoes' => 'tomato',
    'onions' => 'onion',
    'carrots' => 'carrot',
    final text => text,
  };
  final available = {for (final item in inventory) matchKey(item.name): item};
  final chosen = {
    for (final item in selected.reversed) matchKey(item.name): item,
  };
  final ideas =
      _ideas.where((idea) => idea.$3.keys.any(chosen.containsKey)).toList()
        ..sort(
          (a, b) => b.$3.keys
              .where(chosen.containsKey)
              .length
              .compareTo(a.$3.keys.where(chosen.containsKey).length),
        );
  return ideas
      .take(3)
      .map(
        (idea) => Recipe(
          title: idea.$1,
          minutes: idea.$2,
          servings: 2,
          steps: idea.$4,
          ingredients: idea.$3.entries.map((entry) {
            final item = chosen[entry.key] ?? available[entry.key];
            return RecipeIngredient(
              name: item?.name ?? entry.key,
              amount: entry.value,
              batchId: chosen[entry.key]?.id,
              missing: item == null,
            );
          }).toList(),
        ),
      )
      .toList();
}
