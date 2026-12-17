import 'package:flutter/material.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/network/supabase_service.dart';
import '../../../auth/presentation/viewmodels/auth_viewmodel.dart';
import '../../../chat/data/models/unified_chat.dart' show ped01Enabled;
import '../../../chat/data/repositories/chat_orders_repository.dart';
import '../../data/models/profile_order.dart';
import '../../data/repositories/profile_orders_repository.dart';
import '../widgets/profile_subpage.dart';
import 'canonical_profile_orders_view.dart';

import 'package:provider/provider.dart';

/// Presenta los pedidos de la cuenta.
class ProfileOrdersView extends StatefulWidget {
  const ProfileOrdersView({super.key, this.repository, this.productId});

  final ProfileOrdersRepository? repository;
  final String? productId;

  @override
  State<ProfileOrdersView> createState() => _ProfileOrdersViewState();
}

/// Gestiona la carga de pedidos.
class _ProfileOrdersViewState extends State<ProfileOrdersView> {
  late final ProfileOrdersRepository _repository =
      widget.repository ??
      ProfileOrdersRepository(supabaseService: SupabaseService());
  late final _cycles = ChatOrdersRepository(SupabaseService());
  List<ProfileOrder> _orders = const [];
  bool _loading = true;
  String? _error;
  String? _productOwner;

  bool _canReadProductOrders(AuthViewModel auth) =>
      _productOwner != null &&
      auth.currentUser?.id == _productOwner &&
      auth.selectedRole == UserRole.producer &&
      !auth.isAdminProducerMode;

  @override
  void initState() {
    super.initState();
    if (widget.productId != null) {
      _productOwner = context.read<AuthViewModel>().currentUser?.id;
      _load();
    } else if (!ped01Enabled) {
      _load();
    }
  }

  Future<void> _load() async {
    final auth = context.read<AuthViewModel>();
    final productId = widget.productId;
    if (productId != null && !_canReadProductOrders(auth)) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final orders = productId == null
          ? await _repository.listMine()
          : await _repository.listForProduct(_productOwner!, productId);
      if (!mounted || (productId != null && !_canReadProductOrders(auth))) {
        return;
      }
      setState(() {
        _orders = orders;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'No pudimos cargar tus pedidos.';
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthViewModel>();
    final userId = auth.currentUser?.id;
    // El indicador conserva la pantalla histórica mientras el nuevo contrato está cerrado.
    if (widget.productId == null && ped01Enabled && userId != null) {
      final canSell = auth.selectedRole == UserRole.producer;
      return CanonicalProfileOrdersView(
        key: ValueKey((userId, canSell)),
        account: userId,
        canSell: canSell,
        repository: _repository,
        ordersRepository: widget.repository == null ? _cycles : null,
      );
    }
    if (widget.productId != null && !_canReadProductOrders(auth)) {
      return const ProfileSubpage(
        title: 'Pedidos asociados',
        child: Center(
          child: Text(
            'Solo el productor titular puede consultar estos pedidos.',
          ),
        ),
      );
    }
    if (widget.productId == null && ped01Enabled) {
      return const ProfileSubpage(
        title: 'Mis pedidos',
        child: Center(child: Text('Inicia sesión para consultar tus pedidos.')),
      );
    }
    return ProfileSubpage(
      title: widget.productId == null ? 'Mis pedidos' : 'Pedidos asociados',
      actions: [
        IconButton(
          tooltip: 'Actualizar pedidos',
          onPressed: _load,
          icon: const Icon(Icons.refresh_rounded),
        ),
      ],
      child: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? _StateMessage(
              icon: Icons.cloud_off_outlined,
              message: _error!,
              actionLabel: 'Reintentar',
              onPressed: _load,
            )
          : _orders.isEmpty
          ? _StateMessage(
              icon: Icons.receipt_long_outlined,
              message: widget.productId == null
                  ? 'Todavia no tienes pedidos registrados.'
                  : 'Este producto todavía no tiene pedidos registrados.',
            )
          : RefreshIndicator(
              onRefresh: _load,
              color: AppColors.primary,
              child: ListView.separated(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                itemCount: _orders.length,
                separatorBuilder: (_, _) => const SizedBox(height: 10),
                itemBuilder: (context, index) =>
                    _OrderCard(order: _orders[index], userId: userId),
              ),
            ),
    );
  }
}

/// Presenta los datos de un pedido.
class _OrderCard extends StatelessWidget {
  const _OrderCard({required this.order, required this.userId});

  final ProfileOrder order;
  final String? userId;

  @override
  Widget build(BuildContext context) {
    final isBuyer = order.buyerId == userId;
    final names = order.lines.map((line) => line.name).take(2).join(', ');
    final more = order.lines.length > 2
        ? ' y ${order.lines.length - 2} mas'
        : '';
    return Card(
      color: AppColors.surface,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: AppColors.divider.withValues(alpha: .65)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    isBuyer ? 'Compra' : 'Pedido recibido',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      color: AppColors.textPrimary,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: AppColors.primarySurface,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    child: Text(
                      order.status,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: AppColors.primaryDark,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              names.isEmpty
                  ? 'Pedido ${order.id.substring(0, 8)}'
                  : '$names$more',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Text(
                  'Pedido ${order.id.substring(0, 8)}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const Spacer(),
                Text(
                  '\$${order.total.toStringAsFixed(2)}',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    color: AppColors.primaryDark,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Presenta el mensaje correspondiente al estado de la pantalla.
class _StateMessage extends StatelessWidget {
  const _StateMessage({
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
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 56, color: AppColors.textSecondary),
          const SizedBox(height: 16),
          Text(message, textAlign: TextAlign.center),
          if (actionLabel != null) ...[
            const SizedBox(height: 16),
            FilledButton(onPressed: onPressed, child: Text(actionLabel!)),
          ],
        ],
      ),
    ),
  );
}
