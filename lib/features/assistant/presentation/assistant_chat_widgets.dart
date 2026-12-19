import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/widgets/agro_ui.dart';
import 'assistant_viewmodel.dart';

Iterable<InlineSpan> _messageSpans(String text) sync* {
  var end = 0;
  for (final match in RegExp(r'\*\*([^*]+)\*\*').allMatches(text)) {
    if (match.start > end) {
      yield TextSpan(text: text.substring(end, match.start));
    }
    yield TextSpan(
      text: match.group(1),
      style: const TextStyle(fontWeight: FontWeight.w700),
    );
    end = match.end;
  }
  if (end < text.length) yield TextSpan(text: text.substring(end));
}

class AssistantWelcome extends StatelessWidget {
  const AssistantWelcome({
    super.key,
    required this.producer,
    this.onSuggestion,
  });
  final bool producer;
  final ValueChanged<String>? onSuggestion;

  @override
  Widget build(BuildContext context) {
    final suggestions = producer
        ? [
            (
              Icons.inventory_2_outlined,
              'Revisar mi inventario',
              '¿Qué productos tengo y cuánta cantidad física, reservada y vendible hay?',
            ),
            (
              Icons.route_outlined,
              'Mi próxima salida',
              '¿Cuál es mi próxima salida programada?',
            ),
            (
              Icons.receipt_long_outlined,
              'Pedidos y ventas',
              '¿Qué pedidos y ventas externas tengo registrados?',
            ),
            (
              Icons.event_available_outlined,
              'Solicitudes de visita',
              '¿Tengo solicitudes de visita pendientes?',
            ),
          ]
        : [
            (
              Icons.search_rounded,
              'Encontrar productos',
              'Recomiéndame productos del catálogo con sus precios reales.',
            ),
            (
              Icons.near_me_outlined,
              'Productores cercanos',
              'Busca productores cercanos',
            ),
            (
              Icons.receipt_long_outlined,
              'Consultar mis pedidos',
              '¿Cuál es el estado de mis pedidos?',
            ),
            (
              Icons.event_available_outlined,
              'Mis próximas visitas',
              '¿Cuáles son mis próximas visitas autorizadas?',
            ),
          ];
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Align(
            alignment: Alignment.centerLeft,
            child: CircleAvatar(
              backgroundColor: AppColors.primarySurface,
              foregroundColor: AppColors.primary,
              child: Icon(Icons.auto_awesome_outlined),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            '¿En qué puedo ayudarte?',
            style: Theme.of(context).textTheme.titleLarge
                ?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          Text(
            'Consulta productos, pedidos y visitas con tus datos autorizados.',
            style: Theme.of(context).textTheme.bodyMedium
                ?.copyWith(color: AppColors.textSecondary),
          ),
          const SizedBox(height: 16),
          for (final suggestion in suggestions)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: AgroPanel(
                padding: EdgeInsets.zero,
                child: ListTile(
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 0,
                  ),
                  minVerticalPadding: 4,
                  leading: Icon(suggestion.$1, color: AppColors.primary),
                  title: Text(
                    suggestion.$2,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                  trailing: const Icon(Icons.chevron_right, size: 20),
                  onTap: onSuggestion == null
                      ? null
                      : () => onSuggestion!(suggestion.$3),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class AssistantMessageBubble extends StatelessWidget {
  const AssistantMessageBubble({
    super.key,
    required this.message,
    this.results,
    required this.reading,
    this.onRead,
  });
  final AssistantMessage message;
  final Widget? results;
  final bool reading;
  final VoidCallback? onRead;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(left: message.user ? 32 : 0, bottom: 16),
    child: AgroPanel(
      padding: const EdgeInsets.all(12),
      color: message.user ? AppColors.primarySurface : AppColors.surface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              if (!message.user) ...[
                const Icon(
                  Icons.auto_awesome_outlined,
                  color: AppColors.primary,
                  size: 18,
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: Text(
                  message.user ? 'Tú' : 'Asistente AGRO+',
                  style: Theme.of(context).textTheme.labelLarge
                      ?.copyWith(color: AppColors.primaryDark),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SelectableText.rich(
            // Solo énfasis de texto; los destinos siguen en las tarjetas validadas.
            TextSpan(children: _messageSpans(message.text).toList()),
            style: Theme.of(context).textTheme.bodyMedium
                ?.copyWith(height: 1.5, color: AppColors.textPrimary),
          ),
          ?results,
          if (!message.user)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                style: TextButton.styleFrom(
                  minimumSize: const Size(48, 48),
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  textStyle: Theme.of(context).textTheme.bodyMedium,
                ),
                onPressed: onRead,
                icon: Icon(
                  reading ? Icons.stop_rounded : Icons.volume_up_outlined,
                  size: 18,
                ),
                label: Text(reading ? 'Detener lectura' : 'Escuchar respuesta'),
              ),
            ),
        ],
      ),
    ),
  );
}

class AssistantActivity extends StatelessWidget {
  const AssistantActivity({
    super.key,
    this.busy = false,
    this.locating = false,
    this.listening = false,
    this.preparing = false,
    this.speaking = false,
    this.note,
    this.error,
  });
  final bool busy, locating, listening, preparing, speaking;
  final String? note, error;

  @override
  Widget build(BuildContext context) {
    final network =
        error != null &&
            RegExp(
              'conexión|conectar',
              caseSensitive: false,
            ).hasMatch(error!) ||
        note != null &&
            RegExp('sin conexión', caseSensitive: false).hasMatch(note!);
    final title = error != null
        ? network
              ? 'No se pudo conectar'
              : 'No se pudo completar la consulta'
        : listening
        ? 'Escuchando en español'
        : preparing
        ? 'Preparando micrófono'
        : speaking
        ? 'Respondiendo en voz alta'
        : busy
        ? locating
              ? 'Obteniendo zona aproximada'
              : 'Procesando tu consulta'
        : null;
    final color = error != null || network
        ? AppColors.error
        : AppColors.primaryDark;
    final icon = network
        ? Icons.wifi_off_outlined
        : error != null
        ? Icons.error_outline
        : listening
        ? Icons.mic_none_rounded
        : speaking
        ? Icons.volume_up_outlined
        : Icons.auto_awesome_outlined;
    return Semantics(
      liveRegion: true,
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: listening || speaking
              ? AppColors.primarySurface
              : AppColors.surfaceVariant,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if ((busy || preparing) && error == null)
              const SizedBox.square(
                dimension: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            else
              Icon(icon, size: 20, color: color),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (title != null)
                    Text(
                      title,
                      style: Theme.of(context).textTheme.bodyMedium
                          ?.copyWith(color: color, fontWeight: FontWeight.w600),
                    ),
                  if (error != null ||
                      note != null && !listening && !busy && !speaking)
                    Text(
                      error ?? note!,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
