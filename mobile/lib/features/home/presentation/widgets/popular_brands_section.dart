import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_elevation.dart';
import '../../../../core/theme/app_radius.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../shared/widgets/brand_logo.dart';
import '../../domain/models/home_models.dart';
import 'home_section_header.dart';

class PopularBrandsSection extends StatelessWidget {
  const PopularBrandsSection({
    super.key,
    required this.brands,
    this.onViewAll,
  });

  final List<HomeBrand> brands;
  final VoidCallback? onViewAll;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.space4),
          child: HomeSectionHeader(
            title: 'Popular Brands',
            onViewAll: onViewAll,
          ),
        ),
        const SizedBox(height: AppSpacing.space3),
        SizedBox(
          height: BrandCard.tileSize,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.space4),
            itemCount: brands.length,
            separatorBuilder: (_, _) =>
                const SizedBox(width: AppSpacing.space3),
            itemBuilder: (context, index) => BrandCard(brand: brands[index]),
          ),
        ),
      ],
    );
  }
}

/// Brand tile. Uses the logo when available and initials otherwise.
class BrandCard extends StatelessWidget {
  const BrandCard({super.key, required this.brand});

  static const double tileSize = 96;

  final HomeBrand brand;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: brand.name,
      image: true,
      excludeSemantics: true,
      child: SizedBox(
        width: tileSize,
        height: tileSize,
        child: Material(
          color: AppColors.surface,
          elevation: AppElevation.level1,
          shadowColor: AppColors.shadow,
          shape: RoundedRectangleBorder(
            borderRadius: AppRadius.lgAll,
            side: const BorderSide(color: AppColors.divider),
          ),
          clipBehavior: Clip.antiAlias,
          child: Center(child: brand.logoAsset.isNotEmpty
              ? BrandLogo(logoAsset: brand.logoUrl ?? brand.logoAsset, abbreviation: brand.abbreviation, color: Color(brand.color), size: 72)
              : Text(brand.abbreviation, style: TextStyle(color: Color(brand.color), fontSize: 28, fontWeight: FontWeight.w800))),
        ),
      ),
    );
  }
}
