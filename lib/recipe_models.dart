class Recipe {
  const Recipe({
    required this.title,
    required this.minutes,
    required this.servings,
    required this.ingredients,
    required this.steps,
  });
  final String title;
  final int minutes;
  final int servings;
  final List<RecipeIngredient> ingredients;
  final List<String> steps;

  Map<String, dynamic> toJson() => {
    'title': title,
    'minutes': minutes,
    'servings': servings,
    'steps': steps,
    'ingredients': [
      for (final i in ingredients)
        {
          'name': i.name,
          'amount': i.amount,
          'batchId': i.batchId,
          'missing': i.missing,
        },
    ],
  };

  factory Recipe.fromJson(Map<String, dynamic> data) => Recipe(
    title: data['title'] as String,
    minutes: data['minutes'] as int,
    servings: data['servings'] as int,
    ingredients: (data['ingredients'] as List).map((raw) {
      final value = Map<String, dynamic>.from(raw as Map);
      return RecipeIngredient(
        name: value['name'] as String,
        amount: value['amount'] as String,
        batchId: value['batchId'] as String?,
        missing: value['missing'] == true,
      );
    }).toList(),
    steps: List<String>.from(data['steps'] as List),
  );
}

class RecipeIngredient {
  const RecipeIngredient({
    required this.name,
    required this.amount,
    this.batchId,
    this.missing = false,
  });
  final String name;
  final String amount;
  final String? batchId;
  final bool missing;
}
