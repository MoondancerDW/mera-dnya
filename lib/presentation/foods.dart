import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/nutrition.dart';
import '../domain/records.dart';
import '../state.dart';
import 'ui.dart';

Future<FoodProduct?> pickFood(BuildContext context) =>
    showForm<FoodProduct>(context, (_) => const _FoodPicker());

Future<void> addFood(
  BuildContext context,
  WidgetRef ref,
  String day, {
  Meal? meal,
}) async {
  final food = await pickFood(context);
  if (food == null || !context.mounted) return;
  await _savePortion(context, ref, day, food, meal: meal);
}

Future<void> editDiary(BuildContext context, WidgetRef ref, DiaryEntry entry) =>
    _savePortion(
      context,
      ref,
      entry.day,
      entry.food,
      meal: entry.meal,
      entry: entry,
    );

Future<void> _savePortion(
  BuildContext context,
  WidgetRef ref,
  String day,
  FoodProduct food, {
  Meal? meal,
  DiaryEntry? entry,
}) async {
  final result = await showForm<({int grams, Meal meal, bool delete})>(
    context,
    (_) => _PortionEditor(food, meal: meal, entry: entry),
  );
  if (result == null || !context.mounted) return;
  final store = ref.read(storeProvider);
  if (await persist(
    context,
    () => result.delete
        ? store.removeFood(entry!.id)
        : store.logFood(day, result.meal, food, result.grams, id: entry?.id),
  )) {
    ref.invalidate(diaryProvider(day));
  }
}

class _FoodPicker extends ConsumerStatefulWidget {
  const _FoodPicker();
  @override
  ConsumerState<_FoodPicker> createState() => _FoodPickerState();
}

class _FoodPickerState extends ConsumerState<_FoodPicker> {
  String query = '';

  Future<void> edit(FoodProduct? food) async {
    final result = await showForm<FoodProduct>(
      context,
      (_) => _FoodEditor(food),
    );
    if (result == null || !mounted) return;
    late int id;
    if (await persist(context, () async {
      id = await ref.read(storeProvider).saveFood(result);
    })) {
      ref.invalidate(foodsProvider);
      if (mounted && food == null) {
        Navigator.pop(
          context,
          FoodProduct(
            id: id,
            name: result.name,
            brand: result.brand,
            source: result.source,
            carbohydrateBasis: result.carbohydrateBasis,
            per100g: result.per100g,
          ),
        );
      }
    }
  }

  String _normalize(String value) => value.toLowerCase().replaceAll('ё', 'е');

  @override
  Widget build(BuildContext context) {
    final height =
        MediaQuery.sizeOf(context).height -
        MediaQuery.viewInsetsOf(context).bottom;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          0,
          16,
          MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SizedBox(
          height: height * .72,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Выберите продукт',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 10),
              TextField(
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  hintText: 'Название или бренд',
                ),
                onChanged: (value) =>
                    setState(() => query = _normalize(value.trim())),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () => edit(null),
                icon: const Icon(Icons.add),
                label: const Text('Создать свой продукт'),
              ),
              Expanded(
                child: asyncContent(ref.watch(foodsProvider), (foods) {
                  final matching =
                      foods
                          .where(
                            (food) =>
                                _normalize('${food.name} ${food.brand}')
                                    .contains(query),
                          )
                          .toList()
                        ..sort(
                          (a, b) =>
                              (a.source == FoodSource.demonstration ? 1 : 0)
                                  .compareTo(
                                    b.source == FoodSource.demonstration
                                        ? 1
                                        : 0,
                                  ),
                        );
                  if (matching.isEmpty) {
                    return const Center(child: Text('Продукты не найдены'));
                  }
                  return ListView.builder(
                    itemCount: matching.length,
                    itemBuilder: (context, index) {
                      final food = matching[index];
                      return ListTile(
                        title: Text(food.name),
                        subtitle: Text(
                          [
                            if (food.brand.isNotEmpty) food.brand,
                            food.sourceLabel,
                          ].join(' · '),
                        ),
                        onTap: () => Navigator.pop(context, food),
                        trailing: food.source == FoodSource.demonstration
                            ? const Icon(Icons.chevron_right)
                            : IconButton(
                                tooltip: 'Изменить карточку',
                                onPressed: () => edit(food),
                                icon: const Icon(Icons.edit_outlined),
                              ),
                      );
                    },
                  );
                }),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PortionEditor extends StatefulWidget {
  const _PortionEditor(this.food, {this.meal, this.entry});
  final FoodProduct food;
  final Meal? meal;
  final DiaryEntry? entry;
  @override
  State<_PortionEditor> createState() => _PortionEditorState();
}

class _PortionEditorState extends State<_PortionEditor> {
  final _key = GlobalKey<FormState>();
  late final grams = TextEditingController(
    text: quantity(widget.entry?.grams ?? 100 * precision, decimals: 6),
  );
  late Meal meal = widget.meal ?? Meal.breakfast;
  @override
  void dispose() {
    grams.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FormSheet(
    title: widget.food.name,
    formKey: _key,
    children: [
      Text(widget.food.sourceLabel),
      Text('Углеводы · ${widget.food.carbohydrateBasis.label.toLowerCase()}'),
      const SizedBox(height: 12),
      NumberField(grams, 'Масса порции', min: 1, max: 20000, suffix: 'г'),
      DropdownButtonFormField<Meal>(
        initialValue: meal,
        decoration: const InputDecoration(labelText: 'Приём пищи'),
        items: Meal.values
            .map(
              (value) =>
                  DropdownMenuItem(value: value, child: Text(value.label)),
            )
            .toList(),
        onChanged: (value) => setState(() => meal = value!),
      ),
      const SizedBox(height: 12),
      FilledButton(
        onPressed: () {
          if (_key.currentState!.validate()) {
            Navigator.pop(context, (
              grams: parseQuantity(grams.text)!,
              meal: meal,
              delete: false,
            ));
          }
        },
        child: Text(widget.entry == null ? 'Записать в дневник' : 'Сохранить'),
      ),
      if (widget.entry != null)
        TextButton(
          onPressed: () async {
            if (await confirmDelete(
                  context,
                  'Порция будет удалена из дневника.',
                ) &&
                context.mounted) {
              Navigator.pop(context, (grams: 0, meal: meal, delete: true));
            }
          },
          child: const Text('Удалить порцию'),
        ),
    ],
  );
}

class _FoodEditor extends StatefulWidget {
  const _FoodEditor(this.food);
  final FoodProduct? food;
  @override
  State<_FoodEditor> createState() => _FoodEditorState();
}

class _FoodEditorState extends State<_FoodEditor> {
  final _key = GlobalKey<FormState>();
  late final name = TextEditingController(text: widget.food?.name);
  late final brand = TextEditingController(text: widget.food?.brand);
  late FoodSource source = widget.food?.source ?? FoodSource.personal;
  late CarbohydrateBasis basis =
      widget.food?.carbohydrateBasis ?? CarbohydrateBasis.unknown;
  late final amounts = {
    for (final nutrient in Nutrient.values)
      nutrient: _controller(widget.food?.per100g[nutrient]),
  };

  TextEditingController _controller(int? value) => TextEditingController(
    text: value == null ? '' : quantity(value, decimals: 6),
  );

  @override
  void dispose() {
    for (final controller in [name, brand, ...amounts.values]) {
      controller.dispose();
    }
    super.dispose();
  }

  NumberField field(Nutrient n) => NumberField(
    amounts[n]!,
    n.label,
    suffix: n.unit,
    max: n == Nutrient.energy
        ? 1000
        : n.unit == 'г'
        ? 100
        : 100000,
    requiredValue: false,
  );

  @override
  Widget build(BuildContext context) => FormSheet(
    title: widget.food == null ? 'Свой продукт' : 'Карточка продукта',
    formKey: _key,
    children: [
      const Text(
        'Введите значения на 100 г. Пустое поле означает, что данных нет.',
      ),
      const SizedBox(height: 10),
      TextFormField(
        controller: name,
        decoration: const InputDecoration(labelText: 'Название'),
        maxLength: 120,
        validator: (text) =>
            text == null || text.trim().isEmpty ? 'Введите название' : null,
      ),
      TextFormField(
        controller: brand,
        decoration: const InputDecoration(labelText: 'Бренд'),
        maxLength: 120,
      ),
      DropdownButtonFormField<FoodSource>(
        initialValue: source,
        decoration: const InputDecoration(labelText: 'Источник'),
        items: const [
          DropdownMenuItem(
            value: FoodSource.personal,
            child: Text('Ручная запись'),
          ),
          DropdownMenuItem(
            value: FoodSource.label,
            child: Text('Этикетка продукта'),
          ),
        ],
        onChanged: (value) => setState(() => source = value!),
      ),
      const SizedBox(height: 10),
      for (final n in Nutrient.values.take(5)) field(n),
      DropdownButtonFormField<CarbohydrateBasis>(
        initialValue: basis,
        decoration: const InputDecoration(labelText: 'Учёт углеводов'),
        items: CarbohydrateBasis.values
            .map(
              (value) =>
                  DropdownMenuItem(value: value, child: Text(value.label)),
            )
            .toList(),
        onChanged: (value) => setState(() => basis = value!),
      ),
      ExpansionTile(
        maintainState: true,
        title: const Text('Дополнительные нутриенты'),
        children: [for (final n in Nutrient.values.skip(5)) field(n)],
      ),
      const SizedBox(height: 8),
      FilledButton(
        onPressed: () {
          if (!_key.currentState!.validate()) return;
          Navigator.pop(
            context,
            FoodProduct(
              id: widget.food?.id,
              name: name.text.trim(),
              brand: brand.text.trim(),
              source: source,
              carbohydrateBasis: basis,
              per100g: {
                for (final entry in amounts.entries)
                  entry.key: ?parseQuantity(entry.value.text),
              },
            ),
          );
        },
        child: const Text('Сохранить продукт'),
      ),
    ],
  );
}
