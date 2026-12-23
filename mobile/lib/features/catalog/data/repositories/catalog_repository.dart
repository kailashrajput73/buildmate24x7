import 'package:flutter/foundation.dart' hide Category;

import '../../../../core/network/api_client.dart';
import '../../../home/domain/models/home_models.dart'
    show HomePromoBanner, HomeFeedBrand, HomeFeedProduct;
import '../../domain/models/catalog_models.dart';
import '../mappers/catalog_api_mapper.dart';
import '../models/api_catalog_type.dart';
import '../models/api_catalog_product.dart';

class CatalogSkuSnapshot {
  const CatalogSkuSnapshot({
    required this.products,
    required this.typesByCategory,
  });

  final List<ApiCatalogProduct> products;
  final Map<String, List<ApiCatalogType>> typesByCategory;
}

class HomeFeedSnapshot {
  const HomeFeedSnapshot({required this.banners, required this.brands, required this.sections});
  final List<HomePromoBanner> banners;
  final List<HomeFeedBrand> brands;
  final List<HomeFeedProduct> sections;
}

class _CategoryCatalogRows {
  const _CategoryCatalogRows({
    required this.products,
    required this.typesByCategory,
  });

  final List<ApiCatalogProduct> products;
  final Map<String, List<ApiCatalogType>> typesByCategory;
}

class CatalogRepository {
  CatalogRepository({ApiClient? apiClient})
      : _apiClient = apiClient ?? ApiClient();

  final ApiClient _apiClient;

  /// The ASP.NET API returns a direct category array; only active categories
  /// are included by the backend.
  Future<List<Category>> fetchCategories({bool activeOnly = true}) async {
    final rows = _asList(await _apiClient.getJson('/catalog/categories'));
    return rows
        .map((row) => CatalogApiMapper.categoryFromJson(row))
        .where((category) => category.id.isNotEmpty && category.name.isNotEmpty)
        .toList();
  }

  /// Active app banners from the home feed, in the admin's sort order
  /// (the API filters by placement, active flag and start/end dates).
  Future<List<HomePromoBanner>> fetchHomeBanners() async {
    return (await fetchHomeFeed()).banners;
  }

  Future<HomeFeedSnapshot> fetchHomeFeed() async {
    final feed = _asMap(await _apiClient.getJson('/catalog/home'));
    return HomeFeedSnapshot(
      banners: _asList(feed?['banners']).map(HomePromoBanner.fromJson)
          .where((b) => b.title.isNotEmpty || b.imageUrl.isNotEmpty).toList(),
      brands: _asList(feed?['brands']).map(HomeFeedBrand.fromJson)
          .where((b) => b.id.isNotEmpty && b.name.isNotEmpty).toList(),
      sections: _asList(feed?['sections']).map(HomeFeedProduct.fromJson).toList(),
    );
  }

  /// ProductType DTOs are a direct array with numeric IDs and category IDs.
  Future<List<ApiCatalogType>> fetchProductTypes({
    required String categoryId,
  }) async {
    final rows = _asList(
      await _apiClient.getJson(
        '/catalog/types',
        queryParameters: {'categoryId': categoryId},
      ),
    );
    return rows
        .map(ApiCatalogType.fromJson)
        .where((type) => type.id.isNotEmpty && type.name.isNotEmpty)
        .toList();
  }

  /// Loads products from every active category. Category names are data, so
  /// adding a category in the dashboard must not require an app release.
  Future<CatalogSkuSnapshot> fetchCatalogSkus({
    List<Category> categories = const [],
  }) async {
    final sourceCategories = categories.isEmpty
        ? await fetchCategories()
        : categories;
    final results = await Future.wait(
      sourceCategories.map(_fetchCategoryProducts),
    );
    final byId = <String, ApiCatalogProduct>{};
    final typesByCategory = <String, List<ApiCatalogType>>{};
    for (final products in results) {
      for (final product in products.products) {
        if (product.id.isNotEmpty) byId[product.id] = product;
      }
      typesByCategory.addAll(products.typesByCategory);
    }
    return CatalogSkuSnapshot(
      products: byId.values.toList(),
      typesByCategory: typesByCategory,
    );
  }

  /// Same public detail contract used by the storefront, including dynamic
  /// `variantAxes`, specs, images, pricing and category-specific catalog data.
  Future<Map<String, dynamic>> fetchProductDetail(String productId) async {
    final response = await _apiClient.getJson('/catalog/products/$productId');
    if (response is Map) return Map<String, dynamic>.from(response);
    throw ApiException('Expected a product detail object from the catalogue API');
  }

  Future<_CategoryCatalogRows> _fetchCategoryProducts(
    Category category,
  ) async {
    final categoryId = category.id;
    final responses = await Future.wait([
      _fetchCategoryItems(categoryId),
      fetchProductTypes(categoryId: categoryId),
    ]);

    final details = responses[0] as List<Map<String, dynamic>>;
    final types = responses[1] as List<ApiCatalogType>;
    final typesById = {for (final type in types) type.id: type};

    final products = details.map((detail) {
      final merged = Map<String, dynamic>.from(detail);
      merged.putIfAbsent('categoryId', () => int.tryParse(categoryId));
      merged.putIfAbsent('categoryName', () => category.name);
      merged.putIfAbsent('category', () => category.name);

      final catalog = Map<String, dynamic>.from(
        (merged['catalog'] as Map?)?.cast<String, dynamic>() ?? const {},
      );
      final typeId = _string(catalog['typeId'] ?? merged['typeId']);
      if (_string(catalog['typeId']).isEmpty && typeId.isNotEmpty) {
        catalog['typeId'] = typeId;
      }
      final type = typesById[typeId];
      if (_string(catalog['typeName']).isEmpty && type != null) {
        catalog['typeName'] = type.name;
      }
      if (type?.imageUrl != null) {
        catalog['typeImageUrl'] = type!.imageUrl;
      }
      merged['catalog'] = catalog;

      return ApiCatalogProduct.fromJson(merged);
    }).toList();
    return _CategoryCatalogRows(
      products: products,
      typesByCategory: {categoryId: types},
    );
  }

  /// Product search on the server — the same search the website uses
  /// (`GET /catalog/products?q=…`): the matching product IDs, most relevant
  /// first. Upper/lower case and extra spaces don't matter.
  Future<List<String>> searchProductIds(String query, {int maxResults = 400}) async {
    final term = query.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (term.isEmpty) return const [];
    const pageSize = 200; // ASP.NET PageRequest accepts at most 200.
    final ids = <String>[];
    var page = 1;
    while (ids.length < maxResults) {
      final response = await _apiClient.getJson(
        '/catalog/products',
        queryParameters: {'q': term, 'page': '$page', 'pageSize': '$pageSize'},
      );
      final rows = _asList(response);
      final total = _int(_asMap(response)?['total']) ?? rows.length;
      for (final row in rows) {
        final id = _string(row['id']);
        if (id.isNotEmpty) ids.add(id);
      }
      if (rows.length < pageSize || ids.length >= total) break;
      page++;
    }
    return ids;
  }

  Future<List<Map<String, dynamic>>> _fetchCategoryItems(
    String categoryId,
  ) async {
    final response = await _apiClient.getJson(
      '/catalog/categories/$categoryId/items',
    );
    return _asList(response);
  }

  static List<Map<String, dynamic>> _asList(dynamic response) {
    dynamic value = response;
    if (value is Map) {
      value = value['items'] ?? value['data'] ?? value;
    }
    if (value is! List) {
      throw ApiException('Expected a JSON array from the catalogue API');
    }
    return value
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
  }

  static Map<String, dynamic>? _asMap(dynamic response) {
    if (response is Map) return Map<String, dynamic>.from(response);
    return null;
  }

  static String _string(dynamic value) => value?.toString().trim() ?? '';

  static int? _int(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse(_string(value));
  }

  void dispose() => _apiClient.dispose();
}
