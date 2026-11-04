import 'nutrition.dart';

enum Meal {
  breakfast('Завтрак'),
  secondBreakfast('Второй завтрак'),
  lunch('Обед'),
  afternoon('Полдник'),
  dinner('Ужин'),
  snack('Перекус');

  const Meal(this.label);
  final String label;
}

String dayKey(DateTime date) =>
    '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

/// Uses calendar arithmetic, which also works on days with DST transitions.
DateTime shiftDay(DateTime day, int days) =>
    DateTime(day.year, day.month, day.day + days);

class DiaryEntry {
  const DiaryEntry({
    required this.id,
    required this.day,
    required this.meal,
    required this.grams,
    required this.food,
  });

  final int id;
  final String day;
  final Meal meal;
  final int grams;
  final FoodProduct food;
  Map<Nutrient, int> get nutrients => food.portion(grams);
}

class WeightEntry {
  const WeightEntry(this.id, this.at, this.weight);
  final int id;
  final DateTime at;
  final int weight;
}

class BodyMeasurement {
  const BodyMeasurement(
    this.id,
    this.day,
    this.zone,
    this.centimeters,
    this.note,
  );
  final int id;
  final String day;
  final String zone;
  final int centimeters;
  final String note;
}
