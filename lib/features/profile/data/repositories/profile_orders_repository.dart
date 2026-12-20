import '../../../../core/network/supabase_service.dart';
import '../../../chat/data/repositories/chat_realtime.dart';
import '../models/order_overview.dart';
import '../models/profile_order.dart';

/// Consulta los pedidos asociados a la cuenta.
class ProfileOrdersRepository {
  ProfileOrdersRepository({required this._supabaseService});

  final SupabaseService _supabaseService;

  Stream<void> changes(String account) =>
      ChatRealtime.changes(_supabaseService, account);

  /// La RPC pagina y cuenta con RLS. Las fotos usan la autorización del catálogo.
  Future<OrdersOverviewPage> readPage(
    String account, {
    required bool sales,
    required String state,
    required String search,
    OrderOverview? before,
  }) async {
    _requireAccount(account);
    final row = await _supabaseService.client.rpc(
      'agro_listar_mis_pedidos',
      params: {
        'p_participacion': sales ? 'venta' : 'compra',
        'p_estado': state,
        'p_busqueda': search,
        if (before != null) 'p_antes_id': before.id,
        if (before?.date case final date?)
          'p_antes_fecha': date.toUtc().toIso8601String(),
      },
    ) as Map<String, dynamic>;
    final orders = (row['pedidos'] as List)
        .map((item) => OrderOverview.fromMap(item as Map<String, dynamic>))
        .toList(growable: false);
    final products = orders
        .expand((order) => order.lines)
        .map((line) => line.product)
        .whereType<String>()
        .toSet();
    final photos = <String, String>{};
    if (products.isNotEmpty) {
      try {
        final rows = await _supabaseService.client
            .from('productos')
            .select('id_producto,fotografias_producto(url_fotografia)')
            .inFilter('id_producto', products.toList());
        for (final item in rows) {
          final photo = (item['fotografias_producto'] as List?)?.firstOrNull;
          if (photo is Map && photo['url_fotografia'] is String) {
            photos[item['id_producto'] as String] =
                photo['url_fotografia'] as String;
          }
        }
      } on Exception {
        // Una foto ausente, oculta o denegada no impide leer el pedido.
      }
    }
    _requireAccount(account);
    return OrdersOverviewPage(
      orders,
      Map<String, int>.from(row['contadores'] as Map),
      photos,
      row['hay_mas'] == true,
    );
  }

  void _requireAccount(String account) {
    if (_supabaseService.currentUser?.id != account) {
      throw StateError('La sesión cambió.');
    }
  }

  Future<List<ProfileOrder>> listMine() async {
    final user = _supabaseService.currentUser;
    if (user == null) return const [];

    final rows = await _supabaseService.client
        .from('pedidos')
        .select(
          'id_pedido,id_comprador,id_productor,monto_total,estado_pedido,'
          'detalles_pedido(id_detalle,cantidad_solicitada,productos(nombre_producto))',
        )
        .or('id_comprador.eq.${user.id},id_productor.eq.${user.id}');

    return rows.map((row) => ProfileOrder.fromMap(row)).toList(growable: false);
  }

  /// Filtra por el ID de la línea del pedido y conserva la autorización de RLS.
  Future<List<ProfileOrder>> listForProduct(
    String account,
    String productId,
  ) async {
    _requireAccount(account);
    final rows = await _supabaseService.client
        .from('pedidos')
        .select(
          'id_pedido,id_comprador,id_productor,monto_total,estado_pedido,'
          'detalles_pedido!inner(id_detalle,cantidad_solicitada,productos(nombre_producto))',
        )
        .eq('id_productor', account)
        .eq('detalles_pedido.id_producto', productId);
    _requireAccount(account);
    return rows.map(ProfileOrder.fromMap).toList(growable: false);
  }
}
