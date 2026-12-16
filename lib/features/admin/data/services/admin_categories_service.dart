import '../../../../core/network/marketplace_revision.dart';
import '../../../../core/network/supabase_service.dart';

/// Invoca las RPC de categorías con la sesión autenticada.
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

  // El servidor autoriza la escritura y devuelve el ID y el nombre guardado.
  Future<void> save({int? id, required String name}) async {
    await supabase.client.rpc(
      id == null ? 'agro_admin_crear_categoria' : 'agro_admin_editar_categoria',
      params: {'p_nombre': name, 'p_id_categoria': ?id},
    );
    MarketplaceRevision.invalidateReferences();
  }

  // El servidor comprueba las dependencias antes de eliminar.
  Future<void> delete(int id) async {
    await supabase.client.rpc(
      'agro_admin_eliminar_categoria',
      params: {'p_id_categoria': id},
    );
    MarketplaceRevision.invalidateReferences();
  }
}
