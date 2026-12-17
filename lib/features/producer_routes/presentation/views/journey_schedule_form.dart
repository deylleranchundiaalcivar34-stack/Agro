import '../widgets/journey_calculation_summary.dart';
import '../../../../core/widgets/agro_ui.dart';
import '../../../../core/constants/app_colors.dart';
import '../widgets/journey_design.dart';

import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/widgets/unsaved_changes_guard.dart';
import '../../../../core/widgets/agro_page_app_bar.dart';

import '../../data/models/producer_journey.dart';
import '../../data/models/journey_schedule.dart';
import '../viewmodels/journey_schedules_viewmodel.dart';

class JourneyScheduleForm extends StatefulWidget {
  const JourneyScheduleForm({
    super.key,
    required this.journey,
    required this.model,
    this.schedule,
  });
  final ProducerJourney journey;
  final JourneySchedulesViewModel model;
  final JourneySchedule? schedule;
  @override
  State<JourneyScheduleForm> createState() => _JourneyScheduleFormState();
}

class _JourneyScheduleFormState extends State<JourneyScheduleForm> {
  late final String _id = widget.schedule?.id ?? const Uuid().v4();
  late String _kind = widget.schedule?.kind ?? 'unico';
  late DateTime _start =
      widget.schedule?.start ?? EcuadorClock.wall(DateTime.now());
  late DateTime? _end = widget.schedule?.end;
  late TimeOfDay _time = TimeOfDay(
    hour: widget.schedule?.hour ?? 8,
    minute: widget.schedule?.minute ?? 0,
  );
  late final Set<int> _days = {...?widget.schedule?.days};
  String? _validation;
  final _guard = GlobalKey<UnsavedChangesGuardState>();
  late final String _baseline;
  String get _signature =>
      '$_kind|${EcuadorClock.date(_start)}|${_end == null ? '' : EcuadorClock.date(_end!)}|${_time.hour}:${_time.minute}|${(_days.toList()..sort()).join(',')}';
  @override
  void initState() {
    super.initState();
    // Capturar antes de la primera modificación, no al primer regreso.
    _baseline = _signature;
  }

  Future<void> _date(bool end) async {
    final value = await showDatePicker(
      context: context,
      initialDate: end ? (_end ?? _start) : _start,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (value != null && mounted) {
      setState(() {
        if (end) {
          _end = value;
        } else {
          _start = value;
        }
      });
    }
  }

  Future<void> _save() async {
    if (widget.model.saving) return;
    if (_kind == 'semanal' && _days.isEmpty) {
      setState(() => _validation = 'Selecciona al menos un día.');
      return;
    }
    if (_end != null &&
        EcuadorClock.date(_end!).compareTo(EcuadorClock.date(_start)) < 0) {
      setState(
        () => _validation = 'La fecha final debe ser posterior al inicio.',
      );
      return;
    }
    if (_kind == 'unico' &&
        !EcuadorClock.instant(
          _start,
          _time.hour,
          _time.minute,
        ).isAfter(DateTime.now())) {
      setState(() => _validation = 'Selecciona una salida futura.');
      return;
    }
    setState(() => _validation = null);
    final value = JourneySchedule(
      id: _id,
      journeyId: widget.journey.id,
      kind: _kind,
      start: _start,
      end: _kind == 'semanal' ? _end : null,
      hour: _time.hour,
      minute: _time.minute,
      days: _kind == 'semanal' ? (_days.toList()..sort()) : [],
      version: widget.schedule?.version,
    );
    var result = await widget.model.save(value);
    if (!mounted || result == null) return;
    if (result.isNotEmpty) {
      final confirmed = await showJourneyDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Posible cruce de horarios'),
          content: Text(
            'Coincide con: ${result!.join(', ')}. ¿Guardar de todos modos?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Revisar'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Guardar igualmente'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
      result = await widget.model.save(value, acceptConflicts: true);
    }
    if (mounted && result != null && result.isEmpty) {
      await _guard.currentState?.leave(saved: true, result: true);
    }
  }

  DateTime? _nextPreview() {
    final now = DateTime.now().toUtc();
    if (_kind == 'unico') {
      final value = EcuadorClock.instant(_start, _time.hour, _time.minute);
      return value.isAfter(now) ? value : null;
    }
    if (_days.isEmpty) return null;
    final today = EcuadorClock.wall(now);
    final day = DateTime.utc(today.year, today.month, today.day);
    final start = DateTime.utc(_start.year, _start.month, _start.day);
    final base = start.isAfter(day) ? start : day;
    for (var i = 0; i < 8; i++) {
      final date = base.add(Duration(days: i));
      if (_end != null &&
          date.isAfter(DateTime.utc(_end!.year, _end!.month, _end!.day))) {
        return null;
      }
      final value = EcuadorClock.instant(date, _time.hour, _time.minute);
      if (_days.contains(date.weekday) && value.isAfter(now)) return value;
    }
    return null;
  }

  String get _scheduleSummary => _kind == 'unico'
      ? 'Una vez'
      : (_days.toList()..sort())
            .map(
              (d) => ['Lun', 'Mar', 'Mié', 'Jue', 'Vie', 'Sáb', 'Dom'][d - 1],
            )
            .join(' · ');

  @override
  Widget build(BuildContext context) =>
      JourneyDesign(builder: _buildJourneyContent);

  Widget _buildJourneyContent(BuildContext context) => UnsavedChangesGuard(
    key: _guard,
    isDirty: () => _signature != _baseline,
    isBusy: () => widget.model.saving,
    builder: (context, back) => Scaffold(
      appBar: AgroPageAppBar(
        neutral: false,
        onBack: back,
        title: widget.schedule == null
            ? 'Programar recorrido'
            : 'Editar programación',
      ),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: widget.model,
          builder: (context, _) => ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(
                widget.journey.title,
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 8),
              AgroPanel(
                color: AppColors.primarySurface,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Próxima salida',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    Text(
                      _nextPreview() == null
                          ? 'Selecciona una fecha y días disponibles'
                          : journeyNaturalTime(_nextPreview()),
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    if (_scheduleSummary.isNotEmpty)
                      Text('$_scheduleSummary · ${_time.format(context)}'),
                    Text(
                      'Hora de Ecuador continental · vista previa',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final kind in ['unico', 'semanal'])
                    ChoiceChip(
                      label: Text(kind == 'unico' ? 'Una vez' : 'Semanal'),
                      selected: _kind == kind,
                      onSelected: widget.model.saving
                          ? null
                          : (_) => setState(() => _kind = kind),
                    ),
                ],
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(_kind == 'unico' ? 'Fecha de salida' : 'Desde'),
                subtitle: Text(EcuadorClock.date(_start)),
                trailing: const Icon(Icons.calendar_month_outlined),
                onTap: widget.model.saving ? null : () => _date(false),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Hora de salida'),
                subtitle: Text(_time.format(context)),
                trailing: const Icon(Icons.schedule),
                onTap: widget.model.saving
                    ? null
                    : () async {
                        final time = await showTimePicker(
                          context: context,
                          initialTime: _time,
                        );
                        if (time != null && mounted) {
                          setState(() => _time = time);
                        }
                      },
              ),
              if (_kind == 'semanal') ...[
                const Text('Repetir los días'),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (var i = 1; i <= 7; i++)
                      ChoiceChip(
                        label: Text(
                          ['Lun', 'Mar', 'Mié', 'Jue', 'Vie', 'Sáb', 'Dom'][i -
                              1],
                        ),
                        selected: _days.contains(i),
                        onSelected: widget.model.saving
                            ? null
                            : (selected) => setState(() {
                                if (selected) {
                                  _days.add(i);
                                } else {
                                  _days.remove(i);
                                }
                              }),
                      ),
                  ],
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Hasta (opcional)'),
                  subtitle: Text(
                    _end == null ? 'Sin fecha final' : EcuadorClock.date(_end!),
                  ),
                  onTap: widget.model.saving ? null : () => _date(true),
                  trailing: _end == null
                      ? const Icon(Icons.calendar_month_outlined)
                      : IconButton(
                          tooltip: 'Quitar fecha final',
                          onPressed: widget.model.saving
                              ? null
                              : () => setState(() => _end = null),
                          icon: const Icon(Icons.close),
                        ),
                ),
              ],
              const SizedBox(height: 12),
              if (_validation ?? widget.model.error case final error?)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                    error,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: widget.model.saving ? null : _save,
                child: Text(
                  widget.model.saving ? 'Guardando…' : 'Guardar programación',
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
