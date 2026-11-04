import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mera_dnya/data/food_catalog.dart';
import 'package:mera_dnya/domain/barcode.dart';
import 'package:mera_dnya/domain/nutrition.dart';

const offCode = '3017620422003';
const upc = '036000291452';
final observedAt = DateTime.utc(2026, 11, 4);

Map<String, Object?> offProduct({
  Map<String, Object?> nutrients = const {},
  String unit = 'g',
}) => {
  'code': offCode,
  'product_name': 'Nutella',
  'product_name_ru': 'Нутелла',
  'brands': 'Ferrero',
  'product_quantity_unit': unit,
  'nutrition_data_per': '100g',
  'nutriments': nutrients,
  'nutriments_estimated': {'fiber_100g': 0},
};

Map<String, Object?> usdaProduct({
  int id = 123,
  String dataType = 'Foundation',
  String? barcode,
  String? servingUnit,
  List<Map<String, Object?>> nutrients = const [],
}) => {
  'fdcId': id,
  'description': 'Apple, raw',
  'dataType': dataType,
  'gtinUpc': barcode,
  'servingSizeUnit': servingUnit,
  'foodNutrients': nutrients,
};

Map<String, Object?> nutrient(int id, String unit, num value) => {
  'nutrientId': id,
  'unitName': unit,
  'value': value,
};

CatalogResponse ok(Object value) => (status: 200, body: jsonEncode(value));

void main() {
  test('validates GTIN and expands UPC-E without conflating it with EAN-8', () {
    expect(parseBarcode(' $offCode '), offCode);
    expect(parseBarcode('12345670'), '12345670');
    expect(parseBarcode(upc), upc);
    expect(parseBarcode('04252614', upcE: true), '042100005264');
    expect(parseBarcode('04252614'), isNull);
    expect(parseBarcode('3017620422004'), isNull);
    expect(parseBarcode('abcd'), isNull);
    expect(barcodeKey(upc), barcodeKey('0$upc'));
  });

  test(
    'Open Food Facts uses standardized units and preserves missing and zero',
    () async {
      final catalog = FoodCatalog(
        now: () => observedAt,
        request: (uri) async {
          expect(uri.host, 'world.openfoodfacts.org');
          expect(uri.path, '/api/v3/product/$offCode');
          return ok({
            'product': offProduct(
              nutrients: {
                'energy-kcal_100g': 539,
                'proteins_100g': 6.3,
                'sugars_100g': 0,
                'sodium_100g': 0.0428,
                'sodium_unit': 'mg',
                'vitamin-d_100g': 0.0000025,
                'water_100g': -1,
              },
            ),
          });
        },
      );
      final food = (await catalog.findBarcode(offCode))!;
      expect(food.name, 'Нутелла');
      expect(food.source, FoodSource.openFoodFacts);
      expect(
        food.sourceUrl,
        'https://world.openfoodfacts.org/product/$offCode',
      );
      expect(food.retrievedAt, observedAt);
      expect(food.per100g[Nutrient.energy], 539 * precision);
      expect(food.per100g[Nutrient.protein], 6300000);
      expect(food.per100g[Nutrient.sugars], 0);
      expect(food.per100g[Nutrient.sodium], 42800000);
      expect(food.per100g[Nutrient.vitaminD], 2500000);
      expect(food.per100g[Nutrient.water], isNull);
      expect(food.per100g[Nutrient.fiber], isNull);
    },
  );

  test('Open Food Facts full-text search encodes query and excludes liquid composition', () async {
    final item = offProduct(unit: 'ml', nutrients: {'energy-kcal_100g': 40});
    final catalog = FoodCatalog(
      request: (uri) async {
        expect(uri.host, 'search.openfoodfacts.org');
        expect(uri.path, '/search');
        expect(uri.queryParameters['q'], 'Молоко 2%');
        expect(uri.queryParameters['page_size'], '15');
        return ok({
          'hits': [
            item,
            item,
            {'code': 'invalid'},
          ],
        });
      },
    );
    final list = await catalog.search(FoodSource.openFoodFacts, 'Молоко 2%');
    expect(list, hasLength(1));
    expect(list.single.per100g, isEmpty);
  });

  test(
    'USDA keeps per-100-g units and chooses only one energy value',
    () async {
      final catalog = FoodCatalog(
        request: (uri) async {
          expect(uri.host, 'api.nal.usda.gov');
          expect(uri.path, '/fdc/v1/foods/search');
          expect(uri.queryParameters['query'], 'apple raw');
          expect(uri.queryParameters['api_key'], 'DEMO_KEY');
          return ok({
            'foods': [
              usdaProduct(
                nutrients: [
                  nutrient(2047, 'KCAL', 64.7),
                  nutrient(2048, 'KCAL', 58.2),
                  nutrient(1005, 'G', 15.7),
                  nutrient(1079, 'G', 2.08),
                  nutrient(1087, 'MG', 5.98),
                  nutrient(1114, 'IU', 10),
                ],
              ),
            ],
          });
        },
      );
      final food = (await catalog.search(FoodSource.usda, 'apple raw')).single;
      expect(
        food.sourceUrl,
        'https://fdc.nal.usda.gov/food-details/123/nutrients',
      );
      expect(food.carbohydrateBasis, CarbohydrateBasis.total);
      expect(food.per100g[Nutrient.energy], 58200000);
      expect(food.per100g[Nutrient.carb], 15700000);
      expect(food.per100g[Nutrient.fiber], 2080000);
      expect(food.per100g[Nutrient.calcium], 5980000);
      expect(food.per100g[Nutrient.vitaminD], isNull);
    },
  );

  test('barcode fallback uses exact normalized USDA GTIN and respects serving units', () async {
    final catalog = FoodCatalog(
      request: (uri) async {
        if (uri.host == 'world.openfoodfacts.org') {
          return (status: 404, body: '');
        }
        expect(uri.queryParameters['query'], upc);
        expect(uri.queryParameters['dataType'], 'Branded');
        return ok({
          'foods': [
            usdaProduct(id: 10, dataType: 'Branded', barcode: offCode),
            usdaProduct(
              id: 11,
              dataType: 'Branded',
              barcode: upc,
              servingUnit: 'mL',
              nutrients: [nutrient(1008, 'KCAL', 40)],
            ),
          ],
        });
      },
    );
    final food = (await catalog.findBarcode('0$upc'))!;
    expect(food.externalId, '11');
    expect(food.source, FoodSource.usda);
    expect(food.per100g, isEmpty);
  });

  test(
    'offline and rate-limit errors stay distinct from an empty result',
    () async {
      final offline = FoodCatalog(
        request: (_) async => throw const SocketException('Offline'),
      );
      await expectLater(
        offline.findBarcode(offCode),
        throwsA(
          isA<CatalogException>().having(
            (error) => error.message,
            'message',
            contains('интернету'),
          ),
        ),
      );
      final limited = FoodCatalog(
        request: (_) async => (status: 429, body: ''),
      );
      await expectLater(
        limited.search(FoodSource.usda, 'apple'),
        throwsA(
          isA<CatalogException>().having(
            (error) => error.message,
            'message',
            contains('лимит'),
          ),
        ),
      );
      final notFound = FoodCatalog(
        request: (uri) async => uri.host == 'world.openfoodfacts.org'
            ? (status: 404, body: '')
            : ok({'foods': []}),
      );
      expect(await notFound.findBarcode(offCode), isNull);
    },
  );
}
