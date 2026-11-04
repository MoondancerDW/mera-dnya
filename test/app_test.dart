import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mera_dnya/data/local_store.dart';
import 'package:mera_dnya/domain/nutrition.dart';
import 'package:mera_dnya/domain/records.dart';
import 'package:mera_dnya/main.dart';
import 'package:mera_dnya/state.dart';

class _UnusedStore extends Fake implements LocalStore {}

void main() {
  testWidgets('the daily screen shows missing fiber and opens all five tabs', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final now = DateTime.now();
    final today = dayKey(now);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          storeProvider.overrideWithValue(_UnusedStore()),
          themeProvider.overrideWith((ref) async => false),
          profileProvider.overrideWith((ref) async => null),
          goalProvider.overrideWith((ref, day) async => null),
          diaryProvider.overrideWith(
            (ref, day) async => [
              DiaryEntry(
                id: 1,
                day: today,
                meal: Meal.breakfast,
                grams: 100 * precision,
                food: FoodProduct(
                  name: 'Творог',
                  per100g: {Nutrient.energy: 120 * precision},
                ),
              ),
            ],
          ),
          waterProvider.overrideWith((ref, day) async => 0),
          waterGoalProvider.overrideWith((ref) async => null),
          recipesProvider.overrideWith((ref) async => []),
          menuProvider.overrideWith((ref, week) async => []),
          weightsProvider.overrideWith(
            (ref) async => [
              WeightEntry(1, now, 70 * precision),
              WeightEntry(2, shiftDay(now, -12), 76 * precision),
            ],
          ),
          measurementsProvider.overrideWith(
            (ref) async => [
              BodyMeasurement(
                1,
                dayKey(shiftDay(now, -12)),
                'Талия',
                85 * precision,
                '',
              ),
            ],
          ),
        ],
        child: const MeraApp(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('120 ккал'), findsWidgets);
    expect(find.text('Клетчатка · Нет данных'), findsOneWidget);
    expect(find.text('Известно у 0 из 1 продуктов'), findsWidgets);
    expect(find.byType(NavigationDestination), findsNWidgets(5));
    for (final (label, control) in [
      ('Рецепты', 'Новый рецепт'),
      ('План', 'Добавить блюдо'),
      ('Прогресс', 'Записать вес'),
      ('Профиль', 'Заполнить профиль'),
      ('Сегодня', 'Добавить продукт'),
    ]) {
      await tester.tap(find.widgetWithText(NavigationDestination, label));
      await tester.pumpAndSettle();
      expect(find.text(control), findsOneWidget);
      if (label == 'Прогресс') {
        expect(find.text('76 кг'), findsOneWidget);
        await tester.tap(find.widgetWithText(ChoiceChip, '7 дней'));
        await tester.pumpAndSettle();
        expect(find.text('76 кг'), findsNothing);
        await tester.tap(find.text('Замеры'));
        await tester.pumpAndSettle();
        expect(
          find.text('За выбранный период в этой зоне замеров нет.'),
          findsOneWidget,
        );
      }
    }
    expect(tester.takeException(), isNull);
  });
}
