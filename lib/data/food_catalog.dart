import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../domain/barcode.dart';
import '../domain/nutrition.dart';

typedef CatalogResponse = ({int status, String body});
typedef CatalogRequest = Future<CatalogResponse> Function(Uri uri);

class CatalogException implements Exception {
  const CatalogException(this.message);
  final String message;
}

class FoodCatalog {
  FoodCatalog({CatalogRequest? request, DateTime Function()? now})
    : _request = request ?? _get,
      _now = now ?? DateTime.now;

  final CatalogRequest _request;
  final DateTime Function() _now;

  static const _offFields =
      'code,product_name,product_name_ru,brands,nutriments,nutrition_data_per,'
      'product_quantity_unit,serving_size,categories_tags,no_nutrition_data';

  Future<List<FoodProduct>> search(FoodSource source, String query) async {
    switch (source) {
      case FoodSource.openFoodFacts:
        final data = await _json(
          Uri.https('search.openfoodfacts.org', '/search', {
            'q': query,
            'langs': 'ru,en',
            'page_size': '15',
            'fields': 'code,product_name,product_name_ru,brands',
          }),
        );
        return _products(data?['hits'], _offProduct);
      case FoodSource.usda:
        final data = await _usdaSearch(query, 'Foundation,SR Legacy,Branded');
        return _products(data?['foods'], _usdaProduct);
      default:
        throw ArgumentError.value(source);
    }
  }

  Future<FoodProduct?> loadOpenFoodFacts(String barcode) async {
    final data = await _json(
      Uri.https('world.openfoodfacts.org', '/api/v3/product/$barcode', {
        'fields': _offFields,
      }),
      allowNotFound: true,
    );
    final product = _offProduct(data?['product']);
    final code = product?.barcode;
    return code != null && barcodeKey(code) == barcodeKey(barcode)
        ? product
        : null;
  }

  Future<FoodProduct?> findBarcode(String barcode) async {
    final off = await loadOpenFoodFacts(barcode);
    if (off != null) return off;
    final gtin = barcode.length == 13 && barcode.startsWith('0')
        ? barcode.substring(1)
        : barcode;
    final usda = await _usdaSearch(gtin, 'Branded');
    for (final item in _products(usda?['foods'], _usdaProduct)) {
      final candidate = item.barcode;
      if (candidate != null && barcodeKey(candidate) == barcodeKey(barcode)) {
        return item;
      }
    }
    return null;
  }

  Future<Map<String, dynamic>?> _usdaSearch(String query, String types) =>
      _json(
        Uri.https('api.nal.usda.gov', '/fdc/v1/foods/search', {
          // USDA publishes this shared key for demos. A production key belongs on a backend.
          'api_key': 'DEMO_KEY',
          'query': query,
          'dataType': types,
          'pageSize': '15',
        }),
      );

  List<FoodProduct> _products(
    Object? rows,
    FoodProduct? Function(Object?) parse,
  ) {
    if (rows is! List) return const [];
    final seen = <String>{};
    final products = <FoodProduct>[];
    for (final row in rows) {
      final product = parse(row);
      if (product != null && seen.add(product.externalId!)) {
        products.add(product);
      }
    }
    return products;
  }

  Future<Map<String, dynamic>?> _json(
    Uri uri, {
    bool allowNotFound = false,
  }) async {
    try {
      final response = await _request(uri);
      if (response.status == 404 && allowNotFound) return null;
      if (response.status == 429) {
        throw const CatalogException(
          'Достигнут лимит запросов. Попробуйте позже.',
        );
      }
      if (response.status != 200) {
        throw const CatalogException('Справочник временно недоступен.');
      }
      final data = jsonDecode(response.body);
      if (data is! Map<String, dynamic>) throw const FormatException();
      return data;
    } on IOException {
      throw const CatalogException(
        'Проверьте подключение к интернету и повторите запрос.',
      );
    } on TimeoutException {
      throw const CatalogException(
        'Справочник не ответил вовремя. Повторите запрос.',
      );
    } on FormatException {
      throw const CatalogException(
        'Справочник вернул данные в неизвестном формате.',
      );
    }
  }

  static Future<CatalogResponse> _get(Uri uri) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
    try {
      return await (() async {
        final request = await client.getUrl(uri);
        request.headers.set(
          HttpHeaders.userAgentHeader,
          'MeraDnya/0.2.0 (Android; app.meradnya.mera_dnya)',
        );
        request.headers.set(HttpHeaders.acceptHeader, 'application/json');
        final response = await request.close();
        if (response.statusCode != 200) {
          return (status: response.statusCode, body: '');
        }
        final body = await response.transform(utf8.decoder).join();
        return (status: response.statusCode, body: body);
      })().timeout(const Duration(seconds: 12));
    } finally {
      client.close(force: true);
    }
  }

  FoodProduct? _offProduct(Object? input) {
    if (input is! Map<String, dynamic>) return null;
    final code = parseBarcode(_string(input['code']));
    final ru = _string(input['product_name_ru']);
    final name = ru.isNotEmpty ? ru : _string(input['product_name']);
    if (code == null || name.isEmpty) return null;
    final values = input['nutriments'];
    final massBasis =
        !_liquidUnit(_string(input['product_quantity_unit'])) &&
        !_liquidUnit(_string(input['serving_size'])) &&
        _string(input['nutrition_data_per']) != '100ml' &&
        !_beverage(input['categories_tags']);
    return FoodProduct(
      name: name,
      brand: _brands(input['brands']),
      barcode: code,
      externalId: code,
      source: FoodSource.openFoodFacts,
      retrievedAt: _now().toUtc(),
      per100g: {
        if (values is Map && massBasis && input['no_nutrition_data'] != 'on')
          for (final entry in _offNutrients.entries)
            entry.value: ?_scaled(
              values['${entry.key}_100g'],
              switch (entry.value.unit) {
                'мг' => 1000,
                'мкг' => 1000000,
                _ => 1,
              },
            ),
      },
    );
  }

  FoodProduct? _usdaProduct(Object? input) {
    if (input is! Map<String, dynamic>) return null;
    final id = input['fdcId'];
    final name = _string(input['description']);
    if (id is! int || id <= 0 || name.isEmpty) return null;
    final brand = _string(input['brandName']);
    final branded = input['dataType'] == 'Branded';
    final per100g = <Nutrient, int>{};
    final values = input['foodNutrients'];
    if (values is List &&
        (!branded || _string(input['servingSizeUnit']).toLowerCase() == 'g')) {
      final byId = <int, ({Object? value, String unit})>{};
      for (final row in values.whereType<Map<String, dynamic>>()) {
        final id = row['nutrientId'];
        if (id is int) {
          byId[id] = (value: row['value'], unit: _string(row['unitName']));
        }
      }
      for (final entry in _usdaNutrients.entries) {
        for (final nutrientId in entry.value) {
          final item = byId[nutrientId];
          if (item == null) continue;
          final unit = switch (entry.key.unit) {
            'г' => 'G',
            'мг' => 'MG',
            'мкг' => 'UG',
            _ => 'KCAL',
          };
          if (item.unit.toUpperCase() != unit) continue;
          final value = _scaled(item.value, 1);
          if (value != null) {
            per100g[entry.key] = value;
            break;
          }
        }
      }
    }
    return FoodProduct(
      name: name,
      brand: brand.isNotEmpty ? brand : _string(input['brandOwner']),
      barcode: parseBarcode(_string(input['gtinUpc'])),
      externalId: id.toString(),
      source: FoodSource.usda,
      carbohydrateBasis: !branded && per100g.containsKey(Nutrient.carb)
          ? CarbohydrateBasis.total
          : CarbohydrateBasis.unknown,
      retrievedAt: _now().toUtc(),
      per100g: per100g,
    );
  }
}

String _string(Object? value) => value is String ? value.trim() : '';

String _brands(Object? value) => value is List
    ? value
          .whereType<String>()
          .map((name) => name.trim())
          .where((name) => name.isNotEmpty)
          .join(', ')
    : _string(value);

bool _liquidUnit(String value) => RegExp(
  r'(?:^|[\d\s])(?:ml|cl|dl|l|fl\.?\s?oz|мл|л)(?:$|\b|\s)',
  caseSensitive: false,
).hasMatch(value);

bool _beverage(Object? categories) =>
    categories is List &&
    categories.any(
      (tag) => const {
        'en:beverages',
        'en:plant-based-beverages',
        'en:milks',
        'en:waters',
        'en:juices-and-nectars',
        'en:soft-drinks',
      }.contains(tag),
    );

int? _scaled(Object? raw, int multiplier) {
  if (raw is! num || !raw.isFinite || raw < 0) return null;
  final value = raw * multiplier;
  return value <= maxInput ? (value * precision).round() : null;
}

const _offNutrients = {
  'energy-kcal': Nutrient.energy,
  'proteins': Nutrient.protein,
  'fat': Nutrient.fat,
  'carbohydrates': Nutrient.carb,
  'fiber': Nutrient.fiber,
  'sugars': Nutrient.sugars,
  'added-sugars': Nutrient.addedSugar,
  'starch': Nutrient.starch,
  'polyols': Nutrient.polyols,
  'saturated-fat': Nutrient.saturated,
  'monounsaturated-fat': Nutrient.monounsaturated,
  'polyunsaturated-fat': Nutrient.polyunsaturated,
  'trans-fat': Nutrient.transFat,
  'omega-3-fat': Nutrient.omega3,
  'omega-6-fat': Nutrient.omega6,
  'cholesterol': Nutrient.cholesterol,
  'sodium': Nutrient.sodium,
  'salt': Nutrient.salt,
  'potassium': Nutrient.potassium,
  'calcium': Nutrient.calcium,
  'magnesium': Nutrient.magnesium,
  'phosphorus': Nutrient.phosphorus,
  'iron': Nutrient.iron,
  'zinc': Nutrient.zinc,
  'iodine': Nutrient.iodine,
  'selenium': Nutrient.selenium,
  'vitamin-a': Nutrient.vitaminA,
  'vitamin-c': Nutrient.vitaminC,
  'vitamin-d': Nutrient.vitaminD,
  'vitamin-e': Nutrient.vitaminE,
  'vitamin-k': Nutrient.vitaminK,
  'vitamin-b1': Nutrient.vitaminB1,
  'vitamin-b2': Nutrient.vitaminB2,
  'vitamin-pp': Nutrient.vitaminB3,
  'pantothenic-acid': Nutrient.vitaminB5,
  'vitamin-b6': Nutrient.vitaminB6,
  'biotin': Nutrient.vitaminB7,
  'vitamin-b9': Nutrient.vitaminB9,
  'vitamin-b12': Nutrient.vitaminB12,
  'water': Nutrient.water,
  'caffeine': Nutrient.caffeine,
};

const _usdaNutrients = {
  Nutrient.energy: [1008, 2048, 2047],
  Nutrient.protein: [1003],
  Nutrient.fat: [1004],
  Nutrient.carb: [1005],
  Nutrient.fiber: [1079],
  Nutrient.sugars: [2000, 1063],
  Nutrient.addedSugar: [1235],
  Nutrient.starch: [1009],
  Nutrient.saturated: [1258],
  Nutrient.monounsaturated: [1292],
  Nutrient.polyunsaturated: [1293],
  Nutrient.transFat: [1257],
  Nutrient.cholesterol: [1253],
  Nutrient.sodium: [1093],
  Nutrient.potassium: [1092],
  Nutrient.calcium: [1087],
  Nutrient.magnesium: [1090],
  Nutrient.phosphorus: [1091],
  Nutrient.iron: [1089],
  Nutrient.zinc: [1095],
  Nutrient.iodine: [1100],
  Nutrient.selenium: [1103],
  Nutrient.vitaminA: [1106],
  Nutrient.vitaminC: [1162],
  Nutrient.vitaminD: [1114],
  Nutrient.vitaminE: [1109],
  Nutrient.vitaminK: [1185],
  Nutrient.vitaminB1: [1165],
  Nutrient.vitaminB2: [1166],
  Nutrient.vitaminB3: [1167],
  Nutrient.vitaminB5: [1170],
  Nutrient.vitaminB6: [1175],
  Nutrient.vitaminB7: [1176],
  Nutrient.vitaminB9: [1177],
  Nutrient.vitaminB12: [1178],
  Nutrient.water: [1051],
  Nutrient.caffeine: [1057],
};
