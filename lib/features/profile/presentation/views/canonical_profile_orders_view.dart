import '../../../../core/router/navigation.dart';
import '../../../../core/widgets/agro_ui.dart';
import '../../../../core/widgets/agro_brand_loading.dart';

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/constants/app_routes.dart';
import '../../../auth/presentation/viewmodels/auth_viewmodel.dart';
import '../../../chat/data/repositories/chat_orders_repository.dart';
import '../../../chat/presentation/order_presentation.dart';
import '../../../chat/presentation/widgets/chat_order_section.dart';
import '../../../chat/utils/chat_timestamp_formatter.dart';
import '../../../products/data/models/product_unit.dart';
import '../../../products/presentation/widgets/purchase_amount_format.dart';
import '../../data/models/order_overview.dart';
import '../../data/repositories/profile_orders_repository.dart';
import '../viewmodels/orders_overview_viewmodel.dart';
import '../widgets/profile_subpage.dart';

const _groups = {
  'todos': 'Totales',
  'activos': 'Activos',
  'entregados': 'Entregados',
  'incidencias': 'Con incidencias',
  'cancelados': 'Cancelados',
};
const _filters = {
  'todos': 'Todos',
  'activos': 'Activos',
  'confirmado': 'Confirmados',
  'en_preparacion': 'En preparación',
  'en_entrega': 'En entrega',
  'entregados': 'Entregados',
  'incidencias': 'Con incidencias',
  'cancelacion_solicitada': 'Cancelación solicitada',
  'cancelados': 'Cancelados',
};

/// Listado paginado para la sesión activa, con los contadores de su sección.
class CanonicalProfileOrdersView extends StatefulWidget {
  const CanonicalProfileOrdersView({
    super.key,
    required this.account,
    required this.canSell,
    required this.repository,
    this.ordersRepository,
  });

  final String account;
  final bool canSell;
  final ProfileOrdersRepository repository;
  final ChatOrdersRepository? ordersRepository;

  @override
  State<CanonicalProfileOrdersView> createState() =>
      _CanonicalProfileOrdersViewState();
}

class _CanonicalProfileOrdersViewState extends State<CanonicalProfileOrdersView>
    with WidgetsBindingObserver {
  late final _model = OrdersOverviewViewModel(
    widget.repository,
    widget.account,
    canSell: widget.canSell,
    cycles: widget.ordersRepository,
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_model.refresh());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _model.dispose();
    super.dispose();
  }

  Future<void> _detail(
    OrderOverview order,
    String? photo,
    String? initialAction,
  ) async {
    await pushPageOnce<void>(
      context,
      AgroPageRoute(
        builder: (_) => _OrderDetail(
          order: order,
          photo: photo,
          account: widget.account,
          initialAction: initialAction,
          repository: widget.ordersRepository,
        ),
      ),
    );
    if (mounted) await _model.refresh();
  }

  @override
  Widget build(BuildContext context) {
    final readOnly =
        context.watch<AuthViewModel?>()?.isVerifiedAdministrator == true;
    return ListenableBuilder(
      listenable: _model,
      builder: (context, _) => ProfileSubpage(
        title: 'Mis pedidos',
        actions: [
          IconButton(
            tooltip: 'Actualizar pedidos',
            onPressed: _model.loading ? null : _model.refresh,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
        child: RefreshIndicator(
          onRefresh: _model.refresh,
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverToBoxAdapter(child: _controls()),
              if (_model.loading && _model.orders.isEmpty)
                const SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (_model.error != null && _model.orders.isEmpty)
                SliverFillRemaining(hasScrollBody: false, child: _error())
              else if (_model.orders.isEmpty)
                const SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.receipt_long_outlined, size: 48),
                          SizedBox(height: 16),
                          Text(
                            'No hay pedidos para esta búsqueda.',
                            textAlign: TextAlign.center,
                          ),
                          SizedBox(height: 8),
                          Text(
                            'Tus pedidos aparecerán aquí cuando se confirmen.',
                            textAlign: TextAlign.center,
                          ),
                        ],
                      ),
                    ),
                  ),
                )
              else ...[
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  sliver: SliverList.builder(
                    itemCount: _model.orders.length,
                    itemBuilder: (_, index) {
                      final order = _model.orders[index];
                      final photo = order.lines
                          .map((line) => _model.photos[line.product])
                          .whereType<String>()
                          .firstOrNull;
                      return _OrderTile(
                        key: ValueKey(order.id),
                        order: order,
                        photo: photo,
                        cycle: _model.cardContexts[order.id],
                        readOnly: readOnly,
                        isProducer: order.producer == widget.account,
                        onDetail: (action) => _detail(order, photo, action),
                        onReturn: _model.refresh,
                      );
                    },
                  ),
                ),
                SliverToBoxAdapter(
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: _model.loading
                          ? const SizedBox(
                              width: 160,
                              child: AgroBrandProgress(),
                            )
                          : _model.error != null
                          ? _error()
                          : _model.hasMore
                          ? OutlinedButton(
                              onPressed: _model.loadMore,
                              child: const Text('Cargar más'),
                            )
                          : const SizedBox.shrink(),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _error() => Padding(
    padding: const EdgeInsets.all(16),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(_model.error!, textAlign: TextAlign.center),
        TextButton(onPressed: _model.refresh, child: const Text('Reintentar')),
      ],
    ),
  );

  Widget _controls() => Padding(
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.canSell)
          Wrap(
            spacing: 8,
            children: [
              ChoiceChip(
                label: const Text('Mis ventas'),
                selected: _model.sales,
                onSelected: (_) => _model.selectSide(true),
              ),
              ChoiceChip(
                label: const Text('Mis compras'),
                selected: !_model.sales,
                onSelected: (_) => _model.selectSide(false),
              ),
            ],
          )
        else
          Text('Mis compras', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        SingleChildScrollView(
          key: const ValueKey('contadores-pedidos'),
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final entry in _groups.entries)
                Card(
                  elevation: 0,
                  shape: AgroUi.panelShape,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _model.counts[entry.key]?.toString() ?? '—',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        Text(entry.value),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          maxLength: 150,
          onChanged: _model.setSearch,
          decoration: AgroUi.search('Buscar producto o pedido')
              .copyWith(counterText: ''),
        ),
        const SizedBox(height: 8),
        SingleChildScrollView(
          key: const ValueKey('filtros-pedidos'),
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final entry in _filters.entries)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: FilterChip(
                    label: Text(entry.value),
                    selected: _model.state == entry.key,
                    onSelected: (_) => _model.selectState(entry.key),
                  ),
                ),
            ],
          ),
        ),
      ],
    ),
  );
}

/// Destaca la acción de la proyección vigente y conserva los accesos del pedido.
class _OrderTile extends StatelessWidget {
  const _OrderTile({
    super.key,
    required this.order,
    required this.photo,
    required this.cycle,
    required this.readOnly,
    required this.isProducer,
    required this.onDetail,
    required this.onReturn,
  });
  final OrderOverview order;
  final String? photo;
  final OrderCardContext? cycle;
  final bool readOnly, isProducer;
  final void Function(String?) onDetail;
  final Future<void> Function() onReturn;

  @override
  Widget build(BuildContext context) {
    final progress = cycle?.progress ?? OrderProgress({'estado': order.state});
    final pending = cycle?.pending == true;
    final primary = readOnly || pending ? null : progress.primary;
    final waiting = progress.waiting(isProducer: isProducer);
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      elevation: 0,
      shape: AgroUi.panelShape,
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _OrderSummary(order: order, photo: photo, state: progress.state),
            if (progress.contextNote case final note?)
              Text(note, maxLines: 2, overflow: TextOverflow.ellipsis),
            if (pending)
              const Text('Hay una operación pendiente de verificar.')
            else if (primary == null && waiting != null)
              Text(waiting, style: Theme.of(context).textTheme.labelLarge),
            if (primary != null)
              FilledButton.tonal(
                onPressed: () => onDetail(primary),
                child: Text(orderActionLabel(primary)),
              ),
            Wrap(
              spacing: 8,
              children: [
                TextButton(
                  onPressed: () => onDetail(null),
                  child: const Text('Ver detalle'),
                ),
                if (order.conversation case final room?)
                  TextButton(
                    onPressed: () async {
                      await _openChat(context, room);
                      await onReturn();
                    },
                    child: const Text('Abrir conversación'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _OrderSummary extends StatelessWidget {
  const _OrderSummary({
    required this.order,
    required this.photo,
    this.detail = false,
    this.state,
  });
  final OrderOverview order;
  final String? photo;
  final bool detail;
  final String? state;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (photo case final url?) ...[
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Image.network(
                  url,
                  width: 52,
                  height: 52,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                ),
              ),
              const SizedBox(width: 10),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (!detail || order.agreement == null)
                    Text(
                      orderStatus(state ?? order.state),
                      style: style.titleMedium,
                    ),
                  if (detail)
                    Text('Pedido ${order.id}', style: style.bodySmall),
                  if (order.date case final date?)
                    Text(
                      ChatTimestampFormatter.dateTimeLabel(date),
                      style: style.bodySmall,
                    ),
                ],
              ),
            ),
          ],
        ),
        for (final line in order.lines)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              [
                ?line.name,
                if (line.quantity case final quantity?)
                  _quantity(quantity, line.unit),
                if (detail && line.price != null)
                  'Precio unitario ${_money(line.price!, order.currency)}',
              ].join(' · '),
            ),
          ),
        const SizedBox(height: 6),
        Text(
          'Total acordado ${_money(order.total, order.currency)}',
          style: style.titleSmall,
        ),
      ],
    );
  }
}

/// El ciclo se presenta con el mismo componente que usa la tarjeta en Chat.
class _OrderDetail extends StatefulWidget {
  const _OrderDetail({
    required this.order,
    required this.photo,
    required this.account,
    this.initialAction,
    this.repository,
  });
  final OrderOverview order;
  final String? photo;
  final String account;
  final String? initialAction;
  final ChatOrdersRepository? repository;

  @override
  State<_OrderDetail> createState() => _OrderDetailState();
}

class _OrderDetailState extends State<_OrderDetail> {
  int _refresh = 0;

  @override
  Widget build(BuildContext context) {
    final order = widget.order;
    final auth = context.watch<AuthViewModel?>();
    if (auth != null && auth.currentUser?.id != widget.account) {
      return const ProfileSubpage(
        title: 'Detalle del pedido',
        child: Center(child: Text('La sesión cambió.')),
      );
    }
    return ProfileSubpage(
      title: 'Detalle del pedido',
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _OrderSummary(order: order, photo: widget.photo, detail: true),
          if (order.origin case final origin?)
            Text(
              origin == 'negociada'
                  ? 'Origen: negociación'
                  : 'Origen: compra directa',
            ),
          if (order.buyer case final buyer?)
            Text('Comprador: ${buyer == widget.account ? 'Tú' : buyer}'),
          if (order.producer case final producer?)
            Text('Productor: ${producer == widget.account ? 'Tú' : producer}'),
          if (order.conversation case final room?)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () async {
                  await _openChat(context, room);
                  if (mounted) setState(() => _refresh++);
                },
                icon: const Icon(Icons.chat_bubble_outline),
                label: const Text('Abrir conversación'),
              ),
            ),
          if (order.agreement case final agreement?)
            ChatOrderSection.order(
              key: ValueKey((widget.account, agreement, _refresh)),
              agreementId: agreement,
              account: widget.account,
              name: order.lines.firstOrNull?.name ?? '',
              // El modo visual no concede permisos para operar pedidos.
              readOnly: auth?.isVerifiedAdministrator == true,
              isProducer: order.producer == widget.account,
              initialAction: _refresh == 0 ? widget.initialAction : null,
              repository: widget.repository,
            ),
        ],
      ),
    );
  }
}

Future<void> _openChat(BuildContext context, String room) =>
    context.pushOnce<void>(
      AppRoutes.profileOrderChat.replaceFirst(
        ':roomId',
        Uri.encodeComponent(room),
      ),
    );

String _quantity(num value, String? unit) {
  final symbol = ProductUnit.fromValue(unit)?.symbol ?? unit;
  return symbol == null ? '$value' : '$value $symbol';
}

String _money(num value, String? currency) =>
    [formatPurchaseAmount(value.toString()), ?currency].join(' ');
