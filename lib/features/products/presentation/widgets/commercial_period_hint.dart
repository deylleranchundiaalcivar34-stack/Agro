import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../data/models/commercial_period_preview.dart';
import '../../data/models/phase_proposal.dart';
import '../viewmodels/products_viewmodel.dart';

/// Una línea de calendario y su aclaración, sin agregar campos al formulario.
class CommercialPeriodHint extends StatefulWidget {
  const CommercialPeriodHint({
    super.key,
    required this.categoryId,
    this.referenceId,
    required this.presale,
    this.estimatedHarvest,
  });

  final int? categoryId;
  final int? referenceId;
  final bool presale;
  final DateTime? estimatedHarvest;

  @override
  State<CommercialPeriodHint> createState() => _CommercialPeriodHintState();
}

class _CommercialPeriodHintState extends State<CommercialPeriodHint> {
  Future<CommercialPeriodPreview?>? _request;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(CommercialPeriodHint oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.categoryId != widget.categoryId ||
        oldWidget.referenceId != widget.referenceId) {
      _load();
    }
  }

  void _load() {
    final category = widget.categoryId;
    _request = category == null
        ? null
        : context.read<ProductsViewModel>().previewCommercialPeriod(
            category,
            referenceId: widget.referenceId,
          );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.categoryId == null) return const SizedBox.shrink();
    return FutureBuilder<CommercialPeriodPreview?>(
      // Descartar también los datos de la selección anterior mientras carga.
      key: ValueKey((widget.categoryId, widget.referenceId)),
      future: _request,
      builder: (context, snapshot) {
        final policy = snapshot.data;
        final days = policy?.directSaleDays;
        final entry = widget.presale ? widget.estimatedHarvest : policy?.today;
        final review = policy?.reviewDate(entry);
        final text = snapshot.connectionState == ConnectionState.waiting
            ? 'Consultando plazo comercial…'
            : policy == null
            ? 'Plazo comercial pendiente de consultar.'
            : days == null
            ? 'Sin plazo comercial configurado.'
            : 'Venta directa: $days días'
                  '${policy.alternativeChannelsDays == null ? '' : ' · Alternativos: ${policy.alternativeChannelsDays} días'}'
                  '${review == null ? '' : '\nRevisión estimada: ${formatPhaseDateEs(review)}'}';
        return Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            '$text\nLa revisión requiere tu confirmación. No indica caducidad.'
            '${widget.presale ? ' El conteo inicia al pasar a Venta directa.' : ''}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        );
      },
    );
  }
}
