import '../domain/nutrition.dart';
import 'local_store.dart';

enum CsvReport {
  diary('Дневник питания', 'dnevnik-pitaniya.csv'),
  weight('Вес', 'ves.csv'),
  body('Замеры тела', 'zamery.csv');

  const CsvReport(this.title, this.fileName);
  final String title;
  final String fileName;
}

Future<String> makeCsv(LocalStore store, CsvReport report) async {
  final rows = switch (report) {
    CsvReport.diary => [
      [
        'Дата',
        'Приём пищи',
        'Продукт',
        'Бренд',
        'Масса (г)',
        'Источник',
        'URL источника',
        'Учёт углеводов',
        for (final n in Nutrient.values) '${n.label} (${n.unit})',
      ],
      for (final item in await store.diary())
        [
          item.day,
          item.meal.label,
          item.food.name,
          item.food.brand,
          _number(item.grams),
          item.food.sourceLabel,
          item.food.sourceUrl ?? '',
          item.food.carbohydrateBasis.label,
          ..._nutrientColumns(item.nutrients),
        ],
    ],
    CsvReport.weight => [
      ['Время (UTC)', 'Вес (кг)'],
      for (final item in await store.weights())
        [item.at.toUtc().toIso8601String(), _number(item.weight)],
    ],
    CsvReport.body => [
      ['Дата', 'Зона', 'Окружность (см)', 'Заметка'],
      for (final item in await store.measurements())
        [item.day, item.zone, _number(item.centimeters), item.note],
    ],
  };
  return '\uFEFF${rows.map((row) => row.map(_field).join(',')).join('\r\n')}\r\n';
}

Iterable<String> _nutrientColumns(Map<Nutrient, int> values) sync* {
  for (final n in Nutrient.values) {
    final value = values[n];
    yield value == null ? '' : _number(value);
  }
}

String _number(int value) => quantity(value, decimals: 6).replaceAll(',', '.');

String _field(String value) {
  final visible = value.trimLeft();
  // Escape cells that spreadsheet programs might evaluate as a formula.
  final safe =
      RegExp(r'^[=+@-]').hasMatch(visible) ||
          value.startsWith('\t') ||
          value.startsWith('\r') ||
          value.startsWith('\n')
      ? "'$value"
      : value;
  return '"${safe.replaceAll('"', '""')}"';
}
