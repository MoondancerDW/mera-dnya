import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../domain/barcode.dart';
import '../domain/goals.dart';
import '../domain/kitchen.dart';
import '../domain/nutrition.dart';
import '../domain/records.dart';

part 'kitchen_store.dart';

class LocalStore {
  LocalStore(this.db);

  final Database db;
  static const schemaVersion = 3;

  static Future<LocalStore> open({
    DatabaseFactory? factory,
    String? path,
  }) async {
    final driver = factory ?? databaseFactory;
    final location =
        path ?? '${await driver.getDatabasesPath()}/mera_dnya.sqlite';
    final db = await driver.openDatabase(
      location,
      options: OpenDatabaseOptions(
        version: schemaVersion,
        onConfigure: (db) async {
          await db.execute('PRAGMA foreign_keys = ON');
          await db.execute('PRAGMA secure_delete = ON');
        },
        onUpgrade: (db, old, next) async {
          if (old < 2) {
            for (final statement in _kitchenSchema) {
              await db.execute(statement);
            }
          }
          if (old < 3) {
            await db.execute(
              'ALTER TABLE food_product ADD COLUMN barcode_key TEXT',
            );
            for (final statement in _catalogSchema) {
              await db.execute(statement);
            }
          }
        },
        onCreate: (db, _) async {
          for (final statement in [
            ..._schema,
            ..._kitchenSchema,
            ..._catalogSchema,
          ]) {
            await db.execute(statement);
          }
        },
      ),
    );
    return LocalStore(db);
  }

  Future<Profile?> profile() async {
    final rows = await db.query('user_profile', limit: 1);
    return rows.isEmpty ? null : Profile.fromJson(_decode(rows.single['data']));
  }

  Future<NutritionGoal?> goalFor(String day) async {
    final rows = await db.query(
      'nutrition_goal',
      where: 'effective_day <= ?',
      whereArgs: [day],
      orderBy: 'effective_day DESC, id DESC',
      limit: 1,
    );
    return rows.isEmpty || rows.single['data'] == null
        ? null
        : NutritionGoal.fromJson(_decode(rows.single['data']));
  }

  Future<void> saveProfile(Profile profile, NutritionGoal? goal, String day) =>
      db.transaction((tx) async {
        await tx.insert('user_profile', {
          'id': 1,
          'data': jsonEncode(profile.toJson()),
        }, conflictAlgorithm: ConflictAlgorithm.replace);
        if (goal != null) {
          await _insertGoal(tx, goal, day);
        } else {
          await tx.insert('nutrition_goal', {
            'effective_day': day,
            'created_at': DateTime.now().toUtc().toIso8601String(),
          });
        }
      });

  Future<void> saveGoal(NutritionGoal goal, String day) =>
      _insertGoal(db, goal, day);

  static Future<void> _insertGoal(
    DatabaseExecutor db,
    NutritionGoal goal,
    String day,
  ) async {
    await db.insert('nutrition_goal', {
      'effective_day': day,
      'created_at': DateTime.now().toUtc().toIso8601String(),
      'data': jsonEncode(goal.toJson()),
    });
  }

  Future<bool> darkTheme() async {
    final rows = await db.query(
      'setting',
      where: 'key = ?',
      whereArgs: ['dark'],
    );
    return rows.isNotEmpty && rows.single['value'] == '1';
  }

  Future<void> setDarkTheme(bool dark) async {
    await db.insert('setting', {
      'key': 'dark',
      'value': dark ? '1' : '0',
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  static const _favoritePrefix = 'favorite_food:';

  Future<Set<String>> favoriteFoodKeys() async {
    final rows = await db.query(
      'setting',
      columns: ['key'],
      where: 'key GLOB ?',
      whereArgs: ['$_favoritePrefix*'],
    );
    return {
      for (final row in rows)
        (row['key'] as String).substring(_favoritePrefix.length),
    };
  }

  Future<void> setFavoriteFood(String foodKey, bool favorite) async {
    final key = '$_favoritePrefix$foodKey';
    if (favorite) {
      await db.insert('setting', {
        'key': key,
        'value': '1',
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
    } else {
      await db.delete('setting', where: 'key = ?', whereArgs: [key]);
    }
  }

  Future<List<FoodProduct>> products() async {
    final rows = await db.query('food_product', orderBy: 'name, brand');
    return [
      ...demonstrationFoods,
      for (final row in rows)
        _foodFromJson(_decode(row['data']), row['id'] as int),
      ...await _externalFoods(),
    ];
  }

  Future<List<FoodProduct>> productsByBarcode(String barcode) async {
    final key = barcodeKey(barcode);
    final rows = await db.query(
      'food_product',
      where: 'barcode_key = ?',
      whereArgs: [key],
    );
    return [
      for (final row in rows)
        _foodFromJson(_decode(row['data']), row['id'] as int),
      ...await _externalFoods(key),
    ];
  }

  Future<List<FoodProduct>> _externalFoods([String? key]) async {
    final items = <FoodProduct>[];
    for (final table in _externalTables.values) {
      final rows = await db.query(
        table,
        where: key == null ? null : 'barcode_key = ?',
        whereArgs: key == null ? null : [key],
      );
      items.addAll(rows.map((row) => _foodFromJson(_decode(row['data']))));
    }
    return items;
  }

  Future<void> saveExternalFood(FoodProduct food) async {
    final table = _externalTables[food.source];
    final id = food.externalId;
    if (table == null || id == null || id.isEmpty || food.id != null) {
      throw ArgumentError(
        'An external food needs a source and an external ID.',
      );
    }
    await db.insert(table, {
      'external_id': id,
      'barcode_key': _foodBarcodeKey(food),
      'data': jsonEncode(_foodJson(food)),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<int> saveFood(FoodProduct food) async {
    if (food.source.isExternal) throw ArgumentError('Use saveExternalFood.');
    final values = {
      'barcode_key': _foodBarcodeKey(food),
      'name': food.name,
      'brand': food.brand,
      'data': jsonEncode(_foodJson(food)),
    };
    final id = food.id;
    if (id == null || id < 0) {
      return db.insert('food_product', values);
    } else {
      await db.update('food_product', values, where: 'id = ?', whereArgs: [id]);
      return id;
    }
  }

  Future<List<DiaryEntry>> diary([String? day]) async {
    final rows = await db.query(
      'food_diary_entry',
      where: day == null ? null : 'day = ?',
      whereArgs: day == null ? null : [day],
      orderBy: 'day, id',
    );
    return [
      for (final row in rows)
        DiaryEntry(
          id: row['id'] as int,
          day: row['day'] as String,
          meal: Meal.values.byName(row['meal'] as String),
          grams: row['grams'] as int,
          food: _foodFromJson(_decode(row['food_snapshot'])),
        ),
    ];
  }

  Future<void> logFood(
    String day,
    Meal meal,
    FoodProduct food,
    int grams, {
    int? id,
  }) async {
    if (grams <= 0) throw ArgumentError.value(grams, 'grams');
    final values = {
      'day': day,
      'meal': meal.name,
      'grams': grams,
      'food_snapshot': jsonEncode(_foodJson(food)),
    };
    if (id == null) {
      await db.insert('food_diary_entry', values);
    } else {
      await db.update(
        'food_diary_entry',
        values,
        where: 'id = ? AND day = ?',
        whereArgs: [id, day],
      );
    }
  }

  Future<int> copyMeal(String sourceDay, String targetDay, Meal meal) {
    if (sourceDay.compareTo(targetDay) >= 0) {
      throw ArgumentError('The source meal must be from an earlier day.');
    }
    return db.transaction((tx) async {
      await tx.execute(
        'INSERT INTO food_diary_entry (day, meal, grams, food_snapshot) '
        'SELECT ?, meal, grams, food_snapshot FROM food_diary_entry '
        'WHERE day = ? AND meal = ? ORDER BY id',
        [targetDay, sourceDay, meal.name],
      );
      final rows = await tx.rawQuery('SELECT changes() AS inserted');
      return rows.single['inserted'] as int;
    });
  }

  Future<void> removeFood(int id) async {
    await db.delete('food_diary_entry', where: 'id = ?', whereArgs: [id]);
  }

  Future<List<WeightEntry>> weights() async {
    final rows = await db.query('weight_entry', orderBy: 'at DESC, id DESC');
    return [
      for (final row in rows)
        WeightEntry(
          row['id'] as int,
          DateTime.parse(row['at'] as String).toLocal(),
          row['weight'] as int,
        ),
    ];
  }

  Future<void> saveWeight(DateTime at, int weight, {int? id}) async {
    if (weight <= 0) throw ArgumentError.value(weight, 'weight');
    final data = {'at': at.toUtc().toIso8601String(), 'weight': weight};
    if (id == null) {
      await db.insert('weight_entry', data);
    } else {
      await db.update('weight_entry', data, where: 'id = ?', whereArgs: [id]);
    }
  }

  Future<void> removeWeight(int id) async {
    await db.delete('weight_entry', where: 'id = ?', whereArgs: [id]);
  }

  Future<List<BodyMeasurement>> measurements() async {
    final rows = await db.query(
      'body_measurement',
      orderBy: 'day DESC, id DESC',
    );
    return [
      for (final row in rows)
        BodyMeasurement(
          row['id'] as int,
          row['day'] as String,
          row['zone'] as String,
          row['centimeters'] as int,
          row['note'] as String,
        ),
    ];
  }

  Future<void> saveMeasurements(
    String day,
    Map<String, int> values,
    String note,
  ) async {
    if (values.values.any((value) => value <= 0)) {
      throw ArgumentError('Invalid measurement.');
    }
    await db.transaction((tx) async {
      final batch = tx.batch();
      for (final entry in values.entries) {
        batch.insert('body_measurement', {
          'day': day,
          'zone': entry.key,
          'centimeters': entry.value,
          'note': note,
        });
      }
      await batch.commit(noResult: true);
    });
  }

  Future<void> updateMeasurement(
    int id,
    String day,
    int centimeters,
    String note,
  ) async {
    await db.update(
      'body_measurement',
      {'day': day, 'centimeters': centimeters, 'note': note},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> removeMeasurement(int id) async {
    await db.delete('body_measurement', where: 'id = ?', whereArgs: [id]);
  }

  Future<int> waterFor(String day) async {
    final rows = await db.rawQuery(
      'SELECT COALESCE(SUM(ml), 0) AS total FROM water_entry WHERE day = ?',
      [day],
    );
    return rows.single['total'] as int;
  }

  Future<Map<String, int>> waterHistory(String first, String last) async {
    final rows = await db.rawQuery(
      'SELECT day, SUM(ml) AS total FROM water_entry '
      'WHERE day BETWEEN ? AND ? GROUP BY day ORDER BY day',
      [first, last],
    );
    return {for (final row in rows) row['day'] as String: row['total'] as int};
  }

  Future<int?> waterGoal() async {
    final rows = await db.query(
      'setting',
      where: 'key = ?',
      whereArgs: ['water_goal_ml'],
    );
    return rows.isEmpty ? null : int.tryParse(rows.single['value'] as String);
  }

  Future<void> setWaterGoal(int? milliliters) async {
    if (milliliters == null) {
      await db.delete(
        'setting',
        where: 'key = ?',
        whereArgs: ['water_goal_ml'],
      );
      return;
    }
    if (milliliters < 1 || milliliters > 10000) {
      throw RangeError.range(milliliters, 1, 10000, 'milliliters');
    }
    await db.insert('setting', {
      'key': 'water_goal_ml',
      'value': milliliters.toString(),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> addWater(String day, int milliliters) async {
    if (milliliters <= 0) throw ArgumentError.value(milliliters);
    await db.insert('water_entry', {'day': day, 'ml': milliliters});
  }

  Future<void> undoWater(String day) async {
    await db.rawDelete(
      'DELETE FROM water_entry WHERE id = (SELECT MAX(id) FROM water_entry WHERE day = ?)',
      [day],
    );
  }

  Future<void> clear() => db.transaction((tx) async {
    for (final table in [
      'food_diary_entry',
      'food_product',
      'nutrition_goal',
      'user_profile',
      'weight_entry',
      'body_measurement',
      'water_entry',
      'setting',
      'meal_plan_item',
      'recipe',
      'pantry_item',
      'shopping_item',
      ..._externalTables.values,
    ]) {
      await tx.delete(table);
    }
  });
}

Map<String, Object?> _decode(Object? raw) =>
    (jsonDecode(raw as String) as Map).cast<String, Object?>();

Map<String, Object?> _foodJson(FoodProduct food) => {
  'id': food.id,
  'name': food.name,
  'brand': food.brand,
  'source': food.source.name,
  'barcode': food.barcode,
  'external_id': food.externalId,
  'retrieved_at': food.retrievedAt?.toIso8601String(),
  'carbohydrate_basis': food.carbohydrateBasis.name,
  'per_100g': {
    for (final entry in food.per100g.entries) entry.key.name: entry.value,
  },
};

FoodProduct _foodFromJson(Map<String, Object?> data, [int? id]) {
  final nutrients = (data['per_100g'] as Map).cast<String, int>();
  return FoodProduct(
    id: id ?? data['id'] as int?,
    name: data['name'] as String,
    brand: data['brand'] as String,
    source: FoodSource.values.byName(data['source'] as String),
    barcode: data['barcode'] as String?,
    externalId: data['external_id'] as String?,
    retrievedAt: DateTime.tryParse(data['retrieved_at'] as String? ?? ''),
    carbohydrateBasis: CarbohydrateBasis.values.byName(
      data['carbohydrate_basis'] as String,
    ),
    per100g: {
      for (final nutrient in Nutrient.values)
        if (nutrients.containsKey(nutrient.name))
          nutrient: nutrients[nutrient.name]!,
    },
  );
}

String? _foodBarcodeKey(FoodProduct food) {
  final barcode = food.barcode;
  return barcode == null ? null : barcodeKey(barcode);
}

const _externalTables = {
  FoodSource.openFoodFacts: 'open_food_facts_product',
  FoodSource.usda: 'usda_food_product',
};

final _catalogSchema = [
  'CREATE INDEX food_product_barcode ON food_product (barcode_key)',
  for (final table in _externalTables.values) ...[
    'CREATE TABLE $table (external_id TEXT PRIMARY KEY NOT NULL, barcode_key TEXT, data TEXT NOT NULL)',
    'CREATE INDEX ${table}_barcode ON $table (barcode_key)',
  ],
];

const _schema = [
  'CREATE TABLE user_profile (id INTEGER PRIMARY KEY CHECK (id = 1), data TEXT NOT NULL)',
  'CREATE TABLE nutrition_goal (id INTEGER PRIMARY KEY, effective_day TEXT NOT NULL, created_at TEXT NOT NULL, data TEXT)',
  'CREATE INDEX nutrition_goal_day ON nutrition_goal (effective_day, id)',
  'CREATE TABLE setting (key TEXT PRIMARY KEY, value TEXT NOT NULL)',
  'CREATE TABLE food_product (id INTEGER PRIMARY KEY, name TEXT NOT NULL, brand TEXT NOT NULL, data TEXT NOT NULL, barcode_key TEXT)',
  'CREATE TABLE food_diary_entry (id INTEGER PRIMARY KEY, day TEXT NOT NULL, meal TEXT NOT NULL, grams INTEGER NOT NULL CHECK (grams > 0), food_snapshot TEXT NOT NULL)',
  'CREATE INDEX food_diary_day ON food_diary_entry (day, id)',
  'CREATE TABLE weight_entry (id INTEGER PRIMARY KEY, at TEXT NOT NULL, weight INTEGER NOT NULL CHECK (weight > 0))',
  'CREATE TABLE body_measurement (id INTEGER PRIMARY KEY, day TEXT NOT NULL, zone TEXT NOT NULL, centimeters INTEGER NOT NULL CHECK (centimeters > 0), note TEXT NOT NULL)',
  'CREATE TABLE water_entry (id INTEGER PRIMARY KEY, day TEXT NOT NULL, ml INTEGER NOT NULL CHECK (ml > 0))',
  'CREATE INDEX water_entry_day ON water_entry (day, id)',
];

final demonstrationFoods = [
  _demo(-1, 'Овсяные хлопья', [370, 13, 7, 65, 10]),
  _demo(-2, 'Яблоко', [52, 0.3, 0.2, 14, 2.4]),
  _demo(-3, 'Куриная грудка', [120, 23, 2.6, 0, 0]),
  _demo(-4, 'Гречневая крупа', [343, 13, 3.4, 72, 10]),
  _demo(-5, 'Творог 5%', [121, 17, 5, 2, null]),
  _demo(-6, 'Морковь', [41, 0.9, 0.2, 9.6, 2.8]),
  _demo(-7, 'Банан', [89, 1.1, 0.3, 22.8, 2.6]),
  _demo(-8, 'Масло оливковое', [884, 0, 100, 0, 0]),
];

FoodProduct _demo(int id, String name, List<num?> numbers) => FoodProduct(
  id: id,
  name: name,
  source: FoodSource.demonstration,
  per100g: {
    for (var i = 0; i < numbers.length; i++)
      if (numbers[i] != null)
        Nutrient.values[i]: (numbers[i]! * precision).round(),
  },
);
