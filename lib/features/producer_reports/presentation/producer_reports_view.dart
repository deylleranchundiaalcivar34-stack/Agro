import '../../../core/constants/agro_icons.dart';
import '../../../core/widgets/agro_feedback.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_routes.dart';
import '../../../core/network/supabase_service.dart';
import '../../../core/router/navigation.dart';
import '../../../core/widgets/agro_expansion_tile.dart';
import '../../../core/widgets/agro_select_field.dart';
import '../../../core/widgets/skeleton_block.dart';
import '../../admin/data/models/admin_statistics.dart';
import '../../admin/data/services/admin_report_encoder.dart';
import '../../admin/data/services/admin_report_files.dart';
import '../../admin/presentation/widgets/admin_statistics_chart.dart';
import '../../admin/presentation/widgets/admin_statistics_controls.dart';
import '../../auth/presentation/viewmodels/auth_viewmodel.dart';
import '../../profile/presentation/widgets/profile_subpage.dart';
import '../data/producer_report.dart';
import '../data/producer_reports_service.dart';
import 'producer_reports_viewmodel.dart';

class ProducerReportsView extends StatefulWidget {
  const ProducerReportsView({super.key, required this.owner, this.model});
  final String owner;
  final ProducerReportsViewModel? model;
  @override
  State<ProducerReportsView> createState() => _ProducerReportsViewState();
}

class _ProducerReportsViewState extends State<ProducerReportsView> {
  late final model =
      widget.model ??
      ProducerReportsViewModel(
        ProducerReportsService(SupabaseService()),
        widget.owner,
      );
  bool _exporting = false;
  int _section = 0, _inventoryPage = 0;
  AdminReportFormat _format = AdminReportFormat.xlsx;

  @override
  void initState() {
    super.initState();
    final auth = context.read<AuthViewModel>();
    if (auth.currentUser?.id == widget.owner &&
        auth.selectedRole == UserRole.producer &&
        !auth.isAdminProducerMode) {
      model.load();
    }
  }

  @override
  void dispose() {
    if (widget.model == null) model.dispose();
    super.dispose();
  }

  Future<void> _export(ProducerReport data) async {
    if (_exporting || model.loading) return;
    setState(() => _exporting = true);
    try {
      model.service.requireOwner(widget.owner);
      final auth = context.read<AuthViewModel>();
      if (auth.selectedRole != UserRole.producer ||
          auth.currentUser?.id != widget.owner) {
        throw ProducerReportsFailure.forbidden;
      }
      final bytes = AdminReportEncoder.encode(
        data.export(),
        data.range,
        DateTime.now(),
        _format,
      );
      final result = await AdminReportFiles.save(
        'AGRO+-productor-${AdminReportRange.isoDate(data.range.end)}.${_format.name}',
        _format,
        bytes,
      );
      if (mounted && result)
        _notice('Reporte guardado.', kind: AgroFeedbackKind.success);
    } on MissingPluginException {
      if (mounted) {
        _notice('La exportación de archivos está disponible en Android.');
      }
    } on PlatformException {
      if (mounted) {
        _notice(
          'No se pudo guardar el reporte. Intenta nuevamente.',
          kind: AgroFeedbackKind.error,
        );
      }
    } catch (_) {
      if (mounted) {
        _notice(
          'La sesión cambió o el reporte ya no está disponible.',
          kind: AgroFeedbackKind.warning,
        );
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  void _notice(
    String message, {
    AgroFeedbackKind kind = AgroFeedbackKind.information,
  }) =>
      ScaffoldMessenger.of(context)
          .showAgroSnackBar(AgroSnackBar(content: Text(message), kind: kind));

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthViewModel>();
    final allowed =
        auth.currentUser?.id == widget.owner &&
        auth.selectedRole == UserRole.producer &&
        !auth.isAdminProducerMode;
    return ProfileSubpage(
      title: 'Reportes y análisis',
      child: !allowed
          ? const Center(child: Text('Acceso exclusivo del productor titular.'))
          : ListenableBuilder(
              listenable: model,
              builder: (context, _) => RefreshIndicator(
                onRefresh: () {
                  _inventoryPage = 0;
                  return model.load();
                },
                child: ListView(
                  key: PageStorageKey('producer-reports-scroll-$_section'),
                  padding: const EdgeInsets.all(16),
                  physics: const AlwaysScrollableScrollPhysics(),
                  children: [
                    Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 800),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              'Tu actividad, con datos verificables',
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            const SizedBox(height: 12),
                            AdminStatisticsPeriodControl(
                              range: model.range,
                              selectedDays: model.selectedDays,
                              onChanged: _exporting
                                  ? (_, _) {}
                                  : (range, days) {
                                      _inventoryPage = 0;
                                      model.load(period: range, days: days);
                                    },
                            ),
                            const SizedBox(height: 12),
                            AgroSelectField<int>(
                              initialValue: model.threshold,
                              decoration: const InputDecoration(
                                labelText:
                                    'Stock bajo · % del saldo de apertura',
                              ),
                              options: [
                                for (final n in [10, 20, 30, 50])
                                  AgroSelectOption(n, '$n%'),
                              ],
                              onChanged: _exporting
                                  ? null
                                  : (value) {
                                      if (value != null) {
                                        _inventoryPage = 0;
                                        model.load(lowStock: value);
                                      }
                                    },
                            ),
                            const SizedBox(height: 12),
                            if (model.loading) ...[
                              Semantics(
                                label: 'Consultando tus indicadores',
                                child: const SkeletonBlock(height: 96),
                              ),
                              const SizedBox(height: 12),
                              const SkeletonBlock(height: 160),
                            ] else if (model.error != null)
                              _feedback(
                                _failure(model.error),
                                () => model.load(),
                              )
                            else if (model.data case final data?)
                              ..._content(data),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
    );
  }

  List<Widget> _content(ProducerReport data) => [
    Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final (index, label) in [
          (0, 'Resumen'),
          (1, 'Inventario'),
          (2, 'Recorridos'),
        ])
          ChoiceChip(
            label: Text(label),
            selected: _section == index,
            onSelected: (_) => setState(() {
              _section = index;
              _inventoryPage = 0;
            }),
          ),
      ],
    ),
    const SizedBox(height: 12),
    Text(
      'Saldo y visibilidad actuales · consulta ${AdminReportRange.ecuadorTime(data.generatedAt).toIso8601String().substring(0, 16).replaceFirst('T', ' ')} (Ecuador)',
      style: Theme.of(context).textTheme.bodySmall,
    ),
    const SizedBox(height: 8),
    if (data.metric('productos') == 0)
      const Padding(
        padding: EdgeInsets.symmetric(vertical: 12),
        child: Text(
          'Todavía no tienes publicaciones. Los indicadores muestran los registros disponibles, sin simular actividad.',
        ),
      ),
    if (_section == 0) ...[
      _metrics(data, [
        'publicados',
        'activos',
        'solicitudes',
        'acuerdos',
        'confirmados',
        'entregados',
      ]),
      const SizedBox(height: 12),
      AdminChartCard(
        title: 'Operaciones del período',
        children: [
          Text(
            'USD ${data.metric('valor_confirmado_usd').toStringAsFixed(2)}',
            style: Theme.of(context).textTheme.titleLarge
                ?.copyWith(color: AppColors.primaryDark),
          ),
          const Text(
            'Valor de pedidos comprometidos con moneda USD verificable. No representa cobros ni ganancias netas; no incluye ventas externas.',
          ),
          const SizedBox(height: 8),
          const Text(
            'Pedidos: fecha de confirmación o fecha histórica del registro; estado actual. Entregado no significa entregado dentro del período. Acuerdos: creados en el período y actualmente aceptados.',
          ),
          if (data.metric('pedidos_sin_fecha') > 0)
            Text(
              '${data.metric('pedidos_sin_fecha')} pedidos sin fecha o zona verificable: excluidos del período.',
            ),
          if (data.metric('pedidos_sin_importe') > 0)
            Text(
              '${data.metric('pedidos_sin_importe')} pedidos sin importe o moneda verificable: excluidos del valor.',
            ),
          Text('Cancelados en la cohorte: ${data.metric('cancelados')}'),
        ],
      ),
    ],
    if (_section == 1) ...[
      if (data.metric('agotados') + data.metric('bajos') > 0)
        AgroAlert(
          'Revisa ${data.metric('agotados')} productos con saldo agotado y ${data.metric('bajos')} con stock bajo. Umbral ${data.threshold}% del saldo de apertura. Es una condición actual verificada, no una predicción de Gemini.',
          kind: AgroFeedbackKind.warning,
        ),
      _metrics(data, [
        'agotados',
        'bajos',
        'sin_stock_verificado',
        'alta_consulta_bajo_stock',
      ]),
      const SizedBox(height: 12),
      AdminChartCard(
        title: 'Inventario actual',
        children: [
          Text(
            'Bajo: disponible positivo ≤ ${data.threshold}% del saldo de apertura de cada producto, en su misma unidad. Sin apertura no se clasifica como bajo. Sin saldo verificado no se clasifica como agotado.',
          ),
          Text(
            'Sin base para umbral: ${data.metric('sin_base_umbral')}. Sin actividad comercial registrada en el período: ${data.metric('sin_actividad')}.',
          ),
          const Text(
            'Físico = disponible + reservado verificados. Las entregas se muestran como pedidos; no vuelven a restarse del saldo.',
          ),
          AgroExpansionTile(
            title: const Text('Ver productos y saldos'),
            children: [
              for (final p in data.products.skip(_inventoryPage * 5).take(5))
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(p.name),
                  subtitle: Text(
                    '${p.phase}\nDisponible: ${p.available ?? 'Sin verificar'} ${p.unit} · Reservado: ${p.reserved ?? 'Sin verificar'} ${p.unit}\nFísico: ${p.physical ?? 'Sin verificar'} ${p.unit}\n${p.requests} solicitudes · ${p.movements} movimientos${p.low ? ' · Stock bajo' : ''}${p.exhausted ? ' · Agotado' : ''}${p.inactive ? ' · Sin actividad' : ''}',
                  ),
                ),
              if (data.products.length > 5)
                Wrap(
                  spacing: 8,
                  children: [
                    TextButton(
                      onPressed: _inventoryPage > 0
                          ? () => setState(() => _inventoryPage--)
                          : null,
                      child: const Text('Anteriores'),
                    ),
                    TextButton(
                      onPressed: (_inventoryPage + 1) * 5 < data.products.length
                          ? () => setState(() => _inventoryPage++)
                          : null,
                      child: const Text('Siguientes'),
                    ),
                  ],
                ),
            ],
          ),
          Text(
            'Muestra: ${data.products.length} de ${data.metric('productos')} publicaciones, ordenadas por solicitudes (máximo 50). Los totales incluyen todos los registros autorizados.',
          ),
        ],
      ),
    ],
    if (_section == 0)
      AdminBreakdown(
        title: 'Productos más solicitados',
        values: data.requested,
        unit: 'solicitudes',
        description: 'Solicitudes recibidas en el período; no son ventas ni compradores únicos. Hasta 50 productos.',
      ),
    if (_section == 1)
      AdminBreakdown(
        title: 'Productos con mayor movimiento',
        values: data.moved,
        unit: 'movimientos',
        description: 'Hasta 10 productos por número de movimientos del libro. Incluye ajustes y reservas; no es volumen vendido.',
      ),
    if (_section == 0)
      AdminBreakdown(
        title: 'Solicitudes por día',
        values: data.days,
        unit: 'solicitudes',
        description:
            'Días con solicitudes registradas, según Ecuador continental.',
      ),
    if (_section == 1)
      AdminBreakdown(
        title: 'Fases actuales',
        values: data.phases,
        unit: 'publicaciones',
        description:
            'Distribución actual, independiente del filtro de actividad.',
      ),
    if (_section == 2) ...[
      _metrics(data, [
        'recorridos_realizados',
        'visitas_solicitadas',
        'visitas_aceptadas',
        'visitas_sin_vinculo',
      ]),
      const SizedBox(height: 12),
      AdminBreakdown(
        title: 'Visitas incorporadas por recorrido',
        values: data.routes,
        unit: 'solicitudes incorporadas',
        description: 'Hasta 10 plantillas con vínculo actual explícito. Solicitudes creadas en el período; no acredita visitas realizadas. No se asignan solicitudes por cercanía.',
      ),
      AdminBreakdown(
        title: 'Paradas públicas con solicitudes incorporadas',
        values: data.stops,
        unit: 'solicitudes',
        description: 'Solo etiquetas actualmente públicas, hasta 10. Las etiquetas iguales se agrupan; no incluye paradas internas ni datos de compradores.',
      ),
      AdminBreakdown(
        title: 'Horas de recepción de solicitudes de visita',
        values: data.hours,
        unit: 'solicitudes',
        description: 'Hora real de registro en Ecuador, no hora planificada de llegada. No permite deducir mejores horarios ni rentabilidad.',
      ),
      AdminChartCard(
        title: 'Zonas y planificación climática',
        children: [
          const Text(
            'Información insuficiente para comparar zonas o predecir demanda. Consulta el pronóstico verificado de cada parada en tus recorridos; el clima no garantiza ventas ni conservación.',
          ),
          TextButton.icon(
            onPressed: () => context.pushOnce(AppRoutes.producerRoutes),
            icon: const Icon(AgroIcons.journeys),
            label: const Text('Consultar mis recorridos'),
          ),
        ],
      ),
    ],
    AdminChartCard(
      title: 'Analizar mi actividad con IA',
      children: [
        const Text(
          'Al solicitarlo, Gemini recibe únicamente indicadores agregados autorizados del período. No recibe compradores, mensajes, ubicaciones ni registros individuales. Solo recomienda; tú decides.',
        ),
        const SizedBox(height: 8),
        FilledButton.tonalIcon(
          onPressed: model.analyzing ? null : model.analyze,
          icon: const Icon(AgroIcons.assistant),
          label: Text(
            model.analyzing ? 'Analizando…' : 'Analizar mi actividad con IA',
          ),
        ),
        if (model.aiError != null) Text(_failure(model.aiError)),
        if (model.recommendations case final items?) ...[
          Text(
            'Período ${data.range.label} · umbral ${data.threshold}%. Datos vueltos a consultar al analizar.',
          ),
          if (items.isEmpty)
            const Text(
              'Información insuficiente para ofrecer recomendaciones verificables.',
            ),
          for (final item in items)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text('• $item'),
            ),
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text(
              'Límites: solo actividad registrada; sin predicción de demanda, precios de mercado, ganancias ni tendencias regionales.',
            ),
          ),
        ],
      ],
    ),
    AdminChartCard(
      title: 'Exportar resumen del período',
      children: [
        AgroSelectField<AdminReportFormat>(
          initialValue: _format,
          decoration: const InputDecoration(labelText: 'Formato'),
          options: [
            for (final format in AdminReportFormat.values)
              AgroSelectOption(format, format.label),
          ],
          onChanged: _exporting
              ? null
              : (format) {
                  if (format != null) setState(() => _format = format);
                },
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: _exporting ? null : () => _export(data),
          icon: const Icon(Icons.file_download_outlined),
          label: Text(_exporting ? 'Guardando…' : 'Guardar reporte'),
        ),
        const Text(
          'Incluye período, fecha de generación, umbral y alcance. Exporta indicadores y la muestra de saldos, sin datos personales de compradores.',
        ),
      ],
    ),
  ];

  Widget _metrics(ProducerReport data, List<String> keys) => LayoutBuilder(
    builder: (context, constraints) => Wrap(
      spacing: 12,
      runSpacing: 12,
      children: [
        for (final key in keys)
          SizedBox(
            width: (constraints.maxWidth - 12) / 2,
            child: Card(
              margin: EdgeInsets.zero,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${data.metric(key)}',
                      style: Theme.of(context).textTheme.titleLarge
                          ?.copyWith(color: AppColors.primaryDark),
                    ),
                    const SizedBox(height: 4),
                    Text(producerMetricLabels[key]!),
                  ],
                ),
              ),
            ),
          ),
      ],
    ),
  );
  Widget _feedback(String message, VoidCallback retry) => Column(
    children: [
      const Icon(Icons.query_stats_outlined, size: 36),
      const SizedBox(height: 8),
      Text(message, textAlign: TextAlign.center),
      TextButton.icon(
        onPressed: retry,
        icon: const Icon(Icons.refresh),
        label: const Text('Reintentar'),
      ),
    ],
  );
  String _failure(Object? error) => switch (error) {
    ProducerReportsFailure.unavailable => 'Reportes o análisis aún no habilitados. Se requiere actualizar el servidor.',
    ProducerReportsFailure.forbidden =>
      'La sesión cambió o esta cuenta no está autorizada.',
    ProducerReportsFailure.quota =>
      'Límite de consultas alcanzado. Intenta más tarde.',
    _ =>
      'No se pudieron consultar los datos. Comprueba tu conexión y reintenta.',
  };
}
