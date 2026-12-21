import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../../core/router/navigation.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_routes.dart';
import '../../../chat/data/models/unified_chat.dart';
import '../../../chat/data/repositories/contact_requests_repository.dart';
import '../../../chat/utils/chat_notification_route.dart';
import '../../../../core/network/supabase_service.dart';
import '../../../../core/widgets/agro_loading.dart';
import '../../../../core/widgets/agro_ui.dart';
import '../../data/models/profile_notification.dart';
import '../viewmodels/profile_notifications_viewmodel.dart';
import '../../../products/presentation/viewmodels/phase_viewmodel.dart';
import '../../../products/data/models/product_result_filter.dart';
import '../widgets/profile_subpage.dart';

/// Presenta las notificaciones de la cuenta.
class ProfileNotificationsView extends StatefulWidget {
  const ProfileNotificationsView({super.key});
  @override
  State<ProfileNotificationsView> createState() =>
      _ProfileNotificationsViewState();
}

class _ProfileNotificationsViewState extends State<ProfileNotificationsView> {
  int filter = 0;
  bool opening = false;

  @override
  Widget build(BuildContext context) {
    final inbox = context.watch<ProfileNotificationsViewModel>();
    return ProfileSubpage(
      title: 'Notificaciones',
      actions: [
        IconButton(
          tooltip: 'Actualizar notificaciones',
          onPressed: inbox.isLoading ? null : inbox.refresh,
          icon: const Icon(Icons.refresh_rounded),
        ),
      ],
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                for (final i in [1, 0, 2])
                  ChoiceChip(
                    label: Text(
                      i == 1
                          ? 'Pendientes · ${inbox.unreadCount}'
                          : i == 0
                          ? 'Todas'
                          : 'Leídas',
                    ),
                    selected: filter == i,
                    onSelected: (_) => setState(() => filter = i),
                  ),
                TextButton(
                  onPressed:
                      inbox.unreadCount == 0 ||
                          inbox.markingAll ||
                          inbox.isLoading
                      ? null
                      : () async {
                          try {
                            await inbox.markAllAsRead();
                          } catch (_) {
                            if (context.mounted)
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text(
                                    'No se pudieron marcar todas como leídas. Intenta de nuevo.',
                                  ),
                                ),
                              );
                          }
                        },
                  child: Text(
                    inbox.markingAll ? 'Marcando…' : 'Marcar todas como leídas',
                  ),
                ),
              ],
            ),
          ),
          Expanded(child: _buildInbox(context, inbox)),
        ],
      ),
    );
  }

  Widget _buildInbox(
    BuildContext context,
    ProfileNotificationsViewModel inbox,
  ) {
    final notifications = inbox.notifications
        .where(
          (item) => filter == 0 || (filter == 1 ? !item.isRead : item.isRead),
        )
        .toList();
    if (notifications.isEmpty) {
      if (inbox.isLoading) {
        return const AgroModuleLoading('Cargando notificaciones…');
      }
      if (inbox.error case final message?) {
        return _MessageState(
          icon: Icons.cloud_off_outlined,
          message: message,
          action: TextButton(
            onPressed: inbox.refresh,
            child: const Text('Reintentar'),
          ),
        );
      }
      return const _MessageState(
        icon: Icons.notifications_none_rounded,
        message: 'No hay notificaciones en esta sección.',
      );
    }
    final error = inbox.error;
    return RefreshIndicator(
      onRefresh: inbox.refresh,
      child: ListView.separated(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(AgroUi.inset, 16, AgroUi.inset, 24),
        itemCount: notifications.length + (error == null ? 0 : 1),
        separatorBuilder: (_, _) => const SizedBox(height: AgroUi.gap),
        itemBuilder: (_, index) {
          if (error != null && index == 0) {
            return AgroPanel(child: Text(error));
          }
          final item = notifications[index - (error == null ? 0 : 1)];
          return _NotificationRow(
            key: ValueKey(item.id),
            notification: item,
            onOpen: inbox.isMarking(item.id)
                ? null
                : () => _open(context, inbox, item),
          );
        },
      ),
    );
  }

  Future<void> _open(
    BuildContext context,
    ProfileNotificationsViewModel inbox,
    ProfileNotification item,
  ) async {
    if (opening) return;
    setState(() => opening = true);
    try {
      // El detalle registra la lectura solo al mostrar la propuesta validada.
      if (item.referenceType == 'propuesta_fase') {
        final phases = inbox.phases;
        if (phases == null) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Las propuestas todavía no están disponibles.'),
            ),
          );
          return;
        }
        try {
          final target = await phases.open(item.id);
          if (context.mounted && target != null) {
            await context.pushOnce(target.location, extra: target);
          }
        } catch (e) {
          if (context.mounted) {
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(SnackBar(content: Text(PhaseViewModel.message(e))));
          }
        }
        return;
      }
      final hasReference =
          item.referenceType != null && item.referenceId != null;
      final service = hasReference ? SupabaseService() : null;
      final account = service?.currentUser?.id;
      if (!item.isRead) {
        try {
          if (!await inbox.markAsRead(item.id)) return;
        } catch (_) {
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('No se pudo marcar como leída.')),
            );
          }
          return;
        }
      }
      if (!hasReference ||
          !context.mounted ||
          account == null ||
          service!.currentUser?.id != account) {
        return;
      }
      if (item.referenceType == 'visita_comercial') {
        final route = await chatNotificationRoute(
          kind: 'visit_request',
          visitRequestId: item.referenceId,
        );
        if (context.mounted && route != null) context.go(route);
        return;
      }
      if (item.referenceType == 'revision_comercial') {
        final id = item.referenceId;
        if (id != null && ProductResultFilter.validId(id)) {
          await context.pushOnce('${AppRoutes.products}/$id');
        }
        return;
      }
      if (!unifiedChatEnabled) {
        switch (item.referenceType) {
          case 'solicitud_contacto':
            context.go(AppRoutes.contactRequests);
          case 'chat':
            if (item.referenceId case final id? when id.isNotEmpty) {
              context.go('${AppRoutes.chatList}/$id');
            }
        }
        return;
      }
      if (item.referenceType == 'purchase' ||
          item.referenceType == 'negotiation') {
        try {
          final target = await service.client.rpc(
            'chat06_resolver_aviso',
            params: {
              'p_tipo': item.referenceType,
              'p_referencia': item.referenceId,
            },
          );
          if (target is! Map) throw StateError('Aviso no disponible.');
          final destination = await chatNotificationRoute(
            kind: item.referenceType,
            chatId: target['chat_id'] as String?,
            requestId: target['request_id'] as String?,
            purchaseId: target['purchase_id'] as String?,
            negotiationId: target['negotiation_id'] as String?,
            resolveRequest: ContactRequestsRepository(supabaseService: service)
                .conversationForRequest,
          );
          if (context.mounted &&
              destination != null &&
              service.currentUser?.id == account) {
            context.go(destination);
          }
        } catch (_) {
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text(
                  'No se pudo abrir esta operación. Intenta de nuevo.',
                ),
              ),
            );
          }
        }
        return;
      }
      final isRequest = item.referenceType == 'solicitud_contacto';
      final location = await chatNotificationRoute(
        kind: isRequest
            ? 'contact_request'
            : item.referenceType == 'chat'
            ? 'message'
            : null,
        chatId: item.referenceType == 'chat' ? item.referenceId : null,
        requestId: isRequest ? item.referenceId : null,
        resolveRequest: unifiedChatEnabled
            ? ContactRequestsRepository(supabaseService: service)
                  .conversationForRequest
            : null,
      );
      if (context.mounted &&
          location != null &&
          service.currentUser?.id == account) {
        context.go(location);
      }
    } finally {
      if (mounted) setState(() => opening = false);
    }
  }
}

class _NotificationRow extends StatelessWidget {
  const _NotificationRow({
    super.key,
    required this.notification,
    required this.onOpen,
  });

  final ProfileNotification notification;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final unread = !notification.isRead;
    final date = notification.createdAt?.toLocal();
    final icon = switch (notification.referenceType) {
      'propuesta_fase' => Icons.eco_outlined,
      'revision_comercial' => Icons.event_outlined,
      'chat' => Icons.chat_bubble_outline_rounded,
      'visita_comercial' => Icons.event_available_outlined,
      'purchase' => Icons.inventory_2_outlined,
      'negotiation' => Icons.handshake_outlined,
      'solicitud_contacto' => Icons.handshake_outlined,
      _ => Icons.notifications_none_rounded,
    };
    return AgroPanel(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      color: unread ? AppColors.primarySurface : AppColors.surface,
      onTap: onOpen,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 20,
            backgroundColor: unread
                ? AppColors.surface
                : AppColors.surfaceVariant,
            foregroundColor: unread
                ? AppColors.primaryDark
                : AppColors.textSecondary,
            child: Icon(icon, size: 20),
          ),
          const SizedBox(width: AgroUi.gap),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  notification.title,
                  style: unread
                      ? text.titleSmall?.copyWith(fontWeight: FontWeight.w800)
                      : text.titleSmall,
                ),
                if (notification.message.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(notification.message, style: text.bodyMedium),
                ],
                if (unread || date != null) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 10,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (unread)
                        Text(
                          'Sin leer',
                          style: text.labelMedium?.copyWith(
                            color: AppColors.primaryDark,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      if (date != null)
                        Text(
                          _dateLabel(context, date),
                          style: text.bodySmall?.copyWith(
                            color: AppColors.textSecondary,
                          ),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _dateLabel(BuildContext context, DateTime date) {
    final now = DateTime.now();
    final time = MaterialLocalizations.of(context)
        .formatTimeOfDay(TimeOfDay.fromDateTime(date));
    if (DateUtils.isSameDay(date, now)) return 'Hoy · $time';
    if (DateUtils.isSameDay(date, DateUtils.addDaysToDate(now, -1))) {
      return 'Ayer · $time';
    }
    return '${date.day}/${date.month}/${date.year} · $time';
  }
}

class _MessageState extends StatelessWidget {
  const _MessageState({required this.icon, required this.message, this.action});

  final IconData icon;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: AppColors.textSecondary, size: 32),
          const SizedBox(height: 12),
          Text(message, textAlign: TextAlign.center),
          ?action,
        ],
      ),
    ),
  );
}
