import '../../../../core/constants/app_routes.dart';
import 'agricultural_product.dart';

// Esta capacidad se habilita solo al compilar un cliente de ensayo.
const assistedPhasesEnabled = bool.fromEnvironment(
  'AGRO_ASSISTED_PHASES_ENABLED',
);

// Esta ampliación (FASE-07.4) permanece desactivada por defecto hasta validar la instalación remota.
const agriculturalTypesEnabled = bool.fromEnvironment(
  'AGRO_AGRICULTURAL_TYPES_ENABLED',
);

typedef PhaseJson = Map<String, dynamic>;

/// Identidad de navegación verificada por el servidor. Nunca se abre una URL del payload.
class PhaseTarget {
  const PhaseTarget(this.productId, this.proposalId, this.notificationId);
  final String productId;
  final String proposalId;
  final String notificationId;

  static String path(String product, String proposal) => Uri(
    path: '${AppRoutes.products}/$product',
    queryParameters: {'propuesta': proposal},
  ).toString();
  String get location => path(productId, proposalId);
}

/// Proyección de la evaluación en vivo. Una propuesta sin evaluación no autoriza cambios.
class PhaseProposal {
  PhaseProposal(this.data);
  final PhaseJson data;
  String get id => data['id_propuesta'] as String;
  String get productId => data['id_producto'] as String;
  String get owner => data['id_productor'] as String;
  String get state => data['estado'] as String;
  String get origin => data['fase_origen'] as String;
  String get target => data['fase_destino'] as String;
  PhaseJson get evaluation =>
      data['evaluacion_actual'] as PhaseJson? ?? const {};
  List<String> get blockers =>
      (evaluation['bloqueos'] as List? ?? []).cast<String>();
  List<String> get fields =>
      (data['requiere_datos']?['campos'] as List? ?? []).cast<String>();
  bool get needsHarvest => fields.contains('fecha_real_cosecha');
  String? get harvest => evaluation['fecha_real_cosecha'] as String?;
  String get targetLabel => switch (target.trim().toLowerCase()) {
    'venta directa' => 'Venta directa',
    'canales alternativos' => 'Canales alternativos',
    'aprovechamiento orgánico' => 'Aprovechamiento orgánico',
    _ => target,
  };
  String? get obsoleteReason {
    final raw = data['motivo_invalidacion'] as String?;
    if (raw == null || raw.trim().isEmpty) return null;
    if (raw.startsWith('bloqueado:')) {
      final codes = raw.substring('bloqueado:'.length).split(',');
      return codes.map(blockerLabel).join(' ');
    }
    return switch (raw) {
      'cambio_manual_de_fase' =>
        'El lote cambió de fase manualmente después de generar esta propuesta.',
      'cambio_de_regla_comercial' =>
        'Las reglas comerciales vigentes cambiaron desde esta sugerencia.',
      'cambio_de_titular' => 'El lote cambió de titular.',
      'fase_terminal' => 'El lote ya se encuentra en su etapa final.',
      _ => raw.replaceAll('_', ' '),
    };
  }
  static String blockerLabel(String code) => switch (code.trim()) {
    'sin_cosecha_confirmada' => 'Falta confirmar la fecha real de cosecha.',
    'sin_fecha_estimada' => 'Falta registrar una fecha estimada de cosecha.',
    'fechas_inconsistentes' =>
      'Las fechas del lote presentan inconsistencias. Revisa cosecha y periodo.',
    'pedido_abierto' => 'Hay pedidos abiertos en curso.',
    'reserva_abierta' => 'Existe stock reservado por pedidos.',
    'compromisos_inconsistentes' =>
      'Las reservas o compromisos del pedido requieren revisión.',
    'inventario_pendiente' => 'Hay un movimiento de inventario pendiente.',
    'inventario_sin_apertura' =>
      'Falta registrar el inventario inicial del lote.',
    'inventario_no_conciliado' =>
      'El inventario del lote no coincide con sus movimientos.',
    'libro_discontinuo' =>
      'El historial de inventario del lote requiere revisión.',
    'preventa_con_libro' =>
      'Un lote en Preventa no debe tener movimientos de inventario.',
    'fase_no_elegible' =>
      'La fase actual no permite esta evaluación comercial.',
    'negociacion_pendiente' || 'acuerdo_abierto' =>
      'Hay una negociación o acuerdo pendiente.',
    'sin_regla_vigente' => 'No hay un periodo comercial vigente configurado.',
    'cantidad_o_unidad_invalida' =>
      'Revisa la cantidad disponible y la unidad de medida.',
    'sin_stock' => 'No hay stock disponible para comercializar.',
    'producto_oculto' => 'La publicación está oculta y no se encuentra visible.',
    'titular_invalido' =>
      'La publicación no pertenece a una cuenta de productor habilitada.',
    'historial_inconsistente' || 'historial_ausente' =>
      'Revisa el historial del lote antes de continuar.',
    _ => code.replaceAll('_', ' '),
  };
  String get reason => switch (evaluation['motivo'] ?? data['motivo']) {
    'confirmar_cosecha_estimada' || 'fecha_estimada_alcanzada' =>
      'Llegó la fecha estimada de cosecha. Confirma si el lote ya está disponible.',
    'cosecha_real_confirmada' => 'La cosecha ya está registrada.',
    'periodo_venta_directa_cumplido' =>
      'Se cumplió el periodo de venta directa.',
    'periodo_canales_cumplido' || 'revision_organica_manual' =>
      'Se cumplió el periodo comercial. Revisa el estado del lote antes de retirarlo de la venta.',
    _ => (data['motivo'] as String? ?? 'Revisión comercial').replaceAll(
      '_',
      ' ',
    ),
  };

  // Verificar además el lote que el titular tiene delante. El servidor vuelve a bloquearlo al aplicar.
  bool matches(AgriculturalProduct p) {
    final expected = p.isPresale
        ? 'venta directa'
        : p.isDirectSale
        ? 'canales alternativos'
        : p.isAlternativeChannels
        ? 'aprovechamiento orgánico'
        : null;
    final evalStock = (evaluation['stock_disponible'] as num?)?.toDouble();
    return owner == p.producerId &&
        productId == p.id &&
        state == 'pendiente' &&
        data['vigente'] == true &&
        evaluation['es_candidato'] == true &&
        evaluation['id_producto'] == p.id &&
        evaluation['id_productor'] == owner &&
        origin == p.phaseName.trim().toLowerCase() &&
        data['id_fase_origen'] == p.phaseId &&
        target == expected &&
        blockers.isEmpty &&
        fields.contains('confirmado') &&
        (p.isPresale ||
            (evalStock == p.availableQuantity && p.availableQuantity > 0)) &&
        (p.isPresale || harvest != null) &&
        p.unit != null &&
        evaluation['unidad_medida'] == p.unit!.value;
  }

  // Las propuestas activas pueden conservar su UUID cuando cambia el saldo o la cosecha.
  Object get revision => (
    data['actualizada_en'],
    evaluation['id_historial'],
    evaluation['id_movimiento'],
    evaluation['id_regla'],
    evaluation['stock_disponible'],
    evaluation['cantidad_estimada'],
    harvest,
  );
}

enum PhaseAction {
  accept('aceptar', 'aceptada'),
  postpone('posponer', 'pospuesta'),
  reject('rechazar', 'rechazada');

  const PhaseAction(this.verb, this.state);
  final String verb;
  final String state;
}

/// Resumen agregado de sincronización de propuestas (`agro_sincronizar_mis_propuestas_fase`).
class PhaseSyncResult {
  const PhaseSyncResult({
    this.fechaEvaluacion,
    required this.evaluados,
    required this.generadas,
    required this.reactivadas,
    required this.invalidadas,
    required this.omitidasRechazo,
    required this.omitidasPospuestas,
  });

  final String? fechaEvaluacion;
  final int evaluados;
  final int generadas;
  final int reactivadas;
  final int invalidadas;
  final int omitidasRechazo;
  final int omitidasPospuestas;

  bool get changed => generadas > 0 || reactivadas > 0 || invalidadas > 0;
}

/// Pluralización uniforme en español para contadores de días (`1 día`, `0 días`, `2 días`).
String formatDaysEs(int days) => days == 1 ? '1 día' : '$days días';

/// Los días civiles se transmiten a RPC/PostgreSQL como `yyyy-MM-dd` sin conversión a UTC.
String phaseDate(DateTime value) => value.toIso8601String().split('T').first;

/// Formato visual uniforme `dd/MM/yyyy` para textos visibles en la interfaz.
String formatPhaseDateEs(DateTime value) =>
    '${value.day.toString().padLeft(2, '0')}/'
    '${value.month.toString().padLeft(2, '0')}/'
    '${value.year}';

/// Convierte una fecha ISO recibida desde RPC a `dd/MM/yyyy` sin alterar el texto si no es fecha.
String formatPhaseDateTextEs(String raw) {
  final parsed = DateTime.tryParse(raw.trim());
  if (parsed == null) return raw;
  return formatPhaseDateEs(DateTime(parsed.year, parsed.month, parsed.day));
}

DateTime phaseToday() {
  final ec = DateTime.now().toUtc().subtract(const Duration(hours: 5));
  return DateTime(ec.year, ec.month, ec.day);
}