import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/network/agro_image_source.dart';
import '../../../../core/widgets/skeleton_block.dart';

/// Galería de publicaciones con navegación horizontal y fotos sin recorte.
class ProductPhotoGallery extends StatelessWidget {
  const ProductPhotoGallery({super.key, required this.images, this.topAction});

  final List<String> images;
  final Widget? topAction;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final height = (constraints.maxWidth * .72)
          .clamp(250.0, 360.0)
          .toDouble();
      return ClipRRect(
        borderRadius: BorderRadius.circular(24),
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
              if (topAction case final action?)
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
                          '${images.length} fotos · desliza para ver',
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
