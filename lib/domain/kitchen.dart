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
  // Use the earliest-expiring suitable lot first so stock with a longer
  // shelf life remains available for the later meals.
  final lots = pantry.toList()
    ..sort((a, b) {
      final left = a.expiry;
      final right = b.expiry;
      if (left == null) return right == null ? 0 : 1;
      if (right == null) return -1;
      return left.compareTo(right);
    });
  final stock = <String, List<({String? expiry, int grams})>>{};
  for (final item in lots) {
    (stock[foodKey(item.food)] ??= []).add((
      expiry: item.expiry,
      grams: item.grams,
    ));
  }
  final planned = menu.where((item) => !item.logged).toList()
    ..sort((a, b) => a.day.compareTo(b.day));
  final missing = <String, Ingredient>{};
  for (final item in planned) {
    final useOn = item.day.compareTo(today) < 0 ? today : item.day;
    for (final ingredient in item.recipe.scaledIngredients(item.grams)) {
      final key = foodKey(ingredient.food);
      var needed = ingredient.grams;
      final available = stock[key];
      if (available != null) {
        for (var i = 0; i < available.length && needed > 0; i++) {
          final lot = available[i];
          if (lot.grams == 0 || (lot.expiry?.compareTo(useOn) ?? 0) < 0) {
            continue;
          }
          final used = math.min(needed, lot.grams);
          available[i] = (expiry: lot.expiry, grams: lot.grams - used);
          needed -= used;
        }
      }
      if (needed > 0) {
        missing.update(
          key,
          (old) => (food: old.food, grams: old.grams + needed),
          ifAbsent: () => (food: ingredient.food, grams: needed),
        );
      }
    }
  }
  return missing;
}
