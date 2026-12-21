import '../widgets/journey_calculation_summary.dart';
import '../widgets/journey_feedback.dart';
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
import '../widgets/visit_request_message.dart';

Future<DateTime?> pickVisitTime(BuildContext context, DateTime initial) async {
  final wall = EcuadorClock.wall(initial),
      today = EcuadorClock.wall(DateTime.now());
  final lastDate = DateTime(today.year + 2);
  final date = await showDatePicker(
    context: context,
    initialDate: wall.isBefore(today)
        ? today
        : wall.isAfter(lastDate)
        ? lastDate
        : wall,
    firstDate: DateTime(today.year, today.month, today.day),
    lastDate: lastDate,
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
      message = TextEditingController(),
      map = MapController();
  final form = GlobalKey<FormState>();
  late final producerName = model.repository.publicProducerName(
    widget.journey.producerId,
  );
  LatLng? selected;
  DateTime time = DateTime.now().add(const Duration(hours: 1));
  int minutes = 15;
  String? validation;
  bool _preparingMessage = true, _messageSupported = false, _confirming = false;
  late final String? _senderAccount;

  @override
  void initState() {
    super.initState();
    _senderAccount = model.repository.account;
    message.text = visitRequestMessage(widget.journey);
    _prepareMessage();
  }

  Future<void> _prepareMessage() async {
    final initial = message.text;
    final owner = _senderAccount;
    final values = await Future.wait<Object?>([
      model.repository.publicBuyerName().catchError((_) => null),
      model.repository.supportsVisitMessage(),
    ]);
    if (!mounted) return;
    setState(() {
      if (owner == model.repository.account && message.text == initial) {
        message.text = visitRequestMessage(
          widget.journey,
          buyerName: values[0] as String?,
        );
      }
      _messageSupported =
          owner == model.repository.account && values[1] == true;
      _preparingMessage = false;
    });
  }

  @override
  void dispose() {
    model.dispose();
    name.dispose();
    message.dispose();
    map.dispose();
    super.dispose();
  }

  Future<void> save() async {
    if (model.busy || model.loading || _preparingMessage || _confirming) return;
    if (_senderAccount == null || _senderAccount != model.repository.account) {
      setState(() => validation = 'La sesión cambió. Vuelve a abrir la solicitud.');
      return;
    }
    if (!form.currentState!.validate()) return;
    if (selected == null || !time.isAfter(DateTime.now())) {
      setState(
        () => validation = 'Selecciona tu punto comercial y un horario futuro.',
      );
      return;
    }
    setState(() => validation = null);
    final draft = message.text.trim();
    FocusScope.of(context).unfocus();
    setState(() => _confirming = true);
    var closing = false;
    void decide(BuildContext dialog, bool result) {
      if (closing) return;
      closing = true;
      Navigator.pop(dialog, result);
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        scrollable: true,
        title: const Text('Revisar visita'),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '${name.text.trim()} · ${EcuadorClock.format(time)} · $minutes min · Ecuador',
              ),
              if (draft.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(draft),
              ],
              const SizedBox(height: 12),
              Text(
                _messageSupported && draft.isNotEmpty
                    ? 'El productor recibirá la solicitud y este mensaje adjunto.'
                    : 'Se enviará solo la solicitud estructurada. El mensaje no se enviará.',
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => decide(dialog, false),
            child: const Text('Seguir editando'),
          ),
          FilledButton(
            onPressed: () => decide(dialog, true),
            child: const Text('Confirmar solicitud'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    setState(() => _confirming = false);
    if (confirmed != true) return;
    if (_senderAccount != model.repository.account) {
      setState(() => validation = 'La sesión cambió. Vuelve a abrir la solicitud.');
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
        message: _messageSupported && draft.isNotEmpty ? draft : null,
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
          neutral: false,
          title: 'Solicitar visita',
          backEnabled: !model.busy,
          onBack: () {
            if (!model.busy) Navigator.pop(context);
          },
        ),
        body: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: Form(
                  key: form,
                  child: SingleChildScrollView(
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        FutureBuilder<String?>(
                          future: producerName,
                          builder: (context, snapshot) => Text(
                            'Para ${snapshot.data ?? 'Productor'}',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'Selecciona tu lugar comercial. Solo este productor recibirá la ubicación.',
                        ),
                        const SizedBox(height: 12),
                        SizedBox(
                          height: (MediaQuery.sizeOf(context).height * .36)
                              .clamp(200.0, 320.0),
                          child: IgnorePointer(
                            ignoring: model.busy,
                            child: Semantics(
                              label: 'Ubicación de la visita comercial',
                              hint: 'Toca el mapa para seleccionar el lugar.',
                              child: MapPointPicker(
                                controller: map,
                                initialCenter:
                                    widget.journey.points.firstOrNull?.point ??
                                    const LatLng(-1.67, -78.65),
                                initialZoom: 14,
                                onMapReady: () {},
                                showTiles: widget.showTiles,
                                selectedPoint: selected,
                                onSelect: (p) {
                                  if (!model.busy) {
                                    setState(() {
                                      selected = p;
                                      validation = null;
                                    });
                                  }
                                },
                              ),
                            ),
                          ),
                        ),
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(Icons.schedule),
                          title: const Text('Fecha y hora · Ecuador'),
                          subtitle: Text(journeyNaturalTime(time)),
                          trailing: const Icon(Icons.edit_outlined),
                          onTap: model.busy
                              ? null
                              : () async {
                                  final value = await pickVisitTime(
                                    context,
                                    time,
                                  );
                                  if (value != null && mounted && !model.busy) {
                                    setState(() {
                                      time = value;
                                      validation = null;
                                    });
                                  }
                                },
                        ),
                        TextFormField(
                          controller: name,
                          enabled: !model.busy,
                          maxLength: 80,
                          textCapitalization: TextCapitalization.sentences,
                          textInputAction: TextInputAction.done,
                          decoration: const InputDecoration(
                            labelText: 'Nombre del lugar comercial',
                            counterText: '',
                          ),
                          validator: (v) => v == null || v.trim().isEmpty
                              ? 'Escribe un nombre.'
                              : null,
                        ),
                        ExpansionTile(
                          tilePadding: EdgeInsets.zero,
                          title: const Text('Mensaje para el productor'),
                          subtitle: Text(
                            _preparingMessage
                                ? 'Preparando borrador…'
                                : _messageSupported
                                ? 'Revisa y edita antes de confirmar'
                                : 'Borrador local · el servidor aún no permite adjuntarlo',
                          ),
                          children: [
                            TextFormField(
                              key: const Key('visit-request-message'),
                              controller: message,
                              enabled: !model.busy && !_confirming,
                              minLines: 3,
                              maxLines: 5,
                              maxLength: 1000,
                              textCapitalization: TextCapitalization.sentences,
                              decoration: const InputDecoration(
                                labelText: 'Mensaje editable',
                                helperText: 'No se envía ningún mensaje de chat automáticamente.',
                                helperMaxLines: 2,
                              ),
                            ),
                          ],
                        ),
                        ExpansionTile(
                          tilePadding: EdgeInsets.zero,
                          enabled: !model.busy,
                          title: Text('Permanencia · $minutes min'),
                          children: [
                            VisitDurationSelector(
                              enabled: !model.busy,
                              value: minutes,
                              onChanged: (v) {
                                if (!model.busy) setState(() => minutes = v);
                              },
                            ),
                          ],
                        ),
                        if (validation ?? model.error case final error?)
                          JourneyFeedback(error, isError: true),
                      ],
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed:
                        model.busy ||
                            model.loading ||
                            _preparingMessage ||
                            _confirming
                        ? null
                        : save,
                    child: Text(model.busy ? 'Enviando…' : 'Enviar solicitud'),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
