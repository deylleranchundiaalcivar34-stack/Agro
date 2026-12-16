import '../../../../core/network/supabase_service.dart';
import '../models/admin_catalog_reference.dart';

class AdminCatalogService {
  AdminCatalogService(this.supabase);

  final SupabaseService supabase;

  static const pageSize = 25;

  Future<AdminCatalogPage> fetch({
    required String query,
    int? categoryId,
    ReferenceStatus? status,
    required bool descending,
    required int offset,
  }) async {
    final result = await supabase.client.rpc(
      'agro_admin_listar_referencias',
      params: {
        'p_busqueda': query,
        'p_id_categoria': categoryId,
        'p_estado': status?.code,
        'p_descendente': descending,
        'p_desplazamiento': offset,
      },
    );
    return AdminCatalogPage.fromMap(Map<String, dynamic>.from(result as Map));
  }

  Future<void> save(AdminCatalogReference reference) async {
    await supabase.client.rpc(
      'agro_admin_guardar_referencia',
      params: {
        'p_referencia': reference.toMap(),
        'p_id_referencia': reference.id,
        'p_version': reference.version,
      },
    );
  }
}
