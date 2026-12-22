import '../../../../core/widgets/agro_feedback.dart';
import '../../../../core/router/navigation.dart';

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/widgets/agro_ui.dart';
import '../../../../core/widgets/agro_loading.dart';
import '../../../../core/constants/app_routes.dart';
import '../../../../core/network/supabase_service.dart';
import '../../../auth/presentation/viewmodels/auth_viewmodel.dart';
import '../../../products/data/models/organic_offer.dart';
import '../../data/models/consultation_context.dart';
import '../../data/models/contact_request.dart';
import '../../data/models/unified_chat.dart';
import '../../data/repositories/chat_realtime.dart';
import '../../data/repositories/contact_requests_repository.dart';

/// Presenta las solicitudes de contacto de la cuenta.
class ContactRequestsView extends StatefulWidget {
  const ContactRequestsView({
    super.key,
    this.repository,
    this.unifiedChanges,
    this.readOnly = false,
  });

  final ContactRequestsRepository? repository;
  final Stream<void>? unifiedChanges;
  final bool readOnly;

  @override
  State<ContactRequestsView> createState() => _ContactRequestsViewState();
}

/// Carga y gestiona las respuestas a solicitudes.
class _ContactRequestsViewState extends State<ContactRequestsView> {
  late final ContactRequestsRepository _repository =
      widget.repository ??
      ContactRequestsRepository(supabaseService: SupabaseService());
  List<ContactRequest> _requests = const [];
  final Map<String, ConsultationContext> _organicContexts = {};
  final Set<String> _organicContextLoading = {};
  final Map<String, String> _organicContextErrors = {};
  bool _loading = true;
  String? _error;
  String? _respondingId;
  StreamSubscription<List<ContactRequest>>? _live;

  @override
  void initState() {
    super.initState();
    if (unifiedChatEnabled) {
      _live =
          liveChatSnapshots(
            widget.unifiedChanges ??
                ChatRealtime.changes(
                  SupabaseService(),
                  _repository.currentUserId,
                ),
            _repository.listMine,
          ).listen(
            (requests) {
              if (!mounted) return;
              setState(() {
                _requests = requests;
                _loading = false;
                _error = null;
              });
              _syncOrganicContexts(requests);
            },
            onError: (Object _) {
              if (!mounted) return;
              setState(() {
                _loading = false;
                if (_requests.isEmpty) {
                  _error = 'No se pudieron cargar las solicitudes.';
                }
              });
            },
          );
    } else {
      _load();
    }
  }

  @override
  void dispose() {
    unawaited(_live?.cancel());
    super.dispose();
  }

  void _syncOrganicContexts(
    List<ContactRequest> requests, {
    bool force = false,
  }) {
    if (!_repository.isOrganicEnabled) return;
    for (final request in requests) {
      if (!request.isOrganic) continue;
      if (!force &&
          (_organicContexts.containsKey(request.id) ||
              _organicContextErrors.containsKey(request.id))) {
        continue;
      }
      unawaited(_loadOrganicContext(request.id, force: force));
    }
  }

  Future<void> _loadOrganicContext(
    String requestId, {
    bool force = false,
  }) async {
    if (!_repository.isOrganicEnabled) return;
    if (!force && _organicContexts.containsKey(requestId)) return;
    if (!_organicContextLoading.add(requestId)) return;
    if (mounted) {
      setState(() => _organicContextErrors.remove(requestId));
    }
    try {
      final ctx = await _repository.readOrganicContext(requestId);
      if (!mounted) return;
      setState(() {
        if (ctx != null) _organicContexts[requestId] = ctx;
        _organicContextErrors.remove(requestId);
      });
    } on OrganicOfferException catch (error) {
      if (!mounted) return;
      setState(() => _organicContextErrors[requestId] = error.message);
    } catch (_) {
      if (!mounted) return;
      setState(
        () => _organicContextErrors[requestId] =
            'No se pudo verificar la disponibilidad orgánica.',
      );
    } finally {
      _organicContextLoading.remove(requestId);
      if (mounted) setState(() {});
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final requests = await _repository.listMine();
      if (!mounted) return;
      setState(() {
        _requests = requests;
        _loading = false;
      });
      _syncOrganicContexts(requests, force: true);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'No se pudieron cargar las solicitudes.';
        _loading = false;
      });
    }
  }

  Future<void> _respond(ContactRequest request, {required bool accept}) async {
    if (widget.readOnly ||
        _respondingId != null ||
        !request.canRespond(_repository.currentUserId)) {
      return;
    }
    if (accept &&
        request.isOrganic &&
        _organicContexts[request.id]?.offerAvailable == false) {
      ScaffoldMessenger.of(context).showAgroSnackBar(
        const SnackBar(
          content: Text('La oferta orgánica ya no está disponible.'),
        ),
      );
      return;
    }
    setState(() => _respondingId = request.id);
    try {
      final chatId = await _repository.respond(
        requestId: request.id,
        accept: accept,
      );
      await _load();
      if (mounted && accept && chatId != null) {
        final target = Uri(
          pathSegments: [...AppRoutes.chatList.split('/'), chatId],
          queryParameters: {'solicitud': request.id},
        ).toString();
        await context.pushOnce<void>(target);
      }
    } on PostgrestException catch (error) {
      if (!mounted) return;
      final lower = error.message.toLowerCase();
      final unavailable =
          error.code == '42501' ||
          lower.contains('no disponible') ||
          lower.contains('retirada') ||
          lower.contains('disponibilidad');
      ScaffoldMessenger.of(context).showAgroSnackBar(
        SnackBar(
          content: Text(
            unavailable && request.isOrganic
                ? 'Esta oferta orgánica ya no está disponible para aceptar.'
                : 'No se pudo responder. Actualiza e intenta de nuevo.',
          ),
        ),
      );
      if (request.isOrganic && _repository.isOrganicEnabled) {
        unawaited(_loadOrganicContext(request.id, force: true));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showAgroSnackBar(
          const SnackBar(
            content: Text(
              'No se pudo responder. Actualiza e intenta de nuevo.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _respondingId = null);
    }
  }

  @override
  Widget build(BuildContext context) =>
      SafeArea(top: false, child: _buildContent(context));

  Widget _buildContent(BuildContext context) {
    if (_loading) {
      return const AgroModuleLoading('Cargando solicitudes…', compact: true);
    }
    if (_error != null) {
      return _RequestMessageState(
        icon: Icons.cloud_off_outlined,
        message: _error!,
        actionLabel: 'Reintentar',
        onPressed: _load,
      );
    }
    if (_requests.isEmpty) {
      return RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            const SizedBox(height: 100),
            _RequestMessageState(
              icon: Icons.mark_chat_unread_outlined,
              message: 'Todavia no tienes solicitudes de producto.',
              actionLabel: 'Ver productos',
              onPressed: () => context.go(AppRoutes.products),
            ),
          ],
        ),
      );
    }

    final userId = _repository.currentUserId;
    return RefreshIndicator(
      onRefresh: _load,
      color: AppColors.primary,
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        itemCount: _requests.length,
        separatorBuilder: (_, _) => const SizedBox(height: 10),
        itemBuilder: (context, index) {
          final request = _requests[index];
          final isBuyer = request.buyerId == userId;
          final responding = _respondingId == request.id;
          return _ContactRequestCard(
            request: request,
            isBuyer: isBuyer,
            responding: responding,
            organicContext: _organicContexts[request.id],
            organicContextLoading: _organicContextLoading.contains(request.id),
            organicContextError: _organicContextErrors[request.id],
            onRetryOrganicContext: () =>
                unawaited(_loadOrganicContext(request.id, force: true)),
            onAccept: widget.readOnly || !request.canRespond(userId)
                ? null
                : () => _respond(request, accept: true),
            onReject: widget.readOnly || !request.canRespond(userId)
                ? null
                : () => _respond(request, accept: false),
            onOpenChat: request.chatId == null
                ? null
                : () => context.pushOnce(
                    Uri(
                      pathSegments: [
                        ...AppRoutes.chatList.split('/'),
                        request.chatId!,
                      ],
                      queryParameters: {'solicitud': request.id},
                    ).toString(),
                  ),
          );
        },
      ),
    );
  }
}

/// Presenta una solicitud y sus acciones disponibles.
class _ContactRequestCard extends StatelessWidget {
  const _ContactRequestCard({
    required this.request,
    required this.isBuyer,
    required this.responding,
    required this.onAccept,
    required this.onReject,
    required this.onOpenChat,
    this.organicContext,
    this.organicContextLoading = false,
    this.organicContextError,
    this.onRetryOrganicContext,
  });

  final ContactRequest request;
  final bool isBuyer;
  final bool responding;
  final VoidCallback? onAccept;
  final VoidCallback? onReject;
  final VoidCallback? onOpenChat;
  final ConsultationContext? organicContext;
  final bool organicContextLoading;
  final String? organicContextError;
  final VoidCallback? onRetryOrganicContext;

  @override
  Widget build(BuildContext context) {
    final statusLabel = switch (request.status) {
      'aceptada' => 'Aceptada',
      'rechazada' => 'Rechazada',
      _ => 'Pendiente',
    };
    final title = isBuyer
        ? request.productName
        : '${request.buyerName} consulta por ${request.productName}';
    final organicUnavailable =
        request.isOrganic && organicContext?.offerAvailable == false;
    final canAccept = !responding && !organicUnavailable && onAccept != null;

    return AgroPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (request.isOrganic || request.isUnknownContext) ...[
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                AgroTag(
                  request.isOrganic
                      ? 'Consulta orgánica'
                      : 'Contexto no compatible',
                  muted: !request.isOrganic,
                ),
                if (request.isOrganic && organicContext?.offerAvailable != null)
                  AgroTag(
                    organicContext!.offerAvailable == true
                        ? 'Oferta disponible'
                        : 'Oferta ya no disponible',
                    muted: organicContext!.offerAvailable != true,
                  ),
              ],
            ),
            const SizedBox(height: 8),
          ],
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: Theme.of(context).textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w800),
                ),
              ),
              AgroTag(statusLabel, muted: !request.isAccepted),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            isBuyer
                ? 'Tu consulta por ${_quantityLabel(request)}'
                : 'Cantidad solicitada: ${_quantityLabel(request)}',
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: AppColors.textSecondary),
          ),
          if (request.isOrganic && organicContext?.offerAvailable != null) ...[
            const SizedBox(height: 6),
            Text(
              organicContext!.offerAvailable == true
                  ? (organicContext!.formattedAvailableOrganic == null
                        ? 'Oferta orgánica disponible.'
                        : 'Disponible actual: ${organicContext!.formattedAvailableOrganic}${organicContext!.unit?.symbol != null ? ' ${organicContext!.unit!.symbol}' : (organicContext!.rawUnit != null ? ' ${organicContext!.rawUnit}' : '')}')
                  : 'Oferta ya no disponible.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: organicContext!.offerAvailable == true
                    ? AppColors.primaryDark
                    : AppColors.warning,
                fontWeight: FontWeight.w600,
              ),
            ),
          ] else if (request.isOrganic && organicContextLoading) ...[
            const SizedBox(height: 6),
            Text(
              'Verificando disponibilidad orgánica…',
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: AppColors.textSecondary),
            ),
          ] else if (request.isOrganic && organicContextError != null) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: Text(
                    organicContextError!,
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: AppColors.error),
                  ),
                ),
                if (onRetryOrganicContext != null)
                  TextButton(
                    onPressed: onRetryOrganicContext,
                    child: const Text('Reintentar'),
                  ),
              ],
            ),
          ] else if (request.isUnknownContext) ...[
            const SizedBox(height: 6),
            Text(
              'Contexto no compatible: acciones comerciales deshabilitadas.',
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: AppColors.textSecondary),
            ),
          ],
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.background,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              request.initialMessage,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ),
          if (request.isPending && !isBuyer && onAccept == null)
            const Padding(
              padding: EdgeInsets.only(top: 12),
              child: Text(adminCommercialWriteNotice),
            ),
          if (request.isPending && !isBuyer && onAccept != null) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  onPressed: canAccept ? onAccept : null,
                  icon: responding
                      ? const SizedBox.square(
                          dimension: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.chat_outlined),
                  label: const Text('Aceptar y abrir chat'),
                ),
                OutlinedButton.icon(
                  onPressed: responding ? null : onReject,
                  icon: const Icon(Icons.close_rounded),
                  label: const Text('Rechazar'),
                ),
              ],
            ),
          ] else if (request.isPending && isBuyer) ...[
            const SizedBox(height: 8),
            Text(
              request.isOrganic
                  ? 'Esperando respuesta del productor. No reserva saldo ni fija precio.'
                  : 'Esperando respuesta del productor. Aun no es un pedido.',
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: AppColors.textSecondary),
            ),
          ] else if ((request.isUnified || request.isAccepted) &&
              onOpenChat != null) ...[
            const SizedBox(height: 12),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TextButton.icon(
                onPressed: onOpenChat,
                icon: const Icon(Icons.chat_bubble_outline_rounded),
                label: const Text('Abrir conversación'),
              ),
            ),
          ],
        ],
      ),
    );
  }

  String _quantityLabel(ContactRequest value) {
    final quantity = value.quantity == value.quantity.roundToDouble()
        ? value.quantity.toStringAsFixed(0)
        : value.quantity.toString();
    return [quantity, value.productUnit].whereType<String>().join(' ');
  }
}

/// Presenta un mensaje de estado de las solicitudes.
class _RequestMessageState extends StatelessWidget {
  const _RequestMessageState({
    required this.icon,
    required this.message,
    this.actionLabel,
    this.onPressed,
  });

  final IconData icon;
  final String message;
  final String? actionLabel;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 56, color: AppColors.textSecondary),
          const SizedBox(height: 16),
          Text(message, textAlign: TextAlign.center),
          if (actionLabel != null) ...[
            const SizedBox(height: 12),
            TextButton(onPressed: onPressed, child: Text(actionLabel!)),
          ],
        ],
      ),
    ),
  );
}
