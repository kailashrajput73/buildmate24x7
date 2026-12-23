/// Type metadata returned by `/api/catalog/types` for an active category.
/// Keep this data separate from products so dashboard ordering and artwork
/// still reach mobile when a type has no products yet.
class ApiCatalogType {
  const ApiCatalogType({
    required this.id,
    required this.name,
    required this.sortOrder,
    this.imageUrl,
    this.subCategoryIds = const {},
  });

  final String id;
  final String name;
  final int sortOrder;
  final String? imageUrl;
  final Set<String> subCategoryIds;

  factory ApiCatalogType.fromJson(Map<String, dynamic> json) {
    final rawOrder = json['sortOrder'] ?? json['sort_order'];
    return ApiCatalogType(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? '').toString().trim(),
      sortOrder: rawOrder is num
          ? rawOrder.toInt()
          : int.tryParse(rawOrder?.toString() ?? '') ?? 0,
      imageUrl: _usableUrl(json['imageUrl'] ?? json['image_url']),
      subCategoryIds: {
        for (final id in json['subCategoryIds'] as List? ?? const [])
          if (id != null) id.toString(),
      },
    );
  }

  static String? _usableUrl(dynamic value) {
    final text = value?.toString().trim();
    return text == null || text.isEmpty ? null : text;
  }
}
