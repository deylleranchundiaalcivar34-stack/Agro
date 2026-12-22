import '../../data/repositories/notification_destination.dart';
import '../../../../core/widgets/agro_feedback.dart';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/router/navigation.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/network/supabase_service.dart';
import '../../../../core/widgets/agro_loading.dart';
import '../../../../core/widgets/agro_ui.dart';
import '../../data/models/profile_notification.dart';
import '../viewmodels/profile_notifications_viewmodel.dart';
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
                              ScaffoldMessenger.of(context).showAgroSnackBar(
                                AgroSnackBar(
                                  kind: AgroFeedbackKind.error,
                                  content: const Text(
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
    final owner = inbox.account;
    if (owner == null) return;
    setState(() => opening = true);
    void notice(String text, AgroFeedbackKind kind) {
      if (context.mounted && inbox.owns(owner))
        ScaffoldMessenger.of(context)
            .showAgroSnackBar(AgroSnackBar(content: Text(text), kind: kind));
    }

    try {
      if (item.referenceType == 'propuesta_fase') {
        final phases = inbox.phases;
        if (phases == null || !phases.owns(owner)) {
          notice(
            'Las propuestas todavía no están disponibles.',
            AgroFeedbackKind.warning,
          );
          return;
        }
        final target = await phases.open(item.referenceId ?? item.id);
        if (!context.mounted || !inbox.owns(owner)) return;
        if (target == null) {
          notice(
            'Esta propuesta ya no está disponible. Actualiza la bandeja.',
            AgroFeedbackKind.warning,
          );
          return;
        }
        await context.pushOnce(target.location, extra: target);
        return;
      }
      if (!item.isRead && !await inbox.markAsRead(item.id)) return;
      if (!context.mounted || !inbox.owns(owner)) return;
      if (item.referenceType == null || item.referenceId == null) {
        notice(
          'Aviso informativo. No requiere otra acción.',
          AgroFeedbackKind.information,
        );
        return;
      }
      final target = await NotificationDestination(SupabaseService())
          .resolve(item, owner);
      if (!context.mounted || !inbox.owns(owner)) return;
      if (target == null) {
        notice(
          'Aviso informativo. No hay una acción disponible.',
          AgroFeedbackKind.information,
        );
        return;
      }
      await context.pushOnce(target);
    } catch (_) {
      notice(
        'El contenido ya no está disponible o no se pudo consultar. Actualiza la bandeja.',
        AgroFeedbackKind.warning,
      );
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
                ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 10,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(notification.typeLabel, style: text.labelSmall),
                      if (unread)
                        Text(
                          'Sin leer',
                          style: text.labelMedium?.copyWith(
                            color: AppColors.primaryDark,
                            fontWeight: FontWeight.w700,
                          ),
                        )
                      else
                        Text('Leída', style: text.labelMedium),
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
