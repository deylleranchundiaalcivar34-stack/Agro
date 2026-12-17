import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:geolocator/geolocator.dart';

import '../../../core/behavior/device_features.dart';
import '../../../core/widgets/agro_page_app_bar.dart';
import '../../../core/widgets/agro_ui.dart';
import '../../../core/constants/app_colors.dart';
import '../../auth/presentation/viewmodels/auth_viewmodel.dart';
import '../../producer_routes/data/repositories/journey_location_source.dart';
import '../data/assistant_service.dart';
import 'assistant_viewmodel.dart';

class AssistantView extends StatelessWidget {
  const AssistantView({super.key});
  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthViewModel>();
    final owner = auth.currentUser?.id;
    if (owner == null ||
        auth.selectedRole == UserRole.admin ||
        auth.isAdminProducerMode) {
      return Scaffold(
        appBar: const AgroPageAppBar(title: 'Asistente AGRO+'),
        body: const Center(
          child: Text(
            'Disponible para productor y comprador con sesión activa.',
          ),
        ),
      );
    }
    return _Conversation(
      key: ValueKey((owner, auth.selectedRole)),
      owner: owner,
      role: auth.selectedRole.value,
    );
  }
}

class _Conversation extends StatefulWidget {
  const _Conversation({super.key, required this.owner, required this.role});
  final String owner, role;
  @override
  State<_Conversation> createState() => _ConversationState();
}

class _ConversationState extends State<_Conversation> {
  late final model = AssistantViewModel(
    AssistantService(),
    owner: widget.owner,
    role: widget.role,
  );
  final input = TextEditingController();
  bool zone = false, locating = false;
  String? locationNote;
  Future<void> send([String? suggestion]) async {
    if (model.busy || locating) return;
    final question = suggestion ?? input.text;
    if (question.trim().isEmpty) return;
    Map<String, double>? position;
    if (zone) {
      setState(() {
        locating = true;
        locationNote = null;
      });
      try {
        if (await JourneyLocationSource().access(request: true) ==
            JourneyGpsAccess.allowed) {
          final gps = await Geolocator.getCurrentPosition(
            locationSettings: const LocationSettings(
              accuracy: LocationAccuracy.low,
              timeLimit: Duration(seconds: 10),
            ),
          );
          if (DeviceFeatures.instance.isEnabled(DeviceFeature.location)) {
            position = {
              'lat': (gps.latitude * 100).round() / 100,
              'lon': (gps.longitude * 100).round() / 100,
            };
          }
        }
      } catch (_) {
        /* La consulta puede continuar sin GPS. */
      }
      if (!mounted) return;
      setState(() {
        locating = false;
        locationNote = position == null
            ? 'Ubicación no disponible. Consulta sin zona.'
            : 'Zona aproximada compartida solo para esta consulta.';
      });
    }
    if (!mounted) return;
    await model.send(question, zone: position);
    if (mounted && model.error == null) input.clear();
  }

  @override
  void dispose() {
    input.dispose();
    model.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: model,
    builder: (context, _) {
      final busy = model.busy || locating;
      return Scaffold(
        appBar: AgroPageAppBar(
          title: 'Asistente AGRO+',
          actions: [
            IconButton(
              tooltip: 'Borrar conversación temporal',
              onPressed: busy ? null : model.clear,
              icon: const Icon(Icons.delete_outline),
            ),
          ],
        ),
        body: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: Text(
                  '${widget.role == 'producer' ? 'Productor' : 'Comprador'} · Al enviar, Gemini recibe tu consulta y un resumen limitado de tus datos autorizados. Conversación temporal; no modifica registros.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
              Expanded(
                child: model.messages.isEmpty
                    ? SingleChildScrollView(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const AgroPanel(
                              child: Text('¡Hola! ¿En qué puedo ayudarte hoy?'),
                            ),
                            const SizedBox(height: 16),
                            for (final suggestion
                                in widget.role == 'producer'
                                    ? [
                                        '¿Cuál es mi próxima parada?',
                                        '¿Qué productos tengo registrados?',
                                        '¿Tengo solicitudes de visita pendientes?',
                                      ]
                                    : [
                                        '¿Cuáles son mis próximas visitas autorizadas?',
                                        '¿Tengo solicitudes de visita pendientes?',
                                        '¿Cómo conservo mejor mis productos?',
                                      ])
                              ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading: const Icon(
                                  Icons.auto_awesome_outlined,
                                  color: AppColors.primary,
                                ),
                                title: Text(suggestion),
                                trailing: const Icon(Icons.chevron_right),
                                onTap: busy ? null : () => send(suggestion),
                              ),
                          ],
                        ),
                      )
                    : ListView.builder(
                        reverse: true,
                        padding: const EdgeInsets.all(16),
                        itemCount: model.messages.length,
                        itemBuilder: (context, index) {
                          final message =
                              model.messages[model.messages.length - 1 - index];
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: AgroPanel(
                              color: message.user
                                  ? AppColors.primarySurface
                                  : AppColors.surface,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    message.user ? 'Tú' : 'Asistente AGRO+',
                                    style: Theme.of(context)
                                        .textTheme
                                        .labelLarge,
                                  ),
                                  const SizedBox(height: 8),
                                  SelectableText(message.text),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
              ),
              if (model.error != null)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Text(
                    model.error!,
                    style: const TextStyle(color: AppColors.error),
                  ),
                ),
              if (locationNote != null)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Text(
                    locationNote!,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              SwitchListTile.adaptive(
                dense: true,
                title: const Text('Usar mi zona aproximada'),
                subtitle: const Text('Opcional · Se consulta al enviar'),
                value: zone,
                onChanged: busy
                    ? null
                    : (value) => setState(() {
                        zone = value;
                        locationNote = null;
                      }),
              ),
              if (busy)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Text(
                    locating ? 'Obteniendo zona…' : 'Consultando asistente…',
                  ),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: TextField(
                        controller: input,
                        enabled: !busy,
                        minLines: 1,
                        maxLines: 3,
                        maxLength: 1200,
                        textInputAction: TextInputAction.send,
                        onSubmitted: (_) => send(),
                        decoration: const InputDecoration(
                          hintText: 'Escribe tu consulta…',
                          counterText: '',
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.filled(
                      tooltip: 'Enviar consulta',
                      onPressed: busy ? null : send,
                      icon: const Icon(Icons.arrow_upward),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}
