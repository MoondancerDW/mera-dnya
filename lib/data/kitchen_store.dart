part of 'local_store.dart';

extension KitchenStore on LocalStore {
  Future<List<Recipe>> recipes() async => [
    ..._demoRecipes,
    for (final row in await db.query('recipe', orderBy: 'id DESC'))
      _recipeFromJson(_decode(row['data']), row['id'] as int),
  ];

  Future<void> saveRecipe(Recipe recipe) async {
    final id = recipe.id;
    final values = {'data': jsonEncode(_recipeJson(recipe))};
    if (id == null || id < 0) {
      await db.insert('recipe', values);
    } else {
      await db.update('recipe', values, where: 'id = ?', whereArgs: [id]);
    }
  }

  Future<void> removeRecipe(int id) async {
    await db.delete('recipe', where: 'id = ?', whereArgs: [id]);
  }

  Future<List<MenuItem>> menu(String first, String last) async {
    final rows = await db.query(
      'meal_plan_item',
      where: 'day BETWEEN ? AND ?',
      whereArgs: [first, last],
      orderBy: 'day, id',
    );
    return [
      for (final row in rows)
        MenuItem(
          row['id'] as int,
          row['day'] as String,
          Meal.values.byName(row['meal'] as String),
          _recipeFromJson(_decode(row['recipe'])),
          row['grams'] as int,
          row['logged'] == 1,
        ),
    ];
  }

  Future<void> saveMenuItem(
    Recipe recipe,
    String day,
    Meal meal,
    int grams, {
    int? id,
  }) async {
    final values = {
      'day': day,
      'meal': meal.name,
      'grams': grams,
      'recipe': jsonEncode(_recipeJson(recipe)),
    };
    if (id == null) {
      await db.insert('meal_plan_item', values);
    } else {
      await db.update(
        'meal_plan_item',
        values,
        where: 'id = ? AND logged = 0',
        whereArgs: [id],
      );
    }
  }

  Future<void> removeMenuItem(int id) async {
    await db.delete('meal_plan_item', where: 'id = ?', whereArgs: [id]);
  }

  Future<void> logMenuItem(MenuItem item) => db.transaction((tx) async {
    final changed = await tx.update(
      'meal_plan_item',
      {'logged': 1},
      where: 'id = ? AND logged = 0',
      whereArgs: [item.id],
    );
    if (changed == 0) return;
    final current = (await tx.query(
      'meal_plan_item',
      where: 'id = ?',
      whereArgs: [item.id],
    )).single;
    final recipe = _recipeFromJson(_decode(current['recipe']));
    final batch = tx.batch();
    for (final ingredient in recipe.scaledIngredients(
      current['grams'] as int,
    )) {
      if (ingredient.grams == 0) continue;
      batch.insert('food_diary_entry', {
        'day': current['day'],
        'meal': current['meal'],
        'grams': ingredient.grams,
        'food_snapshot': jsonEncode(_foodJson(ingredient.food)),
      });
    }
    await batch.commit(noResult: true);
  });

  Future<List<PantryItem>> pantry() async => [
    for (final row in await db.query(
      'pantry_item',
      orderBy: 'expiry IS NULL, expiry, id',
    ))
      PantryItem(
        row['id'] as int,
        _foodFromJson(_decode(row['food'])),
        row['grams'] as int,
        row['expiry'] as String?,
        row['location'] as String,
      ),
  ];

  Future<void> savePantry(
    FoodProduct food,
    int grams,
    String? expiry,
    String location, {
    int? id,
  }) async {
    final values = {
      'food': jsonEncode(_foodJson(food)),
      'grams': grams,
      'expiry': expiry,
      'location': location,
    };
    if (id == null) {
      await db.insert('pantry_item', values);
    } else {
      await db.update('pantry_item', values, where: 'id = ?', whereArgs: [id]);
    }
  }

  Future<void> removePantry(int id) async {
    await db.delete('pantry_item', where: 'id = ?', whereArgs: [id]);
  }

  Future<Set<String>> purchased(String week) async => {
    for (final row in await db.query(
      'shopping_item',
      where: 'week = ?',
      whereArgs: [week],
    ))
      row['product'] as String,
  };

  Future<void> setPurchased(String week, String key, bool checked) async {
    if (checked) {
      await db.insert('shopping_item', {
        'week': week,
        'product': key,
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
    } else {
      await db.delete(
        'shopping_item',
        where: 'week = ? AND product = ?',
        whereArgs: [week, key],
      );
    }
  }
}

Map<String, Object?> _recipeJson(Recipe recipe) => {
  'name': recipe.name,
  'category': recipe.category,
  'instructions': recipe.instructions,
  'minutes': recipe.minutes,
  'servings': recipe.servings,
  'yield': recipe.yieldGrams,
  'ingredients': [
    for (final item in recipe.ingredients)
      {'food': _foodJson(item.food), 'grams': item.grams},
  ],
};

Recipe _recipeFromJson(Map<String, Object?> json, [int? id]) => Recipe(
  id: id,
  name: json['name'] as String,
  category: json['category'] as String,
  instructions: json['instructions'] as String,
  minutes: json['minutes'] as int,
  servings: json['servings'] as int,
  yieldGrams: json['yield'] as int,
  ingredients: [
    for (final row
        in (json['ingredients'] as List).cast<Map<String, dynamic>>())
      (
        food: _foodFromJson((row['food'] as Map).cast<String, Object?>()),
        grams: row['grams'] as int,
      ),
  ],
);

const _kitchenSchema = [
  'CREATE TABLE recipe (id INTEGER PRIMARY KEY, data TEXT NOT NULL)',
  'CREATE TABLE meal_plan_item (id INTEGER PRIMARY KEY, day TEXT NOT NULL, meal TEXT NOT NULL, recipe TEXT NOT NULL, grams INTEGER NOT NULL CHECK (grams > 0), logged INTEGER NOT NULL DEFAULT 0)',
  'CREATE INDEX meal_plan_day ON meal_plan_item (day, id)',
  'CREATE TABLE pantry_item (id INTEGER PRIMARY KEY, food TEXT NOT NULL, grams INTEGER NOT NULL CHECK (grams > 0), expiry TEXT, location TEXT NOT NULL)',
  'CREATE TABLE shopping_item (week TEXT NOT NULL, product TEXT NOT NULL, PRIMARY KEY (week, product))',
];

final _demoRecipes = [
  Recipe(
    id: -1,
    name: 'Тёплые хлопья с яблоком',
    category: 'Завтрак',
    instructions:
        '1. Залейте хлопья водой и варите на слабом огне до мягкости.\n'
        '2. Нарежьте яблоко кубиками. Половину добавьте к хлопьям в конце варки.\n'
        '3. Выложите оставшееся яблоко сверху и взвесьте готовое блюдо.',
    minutes: 12,
    servings: 1,
    yieldGrams: 270 * precision,
    ingredients: [
      (food: demonstrationFoods[0], grams: 55 * precision),
      (food: demonstrationFoods[1], grams: 110 * precision),
    ],
  ),
  Recipe(
    id: -2,
    name: 'Гречка с курицей и морковью',
    category: 'Основное блюдо',
    instructions:
        '1. Отварите гречку до мягкости.\n'
        '2. Нарежьте курицу и морковь, обжарьте на масле до готовности курицы.\n'
        '3. Смешайте с гречкой и взвесьте готовое блюдо.',
    minutes: 30,
    servings: 2,
    yieldGrams: 570 * precision,
    ingredients: [
      (food: demonstrationFoods[3], grams: 120 * precision),
      (food: demonstrationFoods[2], grams: 260 * precision),
      (food: demonstrationFoods[5], grams: 100 * precision),
      (food: demonstrationFoods[7], grams: 12 * precision),
    ],
  ),
  Recipe(
    id: -3,
    name: 'Банановый творог',
    category: 'Перекус',
    instructions:
        '1. Разомните часть банана вилкой.\n'
        '2. Смешайте пюре с творогом. Остаток банана нарежьте и выложите сверху.',
    minutes: 5,
    servings: 1,
    yieldGrams: 230 * precision,
    ingredients: [
      (food: demonstrationFoods[4], grams: 150 * precision),
      (food: demonstrationFoods[6], grams: 80 * precision),
    ],
  ),
];
