import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/records.dart';
import '../state.dart';
import 'ui.dart';

typedef MealCopySelection = ({String sourceDay, Meal meal});

Future<MealCopySelection?> pickMealToCopy(
  BuildContext context,
  DateTime target,
) => showForm<MealCopySelection>(context, (_) => _MealCopyPicker(target));

class _MealCopyPicker extends ConsumerStatefulWidget {
  const _MealCopyPicker(this.target);
  final DateTime target;

  @override
  ConsumerState<_MealCopyPicker> createState() => _MealCopyPickerState();
}

class _MealCopyPickerState extends ConsumerState<_MealCopyPicker> {
  late final DateTime latest = shiftDay(widget.target, -1);
  late DateTime source = latest;
  Meal? meal;

  @override
  Widget build(BuildContext context) {
    final key = dayKey(source);
    final entries = ref.watch(diaryProvider(key));
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Копировать приём пищи',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            Text('К записям за ${shortDate(widget.target)}'),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: () async {
                final selected = await showDatePicker(
                  context: context,
                  initialDate: source,
                  firstDate: DateTime(1900),
                  lastDate: latest,
                );
                if (selected != null && mounted) {
                  setState(() => source = selected);
                }
              },
              icon: const Icon(Icons.calendar_month_outlined),
              label: Text('Из ${shortDate(source)}'),
            ),
            const SizedBox(height: 8),
            asyncContent(entries, (rows) {
              final available = Meal.values
                  .where((m) => rows.any((r) => r.meal == m))
                  .toList();
              if (available.isEmpty) {
                return const Text('В этот день записей нет.');
              }
              final selected = available.contains(meal)
                  ? meal!
                  : available.first;
              final count = rows.where((row) => row.meal == selected).length;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  DropdownButtonFormField<Meal>(
                    key: ValueKey((key, selected)),
                    initialValue: selected,
                    decoration: const InputDecoration(labelText: 'Приём пищи'),
                    items: [
                      for (final item in available)
                        DropdownMenuItem(value: item, child: Text(item.label)),
                    ],
                    onChanged: (value) => setState(() => meal = value),
                  ),
                  const SizedBox(height: 8),
                  Text('Будет добавлено записей — $count.'),
                  const SizedBox(height: 8),
                  FilledButton(
                    onPressed: () => Navigator.pop(context, (
                      sourceDay: key,
                      meal: selected,
                    )),
                    child: const Text('Скопировать записи'),
                  ),
                ],
              );
            }),
          ],
        ),
      ),
    );
  }
}
