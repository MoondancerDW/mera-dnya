import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/nutrition.dart';
import '../domain/records.dart';
import '../state.dart';
import 'ui.dart';

class WaterSection extends ConsumerWidget {
  const WaterSection(this.date, {super.key});
  final DateTime date;

  Future<void> _editGoal(BuildContext context, WidgetRef ref, int? goal) async {
    final result = await showForm<int>(context, (_) => _WaterGoalEditor(goal));
    if (result == null || !context.mounted) return;
    final store = ref.read(storeProvider);
    if (await persist(
          context,
          () => store.setWaterGoal(result == 0 ? null : result),
        ) &&
        context.mounted) {
      ref.invalidate(waterGoalProvider);
    }
  }

  Future<void> _change(
    BuildContext context,
    WidgetRef ref,
    String day,
    int? ml,
  ) async {
    final store = ref.read(storeProvider);
    if (await persist(
          context,
          () => ml == null ? store.undoWater(day) : store.addWater(day, ml),
        ) &&
        context.mounted) {
      ref.invalidate(waterProvider(day));
      ref.invalidate(waterHistoryProvider);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final day = dayKey(date);
    final goal = ref.watch(waterGoalProvider).value;
    return asyncContent(
      ref.watch(waterProvider(day)),
      (total) => Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('$total мл', style: Theme.of(context).textTheme.titleLarge),
            if (goal != null) ...[
              Text('Дневная цель · $goal мл'),
              const SizedBox(height: 8),
              LinearProgressIndicator(
                value: (total / goal).clamp(0.0, 1.0).toDouble(),
                semanticsLabel: 'Вода за день',
                semanticsValue: '$total из $goal мл',
              ),
            ],
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final ml in [150, 250, 500])
                  ActionChip(
                    avatar: const Icon(Icons.water_drop_outlined, size: 16),
                    label: Text('+$ml'),
                    onPressed: () => _change(context, ref, day, ml),
                  ),
                if (total > 0)
                  ActionChip(
                    label: const Text('Отменить'),
                    onPressed: () => _change(context, ref, day, null),
                  ),
              ],
            ),
            Wrap(
              spacing: 6,
              children: [
                TextButton.icon(
                  onPressed: () => _editGoal(context, ref, goal),
                  icon: const Icon(Icons.flag_outlined),
                  label: const Text('Цель воды'),
                ),
                TextButton.icon(
                  onPressed: () =>
                      showForm<void>(context, (_) => _WaterHistory(date)),
                  icon: const Icon(Icons.bar_chart),
                  label: const Text('История воды'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _WaterGoalEditor extends StatefulWidget {
  const _WaterGoalEditor(this.goal);
  final int? goal;

  @override
  State<_WaterGoalEditor> createState() => _WaterGoalEditorState();
}

class _WaterGoalEditorState extends State<_WaterGoalEditor> {
  final form = GlobalKey<FormState>();
  late final value = TextEditingController(text: widget.goal?.toString());

  @override
  void dispose() {
    value.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FormSheet(
    title: 'Дневная цель по воде',
    formKey: form,
    children: [
      const Text('Выберите свой ориентир. Пустое поле убирает цель.'),
      const SizedBox(height: 10),
      NumberField(
        value,
        'Объём воды',
        min: 1,
        max: 10000,
        whole: true,
        requiredValue: false,
        suffix: 'мл',
      ),
      FilledButton(
        onPressed: () {
          if (form.currentState!.validate()) {
            Navigator.pop(
              context,
              (parseQuantity(value.text) ?? 0) ~/ precision,
            );
          }
        },
        child: const Text('Сохранить цель воды'),
      ),
    ],
  );
}

class _WaterHistory extends ConsumerWidget {
  const _WaterHistory(this.last);
  final DateTime last;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final first = shiftDay(last, -6);
    final values = ref.watch(
      waterHistoryProvider((dayKey(first), dayKey(last))),
    );
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Вода за 7 дней',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            Text('${shortDate(first)} — ${shortDate(last)}'),
            const SizedBox(height: 8),
            asyncContent(values, (totals) {
              final peak = totals.values.fold(1, math.max);
              return Column(
                children: [
                  for (var i = 0; i < 7; i++)
                    _historyRow(shiftDay(first, i), totals, peak),
                ],
              );
            }),
          ],
        ),
      ),
    );
  }

  Widget _historyRow(DateTime day, Map<String, int> totals, int peak) {
    final amount = totals[dayKey(day)];
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Expanded(child: Text(longDate(day))),
          if (amount != null)
            Expanded(
              child: LinearProgressIndicator(
                value: amount / peak,
                semanticsLabel: longDate(day),
                semanticsValue: '$amount мл',
              ),
            ),
          const SizedBox(width: 10),
          Text(amount == null ? 'Записей нет' : '$amount мл'),
        ],
      ),
    );
  }
}
