import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mera_dnya/data/csv_export.dart';
import 'package:mera_dnya/data/local_store.dart';
import 'package:mera_dnya/domain/goals.dart';
import 'package:mera_dnya/domain/kitchen.dart';
import 'package:mera_dnya/domain/nutrition.dart';
import 'package:mera_dnya/domain/records.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  final factory = databaseFactoryFfi;
  late Directory temp;
  late LocalStore store;
  late String path;
  const day = '2026-11-04';
  const prior = '2026-11-03';
  const later = '2026-11-05';

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('mera_test_');
    path = '${temp.path}/test.sqlite';
    store = await LocalStore.open(factory: factory, path: path);
  });

  tearDown(() async {
    if (store.db.isOpen) await store.db.close();
    await temp.delete(recursive: true);
  });

  test('diary survives database reopen and product changes preserve past nutrition', () async {
    final product = FoodProduct(
      name: 'Мой хлеб',
      source: FoodSource.label,
      per100g: {
        Nutrient.energy: 100 * precision,
        Nutrient.protein: 5 * precision,
      },
    );
    final id = await store.saveFood(product);
    final saved = (await store.products()).singleWhere((f) => f.id == id);
    await store.logFood(day, Meal.breakfast, saved, 50 * precision);
    await store.saveFood(
      FoodProduct(
        id: id,
        name: 'Изменённый хлеб',
        per100g: {Nutrient.energy: 200 * precision, Nutrient.fiber: 0},
      ),
    );
    await store.db.close();
    store = await LocalStore.open(factory: factory, path: path);
    final entry = (await store.diary(day)).single;
    expect(entry.food.name, 'Мой хлеб');
    expect(entry.food.source, FoodSource.label);
    expect(entry.nutrients[Nutrient.energy], 50 * precision);
    expect(entry.nutrients[Nutrient.fiber], isNull);
    await store.logFood(
      day,
      Meal.lunch,
      entry.food,
      75 * precision,
      id: entry.id,
    );
    expect((await store.diary(day)).single.meal, Meal.lunch);
    await store.removeFood(entry.id);
    expect(await store.diary(day), isEmpty);
  });

  test('goal revisions resolve by date without rewriting prior days', () async {
    const old = NutritionGoal(
      energy: 1800 * precision,
      protein: 0,
      fat: 0,
      carb: 0,
      manual: true,
    );
    const next = NutritionGoal(
      energy: 2000 * precision,
      protein: 0,
      fat: 0,
      carb: 0,
      manual: true,
    );
    await store.saveGoal(old, prior);
    await store.saveGoal(next, day);
    expect((await store.goalFor(prior))!.energy, old.energy);
    expect((await store.goalFor(day))!.energy, next.energy);
    expect((await store.goalFor(later))!.energy, next.energy);
  });

  test(
    'weight accepts multiple same-day entries and updates one row',
    () async {
      await store.saveWeight(DateTime(2026, 11, 4, 8), 70000000);
      await store.saveWeight(DateTime(2026, 11, 4, 19), 71000000);
      final entries = await store.weights();
      expect(entries.map((e) => e.weight), [71000000, 70000000]);
      await store.saveWeight(entries.first.at, 70500000, id: entries.first.id);
      expect((await store.weights()).map((e) => e.weight), [
        70500000,
        70000000,
      ]);
      await store.removeWeight(entries.first.id);
      expect((await store.weights()).single.weight, 70000000);
    },
  );

  test(
    'measurements are stored as distinct zones and edited independently',
    () async {
      await store.saveMeasurements(day, {
        'Талия': 80000000,
        'Икра · левая': 36000000,
      }, 'утро');
      final records = await store.measurements();
      expect(records.map((r) => r.zone).toSet(), {'Талия', 'Икра · левая'});
      final waist = records.singleWhere((r) => r.zone == 'Талия');
      await store.updateMeasurement(waist.id, later, 80500000, 'вечер');
      expect((await store.measurements()).first.note, 'вечер');
      expect((await store.measurements()).first.centimeters, 80500000);
    },
  );

  test('moving a recipe changes the plan only; recording it is atomic and idempotent', () async {
    final recipe = (await store.recipes()).first;
    await store.saveMenuItem(
      recipe,
      prior,
      Meal.breakfast,
      recipe.servingGrams,
    );
    final item = (await store.menu(prior, day)).single;
    await store.saveMenuItem(
      recipe,
      day,
      Meal.lunch,
      235 * precision,
      id: item.id,
    );
    expect(await store.menu(prior, prior), isEmpty);
    expect(await store.diary(day), isEmpty);
    final moved = (await store.menu(day, later)).single;
    expect(moved.grams, 235 * precision);
    expect(moved.meal, Meal.lunch);
    await Future.wait([store.logMenuItem(moved), store.logMenuItem(moved)]);
    expect(await store.diary(day), hasLength(recipe.ingredients.length));
    expect((await store.menu(day, day)).single.logged, isTrue);
  });

  test(
    'shopping combines portions, subtracts stock and ignores expired stock',
    () async {
      final recipe = (await store.recipes()).first;
      final oats = recipe.ingredients.first.food;
      await store.saveMenuItem(recipe, day, Meal.breakfast, recipe.yieldGrams);
      await store.saveMenuItem(
        recipe,
        later,
        Meal.breakfast,
        recipe.yieldGrams,
      );
      await store.savePantry(oats, 15 * precision, later, 'Шкаф');
      await store.savePantry(oats, 100 * precision, prior, 'Шкаф');
      final needs = shoppingNeeds(
        await store.menu(day, later),
        await store.pantry(),
        day,
      );
      expect(needs[foodKey(oats)]!.grams, 95 * precision);
      expect(needs.values, hasLength(2));
      await store.setPurchased(day, foodKey(oats), true);
      expect(await store.purchased(day), {foodKey(oats)});
    },
  );

  test('erasing the local data clears personal records while preserving built-in examples', () async {
    await store.logFood(
      day,
      Meal.lunch,
      demonstrationFoods.first,
      50 * precision,
    );
    await store.saveWeight(DateTime(2026, 11, 4), 70000000);
    await store.savePantry(
      demonstrationFoods.first,
      25 * precision,
      null,
      'Шкаф',
    );
    await store.setDarkTheme(true);
    await store.addWater(day, 250);
    await store.clear();
    expect(await store.diary(day), isEmpty);
    expect(await store.weights(), isEmpty);
    expect(await store.pantry(), isEmpty);
    expect(await store.darkTheme(), isFalse);
    expect(await store.waterFor(day), 0);
    expect(await store.products(), isNotEmpty);
  });

  test('version one upgrades in place and preserves the diary', () async {
    await store.db.close();
    await factory.deleteDatabase(path);
    final old = await factory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (db, _) async {
          await db.execute(
            'CREATE TABLE food_product (id INTEGER PRIMARY KEY, name TEXT NOT NULL, brand TEXT NOT NULL, data TEXT NOT NULL)',
          );
          await db.execute(
            'CREATE TABLE food_diary_entry (id INTEGER PRIMARY KEY, day TEXT NOT NULL, meal TEXT NOT NULL, grams INTEGER NOT NULL, food_snapshot TEXT NOT NULL)',
          );
          await db.insert('food_diary_entry', {
            'day': day,
            'meal': Meal.breakfast.name,
            'grams': 150 * precision,
            'food_snapshot': '{"name":"Тест","brand":"","source":"personal","carbohydrate_basis":"unknown","per_100g":{"energy":100000000}}',
          });
        },
      ),
    );
    await old.close();
    store = await LocalStore.open(factory: factory, path: path);
    expect(await store.db.getVersion(), LocalStore.schemaVersion);
    expect(
      (await store.diary(day)).single.nutrients[Nutrient.energy],
      150 * precision,
    );
    expect(await store.menu(day, day), isEmpty);
  });

  test('CSV protects text cells and retains the difference between zero and missing', () async {
    final food = FoodProduct(
      name: '=2+2',
      brand: 'Имя, "бренд"',
      per100g: {Nutrient.energy: 120 * precision, Nutrient.fiber: 0},
    );
    await store.logFood(prior, Meal.breakfast, food, 100 * precision);
    final result = await makeCsv(store, CsvReport.diary);
    expect(result.startsWith('\uFEFF'), isTrue);
    expect(
      result,
      contains(
        '"'
        "'"
        '=2+2"',
      ),
    );
    expect(result, contains('"Имя, ""бренд"""'));
    expect(result, contains('"120","","","","0"'));
  });

  test('external cards and barcodes survive reopen, while past diary keeps its snapshot', () async {
    const code = '036000291452';
    final retrieved = DateTime.utc(2026, 11, 4);
    FoodProduct card(FoodSource source, int energy) => FoodProduct(
      name: 'Карточка',
      source: source,
      externalId: '123',
      barcode: code,
      retrievedAt: retrieved,
      per100g: {Nutrient.energy: energy * precision},
    );
    final off = card(FoodSource.openFoodFacts, 100);
    await store.saveExternalFood(off);
    await store.saveExternalFood(card(FoodSource.usda, 120));
    await store.saveFood(
      FoodProduct(
        name: 'Моя этикетка',
        barcode: code,
        source: FoodSource.label,
        per100g: {},
      ),
    );
    await store.logFood(day, Meal.breakfast, off, 200 * precision);
    await store.saveExternalFood(card(FoodSource.openFoodFacts, 250));
    await store.db.close();
    store = await LocalStore.open(factory: factory, path: path);
    final matches = await store.productsByBarcode('0$code');
    expect(matches.map((food) => food.source).toList(), [
      FoodSource.label,
      FoodSource.openFoodFacts,
      FoodSource.usda,
    ]);
    expect(matches[1].retrievedAt, retrieved);
    expect(matches[1].per100g[Nutrient.energy], 250 * precision);
    final original = (await store.diary(day)).single;
    expect(original.food.externalId, '123');
    expect(original.food.barcode, code);
    expect(original.nutrients[Nutrient.energy], 200 * precision);
    await store.clear();
    expect(await store.productsByBarcode(code), isEmpty);
  });

  test('shopping ignores lots expiring before a planned meal and allocates the earliest expiry first', () async {
    const friday = '2026-11-06';
    const sunday = '2026-11-08';
    final food = demonstrationFoods.first;
    final recipe = Recipe(
      name: 'Овсянка',
      category: 'Завтрак',
      instructions: '',
      minutes: 5,
      servings: 1,
      yieldGrams: 100 * precision,
      ingredients: [(food: food, grams: 100 * precision)],
    );
    final weekend = MenuItem(
      1,
      sunday,
      Meal.breakfast,
      recipe,
      100 * precision,
      false,
    );
    final expiresFriday = PantryItem(1, food, 100 * precision, friday, 'Шкаф');
    final shelfStable = PantryItem(2, food, 100 * precision, null, 'Шкаф');

    final sundayNeeds = shoppingNeeds([weekend], [expiresFriday], day);
    expect(sundayNeeds[foodKey(food)]!.grams, 100 * precision);

    // Incoming data need not be sorted. A lot remains usable on its expiry day.
    final early = MenuItem(
      2,
      friday,
      Meal.breakfast,
      recipe,
      100 * precision,
      false,
    );
    expect(
      shoppingNeeds([weekend, early], [shelfStable, expiresFriday], day),
      isEmpty,
    );
  });

  test(
    'copying a past meal appends snapshots without rewriting either day',
    () async {
      final food = FoodProduct(
        name: 'Домашний хлеб',
        per100g: {Nutrient.energy: 250 * precision},
      );
      final id = await store.saveFood(food);
      final original = (await store.products()).singleWhere((f) => f.id == id);
      await store.logFood(prior, Meal.breakfast, original, 42 * precision);
      await store.logFood(
        prior,
        Meal.lunch,
        demonstrationFoods.first,
        50 * precision,
      );
      await store.logFood(
        day,
        Meal.breakfast,
        demonstrationFoods[1],
        100 * precision,
      );
      await store.saveFood(
        FoodProduct(
          id: id,
          name: 'Обновлённый хлеб',
          per100g: {Nutrient.energy: 300 * precision},
        ),
      );

      expect(await store.copyMeal(prior, day, Meal.breakfast), 1);
      expect(await store.copyMeal(prior, day, Meal.dinner), 0);
      expect(
        () => store.copyMeal(day, day, Meal.breakfast),
        throwsArgumentError,
      );
      final target = await store.diary(day);
      expect(target.map((row) => row.food.name), [
        demonstrationFoods[1].name,
        'Домашний хлеб',
      ]);
      expect(target.last.nutrients[Nutrient.energy], 105 * precision);
      expect(target.last.meal, Meal.breakfast);
      expect(await store.diary(prior), hasLength(2));
    },
  );

  test(
    'water history groups recorded days and the optional goal persists',
    () async {
      expect(await store.waterGoal(), isNull);
      await store.setWaterGoal(1800);
      await store.addWater(prior, 250);
      await store.addWater(prior, 150);
      await store.addWater(later, 500);
      await store.db.close();
      store = await LocalStore.open(factory: factory, path: path);
      expect(await store.waterGoal(), 1800);
      expect(await store.waterHistory(prior, later), {prior: 400, later: 500});
      await store.undoWater(prior);
      expect(await store.waterHistory(prior, day), {prior: 250});
      await store.setWaterGoal(null);
      expect(await store.waterGoal(), isNull);
      expect(await store.waterFor(prior), 250);
    },
  );

  test('favorite foods survive reopen and can be removed without deleting products', () async {
    final food = demonstrationFoods.first;
    final key = foodKey(food);
    await store.setFavoriteFood(key, true);
    await store.setFavoriteFood(key, true);
    await store.db.close();
    store = await LocalStore.open(factory: factory, path: path);
    expect(await store.favoriteFoodKeys(), {key});
    await store.setFavoriteFood(key, false);
    expect(await store.favoriteFoodKeys(), isEmpty);
    expect(
      (await store.products()).any((item) => foodKey(item) == key),
      isTrue,
    );
  });
}
