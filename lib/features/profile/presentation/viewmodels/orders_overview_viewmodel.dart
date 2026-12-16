import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../chat/data/repositories/chat_orders_repository.dart';
import '../../../chat/presentation/order_presentation.dart';
import '../../data/models/order_overview.dart';
import '../../data/repositories/profile_orders_repository.dart';

typedef OrderCardContext = ({OrderProgress? progress, bool pending});

/// Coordina la consulta, el cursor y las invalidaciones de la cuenta actual.
class OrdersOverviewViewModel extends ChangeNotifier {
  OrdersOverviewViewModel(
    this._repository,
    this.account, {
    required this.canSell,
    this.cycles,
  }) : sales = canSell {
    _changes = _repository.changes(account).listen((_) => unawaited(refresh()));
    unawaited(refresh());
  }

  final ProfileOrdersRepository _repository;
  final ChatOrdersRepository? cycles;
  final String account;
  final bool canSell;
  late final StreamSubscription<void> _changes;
  Timer? _searchTimer;
  bool _disposed = false;
  int _request = 0;

  bool sales;
  String state = 'todos';
  String search = '';
  bool loading = false;
  bool hasMore = false;
  String? error;
  List<OrderOverview> orders = const [];
  Map<String, int> counts = const {};
  Map<String, String> photos = const {};
  final cardContexts = <String, OrderCardContext>{};

  void selectSide(bool value) {
    if (value == sales || (value && !canSell)) return;
    sales = value;
    counts = const {};
    orders = const [];
    unawaited(refresh());
  }

  void selectState(String value) {
    if (value == state) return;
    state = value;
    orders = const [];
    unawaited(refresh());
  }

  void setSearch(String value) {
    _searchTimer?.cancel();
    search = value;
    orders = const [];
    cardContexts.clear();
    // Invalida inmediatamente una página solicitada con el texto anterior.
    _request++;
    loading = true;
    notifyListeners();
    _searchTimer = Timer(
      const Duration(milliseconds: 250),
      () => unawaited(refresh()),
    );
  }

  Future<void> refresh() {
    _searchTimer?.cancel();
    return _load();
  }

  Future<void> loadMore() async {
    if (loading || !hasMore || orders.isEmpty) return;
    await _load(before: orders.last);
  }

  Future<void> _load({OrderOverview? before}) async {
    if (_disposed) return;
    final request = ++_request;
    loading = true;
    error = null;
    if (before == null) {
      hasMore = false;
      cardContexts.clear();
    }
    notifyListeners();
    try {
      final page = await _repository.readPage(
        account,
        sales: sales,
        state: state,
        search: search,
        before: before,
      );
      if (_disposed || request != _request) return;
      if (before == null) {
        orders = page.orders;
        photos = page.photos;
      } else {
        final existing = orders.map((order) => order.id).toSet();
        orders = [
          ...orders,
          ...page.orders.where((order) => existing.add(order.id)),
        ];
        photos = {...photos, ...page.photos};
      }
      counts = page.counts;
      hasMore = page.hasMore;
      unawaited(_loadCardContexts(request));
    } catch (failure) {
      if (_disposed || request != _request) return;
      final code = failure is PostgrestException ? failure.code : null;
      error = code == 'PGRST202' || code == '42883'
          ? 'La consulta de pedidos todavía no está disponible.'
          : 'No pudimos cargar tus pedidos. Revisa tu conexión.';
    } finally {
      if (!_disposed && request == _request) {
        loading = false;
        notifyListeners();
      }
    }
  }

  // Completa las tarjetas sin bloquear la página ni abrir un canal por pedido.
  Future<void> _loadCardContexts(int request) async {
    final cycles = this.cycles;
    if (cycles == null) return;
    final missing = orders
        .where(
          (order) =>
              order.agreement != null && !cardContexts.containsKey(order.id),
        )
        .toList();
    const batchSize = 4;
    for (var offset = 0; offset < missing.length; offset += batchSize) {
      final batch = missing.skip(offset).take(batchSize);
      final updates = await Future.wait(
        batch.map(
          (order) async =>
              MapEntry(order.id, await _readCardContext(cycles, order)),
        ),
      );
      if (_disposed || request != _request) return;
      cardContexts.addEntries(updates);
      notifyListeners();
    }
  }

  Future<OrderCardContext> _readCardContext(
    ChatOrdersRepository cycles,
    OrderOverview order,
  ) async {
    final deal = order.agreement!;
    var pending = false;
    try {
      pending = await cycles.pending(account, deal) != null;
      if (order.state == 'entregado' || order.state == 'cancelado') {
        return (progress: null, pending: pending);
      }
      final row = await cycles.read(account, deal);
      if (row['id_pedido']?.toString() == order.id) {
        return (progress: OrderProgress(row), pending: pending);
      }
    } catch (_) {
      // El detalle permite volver a consultar cuando la proyección falta o se deniega.
    }
    return (progress: null, pending: pending);
  }

  @override
  void dispose() {
    _disposed = true;
    _searchTimer?.cancel();
    unawaited(_changes.cancel());
    super.dispose();
  }
}
