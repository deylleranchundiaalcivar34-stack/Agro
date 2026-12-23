// Modelos compartidos para tipos agrícolas, clasificación, indicadores comerciales y cosecha real.

import 'package:flutter/foundation.dart';

import 'phase_proposal.dart';

DateTime? _parseOptionalDate(Object? raw) {
  if (raw == null) return null;
  final text = raw.toString().trim();
  if (text.isEmpty) return null;
  final parsed = DateTime.tryParse(text);
  if (parsed == null) return null;
  return DateTime(parsed.year, parsed.month, parsed.day);
}

String? _parseOptionalStringId(Object? raw, {required String fieldName}) {
  if (raw == null) return null;
  if (raw is! String) {
    throw FormatException(
      'Campo $fieldName inválido: se esperaba String o null y se recibió ${raw.runtimeType}.',
    );
  }
  final trimmed = raw.trim();
  return trimmed.isEmpty ? null : trimmed;
}

String _stripDiacritics(String value) {
  const map = {
    'á': 'a',
    'à': 'a',
    'ä': 'a',
    'â': 'a',
    'é': 'e',
    'è': 'e',
    'ë': 'e',
    'ê': 'e',
    'í': 'i',
    'ì': 'i',
    'ï': 'i',
    'î': 'i',
    'ó': 'o',
    'ò': 'o',
    'ö': 'o',
    'ô': 'o',
    'ú': 'u',
    'ù': 'u',
    'ü': 'u',
    'û': 'u',
    'ñ': 'n',
  };
  final lower = value.trim().toLowerCase();
  final buffer = StringBuffer();
  for (final code in lower.runes) {
    final ch = String.fromCharCode(code);
    buffer.write(map[ch] ?? ch);
  }
  return buffer.toString().replaceAll(RegExp(r'\s+'), ' ');
}

/// Referencia agrícola y su agrupación por tipo agrícola principal desde `agro_listar_tipos_agricolas`.
class AgriculturalTypeItem {
  const AgriculturalTypeItem({
    required this.referencia,
    required this.nombre,
    this.variedad,
    this.tipo,
    this.nombreTipo,
    required this.habilitada,
    required this.revision,
    required this.asignable,
    this.alias = const [],
  });

  final int referencia;
  final String nombre;
  final String? variedad;
  final int? tipo;
  final String? nombreTipo;
  final bool habilitada;
  final int revision;
  final bool asignable;
  final List<String> alias;

  /// Una referencia cuyo `tipo` coincide con su propio ID es un tipo agrícola principal.
  bool get isCanonical => tipo != null && tipo == referencia;

  /// Variedad agrupada bajo un tipo agrícola principal distinto.
  bool get isVariety => tipo != null && tipo != referencia;

  /// Referencia aún sin agrupación de tipo asignada.
  bool get isUngrouped => tipo == null;

  /// ID de tipo aplicable para reglas (`tipo` cuando existe, o su propio ID).
  int get effectiveTypeId => tipo ?? referencia;

  static bool _containsWordOrPhrase(String haystack, String needle) {
    final h = _stripDiacritics(haystack);
    final n = _stripDiacritics(needle);
    if (h.isEmpty || n.isEmpty) return false;
    return h == n || h.contains(n);
  }

  /// Nombre descriptivo de referencia con variedad si aporta información adicional.
  String get displayLabel {
    final varText = variedad?.trim();
    if (varText != null &&
        varText.isNotEmpty &&
        !_containsWordOrPhrase(nombre, varText)) {
      return '$nombre ($varText)';
    }
    return nombre;
  }

  /// Etiqueta del tipo agrícola principal y su variedad cuando existe.
  String get displayTypeLabel {
    final typeName = nombreTipo?.trim();
    final varText = variedad?.trim();
    if (typeName != null && typeName.isNotEmpty) {
      if (varText != null &&
          varText.isNotEmpty &&
          !_containsWordOrPhrase(typeName, varText)) {
        return '$typeName · $varText';
      }
      return typeName;
    }
    return displayLabel;
  }

  /// Coincidencia local normalizada contra nombre, variedad, tipo y alias aprobados.
  bool matchesQuery(String rawQuery) {
    final q = _stripDiacritics(rawQuery);
    if (q.isEmpty) return true;
    final candidates = <String>[
      nombre,
      ?variedad,
      ?nombreTipo,
      ...alias,
    ];
    for (final item in candidates) {
      if (_stripDiacritics(item).contains(q)) return true;
    }
    return false;
  }

  factory AgriculturalTypeItem.fromJson(Map<String, dynamic> json) {
    final rawAlias = json['alias'];
    final aliasList = rawAlias is List
        ? rawAlias
              .map((e) => e?.toString().trim() ?? '')
              .where((e) => e.isNotEmpty)
              .toList(growable: false)
        : const <String>[];
    return AgriculturalTypeItem(
      referencia: (json['referencia'] as num).toInt(),
      nombre: (json['nombre'] as String? ?? '').trim(),
      variedad: (json['variedad'] as String?)?.trim(),
      tipo: (json['tipo'] as num?)?.toInt(),
      nombreTipo: (json['nombre_tipo'] as String?)?.trim(),
      habilitada: json['habilitada'] as bool? ?? true,
      revision: (json['revision'] as num?)?.toInt() ?? 0,
      asignable: json['asignable'] as bool? ?? (json['habilitada'] != false),
      alias: aliasList,
    );
  }
}

/// Estado comercial y contadores devueltos por `agro_consultar_periodo_publicacion`.
class ProductPeriodStatus {
  const ProductPeriodStatus({
    required this.idProducto,
    required this.fase,
    this.hoy,
    this.idHistorial,
    this.ingreso,
    this.errorHistorial,
    this.referencia,
    this.tipo,
    required this.revision,
    this.idRegla,
    required this.origen,
    this.vigenteDesde,
    this.duracion,
    this.fechaEstimadaCosecha,
    this.fechaRealCosecha,
    required this.revisionCosecha,
    this.diasDesdeCosecha,
    this.diasEnFase,
    this.diasRestantes,
    this.fechaRevision,
    this.bloqueos = const [],
    this.esCandidato = false,
  });

  final String idProducto;
  final String fase;
  final DateTime? hoy;
  final String? idHistorial;
  final DateTime? ingreso;
  final String? errorHistorial;
  final int? referencia;
  final int? tipo;
  final int revision;
  final int? idRegla;
  final String origen;
  final DateTime? vigenteDesde;
  final int? duracion;
  final DateTime? fechaEstimadaCosecha;
  final DateTime? fechaRealCosecha;
  final int revisionCosecha;
  final int? diasDesdeCosecha;
  final int? diasEnFase;
  final int? diasRestantes;
  final DateTime? fechaRevision;
  final List<String> bloqueos;
  final bool esCandidato;

  String get normalizedPhase => fase.trim().toLowerCase();
  bool get isPresalePhase => normalizedPhase == 'preventa';
  bool get isDirectSalePhase => normalizedPhase == 'venta directa';
  bool get isAlternativeChannelsPhase =>
      normalizedPhase == 'canales alternativos';
  bool get isOrganicPhase => normalizedPhase == 'aprovechamiento orgánico';

  bool get hasCommercialCountdown =>
      (isDirectSalePhase || isAlternativeChannelsPhase) && !isOrganicPhase;

  bool get hasHistoryIssue =>
      errorHistorial != null && errorHistorial!.trim().isNotEmpty;

  String? get nextPhaseLabel => switch (normalizedPhase) {
    'preventa' => 'Venta directa',
    'venta directa' => 'Canales alternativos',
    'canales alternativos' => 'Aprovechamiento orgánico',
    _ => null,
  };

  String get originLabel => switch (origen.trim().toLowerCase()) {
    'publicacion' => 'Publicación específica',
    'tipo' => 'Tipo agrícola',
    'categoria' => 'Categoría',
    'sin_regla' => 'Sin regla',
    'no_aplica' => 'No aplica',
    _ => origen,
  };

  double? get progressFraction {
    if (duracion == null || duracion! <= 0 || diasEnFase == null) return null;
    return (diasEnFase! / duracion!).clamp(0.0, 1.0).toDouble();
  }

  String? get historyMessage => switch (errorHistorial?.trim()) {
    'historial_ausente' =>
      'Ingreso sin verificar: no hay registro confirmado de entrada a la fase actual.',
    'historial_inconsistente' =>
      'Historial inconsistente: no se puede determinar el periodo en esta fase.',
    null || '' => null,
    final other => 'Historial no determinable ($other).',
  };

  List<String> get blockerMessages =>
      bloqueos.map(PhaseProposal.blockerLabel).toList(growable: false);

  factory ProductPeriodStatus.fromJson(Map<String, dynamic> json) {
    try {
      final rawBlockers = json['bloqueos'];
      final blockersList = rawBlockers is List
          ? rawBlockers
                .map((e) => e?.toString().trim() ?? '')
                .where((e) => e.isNotEmpty)
                .toList(growable: false)
          : const <String>[];
      return ProductPeriodStatus(
        idProducto: _parseOptionalStringId(
              json['id_producto'],
              fieldName: 'id_producto',
            ) ??
            '',
        fase: (json['fase'] as String? ?? '').trim(),
        hoy: _parseOptionalDate(json['hoy']),
        idHistorial: _parseOptionalStringId(
          json['id_historial'],
          fieldName: 'id_historial',
        ),
        ingreso: _parseOptionalDate(json['ingreso']),
        errorHistorial: (json['error_historial'] as String?)?.trim(),
        referencia: (json['referencia'] as num?)?.toInt(),
        tipo: (json['tipo'] as num?)?.toInt(),
        revision: (json['revision'] as num?)?.toInt() ?? 0,
        idRegla: (json['id_regla'] as num?)?.toInt(),
        origen: (json['origen'] as String? ?? 'sin_regla').trim(),
        vigenteDesde: _parseOptionalDate(json['vigente_desde']),
        duracion: (json['duracion'] as num?)?.toInt(),
        fechaEstimadaCosecha: _parseOptionalDate(
          json['fecha_estimada_cosecha'],
        ),
        fechaRealCosecha: _parseOptionalDate(json['fecha_real_cosecha']),
        revisionCosecha: (json['revision_cosecha'] as num?)?.toInt() ?? 0,
        diasDesdeCosecha: (json['dias_desde_cosecha'] as num?)?.toInt(),
        diasEnFase: (json['dias_en_fase'] as num?)?.toInt(),
        diasRestantes: (json['dias_restantes'] as num?)?.toInt(),
        fechaRevision: _parseOptionalDate(json['fecha_revision']),
        bloqueos: blockersList,
        esCandidato: json['es_candidato'] as bool? ?? false,
      );
    } catch (e) {
      if (kDebugMode) {
        debugPrint(
          'ProductPeriodStatus.fromJson decode error: ${e.runtimeType}',
        );
      }
      rethrow;
    }
  }
}

/// Lectura directa de cosecha real devuelta por `agro_consultar_cosecha` / `agro_confirmar_cosecha`.
class RealHarvestInfo {
  const RealHarvestInfo({
    required this.productId,
    this.realHarvestDate,
    required this.revision,
    this.confirmedAt,
  });

  final String productId;
  final DateTime? realHarvestDate;
  final int revision;
  final DateTime? confirmedAt;

  bool get isConfirmed => realHarvestDate != null;

  factory RealHarvestInfo.fromJson(Map<String, dynamic> json) =>
      RealHarvestInfo(
        productId: (json['id_producto'] as String? ?? '').trim(),
        realHarvestDate: _parseOptionalDate(json['fecha_real_cosecha']),
        revision: (json['revision'] as num?)?.toInt() ?? 0,
        confirmedAt: _parseOptionalDate(json['confirmado_en']),
      );
}
