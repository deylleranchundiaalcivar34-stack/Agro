import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/widgets/agro_ui.dart';
import '../../data/models/agricultural_product.dart';
import '../../data/models/commercial_guidance.dart';
import '../../data/models/phase_proposal.dart';
import '../viewmodels/products_viewmodel.dart';

/// Consulta voluntaria; no genera llamadas Gemini al abrir ni al evaluar una fase.
class CommercialGuidancePanel extends StatefulWidget {
  const CommercialGuidancePanel({super.key, required this.product});
  final AgriculturalProduct product;
  @override
  State<CommercialGuidancePanel> createState() =>
      _CommercialGuidancePanelState();
}

class _CommercialGuidancePanelState extends State<CommercialGuidancePanel> {
  CommercialGuidance? _data;
  String? _error;
  bool _busy = false;
  int _version = 0;
  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(CommercialGuidancePanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.product != widget.product) _load();
  }

  Future<void> _load() async {
    final version = ++_version;
    setState(() {
      _data = null;
      _error = null;
      _busy = true;
    });
    try {
      final data = await context.read<ProductsViewModel>().commercialGuidance(
        widget.product.id,
      );
      if (mounted && version == _version) setState(() => _data = data);
    } catch (_) {
      if (mounted && version == _version) {
        setState(() => _error = 'No se pudo consultar la revisión.');
      }
    } finally {
      if (mounted && version == _version) setState(() => _busy = false);
    }
  }

  Future<void> _recommend() async {
    if (_busy) return;
    final version = _version;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final data = await context
          .read<ProductsViewModel>()
          .requestCommercialGuidance(widget.product.id);
      if (mounted && version == _version) setState(() => _data = data);
    } catch (e) {
      if (mounted && version == _version) {
        setState(
          () => _error = e is FunctionException && e.status == 429
              ? 'Cuota de Gemini alcanzada. Intenta más tarde.'
              : 'No se pudo obtener la orientación. Puedes reintentar.',
        );
      }
    } finally {
      if (mounted && version == _version) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    // Compatibilidad mientras la migración nueva no esté instalada.
    if (data == null && _error == null) return const SizedBox.shrink();
    return AgroPanel(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: ExpansionTile(
        dense: true,
        tilePadding: EdgeInsets.zero,
        shape: const Border(),
        collapsedShape: const Border(),
        leading: Icon(
          data?.remaining == 3 || data?.remaining == 1
              ? Icons.notifications_active_outlined
              : Icons.event_outlined,
          color: AppColors.primary,
        ),
        title: const Text('Revisión comercial'),
        subtitle: Text(
          data == null
              ? _error!
              : '${data.phase} · ${data.countdown}'
                    '${data.reviewDate == null ? '' : ' · ${formatPhaseDateEs(data.reviewDate!)}'}',
        ),
        children: [
          if (data != null) ...[
            Text(data.action),
            const Text(
              'No es una fecha de caducidad. Gemini orienta; tú decides.',
            ),
            for (final text in data.recommendations)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text('• $text'),
              ),
          ],
          if (_error != null && data != null) Text(_error!),
          TextButton.icon(
            onPressed: _busy
                ? null
                : data == null
                ? _load
                : _recommend,
            icon: const Icon(Icons.auto_awesome_outlined, size: 18),
            label: Text(
              _busy
                  ? 'Consultando…'
                  : data == null
                  ? 'Reintentar'
                  : data.recommendations.isEmpty
                  ? 'Consultar Gemini'
                  : 'Actualizar orientación',
            ),
          ),
        ],
      ),
    );
  }
}
