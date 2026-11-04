import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'data/food_catalog.dart';
import 'data/local_store.dart';
import 'domain/goals.dart';
import 'domain/kitchen.dart';
import 'domain/nutrition.dart';
import 'domain/records.dart';

final foodCatalogProvider = Provider<FoodCatalog>((ref) => FoodCatalog());

final storeProvider = Provider<LocalStore>(
  (ref) => throw StateError('SQLite is not open.'),
);
final themeProvider = FutureProvider<bool>(
  (ref) => ref.watch(storeProvider).darkTheme(),
);
final profileProvider = FutureProvider<Profile?>(
  (ref) => ref.watch(storeProvider).profile(),
);
final goalProvider = FutureProvider.family<NutritionGoal?, String>(
  (ref, day) => ref.watch(storeProvider).goalFor(day),
);
final foodsProvider = FutureProvider<List<FoodProduct>>(
  (ref) => ref.watch(storeProvider).products(),
);
final favoriteFoodProvider = FutureProvider.autoDispose<Set<String>>(
  (ref) => ref.watch(storeProvider).favoriteFoodKeys(),
);
final diaryProvider = FutureProvider.family<List<DiaryEntry>, String>(
  (ref, day) => ref.watch(storeProvider).diary(day),
);
final weightsProvider = FutureProvider<List<WeightEntry>>(
  (ref) => ref.watch(storeProvider).weights(),
);
final measurementsProvider = FutureProvider<List<BodyMeasurement>>(
  (ref) => ref.watch(storeProvider).measurements(),
);
final waterProvider = FutureProvider.family<int, String>(
  (ref, day) => ref.watch(storeProvider).waterFor(day),
);

final waterGoalProvider = FutureProvider<int?>(
  (ref) => ref.watch(storeProvider).waterGoal(),
);
final waterHistoryProvider = FutureProvider.autoDispose
    .family<Map<String, int>, (String, String)>(
      (ref, range) => ref.watch(storeProvider).waterHistory(range.$1, range.$2),
    );

final recipesProvider = FutureProvider<List<Recipe>>(
  (ref) => ref.watch(storeProvider).recipes(),
);
final pantryProvider = FutureProvider<List<PantryItem>>(
  (ref) => ref.watch(storeProvider).pantry(),
);
final menuProvider = FutureProvider.family<List<MenuItem>, (String, String)>(
  (ref, days) => ref.watch(storeProvider).menu(days.$1, days.$2),
);
final purchasedProvider = FutureProvider.family<Set<String>, String>(
  (ref, week) => ref.watch(storeProvider).purchased(week),
);
