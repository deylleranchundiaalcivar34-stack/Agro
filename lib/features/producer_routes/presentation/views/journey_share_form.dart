import '../widgets/journey_feedback.dart';
import '../../../../core/widgets/agro_brand_loading.dart';
import '../widgets/journey_design.dart';

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/widgets/unsaved_changes_guard.dart';
import '../viewmodels/journey_foreground_session.dart';

import '../../../../core/widgets/agro_page_app_bar.dart';
import '../../data/models/journey_schedule.dart';
import '../../data/models/shared_journey.dart';
import '../../data/repositories/journey_sharing_repository.dart';
import '../../data/repositories/journey_schedule_repository.dart';

class JourneyShareForm extends StatefulWidget {
  const JourneyShareForm({super.key, required this.execution, this.repository});
  final JourneyExecution execution;
  final JourneySharingRepository? repository;
  @override
  State<JourneyShareForm> createState() => _JourneyShareFormState();
}

class _JourneyShareFormState extends State<JourneyShareForm> {
  late final repo = widget.repository ?? JourneySharingRepository();
  final title = TextEditingController(text: 'Visitas comerciales');
  late final labels = [
    for (final _ in widget.execution.plan.stops) TextEditingController(),
  ];
  late final selected = List.filled(labels.length, false),
      times = List.filled(labels.length, false);
  JourneyShareAuthorization? authorization;
  bool loading = true, saving = false, active = false, ready = false;
  String? error;
  final _guard = GlobalKey<UnsavedChangesGuardState>();
  String? _baseline;
  String get _signature => jsonEncode([
    active,
    title.text,
    selected,
    times,
    labels.map((c) => c.text).toList(),
  ]);
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (mounted) {
      setState(() {
        loading = true;
        ready = false;
        error = null;
      });
    }
    try {
      final value = await repo.authorization(widget.execution.id);
      if (!mounted) return;
      for (var i = 0; i < labels.length; i++) {
        selected[i] = false;
        times[i] = false;
        labels[i].clear();
      }
      active = false;
      title.text = 'Visitas comerciales';
      authorization = value;
      if (value != null) {
        title.text = value.title;
        active = value.active;
        for (final s in value.selection) {
          final i = s['orden'] as int;
          if (i < labels.length) {
            selected[i] = true;
            times[i] = s['horario'] == true;
            labels[i].text = s['etiqueta'];
          }
        }
      }
      ready = true;
      _baseline = _signature;
    } on SchedulingUnavailable {
      error =
          'Compartir recorridos está pendiente de habilitación en el servidor.';
    } catch (_) {
      error = 'No se pudo consultar la autorización. Reintenta.';
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> _save() async {
    if (!ready || saving) return;
    final points = <Map<String, dynamic>>[
      for (var i = 0; i < labels.length; i++)
        if (selected[i])
          {'orden': i, 'etiqueta': labels[i].text.trim(), 'horario': times[i]},
    ];
    if (active &&
        (title.text.trim().isEmpty ||
            points.isEmpty ||
            points.any((p) => (p['etiqueta'] as String).isEmpty))) {
      setState(
        () => error = 'Elige al menos un punto y escribe sus nombres públicos.',
      );
      return;
    }
    setState(() {
      saving = true;
      error = null;
    });
    try {
      if (!active) {
        context
            .read<JourneyForegroundSession?>()
            ?.sharing
            .blockLocationSharing();
        await repo.revoke(widget.execution.id);
      } else {
        await repo.save(
          widget.execution.id,
          version: authorization?.version,
          active: active,
          location:
              active &&
              widget.execution.active &&
              authorization?.location == true,
          title: title.text.trim(),
          points: points,
        );
      }
      if (mounted) await _guard.currentState?.leave(saved: true, result: true);
    } catch (e) {
      if (mounted) {
        setState(
          () => error = e is StateError ? e.message.toString() : 'No se confirmó el guardado. Actualiza la autorización antes de reintentar.',
        );
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> _stopSharing() async {
    if (!ready || saving) return;
    setState(() => active = false);
    await _save();
  }

  @override
  void dispose() {
    title.dispose();
    for (final c in labels) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      JourneyDesign(builder: _buildJourneyContent);

  Widget _buildJourneyContent(BuildContext context) => UnsavedChangesGuard(
    key: _guard,
    isDirty: () => _baseline != null && _baseline != _signature,
    isBusy: () => saving,
    builder: (context, back) => Scaffold(
      appBar: AgroPageAppBar(
        neutral: false,
        title: 'Compartir visitas comerciales',
        onBack: back,
        backEnabled: !saving,
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.all(16),
                children: [
                  if (loading)
                    const AgroBrandLoading('Cargando…', compact: true),
                  if (error != null) JourneyFeedback(error!, isError: true),
                  if (error != null && ready)
                    TextButton(
                      onPressed: saving ? null : _load,
                      child: const Text('Actualizar autorización'),
                    ),
                  if (!ready && !loading)
                    TextButton(
                      onPressed: _load,
                      child: const Text('Reintentar'),
                    ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Compartir visitas comerciales'),
                    subtitle: const Text(
                      'Solo se muestran los puntos que selecciones.',
                    ),
                    value: active,
                    onChanged: ready && !saving
                        ? (v) => setState(() => active = v)
                        : null,
                  ),
                  TextField(
                    controller: title,
                    maxLength: 80,
                    enabled: ready && !saving,
                    decoration: const InputDecoration(
                      labelText: 'Título público',
                      counterText: '',
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'Usa nombres comerciales, sin datos personales. Los nombres de esta lista son privados.',
                  ),
                  for (var i = 0; i < labels.length; i++) ...[
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      title: Text(
                        '${String.fromCharCode(65 + i)} · ${widget.execution.plan.stops[i].name}',
                      ),
                      value: selected[i],
                      onChanged: ready && !saving
                          ? (v) => setState(() => selected[i] = v == true)
                          : null,
                    ),
                    if (selected[i]) ...[
                      TextField(
                        controller: labels[i],
                        maxLength: 80,
                        enabled: ready && !saving,
                        decoration: const InputDecoration(
                          labelText: 'Nombre comercial visible',
                          hintText: 'Ej. Mercado municipal',
                          counterText: '',
                        ),
                      ),
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Mostrar horario estimado'),
                        value: times[i],
                        onChanged: ready && !saving
                            ? (v) => setState(() => times[i] = v == true)
                            : null,
                      ),
                    ],
                    if (i < labels.length - 1) const Divider(),
                  ],
                  const SizedBox(height: 16),
                  Text(
                    'Ubicación en vivo',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  Text(
                    authorization?.location == true
                        ? 'Autorizada para esta ejecución, solo en primer plano.'
                        : 'No autorizada. Se activa por separado desde las opciones del recorrido activo.',
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'No se publica el trazado completo ni los puntos no seleccionados.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  FilledButton(
                    onPressed: ready && !saving ? _save : null,
                    child: Text(saving ? 'Guardando…' : 'Aplicar autorización'),
                  ),
                  if (authorization?.active == true)
                    TextButton.icon(
                      onPressed: ready && !saving ? _stopSharing : null,
                      icon: const Icon(Icons.visibility_off_outlined),
                      label: const Text('Dejar de compartir'),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
