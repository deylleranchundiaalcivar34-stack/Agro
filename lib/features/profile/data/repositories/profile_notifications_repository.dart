import '../../../../core/network/supabase_service.dart';
import '../models/profile_notification.dart';

/// Consulta y actualiza las notificaciones de la cuenta.
class ProfileNotificationsRepository {
  ProfileNotificationsRepository({required this._supabaseService});

  final SupabaseService _supabaseService;

  Stream<List<ProfileNotification>> watchMine(String userId) {
    if (_supabaseService.currentUser?.id != userId) return const Stream.empty();

    return _supabaseService.client
        .from('alertas_notificaciones')
        .stream(primaryKey: ['id_notificacion'])
        .eq('id_usuario_receptor', userId)
        .map(
          (rows) =>
              rows.map(ProfileNotification.fromMap).toList(growable: false),
        );
  }

  Future<void> markAsRead(String userId, String notificationId) async {
    if (_supabaseService.currentUser?.id != userId) {
      throw StateError('La sesión de notificaciones cambió.');
    }
    final row = await _supabaseService.client
        .from('alertas_notificaciones')
        .update({'leida': true})
        .eq('id_notificacion', notificationId)
        .eq('id_usuario_receptor', userId)
        .select('id_notificacion')
        .maybeSingle();
    if (row == null) throw StateError('La notificación ya no está disponible.');
  }
}
