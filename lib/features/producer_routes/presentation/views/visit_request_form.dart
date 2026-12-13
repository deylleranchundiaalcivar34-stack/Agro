import '../widgets/journey_design.dart';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/widgets/agro_page_app_bar.dart';
import '../../../map/presentation/widgets/map_point_picker.dart';
import '../../data/models/journey_schedule.dart';
import '../../data/models/shared_journey.dart';
import '../../data/repositories/visit_requests_repository.dart';
import '../viewmodels/visit_requests_viewmodel.dart';
import '../widgets/visit_duration_selector.dart';

Future<DateTime?> pickVisitTime(BuildContext context, DateTime initial) async {
  final wall = EcuadorClock.wall(initial),
      today = EcuadorClock.wall(DateTime.now());
  final date = await showDatePicker(
    context: context,
    initialDate: wall.isBefore(today) ? today : wall,
    firstDate: DateTime(today.year, today.month, today.day),
    lastDate: DateTime(today.year + 2),
  );
  if (date == null || !context.mounted) return null;
  final time = await showTimePicker(
    context: context,
    initialTime: TimeOfDay(hour: wall.hour, minute: wall.minute),
  );
  return time == null
      ? null
      : EcuadorClock.instant(date, time.hour, time.minute);
}

class VisitRequestForm extends StatefulWidget {
  const VisitRequestForm({
    super.key,
    required this.journey,
    this.repository,
    this.showTiles = true,
  });
  final SharedJourney journey;
  final VisitRequestsRepository? repository;
  final bool showTiles;
  @override
  State<VisitRequestForm> createState() => _VisitRequestFormState();
}

class _VisitRequestFormState extends State<VisitRequestForm> {
  late final model = VisitRequestsViewModel(
    widget.repository ?? VisitRequestsRepository(),
  );
  final id = const Uuid().v4(),
      name = TextEditingController(),
      map = MapController();
  final form = GlobalKey<FormState>();
  LatLng? selected;
  DateTime time = DateTime.now().add(const Duration(hours: 1));
  int minutes = 15;
  String? validation;
  @override
  void dispose() {
    model.dispose();
    name.dispose();
    map.dispose();
    super.dispose();
  }

  Future<void> save() async {
    if (!form.currentState!.validate()) return;
    if (selected == null || !time.isAfter(DateTime.now())) {
      setState(
        () => validation = 'Selecciona tu punto comercial y un horario futuro.',
      );
      return;
    }
    final ok = await model.run(
      () => model.repository.create(
        id: id,
        sharedId: widget.journey.id,
        name: name.text.trim(),
        latitude: selected!.latitude,
        longitude: selected!.longitude,
        time: time,
        minutes: minutes,
      ),
    );
    if (ok && mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) =>
      JourneyDesign(builder: _buildJourneyContent);

  Widget _buildJourneyContent(BuildContext context) => ListenableBuilder(
    listenable: model,
    builder: (context, _) => PopScope(
      canPop: !model.busy,
      child: Scaffold(
        appBar: AgroPageAppBar(
          title: 'Solicitar visita',
          backEnabled: !model.busy,
          onBack: () {
            if (!model.busy) Navigator.pop(context);
          },
        ),
        body: SafeArea(
          child: Form(
            key: form,
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(
                  'Para ${widget.journey.producer}',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const Text(
                  'Comparte únicamente un punto comercial. Solo este productor recibirá sus datos.',
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: name,
                  enabled: !model.busy,
                  maxLength: 80,
                  decoration: const InputDecoration(
                    labelText: 'Nombre del lugar comercial',
                  ),
                  validator: (v) => v == null || v.trim().isEmpty
                      ? 'Escribe un nombre.'
                      : null,
                ),
                const Text('Toca el mapa para elegir dónde recibir la visita.'),
                SizedBox(
                  height: 230,
                  child: MapPointPicker(
                    controller: map,
                    initialCenter: widget.journey.points.first.point,
                    initialZoom: 14,
                    onMapReady: () {},
                    showTiles: widget.showTiles,
                    selectedPoint: selected,
                    onSelect: (p) {
                      if (!model.busy) setState(() => selected = p);
                    },
                  ),
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.schedule),
                  title: const Text('Horario solicitado · Ecuador'),
                  subtitle: Text(EcuadorClock.format(time)),
                  trailing: const Icon(Icons.edit_outlined),
                  onTap: model.busy
                      ? null
                      : () async {
                          final value = await pickVisitTime(context, time);
                          if (value != null && mounted) {
                            setState(() => time = value);
                          }
                        },
                ),
                VisitDurationSelector(
                  enabled: !model.busy,
                  value: minutes,
                  onChanged: (v) {
                    if (!model.busy) setState(() => minutes = v);
                  },
                ),
                if (validation != null) Text(validation!),
                if (model.error != null)
                  Text(
                    model.error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: model.busy ? null : save,
                  child: Text(model.busy ? 'Enviando…' : 'Enviar solicitud'),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
