import 'package:flutter/material.dart';
import 'package:url_launcher/link.dart';

import '../../../../core/constants/app_colors.dart';

class MapAttribution extends StatelessWidget {
  const MapAttribution({super.key});
  @override
  Widget build(BuildContext context) => Link(
    uri: Uri.https('www.openstreetmap.org', '/copyright'),
    builder: (context, followLink) => Material(
      color: AppColors.surface.withValues(alpha: .92),
      borderRadius: BorderRadius.circular(4),
      child: InkWell(
        onTap: followLink,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: Text(
            '© OpenStreetMap',
            style: Theme.of(context).textTheme.labelSmall
                ?.copyWith(color: AppColors.textPrimary),
          ),
        ),
      ),
    ),
  );
}
