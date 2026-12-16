import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/network/supabase_service.dart';
import '../models/admin_statistics.dart';
import 'admin_categories_service.dart';
import 'admin_products_service.dart';
import 'admin_users_service.dart';

class AdminStatisticsService {
  AdminStatisticsService(this.supabase);
  final SupabaseService supabase;

  Future<AdminStatistics> fetch(AdminReportRange range) async {
    try {
      final response = await supabase.client.rpc(
        'agro_admin_estadisticas',
        params: {
          'p_inicio': AdminReportRange.isoDate(range.start),
          'p_fin': AdminReportRange.isoDate(range.end),
        },
      );
      return AdminStatistics.fromMap(
        Map<String, dynamic>.from(response as Map),
      );
    } on PostgrestException catch (error) {
      throw switch (error.code) {
        'PGRST202' || '42883' => AdminStatisticsFailure.unavailable,
        '42501' => AdminStatisticsFailure.forbidden,
        _ => error,
      };
    }
  }

  /// Recupera los totales existentes mientras falta la RPC de agregados.
  /// El listado de usuarios requiere una fila mínima, que aquí se descarta.
  Future<Map<String, int>> fetchAvailableTotals() async {
    final users = AdminUsersService(supabase);
    final products = AdminProductsService(supabase);
    final categories = AdminCategoriesService(supabase);
    final totals = await Future.wait([
      _tryCounts(() async {
        final page = await users.fetch(
          query: '',
          role: null,
          offset: 0,
          limit: 1,
        );
        final roles = page['contadores'] as Map;
        return {
          'usuarios': page['total'] as int,
          'productores': roles['producer'] as int,
          'compradores': roles['buyer'] as int,
          'administradores': roles['admin'] as int,
        };
      }),
      _tryCounts(() async {
        final page = await products.fetch(
          query: '',
          category: null,
          phase: null,
          visible: null,
          offset: 0,
          limit: 1,
        );
        return {'publicaciones': page['total'] as int};
      }),
      _tryCounts(() async {
        final page = await products.fetch(
          query: '',
          category: null,
          phase: null,
          visible: true,
          offset: 0,
          limit: 1,
        );
        return {'visibles': page['total'] as int};
      }),
      _tryCounts(() async {
        final page = await categories.fetch(query: '');
        return {'categorias': (page['contadores'] as Map)['total'] as int};
      }),
    ]);
    return {for (final group in totals) ...group};
  }

  Future<Map<String, int>> _tryCounts(
    Future<Map<String, int>> Function() fetch,
  ) async {
    try {
      return await fetch();
    } catch (_) {
      return const {};
    }
  }
}
