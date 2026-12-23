import 'dart:async';

import 'package:flutter/foundation.dart' hide Category;

import '../../features/catalog/data/mappers/catalog_api_mapper.dart';
import '../../features/catalog/data/models/api_catalog_product.dart';
import '../../features/catalog/data/models/api_catalog_type.dart';
import '../../features/catalog/data/repositories/catalog_repository.dart';
import '../network/api_client.dart';
import '../../features/catalog/domain/models/catalog_models.dart';
import '../../features/catalog/domain/models/category_module_kind.dart';
import '../../features/catalog/domain/models/pipes_fitting_catalog_models.dart';
import '../../features/home/domain/models/home_models.dart'
    show HomePromoBanner, HomeFeedBrand, HomeFeedProduct;
import '../network/api_config.dart';

/// API-backed catalog state with polling for every active catalog category.
/// Also powers Home categories, featured/popular products, category filters,
/// and the specialised Pipes & Fitting / Electrical screens.
class CatalogController extends ChangeNotifier {
  CatalogController({CatalogRepository? repository})
      : _repository = repository ?? CatalogRepository();

  final CatalogRepository _repository;

  Timer? _pollTimer;
  bool _disposed = false;
  bool _catalogRefreshInFlight = false;
  bool _catalogRefreshQueued = false;
  bool _isLoading = false;
  bool _isHomeLoading = false;
  bool _isPolling = false;
  String? _error;
  bool _useApi = false;
  List<ProductVariant> _apiVariants = const [];
  List<Category> _categories = const [];
  PipesFittingCatalog? _pipesFittingCatalog;
  PipesFittingCatalog? _electricalsCatalog;
  Map<String, PipesFittingCatalog> _categoryCatalogs = const {};
  Map<String, String> _pipeMaterialTypeImages = const {};
  String _apiSyncToken = '';

  bool get isLoading => _isLoading;
  bool get isHomeLoading => _isHomeLoading;

  /// True once the server has sent the active category list at least once.
  bool get categoriesLoaded => _categoriesLoaded;
  bool _categoriesLoaded = false;
  String? get error => _error;
  bool get isUsingApi => _useApi;
  bool get isPolling => _isPolling;
  bool get hasCatalogData => _apiVariants.isNotEmpty;

  /// Changes when API catalog content changes — use to reset UI filters.
  String get pipeCatalogFingerprint => _apiSyncToken;

  List<ProductVariant> get pipeVariants {
    if (!_useApi) return const [];
    final categoryId = _pipesCategoryId();
    if (categoryId == null) return const [];
    return _apiVariants
        .where((v) => v.categoryId == categoryId)
        .toList();
  }

  /// Live categories for Home / category grids.
  List<Category> get homeCategories => _categories;

  /// Hierarchical catalog for the Pipes & Fitting category screen.
  PipesFittingCatalog? get pipesFittingCatalog => _pipesFittingCatalog;

  /// Hierarchical catalog for the Electricals category screen.
  PipesFittingCatalog? get electricalsCatalog => _electricalsCatalog;

  PipesFittingCatalog? catalogFor(CategoryModuleKind module) {
    return module == CategoryModuleKind.electricals
        ? _electricalsCatalog
        : _pipesFittingCatalog;
  }

  /// Same category hierarchy for every active category, built from its live
  /// products and API type/subcategory values.
  PipesFittingCatalog? catalogForCategory(String categoryId) {
    if (categoryId == _pipesCategoryId()) return _pipesFittingCatalog;
    if (categoryId == _electricalCategoryId()) return _electricalsCatalog;
    return _categoryCatalogs[categoryId];
  }

  /// Type image URLs are not part of the ASP.NET Type DTO; product imagery is
  /// used as the existing tile fallback instead.
  Map<String, String> get pipeMaterialTypeImages => _pipeMaterialTypeImages;

  /// Resolved server URL for a pipes sidebar **Type** row.
  String? pipeTypeSidebarImageUrl(
    String typeName, {
    String? catalogFallbackUrl,
  }) {
    return CatalogApiMapper.typeSidebarImageUrl(
      typeName,
      _pipeMaterialTypeImages,
      catalogFallbackUrl: catalogFallbackUrl,
    );
  }

  /// Featured strip: highest discount first, then price.
  List<ProductVariant> get featuredVariants {
    final list = List<ProductVariant>.from(_apiVariants);
    list.sort((a, b) {
      final ad = a.discountRate ?? 0;
      final bd = b.discountRate ?? 0;
      final byDiscount = bd.compareTo(ad);
      if (byDiscount != 0) return byDiscount;
      return a.price.compareTo(b.price);
    });
    return list.take(12).toList();
  }

  /// Popular strip: in-stock first, then by name.
  List<ProductVariant> get popularVariants {
    final list = List<ProductVariant>.from(_apiVariants);
    list.sort((a, b) {
      final stockCmp = (b.inStock ? 1 : 0).compareTo(a.inStock ? 1 : 0);
      if (stockCmp != 0) return stockCmp;
      return a.productName.compareTo(b.productName);
    });
    return list.take(12).toList();
  }

  List<CatalogProduct> get featuredProducts =>
      featuredVariants.map(CatalogApiMapper.productFromVariant).toList();

  List<CatalogProduct> get popularProducts =>
      popularVariants.map(CatalogApiMapper.productFromVariant).toList();

  ProductVariant? variantById(String id) {
    for (final v in _apiVariants) {
      if (v.id == id) return v;
    }
    return null;
  }

  /// Product search for the global Search screen, done by the server with the
  /// same rules as the website (name, code/SKU, brand, type, sub-category,
  /// category …). Returns the matching product IDs, most relevant first.
  Future<List<String>> searchProductIds(String query) =>
      _repository.searchProductIds(query);

  Future<Map<String, dynamic>> fetchProductDetail(String productId) =>
      _repository.fetchProductDetail(productId);

  /// The loaded products for [ids], in that order (products the app can open).
  List<ProductVariant> variantsByIds(List<String> ids) {
    if (ids.isEmpty) return const [];
    final byId = {for (final v in _apiVariants) v.id: v};
    return [
      for (final id in ids)
        if (byId[id] != null) byId[id]!,
    ];
  }

  /// Category name matches for search results.
  List<Category> searchCategories(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return const [];
    return _categories
        .where((c) => c.name.toLowerCase().contains(q))
        .toList();
  }

  /// Variants for a product id (API productCode or variant id).
  /// Every loaded variant of [variant]'s product family, all brands: same category, same type and same family name
  /// (the brand is not part of the family — like the API's family grouping). A product without a family name
  /// stands alone. Always contains [variant] itself.
  List<ProductVariant> familyVariantsFor(ProductVariant variant) {
    String norm(String? v) =>
        (v ?? '').trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
    final family = norm(variant.familyName);
    final members = <ProductVariant>[];
    if (family.isNotEmpty) {
      final category = norm(variant.categoryName);
      final type = norm(variant.pipeType);
      members.addAll(_apiVariants.where(
        (v) =>
            norm(v.familyName) == family &&
            norm(v.categoryName) == category &&
            norm(v.pipeType) == type,
      ));
    }
    if (!members.any((v) => v.id == variant.id)) members.insert(0, variant);
    return members;
  }

  List<ProductVariant> variantsForProduct(String productId) {
    final byProduct =
        _apiVariants.where((v) => v.productId == productId).toList();
    if (byProduct.isNotEmpty) return byProduct;
    final single = variantById(productId);
    return single == null ? const [] : [single];
  }

  List<ProductVariant> pipeVariantsForSubCategory(String? subCategoryId) {
    final all = pipeVariants;
    if (subCategoryId == null) return all;
    return all.where((v) => v.subCategoryId == subCategoryId).toList();
  }

  Brand? brandById(String brandId) {
    return _brandsFromVariants().where((b) => b.id == brandId).firstOrNull;
  }

  List<Brand> brandsForPipeCategory() => catalogBrands;

  /// All brands derived from live catalog variants.
  List<Brand> get catalogBrands => _brandsFromVariants();

  Category? categoryById(String id) {
    for (final c in _categories) {
      if (c.id == id) return c;
    }
    return null;
  }

  String? _pipesCategoryId() {
    for (final c in _categories) {
      if (CatalogApiMapper.isPipesModuleCategory(c.name)) {
        return c.id;
      }
    }
    return null;
  }

  String? _electricalCategoryId() {
    for (final c in _categories) {
      if (CatalogApiMapper.isElectricalModuleCategory(c.name)) {
        return c.id;
      }
    }
    return null;
  }

  String? get pipesCategoryId => _pipesCategoryId();

  String? get electricalCategoryId => _electricalCategoryId();

  List<ProductVariant> variantsByBrand(String brandId) =>
      _apiVariants.where((v) => v.brandId == brandId).toList();

  List<ProductVariant> variantsForCategory(String categoryId) =>
      _apiVariants.where((v) => v.categoryId == categoryId).toList();

  List<ProductVariant> variantsForSubCategory(String subCategoryId) =>
      _apiVariants.where((v) => v.subCategoryId == subCategoryId).toList();

  CatalogProduct? productById(String id) {
    final direct = variantById(id);
    if (direct != null) return CatalogApiMapper.productFromVariant(direct);
    final group = variantsForProduct(id);
    if (group.isEmpty) return null;
    return CatalogApiMapper.productFromVariant(group.first);
  }

  ProductVariant? cheapestVariantFor(String productId) {
    final list = List<ProductVariant>.from(variantsForProduct(productId));
    if (list.isEmpty) return null;
    list.sort((a, b) => a.price.compareTo(b.price));
    return list.first;
  }

  List<SubCategory> subCategoriesFor(String categoryId) {
    final subs = categoryById(categoryId)?.subCategories ?? const <SubCategory>[];
    final counts = <String, int>{};
    for (final v in variantsForCategory(categoryId)) {
      counts[v.subCategoryId] = (counts[v.subCategoryId] ?? 0) + 1;
    }
    return [
      for (final sub in subs)
        SubCategory(
          id: sub.id,
          categoryId: categoryId,
          name: sub.name,
          imageUrl: sub.imageUrl,
          productCount: counts[sub.id] ?? 0,
        ),
    ];
  }

  List<Brand> brandsForCategory(String categoryId) {
    final ids = variantsForCategory(categoryId).map((v) => v.brandId).toSet();
    return catalogBrands.where((b) => ids.contains(b.id)).toList();
  }

  List<CatalogProduct> productsForCategory(String categoryId) =>
      _distinctProducts(variantsForCategory(categoryId));

  List<CatalogProduct> get allCatalogProducts =>
      _distinctProducts(_apiVariants);

  List<CatalogProduct> filterCatalogProducts({
    required List<CatalogProduct> source,
    String? subCategoryId,
    String? brandId,
    String? size,
    String? material,
    Map<String, String> attributes = const {},
    ProductSort sort = ProductSort.popularity,
  }) {
    var list = List<CatalogProduct>.from(source);
    if (subCategoryId != null && subCategoryId.isNotEmpty) {
      list = list.where((p) => p.subCategoryId == subCategoryId).toList();
    }
    if (size != null && size.isNotEmpty) {
      final needle = size.toLowerCase();
      list = list.where((p) {
        final specSize = (p.specifications['Size'] ?? '').toLowerCase();
        return specSize.contains(needle) ||
            p.specSummary.toLowerCase().contains(needle);
      }).toList();
    }
    if (material != null && material.isNotEmpty) {
      final needle = material.toLowerCase();
      list = list.where((p) {
        final m = (p.specifications['Material'] ?? '').toLowerCase();
        return m.contains(needle);
      }).toList();
    }
    for (final entry in attributes.entries) {
      final expected = entry.value.trim().toLowerCase();
      if (expected.isEmpty) continue;
      list = list.where((product) {
        final actual = product.specifications.entries
            .where((spec) => spec.key.toLowerCase() == entry.key.toLowerCase())
            .map((spec) => spec.value.trim().toLowerCase())
            .firstOrNull;
        return actual == expected;
      }).toList();
    }
    if (brandId != null && brandId.isNotEmpty) {
      list = list.where((p) {
        return variantsForProduct(p.id).any((v) => v.brandId == brandId);
      }).toList();
    }

    switch (sort) {
      case ProductSort.popularity:
        list.sort((a, b) {
          final pa = (a.isPopular ? 2 : 0) + (a.isFeatured ? 1 : 0);
          final pb = (b.isPopular ? 2 : 0) + (b.isFeatured ? 1 : 0);
          if (pb != pa) return pb.compareTo(pa);
          return a.name.compareTo(b.name);
        });
      case ProductSort.priceLowHigh:
        list.sort((a, b) => a.basePrice.compareTo(b.basePrice));
      case ProductSort.priceHighLow:
        list.sort((a, b) => b.basePrice.compareTo(a.basePrice));
      case ProductSort.newest:
        break;
      case ProductSort.brandAz:
        list.sort((a, b) {
          final va = cheapestVariantFor(a.id);
          final vb = cheapestVariantFor(b.id);
          return (va?.brandName ?? '').compareTo(vb?.brandName ?? '');
        });
    }
    return list;
  }

  List<String> sizeOptionsForCategory(String categoryId) {
    final values = <String>{};
    for (final v in variantsForCategory(categoryId)) {
      final size = v.specifications['Size']?.trim() ?? '';
      if (size.isNotEmpty) values.add(size);
    }
    final sorted = values.toList()..sort();
    return sorted;
  }

  List<String> attributeOptionsForCategory(
    String categoryId,
    String attributeKey,
  ) {
    final values = <String>{};
    for (final v in variantsForCategory(categoryId)) {
      final value = v.specifications[attributeKey]?.trim() ?? '';
      if (value.isNotEmpty) values.add(value);
    }
    final sorted = values.toList()..sort();
    return sorted;
  }

  /// Attribute labels available for this category from the API payloads.
  /// Labels are data-driven, so newly populated product fields are filterable
  /// without adding another app-specific field constant.
  List<String> attributeNamesForCategory(String categoryId) {
    const excluded = {'sku', 'product group', 'variant', 'brand'};
    final names = <String>{};
    for (final variant in variantsForCategory(categoryId)) {
      for (final entry in variant.specifications.entries) {
        final name = entry.key.trim();
        if (name.isNotEmpty && !excluded.contains(name.toLowerCase())) {
          names.add(name);
        }
      }
    }
    return names.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
  }

  List<CatalogProduct> compatibleProductsFor(
    CatalogProduct product, {
    String? sizeFilter,
  }) {
    var list = allCatalogProducts
        .where((p) => p.categoryId == product.categoryId && p.id != product.id)
        .toList();
    final size = sizeFilter?.trim();
    if (size != null && size.isNotEmpty) {
      final needle = size.toLowerCase();
      list = list.where((p) {
        final specSize = (p.specifications['Size'] ?? '').toLowerCase();
        final summary = p.specSummary.toLowerCase();
        final name = p.name.toLowerCase();
        return specSize.contains(needle) ||
            summary.contains(needle) ||
            name.contains(needle);
      }).toList();
    }
    return list.take(12).toList();
  }

  /// Discounted products surfaced as promotional offers.
  List<Offer> get catalogOffers {
    final discounted = _apiVariants
        .where((v) => (v.discountRate ?? 0) > 0)
        .toList();
    discounted.sort(
      (a, b) => (b.discountRate ?? 0).compareTo(a.discountRate ?? 0),
    );
    return discounted.take(24).map((v) {
      final pct = ((v.discountRate ?? 0) * 100).round();
      return Offer(
        id: v.id,
        title: v.productName,
        description: '${v.brandName} · ${v.displayName}',
        discountText: '$pct% OFF',
        validUntil: '',
        productIds: [v.id],
      );
    }).toList();
  }

  Offer? offerById(String offerId) {
    for (final o in catalogOffers) {
      if (o.id == offerId) return o;
    }
    return null;
  }

  List<CatalogProduct> _distinctProducts(List<ProductVariant> variants) {
    final byKey = <String, ProductVariant>{};
    for (final v in variants) {
      final key = v.productId;
      final existing = byKey[key];
      if (existing == null || v.price < existing.price) {
        byKey[key] = v;
      }
    }
    return byKey.values.map(CatalogApiMapper.productFromVariant).toList();
  }

  List<HomePromoBanner> _homeBanners = const [];
  List<HomeFeedBrand> _homeBrands = const [];
  List<HomeFeedProduct> _homeSections = const [];

  /// Promotional banners for the Home carousel (from the API home feed).
  List<HomePromoBanner> get homeBanners => _homeBanners.isNotEmpty
      ? _homeBanners
      : const [HomePromoBanner(
          id: 'mobile-home-default',
          title: 'BuildMate 24x7',
          subtitle: 'Everything you need for your next project',
          imageUrl: '',
        )];
  List<HomeFeedBrand> get homeBrands => _homeBrands;
  List<HomeFeedProduct> get homeSections => _homeSections;

  Future<void> _loadHomeBanners() async {
    try {
      final feed = await _repository.fetchHomeFeed();
      if (_disposed) return;
      _homeBanners = feed.banners;
      _homeBrands = feed.brands;
      _homeSections = feed.sections;
      notifyListeners();
    } catch (_) {
      // Keep the last banners we had; the rest of Home is unaffected.
    }
  }

  /// Loads categories + catalog once for Home, then starts polling.
  Future<void> refreshHomeCatalog({bool showLoading = true}) async {
    if (_disposed) return;
    unawaited(_loadHomeBanners());
    if (showLoading) {
      _isHomeLoading = true;
      notifyListeners();
    }

    try {
      await _refreshCatalogFromServer(showPipeLoading: false);
    } finally {
      if (!_disposed && showLoading) {
        _isHomeLoading = false;
        notifyListeners();
      }
    }

    await startPipeCatalogSync();
  }

  /// Initial load + starts polling (idempotent).
  Future<void> startPipeCatalogSync() async {
    if (_isPolling) return;
    _isPolling = true;
    if (_apiVariants.isEmpty) {
      await refreshPipeCatalog(showLoading: true);
    }
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(
      ApiConfig.catalogPollInterval,
      (_) => refreshPipeCatalog(showLoading: false),
    );
  }

  void stopPipeCatalogSync() {
    _pollTimer?.cancel();
    _pollTimer = null;
    _isPolling = false;
  }

  Future<void> refreshPipeCatalog({bool showLoading = false}) async {
    await _refreshCatalogFromServer(showPipeLoading: showLoading);
  }

  bool _hasCachedCatalog() {
    return _pipesFittingCatalog != null ||
        _electricalsCatalog != null ||
        _apiVariants.isNotEmpty;
  }

  void _recordCatalogFetchFailure(Object error) {
    if (!_hasCachedCatalog()) {
      _error = error.toString();
      if (_apiVariants.isEmpty && _categories.isEmpty) {
        _useApi = false;
      }
      return;
    }
    // Keep showing the last good server catalog; do not flip to mock or error UI.
    _useApi = true;
  }

  /// Single-flight catalog fetch used by Home, Pipes/Electricals, and polling.
  Future<void> _refreshCatalogFromServer({required bool showPipeLoading}) async {
    if (_disposed) return;
    if (_catalogRefreshInFlight) {
      _catalogRefreshQueued = true;
      return;
    }
    _catalogRefreshInFlight = true;

    if (showPipeLoading) {
      _isLoading = true;
      notifyListeners();
    }

    try {
      final categoriesFuture = _repository.fetchCategories();
      List<Category> categories = _categories;
      var categoriesFromServer = false;
      try {
        categories = await categoriesFuture;
        categoriesFromServer = true;
        _categoriesLoaded = true;
        if (!_disposed) {
          // The server list is the truth, even when it shrinks or is empty:
          // a category switched off in the dashboard must disappear here too.
          if (!_sameCategories(_categories, categories)) {
            _categories = categories;
            notifyListeners();
          }
        }
      } catch (_) {
        // Offline: keep the last list the server sent (never a built-in one).
      }

      if (categoriesFromServer) _dropInactiveCatalogs();

      final snapshot = await _repository.fetchCatalogSkus(
        categories: categories,
      );
      if (_disposed) return;

      final changed = await _applyCatalogItems(
        snapshot.products,
        typesByCategory: snapshot.typesByCategory,
        categories: categories,
        authoritative: categoriesFromServer,
      );

      if (_hasCachedCatalog()) {
        _error = null;
      }
      if (changed || _categories.isNotEmpty) {
        notifyListeners();
      }
    } catch (e) {
      if (_disposed) return;
      _recordCatalogFetchFailure(e);
      notifyListeners();
    } finally {
      _catalogRefreshInFlight = false;
      if (!_disposed && showPipeLoading) {
        _isLoading = false;
        notifyListeners();
      }
      if (_catalogRefreshQueued && !_disposed) {
        _catalogRefreshQueued = false;
        await _refreshCatalogFromServer(showPipeLoading: false);
      }
    }
  }

  Future<Map<String, String>> _loadPipeMaterialImages() async {
    return const {};
  }

  static bool _sameCategories(List<Category> a, List<Category> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].id != b[i].id ||
          a[i].name != b[i].name ||
          a[i].imageUrl != b[i].imageUrl ||
          a[i].itemCount != b[i].itemCount) {
        return false;
      }
    }
    return true;
  }

  /// Removes products from categories no longer active on the server and clears
  /// the specialised module trees when their category is switched off.
  void _dropInactiveCatalogs() {
    var dropped = false;
    final activeCategoryIds = _categories.map((category) => category.id).toSet();
    final activeCategoryCatalogs = Map<String, PipesFittingCatalog>.fromEntries(
      _categoryCatalogs.entries.where((entry) => activeCategoryIds.contains(entry.key)),
    );
    if (activeCategoryCatalogs.length != _categoryCatalogs.length) {
      _categoryCatalogs = activeCategoryCatalogs;
      dropped = true;
    }
    final activeVariants = _apiVariants
        .where((variant) => activeCategoryIds.contains(variant.categoryId))
        .toList();
    if (activeVariants.length != _apiVariants.length) {
      _apiVariants = activeVariants;
      dropped = true;
    }
    if (_pipesCategoryId() == null && _pipesFittingCatalog != null) {
      _pipesFittingCatalog = null;
      _apiVariants = _apiVariants
          .where((v) => v.categoryId != _pipesCategoryId())
          .toList();
      dropped = true;
    }
    if (_electricalCategoryId() == null && _electricalsCatalog != null) {
      _electricalsCatalog = null;
      _apiVariants = _apiVariants
          .where((v) => v.categoryId != _electricalCategoryId())
          .toList();
      dropped = true;
    }
    if (dropped) {
      _apiSyncToken = '';
      notifyListeners();
    }
  }

  /// Returns true when variants/tree changed.
  ///
  /// [authoritative]: the category list came from the server just now, so an
  /// empty tree means "nothing to show" rather than "keep the old copy".
  Future<bool> _applyCatalogItems(
    List<ApiCatalogProduct> items, {
    Map<String, List<ApiCatalogType>> typesByCategory = const {},
    List<Category> categories = const [],
    bool authoritative = false,
  }) async {
    if (categories.isNotEmpty || authoritative) {
      _categories = categories;
    }

    final activeItems = items
        .where((item) => item.isActive && item.id.isNotEmpty)
        .toList();
    final pipesCategoryId = _pipesCategoryId() ?? '';
    final electricalCategoryId = _electricalCategoryId() ?? '';

    List<ApiCatalogProduct> categoryItemsFor(String categoryId) {
      final category = categoryById(categoryId);
      if (category == null) return const [];
      return activeItems.where((item) {
        return item.categoryId == categoryId ||
            item.category.toLowerCase() == category.name.toLowerCase();
      }).toList();
    }

    final pipeItems = categoryItemsFor(pipesCategoryId);
    final electricalItems = categoryItemsFor(electricalCategoryId);

    final materialImages = await _loadPipeMaterialImages();
    final materialImagesChanged =
        !_materialImageMapsEqual(_pipeMaterialTypeImages, materialImages);
    _pipeMaterialTypeImages = materialImages;

    var pipeVariants = CatalogApiMapper.toVariants(
      pipeItems,
      categoryId: pipesCategoryId,
      alreadyFiltered: true,
    );
    var electricalVariants = CatalogApiMapper.toVariants(
      electricalItems,
      categoryId: electricalCategoryId,
      alreadyFiltered: true,
    );

    var nextPipeTree = CatalogApiMapper.toPipesFittingCatalog(
      pipeItems,
      materialImagesByName: materialImages,
      configuredTypes: typesByCategory[pipesCategoryId] ?? const [],
      configuredSubCategories: categoryById(pipesCategoryId)?.subCategories ?? const [],
      pipesOnly: false,
    );
    var nextElectricalTree = CatalogApiMapper.toElectricalsCatalog(
      electricalItems,
      materialImagesByName: materialImages,
      configuredTypes: typesByCategory[electricalCategoryId] ?? const [],
      configuredSubCategories: categoryById(electricalCategoryId)?.subCategories ?? const [],
    );

    final nextCategoryCatalogs = <String, PipesFittingCatalog>{};
    final itemsForCategory = <String, List<ApiCatalogProduct>>{};
    for (final category in _categories) {
      final categoryItems = categoryItemsFor(category.id);
      itemsForCategory[category.id] = categoryItems;
      if (category.id == pipesCategoryId ||
          category.id == electricalCategoryId) continue;
      nextCategoryCatalogs[category.id] =
          CatalogApiMapper.toPipesFittingCatalog(
        categoryItems,
        categoryLabel: category.name,
        configuredTypes: typesByCategory[category.id] ?? const [],
        configuredSubCategories: category.subCategories,
        pipesOnly: false,
      );
    }

    if (!authoritative &&
        nextPipeTree.types.isEmpty &&
        (_pipesFittingCatalog?.types.isNotEmpty ?? false)) {
      nextPipeTree = _pipesFittingCatalog!;
      pipeVariants = _apiVariants
          .where((v) => v.categoryId == pipesCategoryId)
          .toList();
    }
    if (!authoritative &&
        nextElectricalTree.types.isEmpty &&
        (_electricalsCatalog?.types.isNotEmpty ?? false)) {
      nextElectricalTree = _electricalsCatalog!;
      electricalVariants = _apiVariants
          .where((v) => v.categoryId == electricalCategoryId)
          .toList();
    }

    final otherVariants = _categories
        .where((category) =>
            category.id != pipesCategoryId &&
            category.id != electricalCategoryId)
        .expand((category) => CatalogApiMapper.toVariants(
              itemsForCategory[category.id] ?? const [],
              categoryId: category.id,
              alreadyFiltered: true,
            ))
        .toList();
    final nextVariants = [...otherVariants, ...pipeVariants, ...electricalVariants];

    if (!authoritative && nextVariants.isEmpty && _apiVariants.isNotEmpty) {
      return false;
    }

    final productToken = items.map((e) => e.syncFingerprint).join('|');
    final typeToken = typesByCategory.entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    final nextToken = [
      productToken,
      for (final category in _categories)
        for (final sub in category.subCategories)
          '${category.id}:${sub.id}:${sub.name}:${sub.imageUrl}',
      for (final entry in typeToken)
        '${entry.key}:${entry.value.map((type) => '${type.id},${type.name},${type.sortOrder},${type.imageUrl},${type.subCategoryIds.join(",")}').join(';')}',
    ].join('||');

    if (nextToken == _apiSyncToken && _apiVariants.isNotEmpty) {
      _categoryCatalogs = nextCategoryCatalogs;
      if (materialImagesChanged) {
        _pipesFittingCatalog = nextPipeTree;
        _electricalsCatalog = nextElectricalTree;
        return true;
      }
      return false;
    }

    final hadCatalogBeforeApply = _hasCachedCatalog();

    _apiSyncToken = nextToken;
    _apiVariants = nextVariants;
    _pipesFittingCatalog = nextPipeTree;
    _electricalsCatalog = nextElectricalTree;
    _categoryCatalogs = nextCategoryCatalogs;
    _useApi = nextVariants.isNotEmpty;
    if (nextVariants.isEmpty && !hadCatalogBeforeApply) {
      _error = 'No products available from server';
    }
    return true;
  }

  bool _materialImageMapsEqual(
    Map<String, String> a,
    Map<String, String> b,
  ) {
    if (a.length != b.length) return false;
    for (final entry in a.entries) {
      if (b[entry.key] != entry.value) return false;
    }
    return true;
  }

  List<Brand> _brandsFromVariants() {
    // Some catalog rows use a name-derived ID instead of the API brand ID.
    final logosById = <String, String>{};
    final logosByName = <String, String>{};
    for (final brand in _homeBrands) {
      final logo = brand.logoUrl?.trim();
      if (logo == null || logo.isEmpty) continue;
      logosById[brand.id] = logo;
      logosByName[brand.name.trim().toLowerCase()] = logo;
    }
    final map = <String, Brand>{};
    for (final variant in _apiVariants) {
      map.putIfAbsent(
        variant.brandId,
        () => Brand(
          id: variant.brandId,
          name: variant.brandName,
          abbreviation: _abbreviation(variant.brandName),
          color: 0xFF1565C0,
          productCount: 0,
        ),
      );
    }
    for (final brand in map.values.toList()) {
      final count = _apiVariants.where((v) => v.brandId == brand.id).length;
      map[brand.id] = Brand(
        id: brand.id,
        name: brand.name,
        abbreviation: brand.abbreviation,
        color: brand.color,
        productCount: count,
        logoAsset: logosById[brand.id] ??
            logosByName[brand.name.trim().toLowerCase()] ??
            '',
      );
    }
    return map.values.toList()..sort((a, b) => a.name.compareTo(b.name));
  }

  String _abbreviation(String name) {
    final parts = name.trim().split(RegExp(r'\s+'));
    if (parts.isEmpty) return '?';
    if (parts.length == 1) {
      return parts.first.length >= 2
          ? parts.first.substring(0, 2).toUpperCase()
          : parts.first.toUpperCase();
    }
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }

  @override
  void dispose() {
    _disposed = true;
    stopPipeCatalogSync();
    _repository.dispose();
    super.dispose();
  }
}

extension<T> on Iterable<T> {
  T? get firstOrNull {
    final iterator = this.iterator;
    if (!iterator.moveNext()) return null;
    return iterator.current;
  }
}
