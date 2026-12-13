import '../../data/models/journey_schedule.dart';
import '../../data/repositories/journey_schedule_repository.dart';
import '../viewmodels/journey_schedules_viewmodel.dart';
import '../widgets/journey_weather_button.dart';
import 'journey_schedule_form.dart';
import 'journey_execution_view.dart';
import '../viewmodels/journey_execution_viewmodel.dart';
import 'journey_share_form.dart';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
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
    this.openPlanner = false,
    this.initialPoint,
  });
  final ProducerJourneysRepository? repository;
  final JourneyScheduleRepository? scheduleRepository;
  final bool showTiles;
  final bool openPlanner;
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
  int _section = 0;
  @override
  void initState() {
    super.initState();
    _model.load();
    _schedules.load();
    _execution.load();
    if (widget.openPlanner) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _plan();
      });
    }
  }

  @override
  void dispose() {
    _schedules.dispose();
    _execution.dispose();
    _model.dispose();
    super.dispose();
  }

  Future<void> _plan({JourneyDraft? draft, int? index}) async {
    final result = await Navigator.push<JourneyDraft>(
      context,
      MaterialPageRoute(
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
      setState(() => _section = 1);
    }
  }

  String _date(DateTime? d) =>
      d == null ? 'Sin fecha de salida' : EcuadorClock.format(d);
  Future<void> _openExecution({String? id, String? journeyId}) async {
    if (_execution.loading || _execution.saving || _execution.uncertain) return;
    if (journeyId != null) {
      await _execution.start(journeyId: journeyId);
    } else if (id != null) {
      await _execution.load(id: id);
      if (_execution.execution?.id == id &&
          _execution.execution?.state == 'programada') {
        await _execution.start(executionId: id);
      }
    }
    if (!mounted) return;
    if (_execution.execution != null &&
        !_execution.uncertain &&
        (id == null || _execution.execution!.id == id)) {
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => JourneyExecutionView(
            model: _execution,
            showTiles: widget.showTiles,
          ),
        ),
      );
      if (mounted) await Future.wait([_execution.load(), _schedules.load()]);
    }
  }

  Widget _executionStatus() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (_execution.loading) const Text('Recuperando recorrido activo…'),
      if (_execution.execution?.active == true)
        FilledButton.icon(
          onPressed: _execution.saving || _execution.loading
              ? null
              : () => _openExecution(),
          icon: const Icon(Icons.route),
          label: Text('Continuar: ${_execution.execution!.plan.title}'),
        ),
      if (_execution.error case final error?)
        Text(
          error,
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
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
          child: const Text('Reintentar inicio sin duplicarlo'),
        ),
      if (_execution.error != null && !_execution.uncertain)
        TextButton(
          onPressed: _execution.loading || _execution.saving
              ? null
              : () => _execution.load(),
          child: const Text('Actualizar ejecución'),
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
    await Navigator.push(
      context,
      MaterialPageRoute(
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
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'No hay una salida vigente. Actualiza la programación.',
          ),
        ),
      );
      return;
    }
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => JourneyShareForm(execution: e)),
    );
  }

  Widget _scheduleCard(JourneySchedule s) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: AgroPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            s.plan?.title ?? 'Recorrido',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          Text('${s.kind == 'unico' ? 'Una vez' : 'Semanal'} · ${s.state}'),
          if (s.kind == 'semanal')
            Text(
              s.days
                  .map(
                    (d) => [
                      'Lun',
                      'Mar',
                      'Mié',
                      'Jue',
                      'Vie',
                      'Sáb',
                      'Dom',
                    ][d - 1],
                  )
                  .join(' · '),
            ),
          Text(EcuadorClock.format(s.next)),
          if (s.plan != null)
            JourneyWeatherButton(
              readStops: () => s.plan!.stops,
              readArrivals: () => plannedJourneyArrivals(
                s.plan!.stops,
                s.plan!.calculation,
                s.next,
              ),
            ),
          Wrap(
            spacing: 8,
            children: [
              if (s.state == 'activa')
                TextButton.icon(
                  onPressed: _schedules.loading
                      ? null
                      : () => _shareSchedule(s),
                  icon: const Icon(Icons.share_outlined),
                  label: const Text('Compartir visitas'),
                ),
              if (s.state == 'activa')
                TextButton.icon(
                  onPressed:
                      _execution.loading ||
                          _execution.saving ||
                          _execution.uncertain ||
                          _execution.unavailable ||
                          _execution.execution?.active == true
                      ? null
                      : () async {
                          await _schedules.load();
                          final rows = _schedules.executions
                              .where(
                                (e) =>
                                    e.state == 'programada' &&
                                    e.scheduleId == s.id &&
                                    e.scheduleVersion == s.version &&
                                    (s.next == null || e.departure == s.next),
                              )
                              .toList();
                          if (rows.isNotEmpty) {
                            await _openExecution(id: rows.first.id);
                          }
                        },
                  icon: const Icon(Icons.play_arrow),
                  label: const Text('Iniciar salida'),
                ),
              if (s.state != 'cancelada')
                TextButton(
                  onPressed: _schedules.saving
                      ? null
                      : () => _schedule(
                          _model.journeys
                                  .where((j) => j.id == s.journeyId)
                                  .firstOrNull ??
                              s.plan!,
                          existing: s,
                        ),
                  child: Text(
                    s.state == 'suspendida' ? 'Reactivar / editar' : 'Editar',
                  ),
                ),
              if (s.state == 'activa')
                TextButton(
                  onPressed: _schedules.saving
                      ? null
                      : () => _schedules.changeState(s, 'suspendida'),
                  child: const Text('Suspender'),
                ),
              if (s.state != 'cancelada')
                TextButton(
                  onPressed: _schedules.saving
                      ? null
                      : () async {
                          final yes = await showDialog<bool>(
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
                                  child: const Text('Cancelar programación'),
                                ),
                              ],
                            ),
                          );
                          if (yes == true) {
                            await _schedules.changeState(s, 'cancelada');
                          }
                        },
                  child: const Text('Cancelar'),
                ),
            ],
          ),
        ],
      ),
    ),
  );
  List<Widget> _scheduleCards() => [
    if (_schedules.loading)
      const AgroBrandLoading('Cargando programaciones…', compact: true),
    if (_schedules.unavailable)
      const Text(
        'Programación semanal pendiente de habilitación en el servidor.',
      ),
    if (_schedules.error case final error?)
      Text(error, style: TextStyle(color: Theme.of(context).colorScheme.error)),
    if (_schedules.next case final next?) ...[
      Text(
        'Próxima salida · Ecuador continental',
        style: Theme.of(context).textTheme.titleSmall,
      ),
      _scheduleCard(next),
    ],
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
          e.startedAt != null ||
          e.departure.isBefore(DateTime.now()) ||
          e.state == 'cancelada',
    ))
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: AgroPanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(e.plan.title, style: Theme.of(context).textTheme.titleSmall),
              Text(EcuadorClock.format(e.departure)),
              Text(
                e.state == 'programada'
                    ? 'Salida pasada · sin ejecución'
                    : executionStateLabel(e.state),
              ),
              Text(
                '${e.plan.stops.length} paradas · ${((e.plan.distanceMeters ?? 0) / 1000).toStringAsFixed(1)} km',
              ),
              TextButton(
                onPressed:
                    (e.startedAt == null && e.state != 'programada') ||
                        (e.state == 'programada' && !_canStartScheduled(e)) ||
                        _execution.loading ||
                        _execution.saving
                    ? null
                    : () => _openExecution(id: e.id),
                child: Text(
                  e.state == 'programada'
                      ? 'Iniciar esta salida'
                      : 'Ver ejecución y tiempos reales',
                ),
              ),
              TextButton(
                onPressed: () => _plan(
                  draft: JourneyDraft(
                    title: 'Copia de ${e.plan.title}',
                    stops: e.plan.stops,
                    departure: e.plan.departure,
                    calculation: e.plan.calculation,
                  ),
                ),
                child: const Text('Ver copia de esta salida'),
              ),
            ],
          ),
        ),
      ),
  ];
  Widget _empty(String title, String body) => AgroPanel(
    padding: const EdgeInsets.all(12),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Icon(Icons.route_outlined, size: 28, color: AppColors.primary),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 4),
              Text(body, style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
        ),
      ],
    ),
  );
  Widget _card(ProducerJourney j) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: AgroPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  j.title,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              Chip(
                label: Text(switch (j.status) {
                  'borrador' => 'Borrador',
                  'publicado' => 'Programado',
                  _ => 'Cancelado',
                }),
              ),
            ],
          ),
          Text(
            _date(j.departure),
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (var i = 0; i < j.stops.length && i < 5; i++)
                CircleAvatar(
                  radius: 15,
                  backgroundColor: AppColors.primarySurface,
                  child: Text(
                    String.fromCharCode(65 + i),
                    style: const TextStyle(color: AppColors.primaryDark),
                  ),
                ),
              if (j.stops.length > 5) Text('+${j.stops.length - 5}'),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            '${j.stops.length} paradas'
            '${j.distanceMeters == null ? '' : ' · ${(j.distanceMeters! / 1000).toStringAsFixed(1)} km'}'
            '${j.durationSeconds == null ? '' : ' · ${(j.durationSeconds! / 60).round()} min'}',
          ),
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed:
                j.calculation == null ||
                    j.status == 'cancelado' ||
                    _execution.loading ||
                    _execution.saving ||
                    _execution.uncertain ||
                    _execution.unavailable ||
                    _execution.execution?.active == true
                ? null
                : () => _openExecution(journeyId: j.id),
            icon: const Icon(Icons.play_arrow),
            label: const Text('Iniciar recorrido'),
          ),
          TextButton.icon(
            onPressed: _schedules.saving || j.calculation == null
                ? null
                : () => _schedule(j),
            icon: const Icon(Icons.event_available_outlined),
            label: const Text('Programar salida'),
          ),
          JourneyWeatherButton(
            readStops: () => j.stops,
            readArrivals: () =>
                plannedJourneyArrivals(j.stops, j.calculation, j.departure),
          ),
          if (j.calculation == null)
            const Text('Calcula y guarda la ruta para programar sus horarios.'),
          OutlinedButton.icon(
            onPressed: () => _plan(
              draft: JourneyDraft(
                id: j.status == 'borrador' ? j.id : null,
                title: j.status == 'borrador' ? j.title : 'Copia de ${j.title}',
                stops: j.stops,
                departure: j.departure,
                calculation: j.calculation,
              ),
            ),
            icon: Icon(
              j.status == 'borrador'
                  ? Icons.edit_outlined
                  : Icons.copy_outlined,
            ),
            label: Text(
              j.status == 'borrador'
                  ? 'Editar borrador'
                  : 'Abrir copia en planificador',
            ),
          ),
        ],
      ),
    ),
  );
  @override
  Widget build(BuildContext context) => ProfileSubpage(
    title: 'Mis recorridos',
    child: ListenableBuilder(
      listenable: Listenable.merge([_model, _schedules, _execution]),
      builder: (context, _) {
        final journeys = _model.journeys
            .where(
              (j) => _section == 3
                  ? true
                  : _section == 1
                  ? j.status == 'borrador'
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
            padding: const EdgeInsets.all(16),
            children: [
              Text(
                'Planifica tus visitas comerciales',
                style: Theme.of(context).textTheme.titleLarge
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              const Text(
                'Organiza tus lugares y el orden de tus paradas de forma privada.',
              ),
              const SizedBox(height: 12),
              _executionStatus(),
              FilledButton.icon(
                onPressed: () => _plan(),
                icon: const Icon(Icons.add),
                label: const Text('Crear recorrido'),
              ),
              const SizedBox(height: 12),
              AgroPanel(
                padding: EdgeInsets.zero,
                onTap: () => context.push(AppRoutes.frequentPoints),
                child: const ListTile(
                  leading: Icon(
                    Icons.bookmarks_outlined,
                    color: AppColors.primary,
                  ),
                  title: Text('Puntos frecuentes'),
                  subtitle: Text(
                    'Tus lugares guardados · solo tú puedes verlos',
                  ),
                  trailing: Icon(Icons.chevron_right),
                ),
              ),
              ListTile(
                leading: const Icon(Icons.event_available_outlined),
                title: const Text('Solicitudes de visita'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => context.push(AppRoutes.visitRequests),
              ),
              const SizedBox(height: 16),
              Text(
                'Próxima salida',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 12),
              if (_model.loading)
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
                  'Puedes empezar organizando un borrador con tus paradas.',
                ),
              if (_model.error case final error?)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: AgroPanel(
                    child: Column(
                      children: [
                        Text(error),
                        TextButton(
                          onPressed: _model.load,
                          child: const Text('Reintentar'),
                        ),
                      ],
                    ),
                  ),
                ),
              const SizedBox(height: 16),
              Text('Tus planes', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (var i = 0; i < 4; i++)
                    ChoiceChip(
                      label: Text(
                        [
                          'Programados',
                          'Borradores',
                          'Historial',
                          'Guardados',
                        ][i],
                      ),
                      selected: _section == i,
                      onSelected: (_) => setState(() => _section = i),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              if (_section == 1) ...[
                if (_model.drafts.isNotEmpty)
                  const Padding(
                    padding: EdgeInsets.only(bottom: 8),
                    child: Text(
                      'En esta sesión · se perderán al salir de Mis recorridos.',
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
                      _schedules.executions.every(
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
                  'Los planes guardados aparecerán aquí. Crea un recorrido para organizar tus próximas visitas.',
                ),
            ],
          ),
        );
      },
    ),
  );
}
