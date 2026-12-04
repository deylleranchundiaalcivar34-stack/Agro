import '../../../../core/network/supabase_service.dart';

/// Invoca la función protegida usando únicamente la sesión del usuario.
class AdminProductsService {
  AdminProductsService(this.supabase);
  final SupabaseService supabase;
  Future<Map<String, dynamic>> fetch({
    required String query,
    required int? category,
    required String? phase,
    required bool? visible,
    required int offset,
    required int limit,
  }) async {
    final result = await supabase.client.rpc(
      'agro_admin_listar_productos',
      params: {
        'p_busqueda': query,
        'p_categoria': category,
        'p_fase': phase,
        'p_visible': visible,
        'p_desplazamiento': offset,
        'p_limite': limit,
      },
    );
    return Map<String, dynamic>.from(result as Map);
  }
}
