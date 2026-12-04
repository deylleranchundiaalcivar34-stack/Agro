import '../../../../core/network/supabase_service.dart';

/// Invoca la RPC con la sesión actual, sin credenciales privilegiadas en Flutter.
class AdminUsersService {
  AdminUsersService(this.supabase);
  final SupabaseService supabase;
  Future<Map<String, dynamic>> fetch({
    required String query,
    required String? role,
    required int offset,
    required int limit,
  }) async {
    final response = await supabase.client.rpc(
      'agro_admin_listar_usuarios',
      params: {
        'p_busqueda': query,
        'p_rol': role,
        'p_desplazamiento': offset,
        'p_limite': limit,
      },
    );
    return Map<String, dynamic>.from(response as Map);
  }
}
