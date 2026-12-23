import '../../../../core/network/supabase_service.dart';
import '../models/phase_proposal.dart';

/// Comprueba la sesión antes y después de cada RPC, incluso entre páginas.
class PhaseService {
  PhaseService(this._supabase);
  final SupabaseService _supabase;
  Future<dynamic> call(
    String account,
    String rpc, [
    PhaseJson params = const {},
  ]) async {
    void check() {
      if (_supabase.currentUser?.id != account) {
        throw StateError('Sesión de fases no disponible');
      }
    }

    check();
    final data = await _supabase.client
        .rpc(rpc, params: params)
        .timeout(const Duration(seconds: 18));
    check();
    return data;
  }
}
