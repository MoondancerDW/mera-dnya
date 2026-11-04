import 'package:flutter_test/flutter_test.dart';
import 'package:mera_dnya/domain/goals.dart';
import 'package:mera_dnya/domain/nutrition.dart';

Profile example({
  int age = 30,
  FormulaSex sex = FormulaSex.female,
  Activity activity = Activity.minimum,
  Goal goal = Goal.maintain,
  int adjustment = 0,
  bool specialNeeds = false,
}) => Profile(
  age: age,
  sex: sex,
  height: 170 * precision,
  weight: 70 * precision,
  targetWeight: 65 * precision,
  activity: activity,
  goal: goal,
  adjustment: adjustment,
  specialNeeds: specialNeeds,
  meals: 3,
  preferences: '',
  restrictions: '',
);

void main() {
  test(
    'Mifflin–St Jeor uses both formula variants and all activity factors',
    () {
      expect(example().bmr, 1451500000);
      expect(example(sex: FormulaSex.male).bmr, 1617500000);
      for (final activity in Activity.values) {
        expect(example(activity: activity).tdee, 1451500 * activity.factor);
      }
    },
  );

  test('deficit and surplus are applied to TDEE', () {
    expect(
      example(goal: Goal.lose, adjustment: -10).estimate()!.energy,
      1567620000,
    );
    expect(
      example(goal: Goal.gain, adjustment: 10).estimate()!.energy,
      1915980000,
    );
    expect(example(goal: Goal.lose, adjustment: -40).estimate(), isNull);
  });

  test(
    'automatic adult estimates are withheld for special needs and minors',
    () {
      expect(example(age: 17).estimate(), isNull);
      expect(example(specialNeeds: true).tdee, isNull);
    },
  );

  test('automatic split and manual discrepancy use the declared grams', () {
    expect(example().estimate()!.difference.abs(), lessThan(10));
    const manual = NutritionGoal(
      energy: 2000 * precision,
      protein: 120 * precision,
      fat: 60 * precision,
      carb: 230 * precision,
      manual: true,
    );
    expect(manual.difference, -60 * precision);
    expect(NutritionGoal.fromJson(manual.toJson()).energy, 2000 * precision);
  });

  test('decimal parsing and display preserve significant zeros', () {
    expect(parseQuantity(' 12,002005 '), 12002005);
    expect(parseQuantity('0'), 0);
    expect(parseQuantity(''), isNull);
    expect(parseQuantity('2e3'), isNull);
    expect(parseQuantity('1000000.1'), isNull);
    expect(quantity(2000 * precision, decimals: 0), '2000');
    expect(quantity(12002005, decimals: 6), '12,002005');
  });

  final food = FoodProduct(
    name: 'Тестовый ингредиент',
    per100g: {
      Nutrient.energy: 300 * precision,
      Nutrient.carb: 60 * precision,
      Nutrient.fiber: 10 * precision,
      Nutrient.sugars: 15 * precision,
      Nutrient.iron: 2500000,
    },
  );

  test('product nutrition scales from 100 g to a fractional portion', () {
    final portion = food.portion(235250000);
    expect(portion[Nutrient.energy], 705750000);
    expect(portion[Nutrient.fiber], 23525000);
    expect(portion[Nutrient.iron], 5881250);
    expect(portion[Nutrient.vitaminD], isNull);
  });

  test(
    'unknown fiber differs from an explicit zero, including mixed totals',
    () {
      final missing = FoodProduct(
        name: 'Без данных',
        per100g: {
          Nutrient.energy: 100 * precision,
          Nutrient.protein: 10 * precision,
          Nutrient.fat: 2 * precision,
          Nutrient.carb: 5 * precision,
        },
      );
      final zero = FoodProduct(
        name: 'Известный ноль',
        per100g: {Nutrient.fiber: 0},
      );
      final unknown = summarize([
        missing.portion(100 * precision),
      ])[Nutrient.fiber]!;
      expect(unknown.amount, isNull);
      expect(unknown.known, 0);
      expect(unknown.incomplete, isTrue);
      final combined = summarize([
        missing.portion(100 * precision),
        zero.portion(100 * precision),
      ])[Nutrient.fiber]!;
      expect(combined.amount, 0);
      expect(combined.known, 1);
      expect(combined.count, 2);
      final positive = summarize([
        food.portion(100 * precision),
        missing.portion(100 * precision),
      ])[Nutrient.fiber]!;
      expect(positive.amount, 10 * precision);
      expect(positive.incomplete, isTrue);
    },
  );

  test('fiber and sugars do not inflate total carbohydrates', () {
    final totals = summarize([food.portion(100 * precision)]);
    expect(totals[Nutrient.carb]!.amount, 60 * precision);
    expect(totals[Nutrient.sugars]!.amount, 15 * precision);
    expect(totals[Nutrient.fiber]!.amount, 10 * precision);
  });

  test(
    'cooking yield preserves energy and changes density and arbitrary portions',
    () {
      final another = FoodProduct(
        name: 'Добавка',
        per100g: {Nutrient.energy: 200 * precision},
      );
      final recipe = RecipeNutrition([
        (food: food, grams: 200 * precision),
        (food: another, grams: 100 * precision),
      ], cookedGrams: 250 * precision);
      expect(
        recipe.portion(250 * precision)[Nutrient.energy]!.amount,
        800 * precision,
      );
      expect(
        recipe.portion(100 * precision)[Nutrient.energy]!.amount,
        320 * precision,
      );
      final serving = recipe.portion(235 * precision);
      expect(serving[Nutrient.energy]!.amount, 752 * precision);
      expect(serving[Nutrient.fiber]!.amount, 18800000);
      expect(serving[Nutrient.fiber]!.known, 1);
      expect(serving[Nutrient.fiber]!.count, 2);
      expect(serving[Nutrient.vitaminD]!.amount, isNull);
    },
  );
}
