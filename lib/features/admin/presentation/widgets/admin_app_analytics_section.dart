import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/network/supabase_service.dart';
import '../../../auth/presentation/viewmodels/auth_viewmodel.dart';
import '../../data/models/admin_app_analytics.dart';
import '../../data/models/admin_statistics.dart';
import '../../data/services/admin_app_analytics_service.dart';
import '../viewmodels/admin_app_analytics_viewmodel.dart';
import 'admin_statistics_chart.dart';

class AdminAppAnalyticsSection extends StatelessWidget {
  const AdminAppAnalyticsSection({super.key, this.viewModel});
  final AdminAppAnalyticsViewModel? viewModel;

  @override
  Widget build(BuildContext context) {
    if (viewModel case final model?) {
      return _AnalyticsPanel(create: () => model, ownsModel: false);
    }

    final auth = context.watch<AuthViewModel?>();
    final userId = auth?.profile?.id;
    if (auth == null || !auth.isVerifiedAdministrator || userId == null) {
      return const SizedBox.shrink();
    }
    return _AnalyticsPanel(
      key: ValueKey(userId),
      create: () => AdminAppAnalyticsViewModel(
        AdminAppAnalyticsService(
          userId: userId,
          currentAdminId: () =>
              auth.isVerifiedAdministrator ? auth.profile?.id : null,
          fetch: AdminAppAnalyticsApi(SupabaseService()).fetch,
        ),
      ),
    );
  }
}

class _AnalyticsPanel extends StatefulWidget {
  const _AnalyticsPanel({
    super.key,
    required this.create,
    this.ownsModel = true,
  });
  final AdminAppAnalyticsViewModel Function() create;
  final bool ownsModel;

  @override
  State<_AnalyticsPanel> createState() => _AnalyticsPanelState();
}

class _AnalyticsPanelState extends State<_AnalyticsPanel> {
  late final _model = widget.create();
  bool _opened = false;

  @override
  void dispose() {
    if (widget.ownsModel && _opened) _model.dispose();
    super.dispose();
  }

  void _onExpansionChanged(bool expanded) {
    if (!expanded || _opened) return;
    setState(() => _opened = true);
    unawaited(_model.load());
  }

  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.only(bottom: 24),
    child: ExpansionTile(
      leading: const Icon(
        Icons.insights_outlined,
        color: AppColors.primaryDark,
      ),
      title: const Text('Actividad de la aplicación'),
      subtitle: const Text('Estadísticas de uso de Google Analytics'),
      onExpansionChanged: _onExpansionChanged,
      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      children: [
        if (_opened)
          ListenableBuilder(
            listenable: _model,
            builder: (context, child) => _AnalyticsContent(model: _model),
          ),
      ],
    ),
  );
}

class _AnalyticsContent extends StatelessWidget {
  const _AnalyticsContent({required this.model});
  final AdminAppAnalyticsViewModel model;

  @override
  Widget build(BuildContext context) {
    final result = model.result;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final period in AdminAppAnalyticsPeriod.values)
              ChoiceChip(
                label: Text('${period.days} días'),
                selected: period == model.period,
                onSelected: (selected) {
                  if (selected) unawaited(model.load(period: period));
                },
              ),
          ],
        ),
        const SizedBox(height: 8),
        const Text(
          'Los usuarios activos se miden en Google Analytics. '
          'Las métricas cubren días completos y pueden tardar en actualizarse.',
        ),
        const SizedBox(height: 8),
        TextButton.icon(
          onPressed: model.loading ? null : () => model.load(refresh: true),
          icon: const Icon(Icons.refresh),
          label: const Text('Actualizar actividad'),
        ),
        if (model.loading)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: LinearProgressIndicator(
              semanticsLabel: 'Consultando actividad de la aplicación',
            ),
          )
        else if (model.failure case final failure?)
          _Status(icon: Icons.info_outline, message: _failureMessage(failure))
        else if (result != null)
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (result.staleBecause case final stale?) ...[
                _Status(
                  icon: Icons.history_outlined,
                  message:
                      'Se muestran datos guardados ${_whenCached(result.report.fetchedAt)}. Podrían estar desactualizados. ${_failureMessage(stale)}',
                ),
                const SizedBox(height: 8),
              ],
              _AnalyticsResults(
                key: ObjectKey(result.report),
                report: result.report,
              ),
            ],
          ),
      ],
    );
  }

  static String _whenCached(DateTime fetchedAt) {
    final age = DateTime.now().difference(fetchedAt);
    if (age.isNegative || age.inMinutes == 0) return 'hace menos de un minuto';
    if (age.inHours == 0) return 'hace ${age.inMinutes} min';
    if (age.inDays == 0) return 'hace ${age.inHours} h';
    return age.inDays == 1 ? 'hace un día' : 'hace ${age.inDays} días';
  }

  static String _failureMessage(
    AdminAppAnalyticsFailure failure,
  ) => switch (failure) {
    AdminAppAnalyticsFailure.forbidden => 'Necesitas una sesión administrativa autorizada para consultar la actividad.',
    AdminAppAnalyticsFailure.notConfigured =>
      'La consulta de Google Analytics está pendiente de configuración.',
    AdminAppAnalyticsFailure.connection => 'Se requiere conexión a Internet para consultar las estadísticas de Google Analytics.',
    AdminAppAnalyticsFailure.providerUnavailable =>
      'Google Analytics está temporalmente fuera de servicio.',
    AdminAppAnalyticsFailure.quotaExhausted => 'Se ha alcanzado la cuota de consultas de Google Analytics. Inténtalo más tarde.',
    AdminAppAnalyticsFailure.providerError ||
    AdminAppAnalyticsFailure.queryError =>
      'No se pudo consultar la actividad de la aplicación. Inténtalo de nuevo.',
  };
}

class _AnalyticsResults extends StatelessWidget {
  const _AnalyticsResults({super.key, required this.report});
  final AdminAppAnalyticsReport report;

  static const _screenLabels = {
    'inicio': 'Inicio',
    'catalogo': 'Catálogo agrícola',
    'detalle_producto': 'Detalle del producto',
    'mapa': 'Mapa',
    'publicar': 'Publicar producto',
  };
  static const _eventLabels = {
    'catalog_search': 'Búsquedas en catálogo',
    'product_view': 'Vistas de productos',
    'map_open': 'Aperturas del mapa (evento anterior)',
    'map_filter_used': 'Filtros del mapa utilizados',
    'publication_created': 'Publicaciones creadas',
    'autocomplete_selected': 'Selecciones del autocompletado',
  };

  @override
  Widget build(BuildContext context) {
    final totals = report.totals;
    final meanEngagement = totals.meanEngagementSeconds;
    final screenCounts = {
      for (final item in report.screens) item.name: item.count,
    };
    final localizations = MaterialLocalizations.of(context);
    final ecuadorTime = report.fetchedAt.subtract(const Duration(hours: 5));
    final updatedTime = localizations.formatTimeOfDay(
      TimeOfDay.fromDateTime(ecuadorTime),
    );
    final period =
        '${localizations.formatShortDate(report.start)} – ${localizations.formatShortDate(report.end)}';
    final updatedAt =
        '${localizations.formatShortDate(ecuadorTime)}, $updatedTime';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Período consultado · $period'),
        Text('Última consulta · $updatedAt (Ecuador continental)'),
        const SizedBox(height: 16),
        if (!report.hasData)
          const _Status(
            icon: Icons.bar_chart_outlined,
            message: 'Aún no hay datos de uso para este período.',
          )
        else ...[
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppColors.primarySurface,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              children: [
                _Metric(
                  label: 'Usuarios activos',
                  value: totals.activeUsers.toString(),
                ),
                _Metric(label: 'Sesiones', value: totals.sessions.toString()),
                _Metric(
                  label: 'Visualizaciones de pantallas',
                  value: totals.screenViews.toString(),
                ),
                _Metric(
                  label: 'Tiempo medio de interacción',
                  value: meanEngagement == null
                      ? 'Sin datos'
                      : _duration(meanEngagement),
                ),
                _Metric(
                  label: 'Eventos registrados',
                  value: totals.eventCount.toString(),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          const Text(
            'Tiempo medio = segundos de interacción en primer plano ÷ usuarios activos del período.',
          ),
          const SizedBox(height: 16),
          AdminChartCard(
            title: 'Catálogo y mapa',
            children: [
              const Text(
                'Aperturas registradas como visualizaciones de pantalla.',
              ),
              const SizedBox(height: 8),
              _Metric(
                label: 'Aperturas del catálogo',
                value: screenCounts['catalogo']?.toString() ?? 'Sin datos',
              ),
              _Metric(
                label: 'Aperturas del mapa',
                value: screenCounts['mapa']?.toString() ?? 'Sin datos',
              ),
            ],
          ),
          AdminBreakdown(
            title: 'Pantallas más visitadas',
            values: _chartValues(report.screens, _screenLabels),
            unit: 'visualizaciones',
          ),
          AdminBreakdown(
            title: 'Eventos de uso más frecuentes',
            description: 'Búsquedas, uso de filtros del mapa, sugerencias seleccionadas y actividad de publicaciones.',
            values: _chartValues(report.events, _eventLabels),
            unit: 'eventos',
          ),
        ],
      ],
    );
  }

  static List<AdminCount> _chartValues(
    List<AdminAppAnalyticsCount> values,
    Map<String, String> names,
  ) => [
    for (final item in values)
      AdminCount(names[item.name] ?? item.name, item.count),
  ];

  static String _duration(double seconds) {
    if (seconds > 0 && seconds < 1) return '< 1 s';
    final time = Duration(seconds: seconds.round());
    if (time.inHours > 0) {
      return '${time.inHours} h ${time.inMinutes.remainder(60)} min';
    }
    if (time.inMinutes > 0) {
      return '${time.inMinutes} min ${time.inSeconds.remainder(60)} s';
    }
    return '${time.inSeconds} s';
  }
}

class _Status extends StatelessWidget {
  const _Status({required this.icon, required this.message});
  final IconData icon;
  final String message;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: AppColors.primaryDark, size: 20),
        const SizedBox(width: 8),
        Expanded(child: Text(message)),
      ],
    ),
  );
}

class _Metric extends StatelessWidget {
  const _Metric({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      children: [
        Expanded(child: Text(label)),
        const SizedBox(width: 8),
        Text(value, style: Theme.of(context).textTheme.titleSmall),
      ],
    ),
  );
}
