import 'package:flutter/material.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../profile/presentation/widgets/public_profile_avatar.dart';

/// Muestra el detalle del interlocutor con contenido desplazable.
class ChatContactDialog extends StatelessWidget {
  const ChatContactDialog({
    super.key,
    required this.name,
    this.avatarUrl,
    this.subtitle,
    this.phone,
    this.onOpenWhatsApp,
  });

  final String name;
  final String? avatarUrl;
  final String? subtitle;
  final String? phone;
  final VoidCallback? onOpenWhatsApp;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return AlertDialog(
      alignment: Alignment.center,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      backgroundColor: AppColors.surface,
      semanticLabel: 'Información del contacto',
      scrollable: true,
      content: SizedBox(
        width: 320,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            PublicProfileAvatar(
              radius: 44,
              initial: name.trim().isEmpty ? 'A' : name.trim()[0],
              imageUrl: avatarUrl,
            ),
            const SizedBox(height: 12),
            Text(
              name,
              textAlign: TextAlign.center,
              style: textTheme.titleLarge,
            ),
            if (subtitle != null) ...[
              const SizedBox(height: 4),
              Text(
                subtitle!,
                textAlign: TextAlign.center,
                style: textTheme.bodyMedium?.copyWith(
                  color: AppColors.textSecondary,
                ),
              ),
            ],
            if (phone != null && phone!.isNotEmpty) ...[
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: onOpenWhatsApp,
                  icon: const Icon(Icons.chat_rounded),
                  label: Text('WhatsApp · $phone', textAlign: TextAlign.center),
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cerrar'),
        ),
      ],
    );
  }
}
