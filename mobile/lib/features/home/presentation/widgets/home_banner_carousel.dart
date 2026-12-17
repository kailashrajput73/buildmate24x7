import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../../../core/config.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_radius.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../domain/models/home_models.dart';

/// Home promotional banner carousel. Shows the admin-managed banners from the
/// API home feed (same data the website uses), in their configured order.
///
/// Layout is the app's existing banner strip (the earlier Home screen's
/// `_BannerStrip`): 160 px tall, next banner peeking, rounded corners, picture
/// cropped to fill, title/subtitle over it, indicator dots below.
class HomeBannerCarousel extends StatefulWidget {
  const HomeBannerCarousel({
    super.key,
    required this.banners,
    this.onTap,
  });

  final List<HomePromoBanner> banners;
  final void Function(HomePromoBanner banner)? onTap;

  @override
  State<HomeBannerCarousel> createState() => _HomeBannerCarouselState();
}

class _HomeBannerCarouselState extends State<HomeBannerCarousel> {
  final _controller = PageController(viewportFraction: 0.92);
  int _index = 0;

  @override
  void didUpdateWidget(HomeBannerCarousel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_index >= widget.banners.length) _index = 0;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.banners.isEmpty) return const SizedBox.shrink();

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: 160,
          child: PageView.builder(
            controller: _controller,
            itemCount: widget.banners.length,
            onPageChanged: (i) => setState(() => _index = i),
            itemBuilder: (context, i) {
              final banner = widget.banners[i];
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: GestureDetector(
                  onTap: widget.onTap == null
                      ? null
                      : () => widget.onTap!(banner),
                  child: ClipRRect(
                    borderRadius: AppRadius.lgAll,
                    child: _BannerSlide(banner: banner),
                  ),
                ),
              );
            },
          ),
        ),
        if (widget.banners.length > 1) ...[
          const SizedBox(height: AppSpacing.space2),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var i = 0; i < widget.banners.length; i++)
                AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  width: i == _index ? 18 : 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: i == _index ? AppColors.primary : AppColors.divider,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

class _BannerSlide extends StatelessWidget {
  const _BannerSlide({required this.banner});

  final HomePromoBanner banner;

  @override
  Widget build(BuildContext context) {
    final subtitle = banner.subtitle;
    return Stack(
      fit: StackFit.expand,
      children: [
        // Brand gradient underneath: shows while the picture loads, or if it
        // can't be loaded.
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [Color(0xFF0B3E86), Color(0xFF1A63C7)],
            ),
          ),
        ),
        _BannerImage(url: banner.mobileImageUrl ?? banner.imageUrl),
        // Darker on the left so the white title stays readable on any picture.
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                Color(0xB3000000),
                Color(0x33000000),
                Color(0x00000000),
              ],
              stops: [0, 0.55, 1],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(AppSpacing.space4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (banner.title.isNotEmpty)
                SizedBox(
                  width: 220,
                  child: Text(
                    banner.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                      fontSize: 19,
                      height: 1.15,
                    ),
                  ),
                ),
              if (subtitle != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: SizedBox(
                    width: 220,
                    child: Text(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 12,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Banner picture without a grey placeholder box, so the gradient behind it
/// shows until the picture arrives.
class _BannerImage extends StatelessWidget {
  const _BannerImage({required this.url});

  final String url;

  @override
  Widget build(BuildContext context) {
    final u = AppConfig.imageUrl(url);
    if (u.isEmpty ||
        (Uri.tryParse(u)?.path.startsWith('/files/mock/') ?? false)) {
      return const SizedBox.shrink();
    }
    if (u.toLowerCase().endsWith('.svg')) {
      return SvgPicture.network(
        u,
        fit: BoxFit.cover,
        alignment: Alignment.centerRight,
        placeholderBuilder: (_) => const SizedBox.shrink(),
      );
    }
    return CachedNetworkImage(
      imageUrl: u,
      fit: BoxFit.cover,
      placeholder: (_, _) => const SizedBox.shrink(),
      errorWidget: (_, _, _) => const SizedBox.shrink(),
    );
  }
}
