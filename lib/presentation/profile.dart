import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/csv_export.dart';
import '../domain/goals.dart';
import '../domain/nutrition.dart';
import '../domain/records.dart';
import '../state.dart';
import 'ui.dart';

class ProfilePage extends ConsumerWidget {
  const ProfilePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = dayKey(DateTime.now());
    final profile = ref.watch(profileProvider);
    final goal = ref.watch(goalProvider(today)).value;
    final store = ref.watch(storeProvider);
    final dark = ref.watch(themeProvider).value ?? false;
    return PageBody(
      children: [
        const PageHeading('Профиль', 'МЕРА ДНЯ'),
        asyncContent(
          profile,
          (value) => Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  value == null ? 'Настройте цели' : value.goal.label,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 8),
                Text(
                  value == null
                      ? 'Ответьте на несколько вопросов, чтобы рассчитать ориентир по калориям.'
                      : '${value.age} лет · ${quantity(value.height)} см · ${quantity(value.weight)} кг\n'
                            'Цель по весу: ${quantity(value.targetWeight)} кг',
                ),
                if (value?.tdee case final energy?) ...[
                  const SizedBox(height: 8),
                  Text(
                    'Расчётный расход: ≈ ${quantity(energy, decimals: 0)} ккал/день. '
                    'Это приближённая оценка.',
                  ),
                ] else if (value != null) ...[
                  const SizedBox(height: 8),
                  const Text(
                    'Автоматический взрослый расчёт недоступен для указанных параметров.',
                  ),
                ],
                const SizedBox(height: 12),
                FilledButton.tonal(
                  onPressed: () async {
                    final result =
                        await showForm<({Profile profile, bool recalculate})>(
                          context,
                          (_) => _ProfileEditor(value, goal?.manual ?? false),
                        );
                    if (result == null || !context.mounted) return;
                    final calculated = result.profile.estimate();
                    final next = result.recalculate || goal == null
                        ? calculated
                        : goal;
                    if (await persist(
                      context,
                      () => store.saveProfile(result.profile, next, today),
                    )) {
                      ref.invalidate(profileProvider);
                      ref.invalidate(goalProvider);
                    }
                  },
                  child: Text(
                    value == null ? 'Заполнить профиль' : 'Изменить профиль',
                  ),
                ),
              ],
            ),
          ),
        ),
        const SectionTitle('Нормы питания'),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                goal == null
                    ? 'Ориентиры пока не заданы'
                    : '${quantity(goal.energy, decimals: 0)} ккал · '
                          '${quantity(goal.protein)} Б / ${quantity(goal.fat)} Ж / ${quantity(goal.carb)} У',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              if (goal != null) ...[
                const SizedBox(height: 6),
                Text(
                  goal.manual
                      ? 'Задано вручную'
                      : 'Расчёт по профилю · 25 / 30 / 45%',
                ),
                if (goal.fiber != null)
                  Text('Клетчатка: ${quantity(goal.fiber!)} г'),
                if (goal.difference.abs() >= precision)
                  Text(
                    'Энергия из БЖУ отличается на ${quantity(goal.difference.abs())} ккал.',
                  ),
              ],
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: () async {
                  final updated = await showForm<NutritionGoal>(
                    context,
                    (_) => _GoalEditor(goal),
                  );
                  if (updated != null &&
                      context.mounted &&
                      await persist(
                        context,
                        () => store.saveGoal(updated, today),
                      )) {
                    ref.invalidate(goalProvider);
                  }
                },
                child: const Text('Задать вручную'),
              ),
            ],
          ),
        ),
        const SectionTitle('На этом устройстве'),
        Panel(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: Column(
            children: [
              SwitchListTile(
                secondary: const Icon(Icons.dark_mode_outlined),
                title: const Text('Тёмная тема'),
                value: dark,
                onChanged: (enabled) async {
                  if (await persist(
                    context,
                    () => store.setDarkTheme(enabled),
                  )) {
                    ref.invalidate(themeProvider);
                  }
                },
              ),
              const ListTile(
                leading: Icon(Icons.lock_outline),
                title: Text('Локальное хранение'),
                subtitle: Text(
                  'Профиль, дневник и замеры хранятся на устройстве.',
                ),
              ),
              ListTile(
                leading: const Icon(Icons.file_download_outlined),
                title: const Text('Экспорт CSV'),
                subtitle: const Text('Дневник, вес или замеры тела'),
                onTap: () => _export(context, ref),
              ),
              ListTile(
                leading: const Icon(Icons.delete_outline),
                title: const Text('Стереть личные данные'),
                onTap: () async {
                  if (!await confirmDelete(
                        context,
                        'Профиль, дневник, рецепты, план и записи прогресса будут удалены.',
                      ) ||
                      !context.mounted) {
                    return;
                  }
                  if (await persist(context, store.clear)) {
                    ref.invalidate(profileProvider);
                    ref.invalidate(goalProvider);
                    ref.invalidate(foodsProvider);
                    ref.invalidate(favoriteFoodProvider);
                    ref.invalidate(diaryProvider);
                    ref.invalidate(weightsProvider);
                    ref.invalidate(measurementsProvider);
                    ref.invalidate(waterProvider);
                    ref.invalidate(waterGoalProvider);
                    ref.invalidate(waterHistoryProvider);
                    ref.invalidate(recipesProvider);
                    ref.invalidate(pantryProvider);
                    ref.invalidate(menuProvider);
                    ref.invalidate(purchasedProvider);
                    ref.invalidate(themeProvider);
                  }
                },
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ProfileEditor extends StatefulWidget {
  const _ProfileEditor(this.profile, this.manualGoal);
  final Profile? profile;
  final bool manualGoal;

  @override
  State<_ProfileEditor> createState() => _ProfileEditorState();
}

class _ProfileEditorState extends State<_ProfileEditor> {
  final _key = GlobalKey<FormState>();
  late final age = TextEditingController(text: widget.profile?.age.toString());
  late final height = _quantityController(widget.profile?.height);
  late final weight = _quantityController(widget.profile?.weight);
  late final target = _quantityController(widget.profile?.targetWeight);
  late final meals = TextEditingController(
    text: '${widget.profile?.meals ?? 3}',
  );
  late final preferences = TextEditingController(
    text: widget.profile?.preferences,
  );
  late final restrictions = TextEditingController(
    text: widget.profile?.restrictions,
  );
  late FormulaSex? sex = widget.profile?.sex;
  late Activity activity = widget.profile?.activity ?? Activity.minimum;
  late Goal goal = widget.profile?.goal ?? Goal.maintain;
  late int adjustment = widget.profile?.adjustment ?? 0;
  late bool special = widget.profile?.specialNeeds ?? false;
  late bool recalculate = !widget.manualGoal;

  @override
  void dispose() {
    for (final controller in [
      age,
      height,
      weight,
      target,
      meals,
      preferences,
      restrictions,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  void submit() {
    if (!_key.currentState!.validate()) return;
    final profile = Profile(
      age: parseQuantity(age.text)! ~/ precision,
      sex: sex!,
      height: parseQuantity(height.text)!,
      weight: parseQuantity(weight.text)!,
      targetWeight: parseQuantity(target.text)!,
      activity: activity,
      goal: goal,
      adjustment: adjustment,
      specialNeeds: special,
      meals: parseQuantity(meals.text)! ~/ precision,
      preferences: preferences.text.trim(),
      restrictions: restrictions.text.trim(),
    );
    Navigator.pop(context, (profile: profile, recalculate: recalculate));
  }

  @override
  Widget build(BuildContext context) => FormSheet(
    title: 'Параметры профиля',
    formKey: _key,
    children: [
      const Text(
        'Формула Миффлина — Сан Жеора оценивает расход энергии. '
        'Указанные значения и цель можно изменить позже.',
      ),
      const SizedBox(height: 12),
      NumberField(age, 'Возраст', min: 1, max: 120, whole: true),
      DropdownButtonFormField<FormulaSex>(
        initialValue: sex,
        decoration: const InputDecoration(labelText: 'Вариант формулы'),
        items: FormulaSex.values
            .map(
              (item) => DropdownMenuItem(value: item, child: Text(item.label)),
            )
            .toList(),
        onChanged: (value) => setState(() => sex = value),
        validator: (value) => value == null ? 'Выберите вариант формулы' : null,
      ),
      const SizedBox(height: 10),
      NumberField(height, 'Рост', min: 30, max: 300, suffix: 'см'),
      NumberField(weight, 'Текущий вес', min: 1, max: 700, suffix: 'кг'),
      NumberField(target, 'Целевой вес', min: 1, max: 700, suffix: 'кг'),
      DropdownButtonFormField<Activity>(
        initialValue: activity,
        decoration: const InputDecoration(labelText: 'Физическая активность'),
        items: Activity.values
            .map(
              (item) => DropdownMenuItem(value: item, child: Text(item.label)),
            )
            .toList(),
        onChanged: (value) => setState(() => activity = value!),
      ),
      const SizedBox(height: 10),
      DropdownButtonFormField<Goal>(
        initialValue: goal,
        decoration: const InputDecoration(labelText: 'Цель'),
        items: Goal.values
            .map(
              (item) => DropdownMenuItem(value: item, child: Text(item.label)),
            )
            .toList(),
        onChanged: (value) => setState(() {
          goal = value!;
          adjustment = goal.defaultAdjustment;
        }),
      ),
      if (goal != Goal.maintain) ...[
        const SizedBox(height: 10),
        Text('${adjustment > 0 ? '+' : ''}$adjustment% к расчётному расходу'),
        Slider(
          value: adjustment.toDouble(),
          min: goal.min.toDouble(),
          max: goal.max.toDouble(),
          divisions: goal.max - goal.min,
          label: '$adjustment%',
          onChanged: (value) => setState(() => adjustment = value.round()),
        ),
        const Text(
          'Если цель требует значительного изменения веса, обсудите её со специалистом.',
        ),
      ],
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text(
          'Беременность, кормление или особые медицинские потребности',
        ),
        subtitle: const Text('Отключает автоматический расчёт взрослых норм.'),
        value: special,
        onChanged: (value) => setState(() => special = value),
      ),
      NumberField(meals, 'Приёмов пищи в день', min: 1, max: 12, whole: true),
      TextFormField(
        controller: preferences,
        maxLength: 500,
        decoration: const InputDecoration(labelText: 'Предпочтения'),
      ),
      TextFormField(
        controller: restrictions,
        maxLength: 500,
        decoration: const InputDecoration(labelText: 'Ограничения и аллергены'),
      ),
      if (widget.manualGoal)
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Заменить ручные нормы расчётными'),
          value: recalculate,
          onChanged: (value) => setState(() => recalculate = value),
        ),
      FilledButton(onPressed: submit, child: const Text('Сохранить')),
    ],
  );
}

class _GoalEditor extends StatefulWidget {
  const _GoalEditor(this.goal);
  final NutritionGoal? goal;
  @override
  State<_GoalEditor> createState() => _GoalEditorState();
}

TextEditingController _quantityController(int? value) => TextEditingController(
  text: value == null ? '' : quantity(value, decimals: 6),
);

class _GoalEditorState extends State<_GoalEditor> {
  final _key = GlobalKey<FormState>();
  late final energy = _quantityController(widget.goal?.energy);
  late final protein = _quantityController(widget.goal?.protein);
  late final fat = _quantityController(widget.goal?.fat);
  late final carb = _quantityController(widget.goal?.carb);
  late final fiber = _quantityController(widget.goal?.fiber);

  @override
  void dispose() {
    for (final controller in [energy, protein, fat, carb, fiber]) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FormSheet(
    title: 'Ручные нормы',
    formKey: _key,
    children: [
      const Text(
        'Изменения действуют с сегодняшнего дня. Прошлые нормы сохраняются.',
      ),
      const SizedBox(height: 12),
      NumberField(energy, 'Энергия', min: 1, max: 15000, suffix: 'ккал'),
      NumberField(protein, 'Белки', max: 2000, suffix: 'г'),
      NumberField(fat, 'Жиры', max: 2000, suffix: 'г'),
      NumberField(carb, 'Углеводы', max: 3000, suffix: 'г'),
      NumberField(
        fiber,
        'Клетчатка',
        max: 500,
        suffix: 'г',
        requiredValue: false,
      ),
      FilledButton(
        onPressed: () {
          if (!_key.currentState!.validate()) return;
          Navigator.pop(
            context,
            NutritionGoal(
              energy: parseQuantity(energy.text)!,
              protein: parseQuantity(protein.text)!,
              fat: parseQuantity(fat.text)!,
              carb: parseQuantity(carb.text)!,
              fiber: parseQuantity(fiber.text),
              manual: true,
            ),
          );
        },
        child: const Text('Сохранить нормы'),
      ),
    ],
  );
}

Future<void> _export(BuildContext context, WidgetRef ref) async {
  final report = await showForm<CsvReport>(
    context,
    (context) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final report in CsvReport.values)
            ListTile(
              title: Text(report.title),
              onTap: () => Navigator.pop(context, report),
            ),
        ],
      ),
    ),
  );
  if (report == null || !context.mounted) return;
  final store = ref.read(storeProvider);
  var saved = false;
  if (await persist(context, () async {
        final text = await makeCsv(store, report);
        if (!context.mounted) return;
        saved =
            await const MethodChannel('app.meradnya/files').invokeMethod<bool>(
              'saveCsv',
              {'name': report.fileName, 'text': text},
            ) ??
            false;
      }) &&
      saved &&
      context.mounted) {
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Файл сохранён')));
  }
}
