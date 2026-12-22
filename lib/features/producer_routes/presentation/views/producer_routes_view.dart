import '../../../../core/widgets/agro_feedback.dart';
import '../widgets/journey_calculation_summary.dart';
import '../../../../core/router/navigation.dart';
import '../widgets/journey_design.dart';
import '../widgets/journey_feedback.dart';
import '../widgets/journey_start_check.dart';
import '../../data/models/journey_schedule.dart';
import '../../data/repositories/journey_schedule_repository.dart';
import '../viewmodels/journey_schedules_viewmodel.dart';
import '../widgets/journey_weather_button.dart';
import 'journey_schedule_form.dart';
import 'journey_execution_view.dart';
import '../viewmodels/journey_execution_viewmodel.dart';
import 'journey_share_form.dart';

import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_routes.dart';
import '../../../../core/widgets/agro_brand_loading.dart';
import '../../../../core/widgets/agro_ui.dart';
import '../../../profile/presentation/widgets/profile_subpage.dart';
import '../../data/models/producer_journey.dart';
import '../../data/repositories/producer_journeys_repository.dart';
import '../viewmodels/producer_routes_viewmodel.dart';
import 'journey_planner_view.dart';

class ProducerRoutesView extends StatefulWidget {
  const ProducerRoutesView({
    super.key,
    this.repository,
    this.scheduleRepository,
    this.showTiles = true,
    this.initialPoint,
  });
  final ProducerJourneysRepository? repository;
  final JourneyScheduleRepository? scheduleRepository;
  final bool showTiles;
  final LatLng? initialPoint;
  @override
  State<ProducerRoutesView> createState() => _ProducerRoutesViewState();
}

class _ProducerRoutesViewState extends State<ProducerRoutesView> {
  late final _model = ProducerRoutesViewModel(
    widget.repository ?? ProducerJourneysRepository(),
  );
  late final _schedules = JourneySchedulesViewModel(
    widget.scheduleRepository ?? JourneyScheduleRepository(),
  );
  late final _execution = JourneyExecutionViewModel(_schedules.repository);
  int _section = 3;
  bool _planning = false;
  bool _viewingPlan = false;
  bool _openingExecution = false;
  @override
  void initState() {
    super.initState();
    _model.load();
    _schedules.load();
    _execution.load();
  }

  @override
  void dispose() {
    _schedules.dispose();
    _execution.dispose();
    _model.dispose();
    super.dispose();
  }

  Future<void> _plan({JourneyDraft? draft, int? index}) async {
    if (_planning) return;
    _planning = true;
    try {
      final result = await pushPageOnce<JourneyDraft>(
        context,
        AgroPageRoute(
          builder: (_) => JourneyPlannerView(
            draft: draft,
            showTiles: widget.showTiles,
            initialPoint: widget.initialPoint,
            journeysRepository: _model.repository,
          ),
        ),
      );
      if (mounted && result != null) {
        if (result.id != null) {
          if (index != null) _model.drafts.removeAt(index);
          await _model.load();
          if (!mounted) return;
        } else {
          _model.keep(result, index: index);
        }
        setState(
          () => _section = result.id == null || result.calculation == null
              ? 1
              : 3,
        );
      }
    } finally {
      _planning = false;
    }
  }

  Future<void> _openExecution({String? id, String? journeyId}) async {
    if (_openingExecution ||
        _execution.loading ||
        _execution.saving ||
        _execution.uncertain) {
      return;
    }
    _openingExecution = true;
    try {
      if (journeyId != null) {
        final plan = _model.journeys
            .where((j) => j.id == journeyId)
            .firstOrNull;
        if (plan == null || !await _confirmStart(plan)) return;
        await _execution.start(journeyId: journeyId);
      } else if (id != null &&
          (_execution.execution?.id != id ||
              _execution.execution?.state == 'programada')) {
        await _execution.load(id: id);
        if (_execution.execution?.id == id &&
            _execution.execution?.state == 'programada') {
          if (!await _confirmStart(_execution.execution!.plan)) return;
          await _execution.start(executionId: id);
        }
      }
      if (!mounted) return;
      if (_execution.execution != null &&
          !_execution.uncertain &&
          (id == null || _execution.execution!.id == id)) {
        await pushPageOnce(
          context,
          AgroPageRoute(
            builder: (_) => JourneyExecutionView(
              model: _execution,
              showTiles: widget.showTiles,
            ),
          ),
        );
        if (mounted) await Future.wait([_execution.load(), _schedules.load()]);
      }
    } finally {
      _openingExecution = false;
    }
  }

  Future<bool> _confirmStart(ProducerJourney plan) async {
    if (!mounted || plan.stops.isEmpty) return false;
    final choice = await checkJourneyStart(context, plan.stops.first.point);
    if (!mounted) return false;
    if (choice == JourneyStartChoice.approach) {
      ScaffoldMessenger.of(context).showAgroSnackBar(
        const SnackBar(
          content: Text('Acércate al punto A del mapa y vuelve a iniciar.'),
        ),
      );
      if (!_viewingPlan) _viewPlan(plan);
    }
    return choice == JourneyStartChoice.start;
  }

  Widget _shortcut(
    String label,
    IconData icon,
    double width,
    VoidCallback action,
  ) => SizedBox(
    width: width,
    child: Material(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: action,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
          child: Column(
            children: [
              Icon(icon, size: 22, color: AppColors.primary),
              const SizedBox(height: 6),
              SizedBox(
                height: MediaQuery.textScalerOf(context).scale(14) * 2.8,
                child: Center(
                  child: Text(
                    label,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _executionStatus() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (_execution.loading)
        const AgroBrandLoading('Recuperando recorrido activo…', compact: true),
      if (_execution.execution?.active == true)
        Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.navigation_outlined,
                      color: AppColors.primary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Recorrido activo',
                        style: Theme.of(context).textTheme.labelLarge,
                      ),
                    ),
                    Text(
                      '${_execution.execution!.resolved}/${_execution.execution!.plan.stops.length}',
                      style: Theme.of(context).textTheme.labelLarge,
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  _execution.execution!.plan.title,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                LinearProgressIndicator(
                  value: _execution.execution!.plan.stops.isEmpty
                      ? 0
                      : _execution.execution!.resolved /
                            _execution.execution!.plan.stops.length,
                  minHeight: 3,
                  borderRadius: BorderRadius.circular(4),
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: _execution.saving || _execution.loading
                      ? null
                      : () => _openExecution(),
                  icon: const Icon(Icons.play_arrow_rounded),
                  label: const Text('Continuar recorrido'),
                ),
              ],
            ),
          ),
        ),
      if (_execution.error case final error?)
        JourneyFeedback(error, isError: true),
      if (_execution.uncertain)
        TextButton(
          onPressed: _execution.saving
              ? null
              : () async {
                  await _execution.retry();
                  if (mounted &&
                      !_execution.uncertain &&
                      _execution.execution?.active == true) {
                    await _openExecution();
                  }
                },
          child: const Text('Reintentar inicio'),
        ),
      if (_execution.error != null && !_execution.uncertain)
        TextButton(
          onPressed: _execution.loading || _execution.saving
              ? null
              : () => _execution.load(),
          child: const Text('Actualizar recorrido'),
        ),
    ],
  );
  bool _canStartScheduled(JourneyExecution e) => _schedules.schedules.any(
    (s) =>
        s.id == e.scheduleId &&
        s.version == e.scheduleVersion &&
        s.state == 'activa',
  );
  Future<void> _schedule(
    ProducerJourney journey, {
    JourneySchedule? existing,
  }) async {
    await pushPageOnce(
      context,
      AgroPageRoute(
        builder: (_) => JourneyScheduleForm(
          journey: journey,
          model: _schedules,
          schedule: existing,
        ),
      ),
    );
  }

  Future<void> _shareSchedule(JourneySchedule s) async {
    await _schedules.load();
    if (!mounted) return;
    final e = _schedules.executions
        .where(
          (e) =>
              e.scheduleId == s.id &&
              e.scheduleVersion == s.version &&
              e.state == 'programada' &&
              (s.next == null || e.departure == s.next),
        )
        .firstOrNull;
    if (e == null) {
      ScaffoldMessenger.of(context).showAgroSnackBar(
        const SnackBar(
          content: Text(
            'No hay una salida vigente. Actualiza la programación.',
          ),
        ),
      );
      return;
    }
    await pushPageOnce(
      context,
      AgroPageRoute(builder: (_) => JourneyShareForm(execution: e)),
    );
  }

  bool get _startingBlocked =>
      _execution.loading ||
      _execution.saving ||
      _execution.uncertain ||
      _execution.unavailable ||
      _execution.execution?.active == true;

  Future<void> _weather(
    ProducerJourney plan, {
    JourneySchedule? schedule,
  }) async {
    await pushPageOnce(
      context,
      AgroPageRoute(
        builder: (_) => JourneyWeatherView(
          readStops: () => plan.stops,
          readArrivals: () => plannedJourneyArrivals(
            plan.stops,
            plan.calculation,
            schedule == null ? plan.departure : schedule.next,
          ),
        ),
      ),
    );
  }

  Future<void> _scheduleAction(JourneySchedule schedule, String action) async {
    if (_schedules.saving || _execution.saving) return;
    final plan =
        _model.journeys.where((j) => j.id == schedule.journeyId).firstOrNull ??
        schedule.plan;
    switch (action) {
      case 'edit':
        if (plan != null) await _schedule(plan, existing: schedule);
      case 'share':
        await _shareSchedule(schedule);
      case 'weather':
        if (plan != null) await _weather(plan, schedule: schedule);
      case 'suspend':
        await _schedules.changeState(schedule, 'suspendida');
      case 'cancel':
        final yes = await showJourneyDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: const Text('¿Cancelar programación?'),
            content: const Text(
              'Se cancelan las salidas futuras. Se conserva el historial.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(c, false),
                child: const Text('Volver'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(c, true),
                style: JourneyDesign.destructiveFilled,
                child: const Text('Cancelar programación'),
              ),
            ],
          ),
        );
        if (yes == true && mounted) {
          await _schedules.changeState(schedule, 'cancelada');
        }
    }
  }

  Future<void> _startSchedule(JourneySchedule schedule) async {
    if (_startingBlocked) return;
    await _schedules.load();
    if (!mounted) return;
    final next = _schedules.executions
        .where(
          (e) =>
              e.state == 'programada' &&
              e.scheduleId == schedule.id &&
              e.scheduleVersion == schedule.version &&
              (schedule.next == null || e.departure == schedule.next),
        )
        .firstOrNull;
    if (next != null) await _openExecution(id: next.id);
  }

  Widget _scheduleMenu(JourneySchedule s) => PopupMenuButton<String>(
    tooltip: 'Opciones de programación ${s.plan?.title ?? ''}',
    enabled:
        !_schedules.saving &&
        !_schedules.loading &&
        !_execution.saving &&
        (s.state != 'cancelada' || s.plan != null),
    onSelected: (action) =>
        action == 'start' ? _startSchedule(s) : _scheduleAction(s, action),
    itemBuilder: (_) => [
      if (s.state == 'activa')
        PopupMenuItem(
          value: 'start',
          enabled: !_startingBlocked && !_schedules.loading,
          child: const Text('Iniciar salida'),
        ),
      if (s.state != 'cancelada')
        PopupMenuItem(
          value: 'edit',
          enabled:
              s.plan != null || _model.journeys.any((j) => j.id == s.journeyId),
          child: Text(
            s.state == 'suspendida'
                ? 'Reactivar / editar'
                : 'Editar programación',
          ),
        ),
      if (s.state == 'activa')
        const PopupMenuItem(value: 'share', child: Text('Compartir visitas')),
      if (s.plan != null)
        const PopupMenuItem(value: 'weather', child: Text('Clima por parada')),
      if (s.state == 'activa')
        const PopupMenuItem(value: 'suspend', child: Text('Suspender')),
      if (s.state != 'cancelada')
        const PopupMenuItem(
          value: 'cancel',
          child: Text(
            'Cancelar programación',
            style: TextStyle(color: AppColors.error),
          ),
        ),
    ],
  );
  Widget _scheduleCard(JourneySchedule s) => Column(
    children: [
      ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 0, vertical: 4),
        leading: const Icon(Icons.event_outlined, color: AppColors.primary),
        title: Text(
          s.plan?.title ?? 'Recorrido',
          style: Theme.of(context).textTheme.titleSmall,
        ),
        subtitle: Text(
          '${journeyNaturalTime(s.next)} · ${s.state == 'activa'
              ? 'Programado'
              : s.state == 'suspendida'
              ? 'Suspendido'
              : 'Cancelado'}',
        ),
        onTap: s.plan == null ? null : () => _viewPlan(s.plan!),
        trailing: _scheduleMenu(s),
      ),
      const Divider(height: 16),
    ],
  );
  List<Widget> _scheduleCards() => [
    if (_schedules.loading &&
        (!_model.loading || _model.next != null || _schedules.next != null))
      const AgroBrandLoading('Cargando programaciones…', compact: true),
    if (_schedules.unavailable)
      const Text(
        'Programación semanal pendiente de habilitación en el servidor.',
      ),
    if (_schedules.error case final error?)
      Text(error, style: TextStyle(color: Theme.of(context).colorScheme.error)),
    for (final s in _schedules.schedules.where(
      (s) => s.id != _schedules.next?.id,
    ))
      _scheduleCard(s),
    if (!_schedules.loading &&
        !_schedules.unavailable &&
        _schedules.schedules.isEmpty)
      const Text('Programa un recorrido calculado desde Guardados.'),
  ];
  List<Widget> _executionCards() => [
    for (final e in _schedules.executions.where(
      (e) =>
          !e.active &&
          (e.startedAt != null ||
              e.departure.isBefore(DateTime.now()) ||
              e.state == 'cancelada'),
    ))
      Column(
        children: [
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(
              Icons.history_outlined,
              color: AppColors.primary,
            ),
            title: Text(
              e.plan.title,
              style: Theme.of(context).textTheme.titleSmall,
            ),
            subtitle: Text(
              '${journeyNaturalTime(e.departure)}\n${e.state == 'programada' ? 'Salida pasada · sin ejecución' : executionStateLabel(e.state)} · ${e.plan.stops.length} paradas · ${((e.plan.distanceMeters ?? 0) / 1000).toStringAsFixed(1)} km',
            ),
            trailing: PopupMenuButton<String>(
              tooltip: 'Opciones de salida ${e.plan.title}',
              onSelected: (_) => _plan(
                draft: JourneyDraft(
                  title: 'Copia de ${e.plan.title}',
                  stops: e.plan.stops,
                  departure: e.plan.departure,
                  calculation: e.plan.calculation,
                ),
              ),
              itemBuilder: (_) => [
                const PopupMenuItem(
                  value: 'copy',
                  child: Text('Reutilizar esta salida'),
                ),
              ],
            ),
          ),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              onPressed:
                  (e.startedAt == null && e.state != 'programada') ||
                      (e.state == 'programada' && !_canStartScheduled(e)) ||
                      _execution.loading ||
                      _execution.saving
                  ? null
                  : () => _openExecution(id: e.id),
              child: Text(
                e.state == 'programada' ? 'Iniciar esta salida' : 'Ver resumen',
              ),
            ),
          ),
          const Divider(height: 16),
        ],
      ),
  ];
  Widget _empty(String title, String body) =>
      JourneyFeedback(body, title: title);
  Future<void> _viewPlan(ProducerJourney journey) async {
    _viewingPlan = true;
    try {
      await pushPageOnce<void>(
        context,
        AgroPageRoute(
          builder: (_) => JourneyPlannerView(
            readOnly: true,
            showTiles: widget.showTiles,
            draft: JourneyDraft(
              id: journey.id,
              title: journey.title,
              stops: journey.stops,
              departure: journey.departure,
              calculation: journey.calculation,
            ),
            onStart: journey.status == 'cancelado' || _startingBlocked
                ? null
                : () => _openExecution(journeyId: journey.id),
            onSchedule: journey.status == 'cancelado'
                ? null
                : () => _schedule(journey),
          ),
        ),
      );
    } finally {
      _viewingPlan = false;
    }
  }

  Future<void> _planAction(ProducerJourney journey, String action) async {
    if (action == 'schedule') {
      await _schedule(journey);
      return;
    }
    if (action == 'weather') {
      await _weather(journey);
      return;
    }
    final edit = action == 'edit' && journey.status == 'borrador';
    await _plan(
      draft: JourneyDraft(
        id: edit ? journey.id : null,
        title: edit ? journey.title : 'Copia de ${journey.title}',
        stops: journey.stops,
        departure: journey.departure,
        calculation: journey.calculation,
      ),
    );
  }

  Widget _planMenu(ProducerJourney j) => PopupMenuButton<String>(
    tooltip: 'Opciones del recorrido ${j.title}',
    enabled: !_schedules.saving && !_execution.saving,
    onSelected: (action) => _planAction(j, action),
    itemBuilder: (_) => [
      PopupMenuItem(
        value: 'edit',
        child: Text(
          j.status == 'borrador'
              ? 'Abrir planificador'
              : 'Abrir copia en planificador',
        ),
      ),
      const PopupMenuItem(value: 'copy', child: Text('Duplicar recorrido')),
      PopupMenuItem(
        value: 'schedule',
        enabled: j.calculation != null && !_schedules.saving,
        child: const Text('Programar salida'),
      ),
      const PopupMenuItem(value: 'weather', child: Text('Clima por parada')),
    ],
  );
  Widget _card(ProducerJourney j) => Card(
    margin: const EdgeInsets.only(bottom: 8),
    child: ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      leading: const Icon(Icons.route_outlined, color: AppColors.primary),
      title: Text(j.title, style: Theme.of(context).textTheme.titleSmall),
      subtitle: Text(
        '${j.stops.length} paradas${j.distanceMeters == null ? '' : ' · ${(j.distanceMeters! / 1000).toStringAsFixed(1)} km'}${j.durationSeconds == null ? '' : ' · ${journeyDuration(j.durationSeconds!)}'} · ${j.status == 'cancelado'
            ? 'Cancelado'
            : j.calculation == null
            ? 'Borrador'
            : 'Guardado'}',
      ),
      onTap: j.calculation == null
          ? () => _planAction(j, 'edit')
          : () => _viewPlan(j),
      trailing: _planMenu(j),
    ),
  );

  @override
  Widget build(BuildContext context) =>
      JourneyDesign(builder: _buildJourneyContent);

  Widget _buildJourneyContent(BuildContext context) => ProfileSubpage(
    neutral: false,
    title: 'Mis recorridos',
    child: ListenableBuilder(
      listenable: Listenable.merge([_model, _schedules, _execution]),
      builder: (context, _) {
        final journeys = _model.journeys
            .where(
              (j) => _section == 3
                  ? j.status != 'cancelado' && j.calculation != null
                  : _section == 1
                  ? j.status != 'cancelado' && j.calculation == null
                  : _section == 2
                  ? j.status == 'cancelado' ||
                        (j.departure?.isBefore(DateTime.now()) ?? false)
                  : j.status == 'publicado' &&
                        (j.departure?.isAfter(DateTime.now()) ?? false),
            )
            .toList();
        return RefreshIndicator(
          onRefresh: () async {
            await Future.wait([
              _model.load(),
              _schedules.load(),
              _execution.load(),
            ]);
          },
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(16),
            children: [
              _executionStatus(),
              Text(
                'Próxima salida',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 12),
              if ((_model.loading || _schedules.loading) &&
                  _schedules.next == null &&
                  _model.next == null)
                const AgroBrandLoading(
                  'Cargando tus recorridos…',
                  compact: true,
                )
              else if (_schedules.next case final nextSchedule?)
                _scheduleCard(nextSchedule)
              else if (_model.next case final next?)
                _card(next)
              else
                _empty(
                  'Sin salidas programadas',
                  'Calcula y guarda un recorrido para programarlo.',
                ),
              const SizedBox(height: 4),
              LayoutBuilder(
                builder: (context, bounds) {
                  final stacked =
                      MediaQuery.textScalerOf(context).scale(14) > 22 ||
                      bounds.maxWidth < 300;
                  final width = stacked
                      ? bounds.maxWidth
                      : (bounds.maxWidth - 16) / 3;
                  return Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      _shortcut(
                        'Crear recorrido',
                        Icons.add_circle_outline,
                        width,
                        () => _plan(),
                      ),
                      _shortcut(
                        'Puntos frecuentes',
                        Icons.bookmark_border,
                        width,
                        () => context.pushOnce(AppRoutes.frequentPoints),
                      ),
                      _shortcut(
                        'Solicitudes de visita',
                        Icons.event_available_outlined,
                        width,
                        () => context.pushOnce(AppRoutes.visitRequests),
                      ),
                    ],
                  );
                },
              ),
              if (_model.error case final error?)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: JourneyFeedback(
                    error,
                    isError: true,
                    onRetry: _model.load,
                  ),
                ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Mis rutas',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                  ),
                  PopupMenuButton<int>(
                    tooltip: 'Ver secciones',
                    initialValue: _section,
                    onSelected: (i) => setState(() => _section = i),
                    itemBuilder: (_) => [
                      for (final i in [3, 1, 0, 2])
                        CheckedPopupMenuItem(
                          value: i,
                          checked: _section == i,
                          child: Text(
                            [
                              'Programados',
                              'Borradores',
                              'Historial',
                              'Guardados',
                            ][i],
                          ),
                        ),
                    ],
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            [
                              'Programados',
                              'Borradores',
                              'Historial',
                              'Guardados',
                            ][_section],
                          ),
                          const Icon(Icons.expand_more),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (_section == 1) ...[
                if (_model.drafts.isNotEmpty)
                  const Padding(
                    padding: EdgeInsets.only(bottom: 8),
                    child: Text(
                      'Sin guardar · disponibles durante esta sesión.',
                    ),
                  ),
                for (var i = 0; i < _model.drafts.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: AgroPanel(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 4,
                      ),
                      onTap: () => _plan(draft: _model.drafts[i], index: i),
                      child: ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(
                          Icons.edit_note_outlined,
                          color: AppColors.primary,
                        ),
                        title: Text(_model.drafts[i].title),
                        subtitle: Text(
                          '${_model.drafts[i].stops.length} paradas · borrador de sesión',
                        ),
                        trailing: const Icon(Icons.chevron_right),
                      ),
                    ),
                  ),
              ],
              if (_section == 0) ..._scheduleCards(),
              if (_section == 2) ..._executionCards(),
              for (final journey in journeys) _card(journey),
              if (!_model.loading &&
                  journeys.isEmpty &&
                  (_section != 0 ||
                      (_schedules.schedules.isEmpty &&
                          !_schedules.unavailable)) &&
                  (_section != 2 ||
                      _schedules.executions
                          .where((e) => !e.active)
                          .every(
                            (e) =>
                                e.startedAt == null &&
                                e.state != 'cancelada' &&
                                e.departure.isAfter(DateTime.now()),
                          )) &&
                  (_section != 1 || _model.drafts.isEmpty))
                _empty(
                  _section == 2
                      ? 'Sin recorridos anteriores'
                      : 'Aún no hay recorridos en esta sección',
                  'Crea tu primer recorrido con el botón superior.',
                ),
            ],
          ),
        );
      },
    ),
  );
}
