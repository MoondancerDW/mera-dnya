import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../domain/goals.dart';
import '../domain/nutrition.dart';
import '../domain/records.dart';
import '../state.dart';
import 'foods.dart';
import 'ui.dart';

class TodayPage extends ConsumerStatefulWidget {
  const TodayPage({super.key});
  @override
  ConsumerState<TodayPage> createState() => _TodayPageState();
}

class _TodayPageState extends ConsumerState<TodayPage> {
  DateTime date = DateUtils.dateOnly(DateTime.now());

  void shift(int days) => setState(() {
    date = DateTime(date.year, date.month, date.day + days);
  });

  @override
  Widget build(BuildContext context) {
    final key = dayKey(date);
    final current = key == dayKey(DateTime.now());
    final diary = ref.watch(diaryProvider(key));
    final profile = ref.watch(profileProvider);
    final goal = ref.watch(goalProvider(key)).value;
    final theme = Theme.of(context);
    final store = ref.watch(storeProvider);
    return PageBody(
      children: [
        PageHeading(
          current ? 'Сегодня' : 'Дневник',
          'МЕРА ДНЯ',
          trailing: IconButton.filledTonal(
            tooltip: 'Открыть календарь',
            onPressed: () async {
              final selected = await pickDate(context, date);
              if (mounted && selected != null) setState(() => date = selected);
            },
            icon: const Icon(Icons.calendar_month_outlined),
          ),
        ),
        Row(
          children: [
            IconButton(
              tooltip: 'Предыдущий день',
              onPressed: () => shift(-1),
              icon: const Icon(Icons.chevron_left),
            ),
            Expanded(
              child: Text(
                longDate(date),
                textAlign: TextAlign.center,
                style: theme.textTheme.titleMedium,
              ),
            ),
            IconButton(
              tooltip: 'Следующий день',
              onPressed: current ? null : () => shift(1),
              icon: const Icon(Icons.chevron_right),
            ),
          ],
        ),
        const SizedBox(height: 8),
        asyncContent(diary, (entries) {
          final totals = summarize(entries.map((entry) => entry.nutrients));
          final bases = entries
              .where((e) => e.nutrients.containsKey(Nutrient.carb))
              .map((e) => e.food.carbohydrateBasis)
              .toSet();
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _EnergyPanel(totals, goal),
              if (profile.hasValue && profile.value == null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: OutlinedButton.icon(
                    onPressed: () => context.go('/profile'),
                    icon: const Icon(Icons.tune),
                    label: const Text('Рассчитать личную норму'),
                  ),
                ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: () => addFood(context, ref, key),
                icon: const Icon(Icons.add),
                label: const Text('Добавить продукт'),
              ),
              OutlinedButton.icon(
                onPressed: () => addFood(context, ref, key, scan: true),
                icon: const Icon(Icons.qr_code_scanner),
                label: const Text('Сканировать штрихкод'),
              ),
              const SizedBox(height: 8),
              Panel(
                padding: EdgeInsets.zero,
                child: ExpansionTile(
                  leading: const Icon(Icons.science_outlined),
                  title: const Text('Все нутриенты'),
                  subtitle: entries.isEmpty
                      ? const Text('Появятся после записи еды')
                      : null,
                  children: [
                    if (bases.length > 1)
                      const ListTile(
                        subtitle: Text(
                          'Источники используют разные способы учёта углеводов. '
                          'Показана сумма значений из карточек.',
                        ),
                      ),
                    for (final entry in totals.entries)
                      ListTile(
                        dense: true,
                        title: Text(entry.key.label),
                        subtitle: entry.value.incomplete
                            ? Text(
                                'Известно у ${entry.value.known} из ${entry.value.count} продуктов',
                              )
                            : null,
                        trailing: Text(
                          nutrientAmount(entry.value.amount, entry.key),
                        ),
                      ),
                  ],
                ),
              ),
              const SectionTitle('Приёмы пищи'),
              if (entries.isEmpty)
                const Panel(child: Text('Записей за этот день пока нет.')),
              for (final meal in Meal.values)
                if (entries.any((entry) => entry.meal == meal))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Panel(
                      padding: const EdgeInsets.fromLTRB(12, 8, 6, 4),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  meal.label,
                                  style: theme.textTheme.titleMedium,
                                ),
                              ),
                              IconButton(
                                tooltip: 'Добавить в приём пищи',
                                onPressed: () =>
                                    addFood(context, ref, key, meal: meal),
                                icon: const Icon(Icons.add_circle_outline),
                              ),
                            ],
                          ),
                          for (final entry in entries.where(
                            (entry) => entry.meal == meal,
                          ))
                            ListTile(
                              contentPadding: const EdgeInsets.only(left: 2),
                              onTap: () => editDiary(context, ref, entry),
                              title: Text(entry.food.name),
                              subtitle: Text(
                                '${quantity(entry.grams)} г · ${entry.food.sourceLabel}',
                              ),
                              trailing: Text(
                                nutrientAmount(
                                  entry.nutrients[Nutrient.energy],
                                  Nutrient.energy,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
            ],
          );
        }),
        const SectionTitle('Вода'),
        asyncContent(
          ref.watch(waterProvider(key)),
          (total) => Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('$total мл', style: theme.textTheme.titleLarge),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final ml in [150, 250, 500])
                      ActionChip(
                        avatar: const Icon(Icons.water_drop_outlined, size: 16),
                        label: Text('+$ml'),
                        onPressed: () async {
                          if (await persist(
                            context,
                            () => store.addWater(key, ml),
                          )) {
                            ref.invalidate(waterProvider(key));
                          }
                        },
                      ),
                    if (total > 0)
                      ActionChip(
                        label: const Text('Отменить'),
                        onPressed: () async {
                          if (await persist(
                            context,
                            () => store.undoWater(key),
                          )) {
                            ref.invalidate(waterProvider(key));
                          }
                        },
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _EnergyPanel extends StatelessWidget {
  const _EnergyPanel(this.totals, this.goal);
  final Map<Nutrient, NutrientTotal> totals;
  final NutritionGoal? goal;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final kcal = totals[Nutrient.energy]!;
    final fiber = totals[Nutrient.fiber]!;
    final target = goal?.energy;
    final logged = kcal.amount;
    final left = target == null || logged == null || kcal.incomplete
        ? null
        : target - logged;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(26),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: theme.brightness == Brightness.dark
              ? const [Color(0xff304d35), Color(0xff21362b)]
              : const [Color(0xffdbe9cd), Color(0xffecf0d8)],
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'ЭНЕРГИЯ ЗА ДЕНЬ',
              style: theme.textTheme.labelLarge?.copyWith(
                color: colors.primary,
                letterSpacing: 1.3,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              logged == null
                  ? '— ккал'
                  : nutrientAmount(logged, Nutrient.energy),
              style: theme.textTheme.displaySmall,
            ),
            Text(
              left != null
                  ? '${left >= 0 ? 'Осталось' : 'Сверх цели'} ${quantity(left.abs(), decimals: 0)} ккал'
                  : target == null
                  ? 'Дневная цель не задана'
                  : 'Цель · ${quantity(target, decimals: 0)} ккал',
            ),
            if (kcal.incomplete)
              Text('Известно у ${kcal.known} из ${kcal.count} продуктов'),
            const SizedBox(height: 10),
            if (target != null && target > 0 && !kcal.incomplete)
              LinearProgressIndicator(
                value: ((logged ?? 0) / target).clamp(0, 1).toDouble(),
                borderRadius: BorderRadius.circular(20),
              ),
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _macro(theme, Nutrient.protein, goal?.protein),
                _macro(theme, Nutrient.fat, goal?.fat),
                _macro(theme, Nutrient.carb, goal?.carb),
              ],
            ),
            const SizedBox(height: 10),
            DecoratedBox(
              decoration: BoxDecoration(
                color: colors.surfaceContainerLow.withValues(alpha: .7),
                borderRadius: BorderRadius.circular(14),
              ),
              child: ListTile(
                dense: true,
                leading: const Icon(Icons.grass_outlined),
                title: Text(
                  'Клетчатка · ${nutrientAmount(fiber.amount, Nutrient.fiber)}',
                ),
                subtitle: fiber.incomplete
                    ? Text(
                        'Известно у ${fiber.known} из ${fiber.count} продуктов',
                      )
                    : goal?.fiber != null
                    ? Text('Цель · ${quantity(goal!.fiber!)} г')
                    : null,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _macro(ThemeData theme, Nutrient nutrient, int? target) => Expanded(
    child: Padding(
      padding: const EdgeInsets.only(right: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(nutrient.label, style: theme.textTheme.labelMedium),
          Text(
            nutrientAmount(totals[nutrient]!.amount, nutrient),
            style: theme.textTheme.titleMedium,
          ),
          if (target != null)
            Text('из ${quantity(target)} г', style: theme.textTheme.bodySmall),
        ],
      ),
    ),
  );
}
