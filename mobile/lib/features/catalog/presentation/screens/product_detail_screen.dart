import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/routes/app_routes.dart';
import '../../../../core/state/cart_controller.dart';
import '../../../../core/state/catalog_controller.dart';
import '../../../../core/state/recently_viewed_controller.dart';
import '../../../../core/state/wishlist_controller.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_radius.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../shared/widgets/catalog_widgets.dart';
import '../../../../shared/widgets/category_image.dart';
import '../../../../shared/widgets/delivery_pin_sheet.dart';
import '../../../../core/state/delivery_controller.dart';
import '../../data/mappers/catalog_api_mapper.dart';
import '../../data/models/api_product_detail.dart';
import '../../domain/models/catalog_models.dart';
import '../widgets/pdp_configurator_chips.dart';

class ProductDetailScreen extends StatefulWidget {
  const ProductDetailScreen({
    super.key,
    required this.productId,
    this.initialVariantId,
  });

  final String productId;
  final String? initialVariantId;

  @override
  State<ProductDetailScreen> createState() => _ProductDetailScreenState();
}

class _ProductDetailScreenState extends State<ProductDetailScreen> {
  int _qty = 1;
  String? _selectedVariantId;
  bool _recorded = false;
  String? _systemSizeFilter;
  ApiProductDetail? _apiDetail;
  bool _detailLoading = false;

  @override
  void initState() {
    super.initState();
    _selectedVariantId = widget.initialVariantId;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final catalog = context.read<CatalogController>();
      if (!catalog.hasCatalogData) {
        catalog.refreshHomeCatalog(showLoading: false);
      }
      _loadInitialDetail(catalog);
    });
  }

  Future<void> _loadInitialDetail(CatalogController catalog) async {
    if (widget.initialVariantId != null) {
      await _loadApiDetail(widget.initialVariantId!);
      return;
    }
    if (!catalog.hasCatalogData) {
      await catalog.refreshHomeCatalog(showLoading: false);
    }
    if (!mounted) return;
    final matches = catalog.variantsForProduct(widget.productId);
    final targetId = widget.initialVariantId ??
        (matches.isNotEmpty ? matches.first.id : null) ??
        catalog.variantById(widget.productId)?.id;
    if (targetId != null) await _loadApiDetail(targetId);
  }

  Future<void> _loadApiDetail(String productId) async {
    if (int.tryParse(productId) == null) return;
    setState(() => _detailLoading = true);
    try {
      final json = await context.read<CatalogController>().fetchProductDetail(productId);
      if (!mounted) return;
      final detail = ApiProductDetail.fromJson(json);
      setState(() {
        _apiDetail = detail;
        _selectedVariantId = detail.id;
        _qty = 1;
        _recorded = false;
        _detailLoading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _detailLoading = false);
    }
  }

  Future<void> _selectApiChoice(String productId) async {
    if (_apiDetail?.id == productId || _detailLoading) return;
    await _loadApiDetail(productId);
  }

  Widget _buildVariantAxisButtons(
    ApiVariantAxis axis,
    ThemeData theme,
  ) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.space4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            axis.name,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: AppSpacing.space2),
          LayoutBuilder(
            builder: (context, constraints) {
              const columns = 4;
              const gap = AppSpacing.space2;
              final itemWidth =
                  (constraints.maxWidth - gap * (columns - 1)) / columns;
              return Wrap(
                spacing: gap,
                runSpacing: gap,
                children: [
                  for (final choice in axis.choices)
                    SizedBox(
                      width: itemWidth,
                      child: FilterPillChip(
                        label: choice.value,
                        subtitle: choice.inStock ? null : 'Out of stock',
                        selected: choice.selected,
                        enabled: !_detailLoading,
                        expand: true,
                        onTap: () => _selectApiChoice(choice.productId),
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildVariantAxisDropdown(
    ApiVariantAxis axis,
    ThemeData theme,
  ) {
    final selected = axis.choices
        .where((choice) => choice.selected)
        .firstOrNull;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.space4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            axis.name,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: AppSpacing.space2),
          DropdownButtonFormField<String>(
            value: selected?.productId,
            isExpanded: true,
            decoration: InputDecoration(
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.space3,
                vertical: AppSpacing.space3,
              ),
              border: OutlineInputBorder(
                borderRadius: AppRadius.smAll,
                borderSide: const BorderSide(color: AppColors.outlineVariant),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: AppRadius.smAll,
                borderSide: const BorderSide(color: AppColors.outlineVariant),
              ),
            ),
            items: [
              for (final choice in axis.choices)
                DropdownMenuItem<String>(
                  value: choice.productId,
                  child: Text(
                    choice.inStock ? choice.value : '${choice.value} · Out of stock',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: _detailLoading
                ? null
                : (productId) {
                    if (productId != null) _selectApiChoice(productId);
                  },
          ),
        ],
      ),
    );
  }

  List<ProductVariant> _resolveVariants(CatalogController catalog) {
    final byProduct = catalog.variantsForProduct(widget.productId);
    if (byProduct.isNotEmpty) return byProduct;

    final initialId = widget.initialVariantId;
    if (initialId != null) {
      final byId = catalog.variantById(initialId);
      if (byId != null) {
        final group = catalog.variantsForProduct(byId.productId);
        return group.isNotEmpty ? group : [byId];
      }
    }
    return const [];
  }

  CatalogProduct? _resolveProduct(
    CatalogController catalog,
    List<ProductVariant> variants,
  ) {
    if (variants.isEmpty) return null;
    ProductVariant? preferred;
    if (_selectedVariantId != null) {
      for (final v in variants) {
        if (v.id == _selectedVariantId) {
          preferred = v;
          break;
        }
      }
    }
    return CatalogApiMapper.productFromVariant(preferred ?? variants.first);
  }

  ProductVariant? _selectedFrom(List<ProductVariant> variants) {
    if (variants.isEmpty) return null;
    if (_selectedVariantId != null) {
      for (final v in variants) {
        if (v.id == _selectedVariantId) return v;
      }
    }
    // Live API products are often single-variant — auto-select.
    if (variants.length == 1) return variants.first;
    return null;
  }

  void _recordView(ProductVariant variant) {
    if (_recorded) return;
    _recorded = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.read<RecentlyViewedController>().add(variant);
    });
  }

  Future<void> _openSystemFilter(
    CatalogController catalog,
    CatalogProduct product,
  ) async {
    final sizes = catalog.sizeOptionsForCategory(product.categoryId);
    if (sizes.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No size filters available for this category'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    final selected = await showModalBottomSheet<String?>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.xl)),
      ),
      builder: (context) {
        final maxHeight = MediaQuery.of(context).size.height * 0.55;
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxHeight),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.space4,
                    AppSpacing.space4,
                    AppSpacing.space4,
                    AppSpacing.space2,
                  ),
                  child: Text(
                    'Filter System (Size)',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                const Divider(height: 1),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      ListTile(
                        title: const Text('All sizes'),
                        trailing: _systemSizeFilter == null
                            ? const Icon(
                                Icons.check_rounded,
                                color: AppColors.primary,
                              )
                            : null,
                        onTap: () => Navigator.pop(context, ''),
                      ),
                      for (final size in sizes)
                        ListTile(
                          title: Text(size),
                          trailing: _systemSizeFilter == size
                              ? const Icon(
                                  Icons.check_rounded,
                                  color: AppColors.primary,
                                )
                              : null,
                          onTap: () => Navigator.pop(context, size),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );

    if (!mounted || selected == null) return;
    setState(() {
      _systemSizeFilter = selected.isEmpty ? null : selected;
    });
  }

  @override
  Widget build(BuildContext context) {
    final catalog = context.watch<CatalogController>();
    final variants = _resolveVariants(catalog);
    final apiVariant = _apiDetail?.toVariant();
    final product = apiVariant == null
        ? _resolveProduct(catalog, variants)
        : CatalogApiMapper.productFromVariant(apiVariant);

    if (product == null || (variants.isEmpty && apiVariant == null)) {
      return Scaffold(
        appBar: AppBar(title: const Text('Product')),
        body: Center(
          child: Text(
            _detailLoading || catalog.isLoading || catalog.isHomeLoading
                ? 'Loading product…'
                : 'Product not found',
          ),
        ),
      );
    }

    final selected = apiVariant ?? _selectedFrom(variants);
    if (selected != null) _recordView(selected);
    final theme = Theme.of(context);
    final wishlist = context.watch<WishlistController>();
    final cart = context.watch<CartController>();
    final deliveryBlocked = context.watch<DeliveryController>().blocked;
    final compatible = catalog.compatibleProductsFor(
      product,
      sizeFilter: _systemSizeFilter,
    );
    final allAxes = _apiDetail?.variantAxes ?? const <ApiVariantAxis>[];
    final optionAxes = allAxes
        .where((axis) => axis.name.toLowerCase() != 'brand')
        .toList()
      ..sort((a, b) {
        const order = [
          'module',
          'color',
          'series',
          'current rating',
          'class',
          'size',
          'length',
        ];
        final aIndex = order.indexOf(a.name.toLowerCase());
        final bIndex = order.indexOf(b.name.toLowerCase());
        return (aIndex < 0 ? order.length : aIndex).compareTo(
          bIndex < 0 ? order.length : bIndex,
        );
      });
    final buttonAxes = [
      ...allAxes.where((axis) => axis.name.toLowerCase() == 'brand'),
      ...optionAxes.take(3),
    ];
    final dropdownAxes = optionAxes.skip(3);

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        title: Text(product.name, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          if (selected != null)
            IconButton(
              onPressed: () => wishlist.toggle(selected),
              icon: Icon(
                wishlist.contains(selected.id)
                    ? Icons.favorite_rounded
                    : Icons.favorite_border_rounded,
                color: wishlist.contains(selected.id) ? AppColors.error : null,
              ),
            ),
          IconButton(
            onPressed: () => Navigator.of(context).pushNamed(AppRoutes.cart),
            icon: Badge(
              isLabelVisible: cart.totalQuantity > 0,
              label: Text('${cart.totalQuantity}'),
              child: const Icon(Icons.shopping_cart_outlined),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.space4),
        children: [
          _ProductHeroImage(
            imageUrl: selected?.imageUrl ?? product.imageUrl,
            borderRadius: AppRadius.lgAll,
          ),
          const SizedBox(height: AppSpacing.space4),
          Text(
            product.categoryName,
            style: theme.textTheme.labelMedium?.copyWith(
              color: AppColors.primary,
              fontWeight: FontWeight.w700,
            ),
          ),
          Text(product.name, style: theme.textTheme.headlineSmall),
          Text(
            '${product.subCategoryName} · SKU ${product.sku}',
            style: theme.textTheme.bodySmall?.copyWith(color: AppColors.outline),
          ),
          if (product.specSummary.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.space2),
            Text(product.specSummary, style: theme.textTheme.bodyMedium),
          ],
          const SizedBox(height: AppSpacing.space4),
          if (_apiDetail != null) ...[
            for (final axis in buttonAxes)
              _buildVariantAxisButtons(axis, theme),
            for (final axis in dropdownAxes)
              _buildVariantAxisDropdown(axis, theme),
            if (_detailLoading) const LinearProgressIndicator(),
          ],
          if (_apiDetail == null) ...[
            Text('Select brand', style: theme.textTheme.titleMedium),
            const SizedBox(height: AppSpacing.space2),
            ...variants.map((v) {
              final isSelected = selected?.id == v.id;
              return Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.space2),
                child: Material(
                  color: isSelected
                      ? AppColors.primaryContainer
                      : AppColors.surface,
                  borderRadius: AppRadius.lgAll,
                  child: InkWell(
                    borderRadius: AppRadius.lgAll,
                    onTap: () {
                      setState(() {
                        _selectedVariantId = v.id;
                        _qty = v.minimumOrderQuantity;
                        _recorded = false;
                      });
                      _recordView(v);
                    },
                    child: Padding(
                      padding: const EdgeInsets.all(AppSpacing.space3),
                      child: Row(
                        children: [
                          Icon(
                            isSelected
                                ? Icons.radio_button_checked
                                : Icons.radio_button_off,
                            color: AppColors.primary,
                            size: 20,
                          ),
                          const SizedBox(width: AppSpacing.space3),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(v.brandName, style: theme.textTheme.titleSmall),
                                Text(
                                  v.specSummary,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodySmall,
                                ),
                              ],
                            ),
                          ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                v.priceWithUnit,
                                style: theme.textTheme.titleSmall?.copyWith(
                                  color: AppColors.primary,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              StockStatusChip(inStock: v.inStock),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            }),
          ],
          if (selected == null) ...[
            const SizedBox(height: AppSpacing.space3),
            Text(
              'Choose a brand to view details, set quantity, and add to cart.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: AppColors.outline,
              ),
            ),
          ] else ...[
            const SizedBox(height: AppSpacing.space4),
            Row(
              children: [
                ...List.generate(5, (i) {
                  final filled = i < selected.rating.round();
                  return Icon(
                    Icons.star_rounded,
                    size: 18,
                    color: filled
                        ? AppColors.secondary
                        : AppColors.outlineVariant,
                  );
                }),
                const SizedBox(width: AppSpacing.space2),
                Text(
                  '${selected.rating} (${selected.reviewCount})',
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.space3),
            Text(
              selected.priceWithUnit,
              style: theme.textTheme.headlineSmall?.copyWith(
                color: AppColors.primary,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: AppSpacing.space2),
            Text(selected.description, style: theme.textTheme.bodyMedium),
            const SizedBox(height: AppSpacing.space4),
            Text('Specifications', style: theme.textTheme.titleMedium),
            const SizedBox(height: AppSpacing.space2),
            ...selected.specifications.entries.map(
              (e) => Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.space1),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 110,
                      child: Text(
                        e.key,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: AppColors.outline,
                        ),
                      ),
                    ),
                    Expanded(
                      child: Text(e.value, style: theme.textTheme.bodyMedium),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.space4),
            Text(
              'Minimum order: ${selected.minimumOrderQuantity} ${selected.unit}',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: AppSpacing.space3),
            Row(
              children: [
                Text('Quantity', style: theme.textTheme.titleSmall),
                const Spacer(),
                IconButton(
                  onPressed: _qty > selected.minimumOrderQuantity
                      ? () => setState(() => _qty--)
                      : null,
                  icon: const Icon(Icons.remove_circle_outline),
                ),
                Text('$_qty', style: theme.textTheme.titleMedium),
                IconButton(
                  onPressed: selected.inStock
                      ? () => setState(() => _qty++)
                      : null,
                  icon: const Icon(Icons.add_circle_outline),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.space4),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: selected.inStock && !deliveryBlocked
                        ? () {
                            if (!ensureDeliverable(context)) return;
                            cart.addVariant(selected, quantity: _qty);
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  '${selected.displayName} added to cart',
                                ),
                                behavior: SnackBarBehavior.floating,
                              ),
                            );
                          }
                        : null,
                    child: const Text('Add to Cart'),
                  ),
                ),
                const SizedBox(width: AppSpacing.space3),
                Expanded(
                  child: FilledButton(
                    onPressed: deliveryBlocked ? null : () {
                      if (!ensureDeliverable(context)) return;
                      if (selected.inStock &&
                          cart.quantityOf(selected.id) == 0) {
                        cart.addVariant(selected, quantity: _qty);
                      }
                      Navigator.of(context).pushNamed(AppRoutes.cart);
                    },
                    child: const Text('Get Quote'),
                  ),
                ),
              ],
            ),
            const DeliveryBlockedNote(),
          ],
          const SizedBox(height: AppSpacing.space6),
          Row(
            children: [
              Expanded(
                child: Text('Complete System', style: theme.textTheme.titleMedium),
              ),
              TextButton.icon(
                onPressed: () => _openSystemFilter(catalog, product),
                icon: const Icon(Icons.tune_rounded, size: 18),
                label: Text(
                  _systemSizeFilter == null
                      ? 'Filter System'
                      : _systemSizeFilter!,
                ),
              ),
            ],
          ),
          Text(
            'Compatible products for building a complete system. The main product above stays unchanged.',
            style: theme.textTheme.bodySmall?.copyWith(color: AppColors.outline),
          ),
          const SizedBox(height: AppSpacing.space3),
          if (compatible.isEmpty)
            Text(
              'No compatible products found for this filter.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: AppColors.outline,
              ),
            )
          else
            _CompatibleProductGrid(
              products: compatible.take(12).toList(),
              onOpen: (item) {
                Navigator.of(context).pushNamed(
                  AppRoutes.productDetail,
                  arguments: ProductDetailArgs(productId: item.id),
                );
              },
            ),
          const SizedBox(height: AppSpacing.space8),
        ],
      ),
    );
  }
}

/// Grid matching the website's "Related products" section
/// (storefront ProductView `Related`): 2 columns on phones, 3 columns from
/// 600 px wide, 8 px gaps. Cards in the same row share one height.
class _CompatibleProductGrid extends StatelessWidget {
  const _CompatibleProductGrid({
    required this.products,
    required this.onOpen,
  });

  final List<CatalogProduct> products;
  final void Function(CatalogProduct product) onOpen;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= 600 ? 3 : 2;
        const gap = AppSpacing.space2;
        final cardWidth =
            (constraints.maxWidth - gap * (columns - 1)) / columns;

        return Column(
          children: [
            for (var start = 0; start < products.length; start += columns)
              Padding(
                padding: EdgeInsets.only(
                  bottom: start + columns < products.length ? gap : 0,
                ),
                child: IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var i = start; i < start + columns; i++) ...[
                        if (i > start) const SizedBox(width: gap),
                        SizedBox(
                          width: cardWidth,
                          child: i < products.length
                              ? _CompatibleProductTile(
                                  product: products[i],
                                  imageSize: cardWidth - AppSpacing.space2 * 2 - 2,
                                  onOpen: () => onOpen(products[i]),
                                )
                              : null,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// Displays the full product image at its own aspect ratio, capped to the
/// visible screen area so tall source images cannot push details off screen.
class _ProductHeroImage extends StatefulWidget {
  const _ProductHeroImage({required this.imageUrl, required this.borderRadius});

  final String? imageUrl;
  final BorderRadius borderRadius;

  @override
  State<_ProductHeroImage> createState() => _ProductHeroImageState();
}

class _ProductHeroImageState extends State<_ProductHeroImage> {
  ImageStream? _imageStream;
  ImageStreamListener? _imageListener;
  String? _resolvedUrl;
  double? _aspectRatio;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _observeImage();
  }

  @override
  void didUpdateWidget(covariant _ProductHeroImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.imageUrl != widget.imageUrl) {
      _removeImageListener();
      _resolvedUrl = null;
      _aspectRatio = null;
      _observeImage();
    }
  }

  void _observeImage() {
    final url = CatalogApiMapper.resolveImageUrl(widget.imageUrl);
    if (url == _resolvedUrl && _imageStream != null) return;
    _removeImageListener();
    _resolvedUrl = url;
    if (url == null || url.isEmpty) return;

    final stream = NetworkImage(url).resolve(
      createLocalImageConfiguration(context),
    );
    final listener = ImageStreamListener((info, _) {
      if (!mounted || _resolvedUrl != url || info.image.height == 0) return;
      final ratio = info.image.width / info.image.height;
      if (_aspectRatio == ratio) return;
      setState(() => _aspectRatio = ratio);
    });
    _imageStream = stream;
    _imageListener = listener;
    stream.addListener(listener);
  }

  void _removeImageListener() {
    final stream = _imageStream;
    final listener = _imageListener;
    if (stream != null && listener != null) stream.removeListener(listener);
    _imageStream = null;
    _imageListener = null;
  }

  @override
  void dispose() {
    _removeImageListener();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final url = CatalogApiMapper.resolveImageUrl(widget.imageUrl);
    return LayoutBuilder(
      builder: (context, constraints) {
        final maxHeight =
            (MediaQuery.sizeOf(context).height * 0.45).clamp(120.0, 420.0);
        final naturalHeight = _aspectRatio != null && _aspectRatio! > 0
            ? constraints.maxWidth / _aspectRatio!
            : 180.0;
        final height = naturalHeight.clamp(1.0, maxHeight).toDouble();
        return ClipRRect(
          borderRadius: widget.borderRadius,
          child: SizedBox(
            width: constraints.maxWidth,
            height: height,
            child: url == null || url.isEmpty
                ? const SizedBox.shrink()
                : Image.network(
                    url,
                    fit: BoxFit.contain,
                    alignment: Alignment.center,
                    errorBuilder: (context, error, stackTrace) =>
                        const SizedBox.shrink(),
                    loadingBuilder: (context, child, loadingProgress) =>
                        loadingProgress == null
                            ? child
                            : const SizedBox.shrink(),
                  ),
          ),
        );
      },
    );
  }
}

/// Card styled like the website's `RelatedCard`: 1 px divider border,
/// 12 px radius, 8 px padding, square contained image, bold price and a
/// 2-line name. Brand, size and the Add button are kept from the app.
class _CompatibleProductTile extends StatelessWidget {
  const _CompatibleProductTile({
    required this.product,
    required this.imageSize,
    required this.onOpen,
  });

  final CatalogProduct product;
  final double imageSize;
  final VoidCallback onOpen;

  Future<void> _add(BuildContext context) async {
    final variant = await showBrandPicker(context, product: product);
    if (variant == null || !context.mounted) return;
    if (!variant.inStock) return;
    if (!ensureDeliverable(context)) return;
    context.read<CartController>().addVariant(variant);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('${variant.displayName} added to cart'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final catalog = context.watch<CatalogController>();
    final from = catalog.cheapestVariantFor(product.id);
    final brandName = from?.brandName ?? product.subCategoryName;
    final size = product.specifications['Size'] ?? product.specSummary;

    return Material(
      color: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: AppRadius.mdAll,
        side: const BorderSide(color: AppColors.divider),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.space2),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  color: AppColors.surfaceContainer,
                  borderRadius: AppRadius.smAll,
                ),
                child: CategoryImage(
                  imageAsset: product.imageAsset,
                  imageUrl: product.imageUrl,
                  fallbackIcon: product.icon,
                  fallbackIconColor: AppColors.primary,
                  fallbackBackground: AppColors.surfaceContainer,
                  width: imageSize,
                  height: imageSize,
                  borderRadius: AppRadius.smAll,
                  fit: BoxFit.contain,
                ),
              ),
              const SizedBox(height: AppSpacing.space1),
              Text(
                brandName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: AppColors.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: AppSpacing.space1),
              Text(
                from?.priceWithUnit ?? product.priceWithUnit,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: AppSpacing.space1),
              Text(
                product.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: AppColors.onSurfaceVariant,
                ),
              ),
              if (size.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.space1),
                Text(
                  size,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: AppColors.outline,
                  ),
                ),
              ],
              const Spacer(),
              const SizedBox(height: AppSpacing.space2),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton(
                  onPressed: () => _add(context),
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    minimumSize: const Size(0, AppSpacing.space8),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: const Text('Add'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
