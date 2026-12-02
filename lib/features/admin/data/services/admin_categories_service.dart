import '../../../../core/network/supabase_service.dart';

/// Consulta la RPC con la sesión autenticada, sin asumir acceso administrativo local.
class AdminCategoriesService {
  AdminCategoriesService(this.supabase);
  final SupabaseService supabase;

  Future<Map<String, dynamic>> fetch({required String query}) async {
    final result = await supabase.client.rpc(
      'agro_admin_listar_categorias',
      params: {'p_busqueda': query},
    );
    return Map<String, dynamic>.from(result as Map);
  }
}
