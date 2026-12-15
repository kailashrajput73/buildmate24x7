import '../../domain/models/catalog_models.dart';

typedef CatalogJson = Map<String, dynamic>;

/// Dynamic product detail contract shared with the storefront API.
class ApiProductDetail {
  const ApiProductDetail({
    required this.id,
    required this.code,
    required this.name,
    required this.brandId,
    required this.brandName,
    required this.categoryId,
    required this.categoryName,
    required this.unit,
    required this.price,
    required this.mrp,
    required this.inStock,
    required this.variantAxes,
    required this.specifications,
    this.description,
    this.subCategoryId,
    this.subCategoryName,
    this.imageUrl,
    this.family,
    this.variantLabel,
    this.maxOrderQty,
  });

  final String id;
  final String code;
  final String name;
  final String brandId;
  final String brandName;
  final String categoryId;
  final String categoryName;
  final String unit;
  final double price;
  final double mrp;
  final bool inStock;
  final List<ApiVariantAxis> variantAxes;
  final Map<String, String> specifications;
  final String? description;
  final String? subCategoryId;
  final String? subCategoryName;
  final String? imageUrl;
  final String? family;
  final String? variantLabel;
  final int? maxOrderQty;

  factory ApiProductDetail.fromJson(CatalogJson json) {
    final catalog = _map(json['catalog']);
    final specs = <String, String>{};
    final rawSpecs = json['specs'];
    if (rawSpecs is List) {
      for (final raw in rawSpecs.whereType<Map>()) {
        final name = _text(raw['name']);
        final value = _text(raw['value']);
        if (name != null && value != null) specs[name] = value;
      }
    } else if (rawSpecs is Map) {
      rawSpecs.forEach((key, value) {
        final name = _text(key);
        final text = _text(value);
        if (name != null && text != null) specs[name] = text;
      });
    }

    final axes = (json['variantAxes'] as List? ?? const [])
        .whereType<Map>()
        .map((axis) => ApiVariantAxis.fromJson(Map<String, dynamic>.from(axis)))
        .where((axis) => axis.choices.isNotEmpty)
        .toList();
    if (axes.isEmpty) {
      final variantChoices = (json['variants'] as List? ?? const [])
          .whereType<Map>()
          .map((row) {
            final variant = Map<String, dynamic>.from(row);
            return ApiVariantChoice(
              value: _text(variant['label']) ??
                  _text(variant['code']) ??
                  _text(variant['id']) ??
                  '',
              productId: _text(variant['id']) ?? '',
              selected: _text(variant['id']) == _text(json['id']),
              inStock: variant['inStock'] == true,
            );
          })
          .where((choice) => choice.value.isNotEmpty && choice.productId.isNotEmpty)
          .toList();
      if (variantChoices.length > 1) {
        axes.add(ApiVariantAxis(name: 'Size', choices: variantChoices));
      }
    }
    final axisNames = axes.map((axis) => axis.name.toLowerCase()).toSet();
    specs.removeWhere((key, _) => axisNames.contains(key.toLowerCase()));

    const hiddenCatalogFields = {
      'typeid', 'familyid', 'familyimageurl', 'typeimageurl', 'imageurl',
      'productfamily', 'sizedimension',
      'sizenormalized', 'sizevalue', 'sizeunit', 'lengthvalue',
      'lengthunit', 'lengthnormalized', 'boxdiscounttype',
      'boxdiscountvalue',
    };
    for (final entry in catalog.entries) {
      final key = entry.key.toString().trim();
      final value = _text(entry.value);
      if (key.isEmpty || value == null) continue;
      final normalized = key.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '').toLowerCase();
      if (hiddenCatalogFields.contains(normalized)) continue;
      final label = switch (normalized) {
        'typename' => 'Type',
        'productfamily' => 'Product Family',
        'currentrating' => 'Current Rating',
        'packmrp' => 'MRP per Pack',
        'boxprice' => 'Box Price',
        _ => key.replaceAllMapped(RegExp(r'([a-z0-9])([A-Z])'), (m) => '${m[1]} ${m[2]}').replaceAll('_', ' '),
      };
      if (!axisNames.contains(label.toLowerCase())) specs.putIfAbsent(label, () => value);
    }

    final images = json['imageUrls'] as List? ?? const [];
    final firstImage = images.isEmpty ? null : _text(images.first);
    return ApiProductDetail(
      id: _text(json['id']) ?? '',
      code: _text(json['code']) ?? '',
      name: _text(json['name']) ?? '',
      brandId: _text(json['brandId']) ?? '',
      brandName: _text(json['brandName']) ?? '',
      categoryId: _text(json['categoryId']) ?? '',
      categoryName: _text(json['categoryName']) ?? '',
      unit: _text(json['unit']) ?? 'pcs',
      price: _number(json['price']) ?? _number(json['listPrice']) ?? 0,
      mrp: _number(json['mrp']) ?? 0,
      inStock: json['inStock'] == true,
      variantAxes: axes,
      specifications: specs,
      description: _text(json['description']),
      subCategoryId: _text(json['subCategoryId']),
      subCategoryName: _text(json['subCategoryName']),
      imageUrl: firstImage ?? _text(catalog['imageUrl']),
      family: _text(json['family']),
      variantLabel: _text(json['variantLabel']),
      maxOrderQty: _number(json['maxOrderQty'])?.toInt(),
    );
  }

  ProductVariant toVariant() => ProductVariant(
        id: id,
        productId: code.isEmpty ? id : code,
        productName: name,
        sku: code.isEmpty ? id : code,
        brandId: brandId,
        brandName: brandName,
        categoryId: categoryId,
        categoryName: categoryName,
        subCategoryId: subCategoryId ?? '',
        subCategoryName: subCategoryName ?? 'Other',
        description: family ?? description ?? name,
        price: price,
        unit: unit,
        icon: 'plumbing',
        rating: 0,
        reviewCount: 0,
        stockStatus: inStock ? StockStatus.inStock : StockStatus.outOfStock,
        specifications: specifications,
        imageUrl: imageUrl,
        mrp: mrp,
      );
}

class ApiVariantAxis {
  const ApiVariantAxis({required this.name, required this.choices});
  final String name;
  final List<ApiVariantChoice> choices;

  factory ApiVariantAxis.fromJson(CatalogJson json) => ApiVariantAxis(
        name: _text(json['name']) ?? '',
        choices: (json['choices'] as List? ?? const [])
            .whereType<Map>()
            .map((choice) => ApiVariantChoice.fromJson(Map<String, dynamic>.from(choice)))
            .where((choice) => choice.value.isNotEmpty && choice.productId.isNotEmpty)
            .toList(),
      );
}

class ApiVariantChoice {
  const ApiVariantChoice({
    required this.value,
    required this.productId,
    required this.selected,
    required this.inStock,
  });
  final String value;
  final String productId;
  final bool selected;
  final bool inStock;

  factory ApiVariantChoice.fromJson(CatalogJson json) => ApiVariantChoice(
        value: _text(json['value']) ?? '',
        productId: _text(json['productId']) ?? '',
        selected: json['selected'] == true,
        inStock: json['inStock'] == true,
      );
}

CatalogJson _map(dynamic value) => value is Map ? Map<String, dynamic>.from(value) : <String, dynamic>{};

String? _text(dynamic value) {
  if (value == null) return null;
  final text = value.toString().trim();
  return text.isEmpty ? null : text;
}

double? _number(dynamic value) {
  if (value is num) return value.toDouble();
  return double.tryParse(value?.toString() ?? '');
}
