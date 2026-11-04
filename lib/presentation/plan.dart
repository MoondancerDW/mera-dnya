import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../data/local_store.dart';
import '../domain/kitchen.dart';
import '../domain/nutrition.dart';
import '../domain/records.dart';
import '../state.dart';
import 'foods.dart';
import 'recipes.dart';
import 'ui.dart';

enum _PlanTab { menu, pantry, shopping }

class PlanPage extends ConsumerStatefulWidget {
  const PlanPage({super.key});
  @override
  ConsumerState<PlanPage> createState() => _PlanPageState();
}

class _PlanPageState extends ConsumerState<PlanPage> {
  DateTime date = DateUtils.dateOnly(DateTime.now());
  _PlanTab tab = _PlanTab.menu;

  DateTime _shift(DateTime d, int days) =>
      DateTime(d.year, d.month, d.day + days);
  DateTime get monday => _shift(date, 1 - date.weekday);

  @override
  Widget build(BuildContext context) {
    final week = dayKey(monday);
    final range = (week, dayKey(_shift(monday, 6)));
    final today = dayKey(DateTime.now());
    return PageBody(
      children: [
        const PageHeading('План', 'МЕНЮ И ЗАПАСЫ'),
        SegmentedButton<_PlanTab>(
          segments: const [
            ButtonSegment(value: _PlanTab.menu, label: Text('Меню')),
            ButtonSegment(value: _PlanTab.pantry, label: Text('Запасы')),
            ButtonSegment(value: _PlanTab.shopping, label: Text('Покупки')),
          ],
          selected: {tab},
          onSelectionChanged: (selection) =>
              setState(() => tab = selection.single),
        ),
        const SizedBox(height: 12),
        if (tab != _PlanTab.pantry)
          Row(
            children: [
              IconButton(
                tooltip: 'Предыдущая неделя',
                icon: const Icon(Icons.chevron_left),
                onPressed: () => setState(() => date = _shift(date, -7)),
              ),
              Expanded(
                child: Text(
                  '${DateFormat('dd.MM').format(monday)} — ${shortDate(_shift(monday, 6))}',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              IconButton(
                tooltip: 'Следующая неделя',
                icon: const Icon(Icons.chevron_right),
                onPressed: () => setState(() => date = _shift(date, 7)),
              ),
            ],
          ),
        switch (tab) {
          _PlanTab.menu => asyncContent(
            ref.watch(menuProvider(range)),
            (items) => _menu(items, today),
          ),
          _PlanTab.pantry => asyncContent(
            ref.watch(pantryProvider),
            (stock) => _pantry(stock, today),
          ),
          _PlanTab.shopping => asyncContent(
            ref.watch(menuProvider(range)),
            (items) => asyncContent(
              ref.watch(pantryProvider),
              (stock) => asyncContent(
                ref.watch(purchasedProvider(week)),
                (checked) => _shopping(items, stock, checked, today, week),
              ),
            ),
          ),
        },
      ],
    );
  }

  Widget _menu(List<MenuItem> week, String today) {
    final day = dayKey(date);
    final items = week.where((item) => item.day == day).toList();
    final totals = summarize([
      for (final item in items)
        for (final ingredient in item.recipe.scaledIngredients(item.grams))
          ingredient.food.portion(ingredient.grams),
    ]);
    final goal = ref.watch(goalProvider(day)).value;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 4,
          children: [
            for (var i = 0; i < 7; i++)
              ChoiceChip(
                selected: date.weekday == i + 1,
                label: Text(
                  DateFormat('EEE d', 'ru').format(_shift(monday, i)),
                ),
                onSelected: (_) => setState(() => date = _shift(monday, i)),
              ),
          ],
        ),
        SectionTitle(longDate(date)),
        if (items.isEmpty)
          const Panel(child: Text('На этот день ничего не запланировано.'))
        else
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('План на день'),
                for (final n in Nutrient.values.take(5))
                  Row(
                    children: [
                      Expanded(child: Text(n.label)),
                      Flexible(
                        child: Text(
                          '${nutrientAmount(totals[n]!.amount, n)}'
                          '${totals[n]!.incomplete ? ' · неполные данные' : ''}',
                          textAlign: TextAlign.end,
                        ),
                      ),
                    ],
                  ),
                if (goal != null)
                  Text('Цель · ${quantity(goal.energy, decimals: 0)} ккал'),
              ],
            ),
          ),
        for (final item in items)
          ListTile(
            title: Text(item.recipe.name),
            subtitle: Text(
              '${item.meal.label} · ${quantity(item.grams)} г'
              '${item.logged ? ' · в дневнике' : ''}',
            ),
            trailing: PopupMenuButton<String>(
              tooltip: 'Действия с блюдом',
              onSelected: (action) => _menuAction(action, item),
              itemBuilder: (context) => [
                if (!item.logged)
                  const PopupMenuItem(
                    value: 'move',
                    child: Text('Изменить или перенести'),
                  ),
                if (!item.logged && day.compareTo(today) <= 0)
                  const PopupMenuItem(
                    value: 'log',
                    child: Text('Записать съеденную порцию'),
                  ),
                const PopupMenuItem(
                  value: 'delete',
                  child: Text('Убрать из плана'),
                ),
              ],
            ),
          ),
        const SizedBox(height: 8),
        FilledButton.icon(
          onPressed: _addRecipe,
          icon: const Icon(Icons.add),
          label: const Text('Добавить блюдо'),
        ),
      ],
    );
  }

  Future<void> _addRecipe() async {
    final selected = await showForm<Recipe>(
      context,
      (_) => const _RecipePicker(),
    );
    if (selected != null && mounted) {
      await editMenuItem(context, ref, selected, date: date);
    }
  }

  Future<void> _menuAction(String action, MenuItem item) async {
    final store = ref.read(storeProvider);
    if (action == 'move') {
      await editMenuItem(context, ref, item.recipe, item: item);
    } else if (action == 'delete') {
      if (await confirmDelete(context, 'Блюдо будет убрано из плана.') &&
          mounted &&
          await persist(context, () => store.removeMenuItem(item.id))) {
        ref.invalidate(menuProvider);
      }
    } else if (action == 'log') {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Записать съеденную порцию?'),
          content: Text(
            'В дневник за ${shortDate(DateTime.parse(item.day))} будут добавлены '
            'ингредиенты на ${quantity(item.grams)} г готового блюда.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Отмена'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Записать'),
            ),
          ],
        ),
      );
      if (confirmed == true &&
          mounted &&
          await persist(context, () => store.logMenuItem(item))) {
        ref.invalidate(menuProvider);
        ref.invalidate(diaryProvider);
      }
    }
  }

  Widget _pantry(List<PantryItem> items, String today) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      FilledButton.icon(
        onPressed: () => _stock(),
        icon: const Icon(Icons.add),
        label: const Text('Добавить запас'),
      ),
      const SectionTitle('В холодильнике'),
      if (items.isEmpty)
        const Panel(
          child: Text('Добавьте продукты, чтобы учесть их в списке покупок.'),
        ),
      for (final item in items)
        ListTile(
          leading: const Icon(Icons.kitchen_outlined),
          title: Text(item.food.name),
          subtitle: Text(
            [
              '${quantity(item.grams)} г',
              if (item.location.isNotEmpty) item.location,
              if (item.expiry case final expiry?)
                expiry.compareTo(today) < 0
                    ? 'Срок истёк'
                    : 'До ${shortDate(DateTime.parse(expiry))}',
            ].join(' · '),
          ),
          onTap: () => _stock(item),
          trailing: IconButton(
            icon: const Icon(Icons.delete_outline),
            tooltip: 'Убрать запас',
            onPressed: () async {
              if (await confirmDelete(
                    context,
                    'Продукт будет убран из запасов.',
                  ) &&
                  mounted &&
                  await persist(
                    context,
                    () => ref.read(storeProvider).removePantry(item.id),
                  )) {
                ref.invalidate(pantryProvider);
              }
            },
          ),
        ),
    ],
  );

  Future<void> _stock([PantryItem? item]) async {
    final food = item?.food ?? await pickFood(context);
    if (food == null || !mounted) return;
    final result = await showForm<_Stock>(
      context,
      (_) => _StockEditor(food, item),
    );
    if (result == null || !mounted) return;
    if (await persist(
      context,
      () => ref
          .read(storeProvider)
          .savePantry(
            food,
            result.grams,
            result.expiry,
            result.location,
            id: item?.id,
          ),
    )) {
      ref.invalidate(pantryProvider);
    }
  }

  Widget _shopping(
    List<MenuItem> menu,
    List<PantryItem> pantry,
    Set<String> checked,
    String today,
    String week,
  ) {
    final needs = shoppingNeeds(menu, pantry, today);
    final items = needs.entries.toList()
      ..sort((a, b) => a.value.food.name.compareTo(b.value.food.name));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionTitle('Список на неделю'),
        const Text(
          'Количество рассчитано по запланированным порциям с учётом запасов.',
        ),
        const SizedBox(height: 8),
        if (items.isEmpty)
          const Panel(child: Text('Недостающих ингредиентов нет.')),
        for (final entry in items)
          CheckboxListTile(
            title: Text(entry.value.food.name),
            subtitle: Text('${quantity(entry.value.grams, decimals: 2)} г'),
            value: checked.contains('${entry.key}:${entry.value.grams}'),
            onChanged: (value) async {
              if (await persist(
                context,
                () => ref
                    .read(storeProvider)
                    .setPurchased(
                      week,
                      '${entry.key}:${entry.value.grams}',
                      value ?? false,
                    ),
              )) {
                ref.invalidate(purchasedProvider(week));
              }
            },
          ),
      ],
    );
  }
}

class _RecipePicker extends ConsumerWidget {
  const _RecipePicker();
  @override
  Widget build(BuildContext context, WidgetRef ref) => SafeArea(
    child: SizedBox(
      height: MediaQuery.sizeOf(context).height * .6,
      child: asyncContent(
        ref.watch(recipesProvider),
        (recipes) => ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const PageHeading('Выберите рецепт', 'МЕНЮ'),
            for (final recipe in recipes)
              ListTile(
                title: Text(recipe.name),
                subtitle: Text(recipe.category),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.pop(context, recipe),
              ),
          ],
        ),
      ),
    ),
  );
}

typedef _Stock = ({int grams, String? expiry, String location});

class _StockEditor extends StatefulWidget {
  const _StockEditor(this.food, this.item);
  final FoodProduct food;
  final PantryItem? item;
  @override
  State<_StockEditor> createState() => _StockEditorState();
}

class _StockEditorState extends State<_StockEditor> {
  final key = GlobalKey<FormState>();
  late final amount = TextEditingController(
    text: widget.item == null ? '' : quantity(widget.item!.grams, decimals: 6),
  );
  late final location = TextEditingController(text: widget.item?.location);
  late DateTime? expiry = widget.item?.expiry == null
      ? null
      : DateTime.parse(widget.item!.expiry!);
  @override
  void dispose() {
    amount.dispose();
    location.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FormSheet(
    title: widget.food.name,
    formKey: key,
    children: [
      NumberField(amount, 'Остаток', min: 1, max: 50000, suffix: 'г'),
      TextFormField(
        controller: location,
        maxLength: 60,
        decoration: const InputDecoration(labelText: 'Место хранения'),
      ),
      Wrap(
        spacing: 6,
        children: [
          ActionChip(
            label: Text(
              expiry == null ? 'Указать срок годности' : shortDate(expiry!),
            ),
            avatar: const Icon(Icons.event_outlined, size: 17),
            onPressed: () async {
              final selected = await pickDate(
                context,
                expiry ?? DateTime.now(),
                future: true,
              );
              if (selected != null && mounted) {
                setState(() => expiry = selected);
              }
            },
          ),
          if (expiry != null)
            ActionChip(
              label: const Text('Убрать срок'),
              onPressed: () => setState(() => expiry = null),
            ),
        ],
      ),
      const SizedBox(height: 8),
      FilledButton(
        onPressed: () {
          if (key.currentState!.validate()) {
            Navigator.pop(context, (
              grams: parseQuantity(amount.text)!,
              expiry: expiry == null ? null : dayKey(expiry!),
              location: location.text.trim(),
            ));
          }
        },
        child: const Text('Сохранить запас'),
      ),
    ],
  );
}
