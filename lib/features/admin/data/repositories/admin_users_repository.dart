import '../models/admin_user.dart';
import '../services/admin_users_service.dart';

/// Traduce la respuesta de la RPC al modelo de la pantalla.
class AdminUsersRepository {
  AdminUsersRepository(this.service);
  final AdminUsersService service;
  Future<AdminUsersPage> fetch({
    required String query,
    required String? role,
    required int offset,
    required int limit,
  }) async => AdminUsersPage.fromMap(
    await service.fetch(query: query, role: role, offset: offset, limit: limit),
  );
}
