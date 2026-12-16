import 'package:supabase_flutter/supabase_flutter.dart';

/// Mis pedidos y Chat dan prioridad a las mismas acciones autorizadas.
const _primaryActions = [
  'confirmar',
  'preparar',
  'despachar',
  'confirmar_recepcion',
  'reanudar',
  'autorizar_cancelacion',
  'conciliar_cancelacion',
];
const _secondaryActions = ['reportar_incidencia', 'solicitar_cancelacion'];

class OrderProgress {
  OrderProgress(Map<String, dynamic> data)
    : state = data['estado'] as String?,
      stage = data['etapa'] as String?,
      actions =
          (data['acciones'] as List?)?.whereType<String>().toSet() ?? const {},
      events =
          (data['eventos'] as List?)
              ?.whereType<Map<String, dynamic>>()
              .toList() ??
          const [];

  final String? state, stage;
  final Set<String> actions;
  final List<Map<String, dynamic>> events;

  String? get primary => _primaryActions.where(actions.contains).firstOrNull;
  Iterable<String> get secondary => _secondaryActions.where(actions.contains);

  // El historial permite distinguir autorización pendiente y saldo por resolver.
  String? waiting({required bool? isProducer}) {
    if (state == 'cancelacion_solicitada') {
      final request = events
          .where((event) => event['accion'] == 'solicitar_cancelacion')
          .firstOrNull;
      final authorization = events.any(
        (event) => event['accion'] == 'autorizar_cancelacion',
      );
      if (stage == 'en_entrega' &&
          isProducer != null &&
          request?['propio'] == isProducer &&
          !authorization) {
        return 'Esperando autorización del comprador';
      }
      return 'El productor debe resolver la reserva de la cancelación';
    }
    return switch ((state, isProducer)) {
      ('confirmado' || 'en_preparacion', false) =>
        'El productor se encarga de la preparación y el despacho',
      ('en_entrega', true) => 'Esperando confirmación de recepción',
      ('con_incidencia', false) =>
        'Esperando que el productor reanude el pedido',
      ('entregado', _) => 'Recepción confirmada',
      ('cancelado', _) => 'Cancelación resuelta',
      _ => null,
    };
  }

  /// Los eventos vienen ordenados por revisión descendente.
  String? get contextNote {
    final action = switch (state) {
      'con_incidencia' => 'reportar_incidencia',
      'cancelacion_solicitada' || 'cancelado' => 'solicitar_cancelacion',
      _ => null,
    };
    if (action == null) return null;
    final event = events
        .where((event) => event['accion'] == action)
        .firstOrNull;
    final category = orderIncidentCategory(event?['categoria']);
    final reason = event?['motivo'];
    final parts = [
      ?category,
      if (reason is String && reason.isNotEmpty) reason,
    ];
    return parts.isEmpty ? null : parts.join(' · ');
  }
}

String orderStatus(Object? state) => switch (state) {
  'confirmado' => 'Confirmado',
  'en_preparacion' => 'En preparación',
  'en_entrega' => 'En entrega',
  'con_incidencia' => 'Con incidencia',
  'cancelacion_solicitada' => 'Cancelación solicitada',
  'cancelado' => 'Cancelado',
  'entregado' => 'Entregado',
  final String value when value.isNotEmpty => value,
  _ => 'Estado sin registrar',
};

String orderActionLabel(String action) => switch (action) {
  'confirmar' => 'Confirmar pedido y reservar',
  'preparar' => 'Preparar pedido',
  'despachar' => 'Registrar despacho',
  'confirmar_recepcion' => 'Confirmar recepción',
  'reportar_incidencia' => 'Reportar incidencia',
  'reanudar' => 'Reanudar pedido',
  'solicitar_cancelacion' => 'Solicitar cancelación',
  'autorizar_cancelacion' => 'Autorizar cancelación',
  'conciliar_cancelacion' => 'Registrar recuperación y pérdida',
  _ => action,
};

const orderIncidentCategories = {
  'transporte': 'Transporte',
  'via_cerrada': 'Vía cerrada o derrumbe',
  'clima': 'Clima',
  'dano_producto': 'Daño del producto',
  'comprador_no_disponible': 'Comprador no disponible',
  'otro': 'Otro',
};

String? orderIncidentCategory(Object? category) =>
    orderIncidentCategories[category];

/// Usa los motivos estables de HAB-02.2 y admite las respuestas anteriores.
String? orderRejectionMessage(Object? reason) => switch (reason) {
  'operacion_pausada' =>
    'La confirmación de pedidos está temporalmente pausada.',
  'no_autorizado' || 'contexto_no_autorizado' =>
    'Tu cuenta no tiene autorización para operar este acuerdo.',
  'fase_no_elegible' =>
    'La fase actual del producto no permite confirmar el pedido.',
  'no_publicado' =>
    'Publica el producto en Venta directa para confirmar el pedido.',
  'inventario_sin_apertura' =>
    'El producto aún no tiene inventario disponible para reservar.',
  'inventario_no_conciliado' =>
    'El inventario requiere conciliación antes de continuar.',
  'acuerdo_no_vigente' =>
    'Abre el acuerdo y revisa que su última propuesta esté aceptada.',
  'origen_no_elegible' =>
    'Este tipo de acuerdo no admite confirmación de pedido.',
  'unidad_incompatible' =>
    'La unidad acordada no coincide con la del inventario.',
  'saldo_insuficiente' =>
    'No hay suficiente saldo disponible para reservar la cantidad acordada.',
  'capacidad_excedida' => 'La cantidad supera la capacidad de inventario.',
  _ => null,
};

String orderOperationMessage(Object failure) {
  final error = failure is PostgrestException ? failure : null;
  return orderRejectionMessage(error?.details) ??
      switch (error?.code) {
        '40001' => 'El pedido cambió. Revisa su estado actualizado.',
        '23514' => 'Revisa el stock disponible, la cantidad pendiente o el estado del pedido.',
        '42501' => 'Tu cuenta no tiene autorización para esta acción.',
        'PGRST202' ||
        '42883' => 'Los pedidos todavía no están disponibles en el servidor.',
        '23505' => 'La clave ya se usó con otros datos.',
        '22023' => 'Revisa los datos ingresados para el pedido.',
        _ => 'No se pudo verificar la operación. Consulta el recibo o revisa la conexión.',
      };
}
