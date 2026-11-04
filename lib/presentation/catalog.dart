import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../data/food_catalog.dart';
import '../domain/barcode.dart';
import '../domain/nutrition.dart';
import '../state.dart';
import 'ui.dart';

typedef BarcodeSelection = ({FoodProduct? food, String? manualBarcode});

Future<FoodProduct?> pickOnlineFood(BuildContext context, String query) =>
    showForm<FoodProduct>(context, (_) => _OnlinePicker(query));

Future<BarcodeSelection?> pickBarcodeFood(
  BuildContext context, {
  bool openCamera = false,
}) => showForm<BarcodeSelection>(context, (_) => _BarcodePicker(openCamera));

class _OnlinePicker extends ConsumerStatefulWidget {
  const _OnlinePicker(this.initialQuery);
  final String initialQuery;

  @override
  ConsumerState<_OnlinePicker> createState() => _OnlinePickerState();
}

class _OnlinePickerState extends ConsumerState<_OnlinePicker> {
  late final query = TextEditingController(text: widget.initialQuery);
  FoodSource source = FoodSource.openFoodFacts;
  List<FoodProduct>? results;
  String? error;
  bool pending = false;

  @override
  void dispose() {
    query.dispose();
    super.dispose();
  }

  Future<void> search() async {
    if (pending) return;
    final text = query.text.trim();
    if (text.length < 2) {
      setState(() => error = 'Введите хотя бы два символа.');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      error = null;
      results = null;
      pending = true;
    });
    try {
      final found = await ref.read(foodCatalogProvider).search(source, text);
      if (mounted) setState(() => results = found);
    } on CatalogException catch (failure) {
      if (mounted) setState(() => error = failure.message);
    } finally {
      if (mounted) setState(() => pending = false);
    }
  }

  Future<void> choose(FoodProduct food) async {
    if (pending) return;
    var product = food;
    if (food.source == FoodSource.openFoodFacts) {
      setState(() {
        pending = true;
        error = null;
      });
      try {
        final barcode = food.barcode;
        final detail = barcode == null
            ? null
            : await ref.read(foodCatalogProvider).loadOpenFoodFacts(barcode);
        if (!mounted) return;
        if (detail == null) {
          setState(() => error = 'Карточка больше недоступна в справочнике.');
          return;
        }
        product = detail;
      } on CatalogException catch (failure) {
        if (mounted) setState(() => error = failure.message);
        return;
      } finally {
        if (mounted) setState(() => pending = false);
      }
    }
    if (mounted && await _confirmExternal(context, product) && mounted) {
      Navigator.pop(context, product);
    }
  }

  @override
  Widget build(BuildContext context) => _CatalogSheet(
    title: 'Онлайн-каталог',
    children: [
      Wrap(
        spacing: 8,
        children: [
          for (final item in [FoodSource.openFoodFacts, FoodSource.usda])
            ChoiceChip(
              label: Text(item == FoodSource.usda ? 'USDA' : 'Open Food Facts'),
              selected: item == source,
              onSelected: pending
                  ? null
                  : (_) => setState(() {
                      source = item;
                      results = null;
                      error = null;
                    }),
            ),
        ],
      ),
      const SizedBox(height: 8),
      TextField(
        controller: query,
        enabled: !pending,
        maxLength: 120,
        textInputAction: TextInputAction.search,
        onSubmitted: (_) => search(),
        onChanged: (_) => setState(() {
          results = null;
          error = null;
        }),
        decoration: InputDecoration(
          labelText: 'Запрос в справочник',
          counterText: '',
          helperText: source == FoodSource.usda
              ? 'Для USDA используйте английские названия'
              : null,
        ),
      ),
      const SizedBox(height: 10),
      FilledButton.icon(
        onPressed: pending ? null : search,
        icon: const Icon(Icons.search),
        label: const Text('Найти онлайн'),
      ),
      if (pending) const LinearProgressIndicator(),
      if (error != null) _CatalogNotice(error!),
      if (results case final products?)
        if (products.isEmpty)
          const _CatalogNotice('Продукты не найдены.')
        else
          for (final product in products)
            _ResultTile(product, onTap: () => choose(product)),
    ],
  );
}

class _BarcodePicker extends ConsumerStatefulWidget {
  const _BarcodePicker(this.openCamera);
  final bool openCamera;

  @override
  ConsumerState<_BarcodePicker> createState() => _BarcodePickerState();
}

class _BarcodePickerState extends ConsumerState<_BarcodePicker> {
  final code = TextEditingController();
  List<FoodProduct>? results;
  String? error;
  String? manualBarcode;
  bool pending = false;

  @override
  void initState() {
    super.initState();
    if (widget.openCamera) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(scan());
      });
    }
  }

  @override
  void dispose() {
    code.dispose();
    super.dispose();
  }

  Future<void> scan() async {
    final detected = await Navigator.of(
      context,
    ).push<String>(MaterialPageRoute(builder: (_) => const _BarcodeCamera()));
    if (detected == null || !mounted) return;
    code.text = detected;
    await lookup();
  }

  Future<void> lookup() async {
    if (pending) return;
    final barcode = parseBarcode(code.text);
    if (barcode == null) {
      setState(() => error = 'Проверьте цифры и контрольную сумму штрихкода.');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      pending = true;
      error = null;
      results = null;
      manualBarcode = null;
    });
    try {
      final local = await ref.read(storeProvider).productsByBarcode(barcode);
      if (!mounted) return;
      if (local.isNotEmpty) {
        setState(() => results = local);
        return;
      }
      final remote = await ref.read(foodCatalogProvider).findBarcode(barcode);
      if (!mounted) return;
      setState(() {
        results = [?remote];
        if (remote == null) manualBarcode = barcode;
      });
    } on CatalogException catch (failure) {
      if (!mounted) return;
      setState(() {
        error = failure.message;
        manualBarcode = barcode;
      });
    } on Exception {
      if (!mounted) return;
      setState(() {
        error = 'Не удалось прочитать локальный каталог.';
        manualBarcode = barcode;
      });
    } finally {
      if (mounted) setState(() => pending = false);
    }
  }

  Future<void> choose(FoodProduct food) async {
    if (food.source.isExternal && !await _confirmExternal(context, food)) {
      return;
    }
    if (mounted) Navigator.pop(context, (food: food, manualBarcode: null));
  }

  @override
  Widget build(BuildContext context) => _CatalogSheet(
    title: 'Поиск по штрихкоду',
    children: [
      OutlinedButton.icon(
        onPressed: pending ? null : scan,
        icon: const Icon(Icons.qr_code_scanner),
        label: const Text('Открыть камеру'),
      ),
      const SizedBox(height: 8),
      TextField(
        controller: code,
        enabled: !pending,
        maxLength: 14,
        keyboardType: TextInputType.number,
        textInputAction: TextInputAction.search,
        decoration: const InputDecoration(
          labelText: 'Цифры штрихкода',
          counterText: '',
        ),
        onSubmitted: (_) => lookup(),
        onChanged: (_) => setState(() {
          results = null;
          error = null;
          manualBarcode = null;
        }),
      ),
      const SizedBox(height: 10),
      FilledButton(
        onPressed: pending ? null : lookup,
        child: const Text('Найти по коду'),
      ),
      if (pending) const LinearProgressIndicator(),
      if (error != null) _CatalogNotice(error!),
      if (results case final products?)
        if (products.isEmpty)
          const _CatalogNotice('Продукт с таким штрихкодом не найден.')
        else
          for (final product in products)
            _ResultTile(product, onTap: () => choose(product)),
      if (manualBarcode case final barcode?)
        OutlinedButton(
          onPressed: () =>
              Navigator.pop(context, (food: null, manualBarcode: barcode)),
          child: const Text('Создать карточку по этикетке'),
        ),
    ],
  );
}

class _BarcodeCamera extends StatefulWidget {
  const _BarcodeCamera();

  @override
  State<_BarcodeCamera> createState() => _BarcodeCameraState();
}

class _BarcodeCameraState extends State<_BarcodeCamera> {
  final scanner = MobileScannerController(
    formats: const [
      BarcodeFormat.ean8,
      BarcodeFormat.ean13,
      BarcodeFormat.upcA,
      BarcodeFormat.upcE,
    ],
    detectionSpeed: DetectionSpeed.noDuplicates,
  );
  bool completed = false;

  @override
  void dispose() {
    unawaited(scanner.dispose());
    super.dispose();
  }

  void detect(BarcodeCapture capture) {
    if (!mounted || completed) return;
    for (final item in capture.barcodes) {
      final code = parseBarcode(
        item.rawValue ?? '',
        upcE: item.format == BarcodeFormat.upcE,
      );
      if (code != null) {
        completed = true;
        Navigator.pop(context, code);
        return;
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Сканировать штрихкод')),
    body: Column(
      children: [
        Expanded(
          child: MobileScanner(
            controller: scanner,
            onDetect: detect,
            errorBuilder: (context, error) => const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text('Камера недоступна. Можно ввести цифры вручную.'),
              ),
            ),
          ),
        ),
        SafeArea(
          top: false,
          child: Column(
            children: [
              const Padding(
                padding: EdgeInsets.all(12),
                child: Text('Поместите штрихкод упаковки в кадр.'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Ввести код вручную'),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

Future<bool> _confirmExternal(BuildContext context, FoodProduct food) async =>
    await showForm<bool>(
      context,
      (_) => _CatalogSheet(
        title: food.name,
        children: [
          if (food.brand.isNotEmpty) Text(food.brand),
          Text(food.sourceLabel),
          if (food.barcode case final barcode?) Text('Штрихкод $barcode'),
          if (food.retrievedAt case final time?)
            Text('Получено ${shortDate(time.toLocal())}'),
          if (food.sourceUrl case final url?) SelectableText(url),
          const SizedBox(height: 8),
          if (food.source == FoodSource.openFoodFacts)
            const Text(
              'Данные Open Food Facts предоставлены по лицензии ODbL.',
            ),
          if (food.per100g.isEmpty)
            const _CatalogNotice(
              'Доступного состава на 100 г нет. Дневник отметит нутриенты как неизвестные.',
            )
          else ...[
            const SectionTitle('На 100 г'),
            for (final nutrient in Nutrient.values.take(5))
              _nutrientLine(food, nutrient),
          ],
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Использовать карточку'),
          ),
          if (food.per100g.keys.any((nutrient) => nutrient.index >= 5))
            ExpansionTile(
              title: const Text('Другие нутриенты'),
              children: [
                for (final nutrient in Nutrient.values.skip(5))
                  if (food.per100g.containsKey(nutrient))
                    _nutrientLine(food, nutrient),
              ],
            ),
        ],
      ),
    ) ??
    false;

Widget _nutrientLine(FoodProduct food, Nutrient nutrient) => ListTile(
  dense: true,
  title: Text(nutrient.label),
  trailing: Text(nutrientAmount(food.per100g[nutrient], nutrient)),
);

class _ResultTile extends StatelessWidget {
  const _ResultTile(this.food, {required this.onTap});
  final FoodProduct food;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListTile(
    title: Text(food.name),
    subtitle: Text(
      [if (food.brand.isNotEmpty) food.brand, food.sourceLabel].join(' · '),
    ),
    trailing: const Icon(Icons.chevron_right),
    onTap: onTap,
  );
}

class _CatalogNotice extends StatelessWidget {
  const _CatalogNotice(this.message);
  final String message;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 10),
    child: Text(message),
  );
}

class _CatalogSheet extends StatelessWidget {
  const _CatalogSheet({required this.title, required this.children});
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final height = MediaQuery.sizeOf(context).height - keyboard;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(bottom: keyboard),
        child: SizedBox(
          height: height * .78,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
            children: [
              Text(title, style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 8),
              ...children,
            ],
          ),
        ),
      ),
    );
  }
}
