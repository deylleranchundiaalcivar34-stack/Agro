import '../../../core/constants/agro_icons.dart';
import '../../../core/widgets/agro_feedback.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_durations.dart';
import '../../../core/constants/app_routes.dart';
import '../../../core/network/supabase_service.dart';
import '../../../core/router/navigation.dart';
import '../../../core/widgets/agro_expansion_tile.dart';
import '../../../core/widgets/agro_select_field.dart';
import '../../../core/widgets/skeleton_block.dart';
import '../../../core/widgets/agro_ui.dart';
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
import 'producer_report_charts.dart';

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
      if (mounted && result) {
        _notice('Reporte guardado.', kind: AgroFeedbackKind.success);
      }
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

  bool get _allowed {
    final auth = context.read<AuthViewModel>();
    return auth.currentUser?.id == widget.owner &&
        auth.selectedRole == UserRole.producer &&
        !auth.isAdminProducerMode;
  }

  Future<void> _panel(String title, Widget child) => showModalBottomSheet<void>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    showDragHandle: true,
    constraints: const BoxConstraints(maxWidth: 640),
    sheetAnimationStyle: AnimationStyle(
      duration: AppDurations.resolve(context, AppDurations.routeTransition),
      reverseDuration: AppDurations.resolve(
        context,
        AppDurations.routeTransition,
      ),
    ),
    builder: (_) => SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 16),
          child,
        ],
      ),
    ),
  );

  void _choosePeriod() => _panel(
    'Período de consulta',
    AdminStatisticsPeriodControl(
      range: model.range,
      selectedDays: model.selectedDays == model.range.days
          ? model.selectedDays
          : null,
      onChanged: (range, days) {
        Navigator.of(context).pop();
        if (!_allowed || _exporting) return;
        _inventoryPage = 0;
        model.load(period: range, days: days);
      },
    ),
  );

  void _chooseThreshold() => _panel(
    'Stock bajo',
    Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Disponible positivo igual o menor a este porcentaje del saldo de apertura de cada producto. Sin apertura no se clasifica como bajo.',
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final value in [10, 20, 30, 50])
              ChoiceChip(
                label: Text('$value%'),
                selected: model.threshold == value,
                onSelected: (_) {
                  Navigator.of(context).pop();
                  if (!_allowed || _exporting) return;
                  _inventoryPage = 0;
                  model.load(lowStock: value);
                },
              ),
          ],
        ),
      ],
    ),
  );

  void _chooseExport(ProducerReport data) => _panel(
    'Exportar reporte',
    StatefulBuilder(
      builder: (context, update) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(data.range.label),
          const SizedBox(height: 12),
          AgroSelectField<AdminReportFormat>(
            initialValue: _format,
            decoration: const InputDecoration(labelText: 'Formato'),
            options: [
              for (final format in AdminReportFormat.values)
                AgroSelectOption(format, format.label),
            ],
            onChanged: (value) {
              if (value != null) update(() => _format = value);
            },
          ),
          const SizedBox(height: 12),
          const Text(
            'Incluye indicadores, muestra de saldos, período y alcance. Sin datos personales de compradores.',
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: () {
              Navigator.of(context).pop();
              if (_allowed && identical(model.data, data)) _export(data);
            },
            icon: const Icon(Icons.file_download_outlined),
            label: const Text('Guardar reporte'),
          ),
        ],
      ),
    ),
  );

  void _selectSection(int value) => setState(() {
    _section = value;
    _inventoryPage = 0;
  });

  @override
  Widget build(BuildContext context) {
    context.watch<AuthViewModel>();
    final allowed = _allowed;
    return ListenableBuilder(
      listenable: model,
      builder: (context, _) {
        final data = model.data;
        return ProfileSubpage(
          title: 'Reportes y análisis',
          actions: [
            if (allowed)
              IconButton(
                tooltip: _exporting ? 'Guardando reporte' : 'Exportar reporte',
                onPressed: data == null || model.loading || _exporting
                    ? null
                    : () => _chooseExport(data),
                icon: const Icon(Icons.file_download_outlined),
              ),
          ],
          child: !allowed
              ? const Center(
                  child: Text('Acceso exclusivo del productor titular.'),
                )
              : RefreshIndicator(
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
                                'Mi actividad comercial',
                                style: Theme.of(context).textTheme.titleLarge
                                    ?.copyWith(fontWeight: FontWeight.w800),
                              ),
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 8,
                                runSpacing: 4,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  OutlinedButton.icon(
                                    key: const Key('report-period'),
                                    onPressed: _exporting
                                        ? null
                                        : _choosePeriod,
                                    icon: const Icon(
                                      Icons.date_range_outlined,
                                      size: 20,
                                    ),
                                    label: Text(
                                      model.selectedDays == null ||
                                              model.selectedDays !=
                                                  model.range.days
                                          ? 'Personalizado'
                                          : '${model.selectedDays} días',
                                    ),
                                  ),
                                  if (_section == 1)
                                    TextButton.icon(
                                      key: const Key('report-threshold'),
                                      onPressed: _exporting
                                          ? null
                                          : _chooseThreshold,
                                      icon: const Icon(
                                        Icons.tune_rounded,
                                        size: 20,
                                      ),
                                      label: Text(
                                        'Stock bajo · ${model.threshold}%',
                                      ),
                                    ),
                                ],
                              ),
                              Text(
                                model.range.label,
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                              const SizedBox(height: 12),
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
                                      onSelected: (_) => _selectSection(index),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 16),
                              if (model.loading) ...[
                                Semantics(
                                  label: 'Consultando tus indicadores',
                                  child: const SkeletonBlock(height: 160),
                                ),
                                const SizedBox(height: 12),
                                const SkeletonBlock(height: 120),
                              ] else if (model.error != null)
                                _feedback(
                                  _failure(model.error),
                                  () => model.load(),
                                )
                              else if (data != null)
                                ..._content(data),
                            ],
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

  List<Widget> _content(ProducerReport data) => [
    if (data.metric('productos') == 0)
      const Padding(
        padding: EdgeInsets.only(bottom: 12),
        child: Text(
          'Todavía no tienes publicaciones. Aquí aparecerá tu actividad registrada.',
        ),
      ),
    _metrics(data, switch (_section) {
      1 => [
        'agotados',
        'bajos',
        'sin_stock_verificado',
        'alta_consulta_bajo_stock',
      ],
      2 => [
        'recorridos_realizados',
        'visitas_solicitadas',
        'visitas_aceptadas',
        'visitas_sin_vinculo',
      ],
      _ => ['activos', 'solicitudes', 'confirmados', 'entregados'],
    }),
    const SizedBox(height: 8),
    Text(switch (_section) {
      1 => 'Saldos actuales · Un inventario sin verificar no equivale a cero.',
      2 => 'Actividad del período · Una visita aceptada no es una visita realizada.',
      _ => 'Pedidos del período, según su estado actual. Solicitudes no son ventas.',
    }, style: Theme.of(context).textTheme.bodySmall),
    const SizedBox(height: 16),
    _attention(data),
    if (_section == 0) ...[
      AdminChartCard(
        title: 'Valor comprometido',
        children: [
          Text(
            'USD ${data.metric('valor_confirmado_usd').toStringAsFixed(2)}',
            style: Theme.of(context).textTheme.headlineSmall?.copyWith(
              color: AppColors.primaryDark,
              fontWeight: FontWeight.w800,
            ),
          ),
          const Text(
            'Pedidos con importe y moneda verificables. No son cobros ni ganancias.',
          ),
        ],
      ),
      ProducerReportTimeline(
        key: ValueKey(('days', data.range.label)),
        values: data.days,
        range: data.range,
      ),
      ProducerReportComparison(
        key: ValueKey(('requested', data.range.label)),
        title: 'Productos más solicitados',
        values: data.requested,
        unit: 'solicitudes',
        description: 'Interés registrado en la muestra · No son ventas ni compradores únicos.',
      ),
    ],
    if (_section == 1) ...[
      ProducerReportPhases(values: data.phases),
      AdminChartCard(
        title: 'Tus productos',
        children: [
          Text(
            'Muestra: ${data.products.length} de ${data.metric('productos')} publicaciones · Hasta 50, por solicitudes.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          AgroExpansionTile(
            key: PageStorageKey(('balances', data.range.label, data.threshold)),
            title: const Text('Ver productos y saldos'),
            children: [
              if (data.products.isEmpty)
                const Text('Sin productos en la muestra.'),
              for (final p in data.products.skip(_inventoryPage * 5).take(5))
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(p.name),
                  subtitle: Text(
                    '${p.phase}\nDisponible: ${p.available ?? 'Sin verificar'} ${p.unit} · Reservado: ${p.reserved ?? 'Sin verificar'} ${p.unit}\nFísico: ${p.physical ?? 'Sin verificar'} ${p.unit}\n${p.requests} solicitudes · ${p.movements} movimientos${p.low ? ' · Stock bajo' : ''}${p.exhausted ? ' · Agotado' : ''}${p.inactive ? ' · Sin actividad' : ''}',
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => context.pushOnce(
                    '${AppRoutes.products}/${Uri.encodeComponent(p.id)}',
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
          AgroExpansionTile(
            key: PageStorageKey(('movements', data.range.label)),
            title: const Text('Actividad de inventario'),
            children: [
              ProducerReportComparison(
                key: ValueKey(data.range.label),
                title: 'Productos con mayor movimiento',
                values: data.moved,
                unit: 'movimientos',
                description: 'Hasta 10 productos. Incluye ajustes y reservas; no es volumen vendido.',
              ),
              _detailMetric(data, 'sin_base_umbral'),
              _detailMetric(data, 'sin_actividad'),
            ],
          ),
        ],
      ),
    ],
    if (_section == 2) ...[
      ProducerReportComparison(
        key: ValueKey(('routes', data.range.label)),
        title: 'Visitas incorporadas por recorrido',
        values: data.routes,
        unit: 'solicitudes incorporadas',
        description:
            'Vínculo actual explícito · No acredita visitas realizadas.',
      ),
      AdminChartCard(
        title: 'Más actividad de recorridos',
        children: [
          AgroExpansionTile(
            key: PageStorageKey(('route-details', data.range.label)),
            title: const Text('Paradas y horarios registrados'),
            children: [
              ProducerReportComparison(
                key: ValueKey(('stops', data.range.label)),
                title: 'Paradas públicas con solicitudes',
                values: data.stops,
                unit: 'solicitudes',
                description: 'Hasta 10 etiquetas públicas; las iguales se agrupan. Sin paradas internas ni datos de compradores.',
              ),
              ProducerReportComparison(
                key: ValueKey(('hours', data.range.label)),
                title: 'Horas de recepción de visitas',
                values: data.hours,
                unit: 'solicitudes',
                description: 'Hora real de registro en Ecuador, no hora de llegada ni recomendación de horario.',
              ),
            ],
          ),
          TextButton.icon(
            onPressed: () => context.pushOnce(AppRoutes.producerRoutes),
            icon: const Icon(AgroIcons.journeys),
            label: const Text('Consultar mis recorridos'),
          ),
        ],
      ),
    ],
    _ai(data),
    _definitions(data),
  ];

  Widget _attention(ProducerReport data) {
    final entries = <Widget>[];
    if (_section != 2) {
      if (data.metric('agotados') + data.metric('bajos') > 0) {
        entries.add(
          _attentionRow(
            'Revisar disponibilidad',
            'Agotados: ${data.metric('agotados')} · Stock bajo: ${data.metric('bajos')}',
            Icons.inventory_2_outlined,
            () => _section == 1
                ? context.pushOnce('${AppRoutes.products}?mine=true')
                : _selectSection(1),
          ),
        );
      }
      if (data.metric('sin_stock_verificado') > 0) {
        entries.add(
          _attentionRow(
            'Verificar inventarios',
            'Inventarios sin saldo conciliado: ${data.metric('sin_stock_verificado')}',
            Icons.fact_check_outlined,
            () => _section == 1
                ? context.pushOnce('${AppRoutes.products}?mine=true')
                : _selectSection(1),
          ),
        );
      }
      if (_section == 0 && entries.length < 2 && data.requested.isNotEmpty) {
        final p = data.products.firstWhere((p) => p.requests > 0);
        entries.add(
          _attentionRow(
            'Interés registrado',
            '${p.name} · Solicitudes del período: ${p.requests}',
            Icons.trending_up_rounded,
            () => context.pushOnce(
              '${AppRoutes.products}/${Uri.encodeComponent(p.id)}',
            ),
          ),
        );
      }
    } else {
      if (data.metric('visitas_sin_vinculo') > 0) {
        entries.add(
          _attentionRow(
            'Revisar vínculos',
            '${data.metric('visitas_sin_vinculo')} solicitudes sin recorrido vinculado',
            Icons.route_outlined,
            () => context.pushOnce(AppRoutes.producerRoutes),
          ),
        );
      }
      if (data.metric('visitas_aceptadas') > 0) {
        entries.add(
          _attentionRow(
            'Coordinar visitas aceptadas',
            '${data.metric('visitas_aceptadas')} solicitudes actualmente aceptadas',
            Icons.event_available_outlined,
            () => context.pushOnce(AppRoutes.producerRoutes),
          ),
        );
      }
    }
    if (entries.isEmpty) return const SizedBox.shrink();
    return AdminChartCard(title: 'Qué revisar', children: entries);
  }

  Widget _attentionRow(
    String title,
    String fact,
    IconData icon,
    VoidCallback action,
  ) => ListTile(
    contentPadding: EdgeInsets.zero,
    leading: Icon(icon, color: AppColors.primaryDark),
    title: Text(title),
    subtitle: Text(fact),
    trailing: const Icon(Icons.chevron_right_rounded),
    onTap: action,
  );

  Widget _ai(ProducerReport data) => AdminChartCard(
    title: 'Decisiones con Gemini',
    children: [
      const Text('Orientación sobre tu actividad registrada. Tú decides.'),
      const SizedBox(height: 8),
      FilledButton.tonalIcon(
        onPressed: model.analyzing ? null : model.analyze,
        icon: const Icon(AgroIcons.assistant),
        label: Text(
          model.analyzing ? 'Analizando…' : 'Analizar mi actividad con IA',
        ),
      ),
      if (model.analyzing)
        const Padding(
          padding: EdgeInsets.only(top: 12),
          child: SkeletonBlock(height: 64),
        ),
      if (model.aiError != null) Text(_failure(model.aiError)),
      if (model.recommendations case final items?) ...[
        if (items.isEmpty)
          const Text(
            'Información insuficiente para ofrecer recomendaciones verificables.',
          ),
        if (items.isNotEmpty)
          Text(
            'Período ${data.range.label} · umbral ${data.threshold}%',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        for (var i = 0; i < items.length; i++) _recommendation(items[i], i),
      ],
      AgroExpansionTile(
        key: PageStorageKey(('ai-info', _section, data.range.label)),
        title: const Text('Sobre este análisis'),
        children: const [
          Text(
            'Al solicitarlo, el servidor vuelve a consultar con tu sesión y Gemini recibe solo indicadores agregados autorizados. No recibe compradores, mensajes, ubicaciones ni registros individuales. Las cifras pueden haberse actualizado desde la consulta del panel.',
          ),
          Text(
            'Solo actividad registrada: no predice demanda, precios de mercado, ganancias ni tendencias regionales. No ejecuta acciones.',
          ),
        ],
      ),
    ],
  );

  Widget _recommendation(String text, int index) {
    // El contrato actual devuelve textos de opciones verificadas, sin IDs de producto.
    final (title, destination) = switch (text) {
      final t when t.startsWith('Verifica el inventario') => (
        'Verificar inventarios',
        '${AppRoutes.products}?mine=true',
      ),
      final t when t.contains('lotes agotados') => (
        'Revisar disponibilidad',
        '${AppRoutes.products}?mine=true',
      ),
      final t when t.contains('al menos tres solicitudes') => (
        'Interés y disponibilidad',
        '${AppRoutes.products}?mine=true',
      ),
      final t when t.startsWith('Revisa la presentación') => (
        'Revisar publicaciones',
        '${AppRoutes.products}?mine=true',
      ),
      final t when t.startsWith('Se recibieron') => (
        'Revisar el interés observado',
        '${AppRoutes.products}?mine=true',
      ),
      final t when t.startsWith('Revisa las fases comerciales') => (
        'Revisar fases comerciales',
        '${AppRoutes.products}?mine=true',
      ),
      final t when t.contains('solicitudes de visita actualmente aceptadas') =>
        ('Coordinar visitas', AppRoutes.producerRoutes),
      final t when t.startsWith('Se finalizaron') => (
        'Planificar recorridos',
        AppRoutes.producerRoutes,
      ),
      final t when t.startsWith('El panel distingue') => (
        'Consultar pedidos y acuerdos',
        AppRoutes.profileOrders,
      ),
      _ => ('Orientación comercial', null),
    };
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: AgroPanel(
        color: AppColors.primarySurface,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: Theme.of(context).textTheme.titleSmall
                  ?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 6),
            Text(text, maxLines: 3, overflow: TextOverflow.ellipsis),
            AgroExpansionTile(
              key: PageStorageKey(('recommendation', text, index)),
              title: const Text('Ver orientación completa'),
              children: [Text(text)],
            ),
            if (destination != null)
              TextButton.icon(
                onPressed: () => context.pushOnce(destination),
                icon: const Icon(Icons.arrow_forward_rounded, size: 20),
                label: const Text('Consultar actividad relacionada'),
              ),
          ],
        ),
      ),
    );
  }

  Widget _definitions(ProducerReport data) => AdminChartCard(
    title: 'Detalles del reporte',
    children: [
      AgroExpansionTile(
        key: PageStorageKey(('definitions', _section, data.range.label)),
        title: const Text('Definiciones y alcance'),
        children: [
          if (_section == 0) ...[
            _detailMetric(data, 'publicados'),
            _detailMetric(data, 'acuerdos'),
            _detailMetric(data, 'cancelados'),
            _detailMetric(data, 'pedidos_sin_fecha'),
            _detailMetric(data, 'pedidos_sin_importe'),
            const Text(
              'Pedidos agrupados por fecha de confirmación o registro histórico; se muestra su estado actual. Entregado no significa entregado dentro del período. Acuerdos: creados en el período y actualmente aceptados. El valor comprometido no incluye ventas externas.',
            ),
          ],
          if (_section == 1) ...[
            Text(
              'Stock bajo: disponible positivo ≤ ${data.threshold}% del saldo de apertura, en la misma unidad. Sin apertura no se clasifica como bajo. Sin saldo verificado no se clasifica como agotado.',
            ),
            const Text(
              'Físico = disponible + reservado verificados. Las entregas se muestran como pedidos y no vuelven a restarse del saldo. Interés con poco stock: al menos tres solicitudes y saldo bajo o agotado.',
            ),
          ],
          if (_section == 2)
            const Text(
              'Hasta 10 plantillas con vínculo actual explícito. Solicitudes creadas en el período; no se asignan por cercanía. Las visitas aceptadas no acreditan visitas realizadas. No hay datos suficientes para comparar zonas o predecir demanda; consulta el clima de las paradas en tus recorridos.',
            ),
          Text(
            'Saldo y visibilidad actuales · consulta ${AdminReportRange.ecuadorTime(data.generatedAt).toIso8601String().substring(0, 16).replaceFirst('T', ' ')} (Ecuador)',
          ),
          Text(
            'Muestra: ${data.products.length} de ${data.metric('productos')} publicaciones, máximo 50 por solicitudes. Los totales incluyen todos los registros autorizados; el ranking está limitado a la muestra.',
          ),
        ],
      ),
    ],
  );

  Widget _detailMetric(ProducerReport data, String key) => ListTile(
    contentPadding: EdgeInsets.zero,
    title: Text(producerMetricLabels[key]!),
    subtitle: Text('${data.metric(key)}'),
  );

  Widget _metrics(ProducerReport data, List<String> keys) => LayoutBuilder(
    builder: (context, constraints) {
      final columns =
          MediaQuery.textScalerOf(context).scale(1) > 1.5 &&
              constraints.maxWidth < 400
          ? 1
          : constraints.maxWidth >= 650
          ? 4
          : 2;
      return Column(
        children: [
          for (var row = 0; row < keys.length; row += columns) ...[
            if (row > 0) const SizedBox(height: 10),
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (
                    var col = 0;
                    col < columns && row + col < keys.length;
                    col++
                  ) ...[
                    if (col > 0) const SizedBox(width: 10),
                    Expanded(child: _metric(data, keys[row + col])),
                  ],
                ],
              ),
            ),
          ],
        ],
      );
    },
  );

  Widget _metric(ProducerReport data, String key) {
    final (label, scope, icon) = switch (key) {
      'activos' => (
        'Publicaciones visibles',
        'Actuales',
        Icons.storefront_outlined,
      ),
      'solicitudes' => (
        'Solicitudes recibidas',
        'Del período',
        Icons.forum_outlined,
      ),
      'confirmados' => (
        'Pedidos confirmados',
        'Del período · estado actual',
        Icons.shopping_bag_outlined,
      ),
      'entregados' => (
        'Pedidos entregados',
        'Del período · estado actual',
        Icons.task_alt_rounded,
      ),
      'agotados' => ('Agotados', 'Saldo actual', Icons.inventory_2_outlined),
      'bajos' => ('Stock bajo', 'Saldo actual', Icons.warning_amber_rounded),
      'sin_stock_verificado' => (
        'Sin verificar',
        'Saldo actual',
        Icons.fact_check_outlined,
      ),
      'alta_consulta_bajo_stock' => (
        'Interés con poco stock',
        'Período y saldo',
        Icons.trending_up_rounded,
      ),
      'recorridos_realizados' => (
        'Recorridos finalizados',
        'Del período',
        Icons.route_outlined,
      ),
      'visitas_solicitadas' => (
        'Visitas solicitadas',
        'Del período',
        Icons.event_outlined,
      ),
      'visitas_aceptadas' => (
        'Visitas aceptadas',
        'Del período · estado actual',
        Icons.event_available_outlined,
      ),
      _ => (
        'Sin recorrido vinculado',
        'Del período · vínculo actual',
        Icons.link_off_rounded,
      ),
    };
    return Tooltip(
      message:
          '${producerMetricLabels[key]}. ${scope.startsWith('Del período ·') ? 'Registros creados o confirmados en el período; consulta las definiciones.' : scope}',
      child: AgroPanel(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 20, color: AppColors.primaryDark),
            const SizedBox(height: 8),
            Text(
              '${data.metric(key)}',
              style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                color: AppColors.primaryDark,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 4),
            Text(label, style: Theme.of(context).textTheme.labelLarge),
            const SizedBox(height: 4),
            Text(scope, style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
      ),
    );
  }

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
