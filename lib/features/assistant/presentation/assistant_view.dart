import 'dart:async';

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
import '../data/assistant_audio.dart';
import 'assistant_viewmodel.dart';
import 'assistant_voice_controller.dart';
import '../data/assistant_reply.dart';
import 'assistant_result_cards.dart';
import '../../../core/router/navigation.dart';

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
    return AssistantConversation(
      key: ValueKey((owner, auth.selectedRole)),
      owner: owner,
      role: auth.selectedRole.value,
    );
  }
}

class AssistantConversation extends StatefulWidget {
  const AssistantConversation({
    super.key,
    required this.owner,
    required this.role,
    this.service,
    this.audio,
  });
  final String owner, role;
  final AssistantService? service;
  final AssistantAudio? audio;
  @override
  State<AssistantConversation> createState() => _AssistantConversationState();
}

class _AssistantConversationState extends State<AssistantConversation>
    with WidgetsBindingObserver {
  late final model = AssistantViewModel(
    widget.service ?? AssistantService(),
    owner: widget.owner,
    role: widget.role,
  );
  final input = TextEditingController();
  late final voice = AssistantVoiceController(
    widget.audio ?? DeviceAssistantAudio(),
  );
  bool zone = false, locating = false, sending = false;
  bool opening = false;
  String? locationNote;

  Future<void> openResult(AssistantTarget target) async {
    if (opening) return;
    setState(() => opening = true);
    try {
      await voice.interrupt();
      final destination = await model.service.destination(
        target,
        owner: widget.owner,
        role: widget.role,
      );
      if (!mounted || ModalRoute.isCurrentOf(context) == false) return;
      await context.pushOnce<void>(destination);
    } catch (error) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              error is StateError ? error.message.toString() : 'No se pudo verificar el acceso. Revisa la conexión e intenta nuevamente.',
            ),
          ),
        );
    } finally {
      if (mounted) setState(() => opening = false);
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (ModalRoute.isCurrentOf(context) == false) unawaited(voice.interrupt());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // La ventana de permiso puede estar inactiva mientras se inicia el dictado.
    if (state != AppLifecycleState.resumed &&
        !(state == AppLifecycleState.inactive && voice.preparing)) {
      unawaited(voice.interrupt());
    }
  }

  Future<void> dictate() async {
    if (voice.listening) {
      await voice.finishDictation();
      return;
    }
    FocusScope.of(context).unfocus();
    final prefix = input.text.trimRight();
    await voice.dictate((words) {
      if (!mounted) return;
      final text = [prefix, words].where((part) => part.isNotEmpty).join(' ');
      var end = text.length.clamp(0, 1200);
      if (end < text.length &&
          end > 0 &&
          text.codeUnitAt(end - 1) >= 0xD800 &&
          text.codeUnitAt(end - 1) <= 0xDBFF) {
        end--;
      }
      input.value = TextEditingValue(
        text: text.substring(0, end),
        selection: TextSelection.collapsed(offset: end),
      );
    });
  }

  Future<void> enableHandsFree() async {
    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Conversar con manos libres'),
        content: const Text(
          'Al terminar de hablar, tu consulta se enviará automáticamente a Gemini. El micrófono se pausa mientras escuchas la respuesta. Puedes detenerlo en cualquier momento; se desactiva al salir.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Activar'),
          ),
        ],
      ),
    );
    if (accepted != true ||
        !mounted ||
        ModalRoute.isCurrentOf(context) == false ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      return;
    }
    FocusScope.of(context).unfocus();
    var prefix = input.text.trimRight();
    await voice.startHandsFree(
      onTranscript: (words) {
        if (!mounted) return;
        final text = [prefix, words].where((part) => part.isNotEmpty).join(' ');
        input.value = TextEditingValue(
          text: text,
          selection: TextSelection.collapsed(offset: text.length),
        );
      },
      onQuestion: (question, active) async {
        final text = [
          prefix,
          question,
        ].where((part) => part.isNotEmpty).join(' ');
        final answer = await send(text, active);
        if (answer != null) prefix = '';
        return answer;
      },
    );
  }

  Future<String?> send([
    String? suggestion,
    bool Function()? turnActive,
  ]) async {
    if (model.busy ||
        sending ||
        locating ||
        (turnActive != null && !turnActive())) {
      return null;
    }
    final question = suggestion ?? input.text;
    if (question.trim().isEmpty) return null;
    setState(() => sending = true);
    try {
      if (turnActive == null) await voice.interrupt();
      if (!mounted) return null;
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
        if (!mounted) return null;
        setState(() {
          locating = false;
          locationNote = position == null
              ? 'Ubicación no disponible. Consulta sin zona.'
              : 'Zona aproximada compartida solo para esta consulta.';
        });
      }
      if (turnActive != null && model.waitBeforeNextQuery > Duration.zero) {
        await Future<void>.delayed(model.waitBeforeNextQuery);
      }
      if (!mounted || (turnActive != null && !turnActive())) return null;
      await model.send(question, zone: position);
      if (mounted && model.error == null) input.clear();
      if (!mounted ||
          model.error != null ||
          model.messages.isEmpty ||
          model.messages.last.user) {
        return null;
      }
      return model.messages.last.text;
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    voice.dispose();
    input.dispose();
    model.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([model, voice]),
    builder: (context, _) {
      final busy = model.busy || locating || sending;
      final keyboardVisible = MediaQuery.viewInsetsOf(context).bottom > 0;
      return Scaffold(
        appBar: AgroPageAppBar(
          title: 'Asistente AGRO+',
          actions: [
            IconButton(
              tooltip: 'Privacidad de la conversación',
              icon: const Icon(Icons.info_outline),
              onPressed: () => showDialog<void>(
                context: context,
                builder: (context) => AlertDialog(
                  title: const Text('Tu conversación'),
                  content: const Text(
                    'Al enviar, Gemini recibe tu consulta y un resumen limitado de tus datos autorizados. La conversación es temporal y no modifica registros.\n\nEl dictado y la lectura usan los servicios de voz del dispositivo, que pueden procesar audio o texto en línea. Revisa el dictado antes de enviarlo. El micrófono solo se activa cuando lo solicitas.',
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Entendido'),
                    ),
                  ],
                ),
              ),
            ),
            IconButton(
              tooltip: 'Borrar conversación temporal',
              onPressed: busy
                  ? null
                  : () {
                      unawaited(voice.interrupt());
                      input.clear();
                      model.clear();
                    },
              icon: const Icon(Icons.delete_outline),
            ),
          ],
        ),
        body: SafeArea(
          child: Column(
            children: [
              if (!keyboardVisible || voice.handsFree)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          voice.handsFree
                              ? 'Manos libres activo\nDetén el modo para continuar por texto.'
                              : '${widget.role == 'producer' ? 'Productor' : 'Comprador'} · Conversación temporal\nSolo lectura de datos autorizados.',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                      IconButton(
                        tooltip: voice.handsFree
                            ? 'Detener manos libres'
                            : 'Activar manos libres',
                        onPressed: voice.handsFree
                            ? () => voice.interrupt()
                            : busy
                            ? null
                            : enableHandsFree,
                        color: voice.handsFree
                            ? AppColors.error
                            : AppColors.primary,
                        icon: Icon(
                          voice.handsFree
                              ? Icons.stop_circle_outlined
                              : Icons.headset_mic_outlined,
                        ),
                      ),
                    ],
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
                                onTap: busy || voice.handsFree
                                    ? null
                                    : () => send(suggestion),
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
                                  if (message.reply != null &&
                                      (message.reply!.products.isNotEmpty ||
                                          message.reply!.sections.isNotEmpty))
                                    AssistantResultCards(
                                      reply: message.reply!,
                                      opening: opening,
                                      onOpen: busy || opening
                                          ? null
                                          : openResult,
                                    ),
                                  if (!message.user)
                                    Align(
                                      alignment: Alignment.centerLeft,
                                      child: TextButton.icon(
                                        onPressed: busy || voice.handsFree
                                            ? null
                                            : () => voice.read(message.text),
                                        icon: Icon(
                                          voice.speakingText == message.text
                                              ? Icons.stop_rounded
                                              : Icons.volume_up_outlined,
                                        ),
                                        label: Text(
                                          voice.speakingText == message.text
                                              ? 'Detener lectura'
                                              : 'Escuchar respuesta',
                                        ),
                                      ),
                                    ),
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
              if (voice.note != null ||
                  (voice.handsFree && voice.speakingText != null))
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      voice.handsFree && voice.speakingText != null
                          ? 'Manos libres · Respondiendo…'
                          : voice.note!,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                ),
              if (voice.permissionDenied)
                TextButton.icon(
                  onPressed: () async {
                    var opened = false;
                    try {
                      opened = await Geolocator.openAppSettings();
                    } catch (_) {
                      /* Fallback a los ajustes del sistema. */
                    }
                    if (!opened && context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                            'Abre los permisos de AGRO+ desde los ajustes del dispositivo.',
                          ),
                        ),
                      );
                    }
                  },
                  icon: const Icon(Icons.settings_outlined),
                  label: const Text('Abrir ajustes'),
                ),
              if (!keyboardVisible && !voice.handsFree)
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
              if (busy && !voice.handsFree)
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
                        enabled:
                            !busy &&
                            !voice.listening &&
                            !voice.preparing &&
                            !voice.handsFree,
                        onChanged: (_) => voice.textEdited(),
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
                    IconButton(
                      tooltip: voice.preparing
                          ? 'Cancelar inicio del dictado'
                          : voice.listening
                          ? 'Detener dictado'
                          : 'Dictar en español',
                      onPressed: busy || voice.handsFree
                          ? null
                          : voice.preparing
                          ? () => voice.interrupt()
                          : dictate,
                      color: voice.listening
                          ? AppColors.error
                          : AppColors.primary,
                      icon: Icon(
                        voice.listening || voice.preparing
                            ? Icons.stop_circle_outlined
                            : Icons.mic_none_rounded,
                      ),
                    ),
                    IconButton.filled(
                      tooltip: 'Enviar consulta',
                      onPressed:
                          busy ||
                              voice.listening ||
                              voice.preparing ||
                              voice.handsFree
                          ? null
                          : send,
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
