import '../../../core/widgets/agro_feedback.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:geolocator/geolocator.dart';

import '../../../core/behavior/device_features.dart';
import '../../../core/widgets/agro_page_app_bar.dart';
import '../../../core/constants/app_colors.dart';
import '../../auth/presentation/viewmodels/auth_viewmodel.dart';
import '../../producer_routes/data/repositories/journey_location_source.dart';
import '../data/assistant_service.dart';
import '../data/assistant_audio.dart';
import 'assistant_viewmodel.dart';
import 'assistant_voice_controller.dart';
import '../data/assistant_reply.dart';
import 'assistant_result_cards.dart';
import 'assistant_chat_widgets.dart';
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
  bool handsFreePrompt = false;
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
      if (mounted) {
        ScaffoldMessenger.of(context).showAgroSnackBar(
          SnackBar(
            content: Text(
              error is StateError ? error.message.toString() : 'No se pudo verificar el acceso. Revisa la conexión e intenta nuevamente.',
            ),
          ),
        );
      }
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
    if (handsFreePrompt ||
        voice.handsFree ||
        model.busy ||
        sending ||
        locating) {
      return;
    }
    setState(() => handsFreePrompt = true);
    bool? accepted;
    try {
      accepted = await showDialog<bool>(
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
    } finally {
      if (mounted) setState(() => handsFreePrompt = false);
    }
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
        backgroundColor: AppColors.background,
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: LayoutBuilder(
                builder: (context, constraints) => Column(
                  children: [
                    if (!keyboardVisible)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.shield_outlined,
                              size: 16,
                              color: AppColors.textSecondary,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                '${widget.role == 'producer' ? 'Productor' : 'Comprador'} · Conversación temporal',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ),
                          ],
                        ),
                      ),
                    Expanded(
                      child: model.messages.isEmpty
                          ? AssistantWelcome(
                              producer: widget.role == 'producer',
                              onSuggestion: busy || voice.handsFree
                                  ? null
                                  : send,
                            )
                          : ListView.builder(
                              reverse: true,
                              keyboardDismissBehavior:
                                  ScrollViewKeyboardDismissBehavior.onDrag,
                              padding: const EdgeInsets.all(16),
                              itemCount: model.messages.length,
                              itemBuilder: (context, index) {
                                final message =
                                    model.messages[model.messages.length -
                                        1 -
                                        index];
                                return AssistantMessageBubble(
                                  key: ObjectKey(message),
                                  message: message,
                                  results: message.reply == null
                                      ? null
                                      : AssistantResultCards(
                                          reply: message.reply!,
                                          opening: opening,
                                          onOpen: busy || opening
                                              ? null
                                              : openResult,
                                        ),
                                  reading: voice.speakingText == message.text,
                                  onRead: busy || voice.handsFree
                                      ? null
                                      : () => voice.read(message.text),
                                );
                              },
                            ),
                    ),
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxHeight: constraints.maxHeight * .65,
                      ),
                      child: SingleChildScrollView(
                        reverse: true,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (busy ||
                                  voice.listening ||
                                  voice.preparing ||
                                  voice.speakingText != null ||
                                  voice.note != null ||
                                  model.error != null)
                                AssistantActivity(
                                  busy: busy,
                                  locating: locating,
                                  listening: voice.listening,
                                  preparing: voice.preparing,
                                  speaking: voice.speakingText != null,
                                  note: voice.note,
                                  error: model.error,
                                ),
                              if (voice.permissionDenied)
                                Align(
                                  alignment: Alignment.centerLeft,
                                  child: TextButton.icon(
                                    onPressed: () async {
                                      var opened = false;
                                      try {
                                        opened =
                                            await Geolocator.openAppSettings();
                                      } catch (_) {
                                        // Conserva la alternativa de abrir los ajustes manualmente.
                                      }
                                      if (!opened && context.mounted) {
                                        ScaffoldMessenger.of(context)
                                            .showAgroSnackBar(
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
                                ),
                              if (locationNote != null && !keyboardVisible)
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 8,
                                  ),
                                  child: Text(
                                    locationNote!,
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodySmall,
                                  ),
                                ),
                              Wrap(
                                alignment: WrapAlignment.spaceBetween,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                spacing: 8,
                                children: [
                                  if (!keyboardVisible && !voice.handsFree)
                                    FilterChip(
                                      avatar: const Icon(
                                        Icons.near_me_outlined,
                                        size: 18,
                                      ),
                                      label: const Text('Zona aproximada'),
                                      labelStyle: Theme.of(context)
                                          .textTheme
                                          .bodyMedium,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 4,
                                      ),
                                      tooltip: 'Usar mi zona aproximada · Opcional, solo al enviar',
                                      selected: zone,
                                      onSelected: busy
                                          ? null
                                          : (value) => setState(() {
                                              zone = value;
                                              locationNote = null;
                                            }),
                                    ),
                                  Tooltip(
                                    message: voice.handsFree
                                        ? 'Detener manos libres'
                                        : 'Activar manos libres',
                                    child: TextButton.icon(
                                      style: TextButton.styleFrom(
                                        minimumSize: const Size(48, 48),
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 4,
                                        ),
                                        textStyle: Theme.of(context)
                                            .textTheme
                                            .bodyMedium,
                                        foregroundColor: voice.handsFree
                                            ? AppColors.error
                                            : AppColors.primary,
                                      ),
                                      onPressed: voice.handsFree
                                          ? () => voice.interrupt()
                                          : busy || handsFreePrompt
                                          ? null
                                          : enableHandsFree,
                                      icon: Icon(
                                        voice.handsFree
                                            ? Icons.stop_circle_outlined
                                            : Icons.headset_mic_outlined,
                                        size: 20,
                                      ),
                                      label: Text(
                                        voice.handsFree
                                            ? 'Detener'
                                            : 'Manos libres',
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              Row(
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
                                        filled: true,
                                        fillColor: AppColors.surface,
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
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}
