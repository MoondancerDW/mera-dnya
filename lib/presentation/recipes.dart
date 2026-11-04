import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/local_store.dart';
import '../domain/kitchen.dart';
import '../domain/nutrition.dart';
import '../domain/records.dart';
import '../state.dart';
import 'foods.dart';
import 'ui.dart';

class RecipesPage extends ConsumerStatefulWidget {
  const RecipesPage({super.key});
  @override
  ConsumerState<RecipesPage> createState() => _RecipesPageState();
}

class _RecipesPageState extends ConsumerState<RecipesPage> {
  String query = '';

  @override
  Widget build(BuildContext context) => PageBody(
    children: [
      const PageHeading('Рецепты', 'ГОТОВИМ ДОМА'),
      TextField(
        decoration: const InputDecoration(
          prefixIcon: Icon(Icons.search),
          hintText: 'Найти рецепт',
        ),
        onChanged: (value) =>
            setState(() => query = value.trim().toLowerCase()),
      ),
      const SizedBox(height: 8),
      FilledButton.icon(
        onPressed: () => _edit(context, ref),
        icon: const Icon(Icons.add),
        label: const Text('Новый рецепт'),
      ),
      const SectionTitle('Каталог'),
      asyncContent(ref.watch(recipesProvider), (recipes) {
        final matching = recipes
            .where(
              (r) => '${r.name} ${r.category}'.toLowerCase().contains(query),
            )
            .toList();
        if (matching.isEmpty) {
          return const Panel(
            child: Text('По этому запросу ничего не найдено.'),
          );
        }
        return Column(
          children: [
            for (final r in matching)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Panel(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: ListTile(
                    leading: CircleAvatar(
                      backgroundColor: Theme.of(context)
                          .colorScheme
                          .secondaryContainer,
                      child: Icon(
                        r.category == 'Завтрак'
                            ? Icons.breakfast_dining_outlined
                            : r.category == 'Перекус'
                            ? Icons.emoji_food_beverage_outlined
                            : Icons.soup_kitchen_outlined,
                      ),
                    ),
                    title: Text(r.name),
                    subtitle: Text(
                      '${r.category} · ${r.minutes} мин${r.demonstration ? ' · пример' : ''}',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () =>
                        showForm<void>(context, (_) => _RecipeDetails(r)),
                  ),
                ),
              ),
          ],
        );
      }),
    ],
  );
}

Future<void> _edit(
  BuildContext context,
  WidgetRef ref, {
  Recipe? recipe,
  bool copy = false,
}) async {
  final updated = await showForm<Recipe>(
    context,
    (_) => _RecipeEditor(recipe, copy),
  );
  if (updated == null || !context.mounted) return;
  if (await persist(
    context,
    () => ref.read(storeProvider).saveRecipe(updated),
  )) {
    ref.invalidate(recipesProvider);
  }
}

class _RecipeDetails extends ConsumerWidget {
  const _RecipeDetails(this.recipe);
  final Recipe recipe;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final totals = recipe.nutrition.portion(100 * precision);
    final hasDemo = recipe.ingredients.any(
      (i) => i.food.source == FoodSource.demonstration,
    );
    return SafeArea(
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        children: [
          PageHeading(
            recipe.name,
            recipe.demonstration ? 'ДЕМОНСТРАЦИОННЫЙ РЕЦЕПТ' : recipe.category,
          ),
          Text(
            '${recipe.minutes} мин · порций: ${recipe.servings} · выход: ${quantity(recipe.yieldGrams)} г',
          ),
          const SectionTitle('На 100 г готового блюда'),
          if (hasDemo)
            const Text('Часть значений взята из демонстрационных карточек.'),
          Panel(
            child: Column(
              children: [
                for (final n in Nutrient.values.where(
                  (n) => n.index < 5 || totals[n]!.amount != null,
                ))
                  ListTile(
                    dense: true,
                    title: Text(n.label),
                    subtitle: totals[n]!.incomplete
                        ? Text(
                            'Известно у ${totals[n]!.known} из ${totals[n]!.count} ингредиентов',
                          )
                        : null,
                    trailing: Text(nutrientAmount(totals[n]!.amount, n)),
                  ),
              ],
            ),
          ),
          const SectionTitle('Ингредиенты'),
          for (final item in recipe.ingredients)
            ListTile(
              dense: true,
              title: Text(item.food.name),
              subtitle: Text(item.food.sourceLabel),
              trailing: Text('${quantity(item.grams)} г'),
            ),
          if (recipe.instructions.trim().isNotEmpty) ...[
            const SectionTitle('Приготовление'),
            Text(recipe.instructions),
          ],
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: () => editMenuItem(context, ref, recipe),
            icon: const Icon(Icons.calendar_month_outlined),
            label: const Text('Добавить в меню'),
          ),
          OutlinedButton(
            onPressed: () => _edit(context, ref, recipe: recipe, copy: true),
            child: const Text('Создать копию'),
          ),
          if (!recipe.demonstration) ...[
            OutlinedButton(
              onPressed: () => _edit(context, ref, recipe: recipe),
              child: const Text('Изменить'),
            ),
            TextButton(
              onPressed: () async {
                if (!await confirmDelete(
                      context,
                      'Рецепт будет удалён из каталога. Записи плана сохранятся.',
                    ) ||
                    !context.mounted) {
                  return;
                }
                if (await persist(
                  context,
                  () => ref.read(storeProvider).removeRecipe(recipe.id!),
                )) {
                  ref.invalidate(recipesProvider);
                  if (context.mounted) Navigator.pop(context);
                }
              },
              child: const Text('Удалить рецепт'),
            ),
          ],
        ],
      ),
    );
  }
}

class _RecipeEditor extends StatefulWidget {
  const _RecipeEditor(this.recipe, this.copy);
  final Recipe? recipe;
  final bool copy;

  @override
  State<_RecipeEditor> createState() => _RecipeEditorState();
}

class _RecipeEditorState extends State<_RecipeEditor> {
  final key = GlobalKey<FormState>();
  late final name = TextEditingController(
    text: widget.recipe == null
        ? ''
        : '${widget.recipe!.name}${widget.copy ? ' (копия)' : ''}',
  );
  late final category = TextEditingController(text: widget.recipe?.category);
  late final instructions = TextEditingController(
    text: widget.recipe?.instructions,
  );
  late final minutes = TextEditingController(
    text: '${widget.recipe?.minutes ?? 15}',
  );
  late final servings = TextEditingController(
    text: '${widget.recipe?.servings ?? 1}',
  );
  late final yield = TextEditingController(
    text: widget.recipe == null
        ? ''
        : quantity(widget.recipe!.yieldGrams, decimals: 6),
  );
  late final ingredients = [...?widget.recipe?.ingredients];
  String? error;

  @override
  void dispose() {
    for (final c in [name, category, instructions, minutes, servings, yield]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> ingredient([int? index]) async {
    final food = index == null
        ? await pickFood(context)
        : ingredients[index].food;
    if (food == null || !mounted) return;
    final grams = await showForm<int>(
      context,
      (_) => GramsEditor(
        food.name,
        index == null ? null : ingredients[index].grams,
      ),
    );
    if (grams == null || !mounted) return;
    setState(() {
      final entry = (food: food, grams: grams);
      if (index == null) {
        ingredients.add(entry);
      } else {
        ingredients[index] = entry;
      }
      error = null;
    });
  }

  @override
  Widget build(BuildContext context) => FormSheet(
    title: 'Редактор рецепта',
    formKey: key,
    children: [
      TextFormField(
        controller: name,
        decoration: const InputDecoration(labelText: 'Название'),
        maxLength: 120,
        validator: (value) =>
            value == null || value.trim().isEmpty ? 'Введите название' : null,
      ),
      TextFormField(
        controller: category,
        decoration: const InputDecoration(labelText: 'Категория'),
        maxLength: 60,
      ),
      NumberField(
        minutes,
        'Время приготовления',
        min: 1,
        max: 2880,
        whole: true,
        suffix: 'мин',
      ),
      NumberField(servings, 'Количество порций', min: 1, max: 100, whole: true),
      NumberField(yield, 'Вес готового блюда', min: 1, max: 50000, suffix: 'г'),
      if (ingredients.isNotEmpty)
        Text(
          'Масса ингредиентов: ${quantity(ingredients.fold(0, (s, i) => s + i.grams))} г',
        ),
      const SectionTitle('Ингредиенты'),
      for (var i = 0; i < ingredients.length; i++)
        ListTile(
          title: Text(ingredients[i].food.name),
          subtitle: Text('${quantity(ingredients[i].grams)} г'),
          onTap: () => ingredient(i),
          trailing: IconButton(
            tooltip: 'Убрать ингредиент',
            icon: const Icon(Icons.remove_circle_outline),
            onPressed: () => setState(() => ingredients.removeAt(i)),
          ),
        ),
      OutlinedButton.icon(
        onPressed: () => ingredient(),
        icon: const Icon(Icons.add),
        label: const Text('Добавить ингредиент'),
      ),
      const SizedBox(height: 8),
      TextFormField(
        controller: instructions,
        minLines: 2,
        maxLines: 6,
        maxLength: 3000,
        decoration: const InputDecoration(labelText: 'Шаги приготовления'),
      ),
      if (error != null)
        Text(
          error!,
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
      FilledButton(
        onPressed: () {
          if (!key.currentState!.validate()) return;
          if (ingredients.isEmpty) {
            setState(() => error = 'Добавьте хотя бы один ингредиент.');
            return;
          }
          Navigator.pop(
            context,
            Recipe(
              id: widget.copy ? null : widget.recipe?.id,
              name: name.text.trim(),
              category: category.text.trim().isEmpty
                  ? 'Свой рецепт'
                  : category.text.trim(),
              instructions: instructions.text.trim(),
              minutes: parseQuantity(minutes.text)! ~/ precision,
              servings: parseQuantity(servings.text)! ~/ precision,
              yieldGrams: parseQuantity(yield.text)!,
              ingredients: ingredients,
            ),
          );
        },
        child: const Text('Сохранить рецепт'),
      ),
    ],
  );
}

class GramsEditor extends StatefulWidget {
  const GramsEditor(this.title, this.grams, {super.key});
  final String title;
  final int? grams;
  @override
  State<GramsEditor> createState() => _GramsEditorState();
}

class _GramsEditorState extends State<GramsEditor> {
  final key = GlobalKey<FormState>();
  late final mass = TextEditingController(
    text: widget.grams == null ? '' : quantity(widget.grams!, decimals: 6),
  );
  @override
  void dispose() {
    mass.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FormSheet(
    title: widget.title,
    formKey: key,
    children: [
      NumberField(mass, 'Масса', min: 1, max: 50000, suffix: 'г'),
      FilledButton(
        onPressed: () {
          if (key.currentState!.validate()) {
            Navigator.pop(context, parseQuantity(mass.text)!);
          }
        },
        child: const Text('Готово'),
      ),
    ],
  );
}

Future<void> editMenuItem(
  BuildContext context,
  WidgetRef ref,
  Recipe recipe, {
  MenuItem? item,
  DateTime? date,
}) async {
  final result = await showForm<({String day, Meal meal, int grams})>(
    context,
    (_) => _MenuEditor(recipe, item: item, date: date),
  );
  if (result == null || !context.mounted) return;
  if (await persist(
    context,
    () => ref
        .read(storeProvider)
        .saveMenuItem(
          recipe,
          result.day,
          result.meal,
          result.grams,
          id: item?.id,
        ),
  )) {
    ref.invalidate(menuProvider);
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Меню обновлено')));
    }
  }
}

class _MenuEditor extends StatefulWidget {
  const _MenuEditor(this.recipe, {this.item, this.date});
  final Recipe recipe;
  final MenuItem? item;
  final DateTime? date;
  @override
  State<_MenuEditor> createState() => _MenuEditorState();
}

class _MenuEditorState extends State<_MenuEditor> {
  final key = GlobalKey<FormState>();
  late DateTime date = widget.item == null
      ? (widget.date ?? DateTime.now())
      : DateTime.parse(widget.item!.day);
  late Meal meal = widget.item?.meal ?? Meal.lunch;
  late final mass = TextEditingController(
    text: quantity(
      widget.item?.grams ?? widget.recipe.servingGrams,
      decimals: 6,
    ),
  );
  @override
  void dispose() {
    mass.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FormSheet(
    title: 'Порция в меню',
    formKey: key,
    children: [
      Text(widget.recipe.name),
      Align(
        alignment: Alignment.centerLeft,
        child: ActionChip(
          avatar: const Icon(Icons.calendar_month, size: 16),
          label: Text(shortDate(date)),
          onPressed: () async {
            final next = await pickDate(context, date, future: true);
            if (next != null && mounted) setState(() => date = next);
          },
        ),
      ),
      NumberField(
        mass,
        'Масса готовой порции',
        min: 1,
        max: 50000,
        suffix: 'г',
      ),
      DropdownButtonFormField<Meal>(
        initialValue: meal,
        decoration: const InputDecoration(labelText: 'Приём пищи'),
        items: Meal.values
            .map((m) => DropdownMenuItem(value: m, child: Text(m.label)))
            .toList(),
        onChanged: (value) => setState(() => meal = value!),
      ),
      const SizedBox(height: 8),
      FilledButton(
        onPressed: () {
          if (key.currentState!.validate()) {
            Navigator.pop(context, (
              day: dayKey(date),
              meal: meal,
              grams: parseQuantity(mass.text)!,
            ));
          }
        },
        child: const Text('Сохранить в плане'),
      ),
    ],
  );
}
