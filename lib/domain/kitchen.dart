import 'dart:math' as math;

import 'nutrition.dart';
import 'records.dart';

typedef Ingredient = ({FoodProduct food, int grams});

class Recipe {
  Recipe({
    this.id,
    required this.name,
    required this.category,
    required this.instructions,
    required this.minutes,
    required this.servings,
    required this.yieldGrams,
    required List<Ingredient> ingredients,
  }) : ingredients = List.unmodifiable(ingredients) {
    if (name.trim().isEmpty ||
        servings <= 0 ||
        minutes <= 0 ||
        yieldGrams <= 0 ||
        ingredients.isEmpty ||
        ingredients.any((i) => i.grams <= 0)) {
      throw ArgumentError('Invalid recipe');
    }
  }

  final int? id;
  final String name;
  final String category;
  final String instructions;
  final int minutes;
  final int servings;
  final int yieldGrams;
  final List<Ingredient> ingredients;

  bool get demonstration => (id ?? 0) < 0;
  int get servingGrams => roundedRatio(yieldGrams, 1, servings);
  RecipeNutrition get nutrition =>
      RecipeNutrition(ingredients, cookedGrams: yieldGrams);

  List<Ingredient> scaledIngredients(int cookedPortionGrams) => [
    for (final ingredient in ingredients)
      (
        food: ingredient.food,
        grams: roundedRatio(ingredient.grams, cookedPortionGrams, yieldGrams),
      ),
  ];
}

class MenuItem {
  const MenuItem(
    this.id,
    this.day,
    this.meal,
    this.recipe,
    this.grams,
    this.logged,
  );
  final int id;
  final String day;
  final Meal meal;
  final Recipe recipe;
  final int grams;
  final bool logged;
}

class PantryItem {
  const PantryItem(this.id, this.food, this.grams, this.expiry, this.location);
  final int id;
  final FoodProduct food;
  final int grams;
  final String? expiry;
  final String location;
}

String foodKey(FoodProduct food) {
  if (food.externalId case final id?) return '${food.source.name}:$id';
  if (food.id case final id?) return 'product:$id';
  return 'name:${food.name.trim().toLowerCase()}|brand:${food.brand.trim().toLowerCase()}';
}

Map<String, Ingredient> shoppingNeeds(
  List<MenuItem> menu,
  List<PantryItem> pantry,
  String today,
) {
  final available = <String, int>{};
  for (final item in pantry) {
    if (item.expiry != null && item.expiry!.compareTo(today) < 0) continue;
    available.update(
      foodKey(item.food),
      (sum) => sum + item.grams,
      ifAbsent: () => item.grams,
    );
  }
  final needs = <String, Ingredient>{};
  for (final item in menu.where((item) => !item.logged)) {
    for (final ingredient in item.recipe.scaledIngredients(item.grams)) {
      needs.update(
        foodKey(ingredient.food),
        (old) => (food: old.food, grams: old.grams + ingredient.grams),
        ifAbsent: () => ingredient,
      );
    }
  }
  return {
    for (final item in needs.entries)
      if (item.value.grams > (available[item.key] ?? 0))
        item.key: (
          food: item.value.food,
          grams: math.max(0, item.value.grams - (available[item.key] ?? 0)),
        ),
  };
}
