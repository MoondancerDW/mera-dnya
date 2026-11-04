/// Integer micro-units in the nutrient's declared unit. Round only when
/// scaling a portion or formatting a number for display.
const precision = 1000000;
const maxInput = 1000000;

int? parseQuantity(String text) {
  final match = RegExp(r'^(\d{1,7})(?:[.,](\d{1,6}))?$')
      .firstMatch(text.trim());
  if (match == null) return null;
  final whole = int.parse(match[1]!);
  final fraction = int.parse((match[2] ?? '').padRight(6, '0'));
  final value = whole * precision + fraction;
  return value <= maxInput * precision ? value : null;
}

int roundedRatio(int amount, int numerator, int denominator) {
  if (denominator <= 0 || amount < 0 || numerator < 0) {
    throw ArgumentError(
      'Positive denominator and nonnegative operands required.',
    );
  }
  // Use an arbitrary-precision intermediate on every platform.
  final divisor = BigInt.from(denominator);
  return ((BigInt.from(amount) * BigInt.from(numerator) + (divisor >> 1)) ~/
          divisor)
      .toInt();
}

String quantity(int value, {int decimals = 1}) {
  final formatted = (value / precision).toStringAsFixed(decimals);
  if (decimals == 0) return formatted;
  return formatted.replaceFirst(RegExp(r'\.?0+$'), '').replaceAll('.', ',');
}

enum Nutrient {
  energy('Энергия', 'ккал'),
  protein('Белки', 'г'),
  fat('Жиры', 'г'),
  carb('Углеводы', 'г'),
  fiber('Клетчатка', 'г'),
  sugars('Сахара', 'г'),
  addedSugar('Добавленный сахар', 'г'),
  starch('Крахмал', 'г'),
  polyols('Сахарные спирты', 'г'),
  solubleFiber('Растворимая клетчатка', 'г'),
  insolubleFiber('Нерастворимая клетчатка', 'г'),
  saturated('Насыщенные жиры', 'г'),
  monounsaturated('Мононенасыщенные жиры', 'г'),
  polyunsaturated('Полиненасыщенные жиры', 'г'),
  transFat('Трансжиры', 'г'),
  omega3('Омега-3', 'г'),
  omega6('Омега-6', 'г'),
  cholesterol('Холестерин', 'мг'),
  sodium('Натрий', 'мг'),
  salt('Соль', 'г'),
  potassium('Калий', 'мг'),
  calcium('Кальций', 'мг'),
  magnesium('Магний', 'мг'),
  phosphorus('Фосфор', 'мг'),
  iron('Железо', 'мг'),
  zinc('Цинк', 'мг'),
  iodine('Йод', 'мкг'),
  selenium('Селен', 'мкг'),
  vitaminA('Витамин A', 'мкг'),
  vitaminC('Витамин C', 'мг'),
  vitaminD('Витамин D', 'мкг'),
  vitaminE('Витамин E', 'мг'),
  vitaminK('Витамин K', 'мкг'),
  vitaminB1('Витамин B1', 'мг'),
  vitaminB2('Витамин B2', 'мг'),
  vitaminB3('Витамин B3', 'мг'),
  vitaminB5('Витамин B5', 'мг'),
  vitaminB6('Витамин B6', 'мг'),
  vitaminB7('Витамин B7', 'мкг'),
  vitaminB9('Витамин B9', 'мкг'),
  vitaminB12('Витамин B12', 'мкг'),
  water('Вода в пище', 'г'),
  caffeine('Кофеин', 'мг');

  const Nutrient(this.label, this.unit);
  final String label;
  final String unit;
}

enum FoodSource {
  personal,
  label,
  demonstration,
  openFoodFacts,
  usda;

  bool get isExternal => this == openFoodFacts || this == usda;
}

enum CarbohydrateBasis {
  unknown('Способ учёта не указан'),
  total('Включая клетчатку'),
  available('Без клетчатки');

  const CarbohydrateBasis(this.label);
  final String label;
}

class FoodProduct {
  FoodProduct({
    this.id,
    required this.name,
    this.brand = '',
    this.source = FoodSource.personal,
    this.barcode,
    this.externalId,
    this.retrievedAt,
    this.carbohydrateBasis = CarbohydrateBasis.unknown,
    required Map<Nutrient, int> per100g,
  }) : per100g = Map.unmodifiable(per100g);

  final int? id;
  final String name;
  final String brand;
  final FoodSource source;
  final String? barcode;
  final String? externalId;
  final DateTime? retrievedAt;
  final CarbohydrateBasis carbohydrateBasis;
  final Map<Nutrient, int> per100g;

  String get sourceLabel => switch (source) {
    FoodSource.personal => 'Введено вручную',
    FoodSource.label => 'Данные с этикетки, внесённые вручную',
    FoodSource.demonstration => 'Демонстрационные значения',
    FoodSource.openFoodFacts => 'Open Food Facts',
    FoodSource.usda => 'USDA FoodData Central',
  };

  String? get sourceUrl {
    final key = externalId;
    if (key == null) return null;
    return switch (source) {
      FoodSource.openFoodFacts => Uri.https(
        'world.openfoodfacts.org',
        '/product/$key',
      ).toString(),
      FoodSource.usda => Uri.https(
        'fdc.nal.usda.gov',
        '/food-details/$key/nutrients',
      ).toString(),
      _ => null,
    };
  }

  Map<Nutrient, int> portion(int grams) => {
    for (final entry in per100g.entries)
      entry.key: roundedRatio(entry.value, grams, 100 * precision),
  };
}

class NutrientTotal {
  const NutrientTotal(this.amount, this.known, this.count);
  final int? amount;
  final int known;
  final int count;
  bool get incomplete => known < count;
}

Map<Nutrient, NutrientTotal> summarize(Iterable<Map<Nutrient, int>> portions) {
  final amounts = <Nutrient, int>{};
  final known = <Nutrient, int>{};
  var count = 0;
  for (final portion in portions) {
    count++;
    for (final entry in portion.entries) {
      amounts.update(
        entry.key,
        (sum) => sum + entry.value,
        ifAbsent: () => entry.value,
      );
      known.update(entry.key, (sum) => sum + 1, ifAbsent: () => 1);
    }
  }
  return {
    for (final nutrient in Nutrient.values)
      nutrient: NutrientTotal(amounts[nutrient], known[nutrient] ?? 0, count),
  };
}

class RecipeNutrition {
  RecipeNutrition(this.ingredients, {required this.cookedGrams}) {
    if (cookedGrams <= 0 || ingredients.isEmpty) {
      throw ArgumentError('A recipe needs ingredients and a positive yield.');
    }
  }

  final List<({FoodProduct food, int grams})> ingredients;
  final int cookedGrams;

  Map<Nutrient, NutrientTotal> portion(int grams) {
    final totals = summarize(ingredients.map((i) => i.food.portion(i.grams)));
    return totals.map((key, total) {
      final amount = total.amount;
      return MapEntry(
        key,
        NutrientTotal(
          amount == null ? null : roundedRatio(amount, grams, cookedGrams),
          total.known,
          total.count,
        ),
      );
    });
  }
}
