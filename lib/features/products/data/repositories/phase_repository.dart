import '../../../profile/data/models/profile_notification.dart';
import '../models/agricultural_type.dart';
import '../models/phase_proposal.dart';
import '../models/preorder_policy.dart';
import '../services/phase_service.dart';

typedef PhaseInbox = ({
  Map<String, String> pending,
  List<ProfileNotification> alerts,
  int unread,
});

/// Une la bandeja de FASE-02.5 con las propuestas. Los espejos públicos se filtran en Perfil.
class PhaseRepository {
  PhaseRepository(this._service);
  final PhaseService _service;

  Future<PreorderPolicy> preorderPolicy(String account) async {
    final days = await _service.call(account, 'agro_plazo_preventa');
    if (days is! int || days < 1 || days > 365) {
      throw const FormatException('Plazo de Preventa inválido');
    }
    return PreorderPolicy(maxDays: days);
  }

  Future<PhaseInbox> inbox(String account) async {
    final pending = <String, String>{};
    final alerts = <String, ProfileNotification>{};
    final counts = await _service.call(
      account,
      'agro_contar_notificaciones_fase',
    ) as PhaseJson;
    final rows = await _service.call(
      account,
      'agro_listar_mis_propuestas_fase',
      {'p_estado': 'pendiente', 'p_limite': 100},
    ) as List;
    for (final row in rows.cast<PhaseJson>()) {
      if (row['id_productor'] == account && row['estado'] == 'pendiente') {
        pending[row['id_producto'] as String] = row['id_propuesta'] as String;
      }
    }
    // El servidor coloca primero los no leídos dentro de cada página. Avanzar por la
    // pareja cronológica más antigua, nunca por la última fila de la presentación.
    String? stamp, id;
    while (true) {
      final page = (await _service.call(
        account,
        'agro_listar_notificaciones_fase',
        {
          'p_estado': 'activas',
          'p_limite': 100,
          'p_despues': ?stamp,
          'p_despues_id': ?id,
        },
      ) as List).cast<PhaseJson>().toList();
      for (final n in page) {
        if (n['estado_aviso'] != 'activo' ||
            n['estado_propuesta'] != 'pendiente') {
          continue;
        }
        final key = n['id_notificacion'] as String;
        pending[n['id_producto'] as String] = n['id_propuesta'] as String;
        alerts[key] = ProfileNotification(
          id: key,
          title: n['titulo'] as String,
          message: n['mensaje_cuerpo'] as String,
          isRead: n['leida'] == true,
          createdAt: DateTime.parse(n['creado_en'] as String),
          referenceType: 'propuesta_fase',
          referenceId: n['id_propuesta'] as String,
        );
      }
      if (page.length < 100) break;
      page.sort((a, b) {
        final byDate = DateTime.parse(a['creado_en'])
            .compareTo(DateTime.parse(b['creado_en']));
        return byDate != 0
            ? byDate
            : (a['id_notificacion'] as String).compareTo(b['id_notificacion']);
      });
      if (id == page.first['id_notificacion']) throw const FormatException();
      stamp = page.first['creado_en'];
      id = page.first['id_notificacion'];
    }
    return (
      pending: pending,
      alerts: alerts.values.toList(),
      unread: (counts['no_leidas'] as num?)?.toInt() ?? 0,
    );
  }

  Future<PhaseTarget> resolve(String account, String reference) async {
    final row = await _service.call(
      account,
      'agro_resolver_notificacion_fase',
      {'p_referencia': reference},
    ) as PhaseJson;
    final target = PhaseTarget(
      row['id_producto'],
      row['id_propuesta'],
      row['id_notificacion'],
    );
    if (row['autorizado'] != true ||
        row['tipo'] != 'propuesta_fase' ||
        (reference != target.notificationId &&
            reference != target.proposalId) ||
        row['ruta_flutter'] != target.location) {
      throw const FormatException();
    }
    return target;
  }

  Future<int> mark(String account, String id) async {
    final row = await _service.call(
      account,
      'agro_marcar_notificaciones_fase_leidas',
      {
        'p_ids': [id],
        'p_todas_pendientes': false,
      },
    ) as PhaseJson;
    return (row['no_leidas_restantes'] as num?)?.toInt() ?? 0;
  }

  Future<PhaseProposal> detail(String account, String proposal) async =>
      PhaseProposal(
        await _service.call(account, 'agro_consultar_propuesta_fase', {
          'p_propuesta': proposal,
        }) as PhaseJson,
      );

  Future<PhaseJson> submit(
    String account,
    PhaseAction action,
    PhaseJson arguments,
  ) async => await _service.call(
    account,
    'agro_${action.verb}_propuesta_fase',
    arguments,
  ) as PhaseJson;

  Future<List<AgriculturalTypeItem>> listAgriculturalTypes(
    String account,
    int categoryId,
  ) async {
    final rows = await _service.call(
      account,
      'agro_listar_tipos_agricolas',
      {'p_categoria': categoryId},
    );
    if (rows is! List) {
      throw const FormatException('Respuesta inesperada de tipos agrícolas.');
    }
    return rows
        .map((row) => AgriculturalTypeItem.fromJson(Map<String, dynamic>.from(row as Map)))
        .toList();
  }

  Future<PhaseJson> classifyProduct(
    String account, {
    required String key,
    required String productId,
    required int? referenceId,
    required int expectedRevision,
  }) async =>
      await _service.call(account, 'agro_clasificar_publicacion', {
        'p_clave': key,
        'p_producto': productId,
        'p_referencia': referenceId,
        'p_revision': expectedRevision,
      }) as PhaseJson;

  Future<ProductPeriodStatus> productPeriod(
    String account,
    String productId,
  ) async {
    final row = await _service.call(
      account,
      'agro_consultar_periodo_publicacion',
      {'p_producto': productId},
    );
    return ProductPeriodStatus.fromJson(Map<String, dynamic>.from(row as Map));
  }

  Future<RealHarvestInfo> consultHarvest(
    String account,
    String productId,
  ) async {
    final row = await _service.call(
      account,
      'agro_consultar_cosecha',
      {'p_producto': productId},
    );
    return RealHarvestInfo.fromJson(Map<String, dynamic>.from(row as Map));
  }

  Future<RealHarvestInfo> confirmHarvest(
    String account, {
    required String key,
    required String productId,
    required DateTime realHarvestDate,
    required int expectedRevision,
    String? reason,
  }) async {
    final trimmedReason = reason?.trim();
    final row = await _service.call(account, 'agro_confirmar_cosecha', {
      'p_producto': productId,
      'p_fecha_real': phaseDate(realHarvestDate),
      'p_clave': key,
      'p_revision_esperada': expectedRevision,
      'p_motivo': trimmedReason == null || trimmedReason.isEmpty
          ? null
          : trimmedReason,
    });
    return RealHarvestInfo.fromJson(Map<String, dynamic>.from(row as Map));
  }

  /// Sincroniza de forma paginada e idempotente las propuestas del titular autenticado.
  Future<PhaseSyncResult> syncMyProposals(
    String account, {
    int pageSize = 100,
  }) async {
    final limit = pageSize.clamp(1, 100);
    String? after;
    String? fechaEvaluacion;
    var evaluados = 0;
    var generadas = 0;
    var reactivadas = 0;
    var invalidadas = 0;
    var omitidasRechazo = 0;
    var omitidasPospuestas = 0;

    while (true) {
      final raw = await _service.call(
        account,
        'agro_sincronizar_mis_propuestas_fase',
        {
          'p_despues': after,
          'p_limite': limit,
        },
      );
      if (raw is! Map) {
        throw const FormatException('Respuesta inesperada de sincronización.');
      }
      final page = Map<String, dynamic>.from(raw);
      fechaEvaluacion ??= page['fecha_evaluacion']?.toString();
      final pageEvaluados = (page['evaluados'] as num?)?.toInt() ?? 0;
      evaluados += pageEvaluados;
      generadas += (page['generadas'] as num?)?.toInt() ?? 0;
      reactivadas += (page['reactivadas'] as num?)?.toInt() ?? 0;
      invalidadas += (page['invalidadas'] as num?)?.toInt() ?? 0;
      omitidasRechazo += (page['omitidas_rechazo'] as num?)?.toInt() ?? 0;
      omitidasPospuestas +=
          (page['omitidas_pospuestas'] as num?)?.toInt() ?? 0;
      final lastId = page['ultimo_id']?.toString();
      if (pageEvaluados < limit || lastId == null || lastId.isEmpty) break;
      if (lastId == after) throw const FormatException();
      after = lastId;
    }

    return PhaseSyncResult(
      fechaEvaluacion: fechaEvaluacion,
      evaluados: evaluados,
      generadas: generadas,
      reactivadas: reactivadas,
      invalidadas: invalidadas,
      omitidasRechazo: omitidasRechazo,
      omitidasPospuestas: omitidasPospuestas,
    );
  }
}
