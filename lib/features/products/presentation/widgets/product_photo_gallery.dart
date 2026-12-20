import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/network/agro_image_source.dart';
import '../../../../core/widgets/skeleton_block.dart';

/// Galería de publicaciones con navegación horizontal y fotos sin recorte.
class ProductPhotoGallery extends StatefulWidget {
  const ProductPhotoGallery({super.key, required this.images, this.topAction});

  final List<String> images;
  final Widget? topAction;

  @override
  State<ProductPhotoGallery> createState() => _ProductPhotoGalleryState();
}

class _ProductPhotoGalleryState extends State<ProductPhotoGallery> {
  int _page = 0;

  @override
  void didUpdateWidget(ProductPhotoGallery oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!listEquals(oldWidget.images, widget.images)) _page = 0;
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final images = widget.images;
      final maxHeight = (MediaQuery.sizeOf(context).height * .36).clamp(
        160.0,
        images.isEmpty ? 160.0 : 300.0,
      );
      final height = (constraints.maxWidth * .67)
          .clamp(160.0, maxHeight)
          .toDouble();
      return ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: SizedBox(
          width: double.infinity,
          height: height,
          child: Stack(
            fit: StackFit.expand,
            children: [
              ColoredBox(
                color: AppColors.primarySurface,
                child: images.isEmpty
                    ? const Center(
                        child: Icon(
                          Icons.eco_outlined,
                          size: 72,
                          color: AppColors.primary,
                          semanticLabel: 'Publicación sin fotografías',
                        ),
                      )
                    : PageView.builder(
                        key: ValueKey(Object.hashAll(images)),
                        onPageChanged: (page) => setState(() => _page = page),
                        itemCount: images.length,
                        itemBuilder: (context, index) => Semantics(
                          image: true,
                          label: 'Fotografía ${index + 1} de ${images.length}',
                          child: CachedNetworkImage(
                            imageUrl: AgroImageSource.detail(
                              images[index],
                              AgroImageSource.pixels(
                                constraints.maxWidth,
                                MediaQuery.devicePixelRatioOf(context),
                              ),
                            ),
                            memCacheWidth: AgroImageSource.pixels(
                              constraints.maxWidth,
                              MediaQuery.devicePixelRatioOf(context),
                            ),
                            fit: BoxFit.contain,
                            placeholder: (_, _) => const SkeletonBlock(),
                            errorWidget: (_, _, _) => const Center(
                              child: Icon(
                                Icons.broken_image_outlined,
                                size: 48,
                                color: AppColors.textSecondary,
                                semanticLabel:
                                    'No se pudo cargar la fotografía',
                              ),
                            ),
                          ),
                        ),
                      ),
              ),
              if (widget.topAction case final action?)
                Positioned(top: 12, right: 12, child: action),
              if (images.length > 1)
                Positioned(
                  bottom: 12,
                  left: 0,
                  right: 0,
                  child: Center(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: AppColors.textPrimary.withValues(alpha: .62),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        child: Text(
                          '${_page + 1} / ${images.length}',
                          style: Theme.of(context).textTheme.labelSmall
                              ?.copyWith(color: AppColors.surface),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
    },
  );
}
