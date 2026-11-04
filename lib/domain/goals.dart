import 'nutrition.dart';

enum FormulaSex {
  female('Женский', -161),
  male('Мужской', 5);

  const FormulaSex(this.label, this.constant);
  final String label;
  final int constant;
}

enum Activity {
  minimum('Минимальная', 1200),
  low('Низкая', 1375),
  medium('Средняя', 1550),
  high('Высокая', 1725),
  veryHigh('Очень высокая', 1900);

  const Activity(this.label, this.factor);
  final String label;
  final int factor;
}

enum Goal {
  maintain('Поддержание', 0, 0, 0),
  lose('Похудение', -20, -5, -10),
  gain('Набор', 5, 15, 8);

  const Goal(this.label, this.min, this.max, this.defaultAdjustment);
  final String label;
  final int min;
  final int max;
  final int defaultAdjustment;
}

class Profile {
  const Profile({
    required this.age,
    required this.sex,
    required this.height,
    required this.weight,
    required this.targetWeight,
    required this.activity,
    required this.goal,
    required this.adjustment,
    required this.specialNeeds,
    required this.meals,
    required this.preferences,
    required this.restrictions,
  });

  final int age;
  final FormulaSex sex;
  final int height;
  final int weight;
  final int targetWeight;
  final Activity activity;
  final Goal goal;
  final int adjustment;
  final bool specialNeeds;
  final int meals;
  final String preferences;
  final String restrictions;

  bool get canEstimate => age >= 18 && !specialNeeds;
  int? get bmr {
    if (!canEstimate) return null;
    final result =
        10 * weight +
        roundedRatio(height, 625, 100) +
        (sex.constant - 5 * age) * precision;
    return result > 0 ? result : null;
  }

  int? get tdee {
    final value = bmr;
    return value == null ? null : roundedRatio(value, activity.factor, 1000);
  }

  NutritionGoal? estimate() {
    final value = tdee;
    if (value == null || adjustment < goal.min || adjustment > goal.max) {
      return null;
    }
    final energy = roundedRatio(value, 100 + adjustment, 100);
    // Starter split by energy: 25% protein, 30% fat, 45% carbohydrate.
    return NutritionGoal(
      energy: energy,
      protein: roundedRatio(energy, 25, 400),
      fat: roundedRatio(energy, 30, 900),
      carb: roundedRatio(energy, 45, 400),
      manual: false,
    );
  }

  Map<String, Object?> toJson() => {
    'age': age,
    'sex': sex.name,
    'height': height,
    'weight': weight,
    'targetWeight': targetWeight,
    'activity': activity.name,
    'goal': goal.name,
    'adjustment': adjustment,
    'specialNeeds': specialNeeds,
    'meals': meals,
    'preferences': preferences,
    'restrictions': restrictions,
  };

  factory Profile.fromJson(Map<String, Object?> json) => Profile(
    age: json['age'] as int,
    sex: FormulaSex.values.byName(json['sex'] as String),
    height: json['height'] as int,
    weight: json['weight'] as int,
    targetWeight: json['targetWeight'] as int,
    activity: Activity.values.byName(json['activity'] as String),
    goal: Goal.values.byName(json['goal'] as String),
    adjustment: json['adjustment'] as int,
    specialNeeds: json['specialNeeds'] as bool,
    meals: json['meals'] as int,
    preferences: json['preferences'] as String,
    restrictions: json['restrictions'] as String,
  );
}

class NutritionGoal {
  const NutritionGoal({
    required this.energy,
    required this.protein,
    required this.fat,
    required this.carb,
    required this.manual,
    this.fiber,
  });

  final int energy;
  final int protein;
  final int fat;
  final int carb;
  final int? fiber;
  final bool manual;
  int get difference => 4 * protein + 9 * fat + 4 * carb - energy;

  Map<String, Object?> toJson() => {
    'energy': energy,
    'protein': protein,
    'fat': fat,
    'carb': carb,
    'manual': manual,
    'fiber': fiber,
  };

  factory NutritionGoal.fromJson(Map<String, Object?> json) => NutritionGoal(
    energy: json['energy'] as int,
    protein: json['protein'] as int,
    fat: json['fat'] as int,
    carb: json['carb'] as int,
    manual: json['manual'] as bool,
    fiber: json['fiber'] as int?,
  );
}
