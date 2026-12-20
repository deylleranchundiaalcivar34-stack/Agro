import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/network/supabase_service.dart';
import '../../../products/data/models/phase_proposal.dart';

/// Invoca las RPC administrativas de periodos comerciales (FASE-02.2) y tipos agrícolas (FASE-07.3).
class AdminCommercialRulesService {
  AdminCommercialRulesService(this.supabase, {this.canAccessAdmin});

  final SupabaseService supabase;
  final bool Function()? canAccessAdmin;

  static const _rpcTimeout = Duration(seconds: 18);

  void _ensureAdminMode() {
    if (canAccessAdmin != null && !canAccessAdmin!()) {
      throw const PostgrestException(
        message: 'Se requiere sesión administrativa activa.',
        code: '42501',
      );
    }
  }

  List<Map<String, dynamic>> _asMapList(dynamic result, String message) {
    if (result is! List) {
      throw FormatException(message);
    }
    return result
        .map((row) => Map<String, dynamic>.from(row as Map))
        .toList();
  }

  Future<List<Map<String, dynamic>>> listPeriods({
    String? productId,
    int? categoryId,
  }) async {
    _ensureAdminMode();
    if ((productId == null) == (categoryId == null)) {
      throw ArgumentError('Indica exactamente producto o categoría.');
    }
    final result = await supabase.client
        .rpc(
          'agro_admin_listar_periodos',
          params: {'p_producto': productId, 'p_categoria': categoryId},
        )
        .timeout(_rpcTimeout);
    return _asMapList(result, 'Respuesta inesperada de periodos.');
  }

  Future<List<Map<String, dynamic>>> listTypePeriods(int typeId) async {
    _ensureAdminMode();
    final result = await supabase.client
        .rpc('agro_admin_listar_periodos_tipo', params: {'p_tipo': typeId})
        .timeout(_rpcTimeout);
    return _asMapList(result, 'Respuesta inesperada de periodos por tipo.');
  }

  Future<Map<String, dynamic>> configurePeriod({
    required String key,
    required DateTime effectiveFrom,
    int? directSaleDays,
    int? alternativeChannelsDays,
    String? productId,
    int? categoryId,
    int? expectedRuleId,
    bool withdraw = false,
  }) async {
    _ensureAdminMode();
    if ((productId == null) == (categoryId == null)) {
      throw ArgumentError('Indica exactamente producto o categoría.');
    }
    final result = await supabase.client
        .rpc(
          'agro_admin_configurar_periodos',
          params: {
            'p_clave': key,
            'p_desde': phaseDate(effectiveFrom),
            'p_dias_venta_directa': withdraw ? null : directSaleDays,
            'p_dias_canales_alternativos': withdraw
                ? null
                : alternativeChannelsDays,
            'p_producto': productId,
            'p_categoria': categoryId,
            'p_regla_esperada': expectedRuleId,
            'p_retirar': withdraw,
          },
        )
        .timeout(_rpcTimeout);
    return Map<String, dynamic>.from(result as Map);
  }

  Future<Map<String, dynamic>> configureTypePeriod({
    required String key,
    required int typeId,
    required DateTime effectiveFrom,
    int? directSaleDays,
    int? alternativeChannelsDays,
    int? expectedRuleId,
    bool withdraw = false,
  }) async {
    _ensureAdminMode();
    final result = await supabase.client
        .rpc(
          'agro_admin_configurar_periodos_tipo',
          params: {
            'p_clave': key,
            'p_tipo': typeId,
            'p_desde': phaseDate(effectiveFrom),
            'p_dias_venta_directa': withdraw ? null : directSaleDays,
            'p_dias_canales_alternativos': withdraw
                ? null
                : alternativeChannelsDays,
            'p_regla_esperada': expectedRuleId,
            'p_retirar': withdraw,
          },
        )
        .timeout(_rpcTimeout);
    return Map<String, dynamic>.from(result as Map);
  }

  /// Lista referencias, tipos agrícolas principales, variedades y alias de una categoría.
  Future<List<Map<String, dynamic>>> listAgriculturalTypes(
    int categoryId,
  ) async {
    _ensureAdminMode();
    final result = await supabase.client
        .rpc('agro_listar_tipos_agricolas', params: {'p_categoria': categoryId})
        .timeout(_rpcTimeout);
    return _asMapList(result, 'Respuesta inesperada de tipos agrícolas.');
  }

  /// Agrupa una referencia como tipo agrícola principal o variedad, o actualiza si es asignable.
  Future<Map<String, dynamic>> groupReference({
    required String key,
    required int referenceId,
    required int typeId,
    required bool enabled,
    required int expectedRevision,
  }) async {
    _ensureAdminMode();
    final result = await supabase.client
        .rpc(
          'agro_admin_agrupar_referencia',
          params: {
            'p_clave': key,
            'p_referencia': referenceId,
            'p_tipo': typeId,
            'p_habilitada': enabled,
            'p_revision': expectedRevision,
          },
        )
        .timeout(_rpcTimeout);
    return Map<String, dynamic>.from(result as Map);
  }

  /// Consulta la evaluación en vivo (incluyendo tipo y origen efectivo) de una publicación.
  Future<Map<String, dynamic>> inspectProductPeriod(String productId) async {
    _ensureAdminMode();
    final result = await supabase.client
        .rpc(
          'agro_consultar_periodo_publicacion',
          params: {'p_producto': productId},
        )
        .timeout(_rpcTimeout);
    return Map<String, dynamic>.from(result as Map);
  }
}
