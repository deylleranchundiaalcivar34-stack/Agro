import '../../../../core/widgets/agro_feedback.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../data/models/agricultural_product.dart';

/// Lista explícita de datos públicos; nunca comparte saldos, IDs o contactos.
Uri? productWhatsAppUri(AgriculturalProduct product) {
  if (!product.isPublished || product.isOrganic) return null;
  return Uri.https('wa.me', '/', {
    'text': [
      'Mira este producto en AGRO+:',
      product.name,
      '${product.categoryName} · ${product.phaseName}',
      'Precio publicado: ${product.priceWithUnit}',
      if (product.harvestLabel != null)
        'Cosecha estimada: ${product.harvestLabel}',
      'Consulta disponibilidad y condiciones en AGRO+.',
    ].join('\n'),
  });
}

class ProductShareButton extends StatefulWidget {
  const ProductShareButton({super.key, required this.product});
  final AgriculturalProduct product;

  @override
  State<ProductShareButton> createState() => _ProductShareButtonState();
}

class _ProductShareButtonState extends State<ProductShareButton> {
  bool _opening = false;

  Future<void> _share() async {
    final uri = productWhatsAppUri(widget.product);
    if (_opening || uri == null) return;
    setState(() => _opening = true);
    try {
      if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
        throw StateError('No se pudo abrir WhatsApp');
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showAgroSnackBar(
          const SnackBar(
            content: Text('No se pudo abrir WhatsApp. Intenta nuevamente.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  @override
  Widget build(BuildContext context) =>
      productWhatsAppUri(widget.product) == null
      ? const SizedBox.shrink()
      : IconButton(
          tooltip: 'Compartir por WhatsApp',
          onPressed: _opening ? null : _share,
          icon: const Icon(Icons.share_outlined),
        );
}
