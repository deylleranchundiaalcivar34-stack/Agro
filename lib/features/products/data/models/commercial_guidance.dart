import 'product_phase.dart';

class CommercialGuidance {
  const CommercialGuidance({
    required this.phase,
    required this.action,
    this.remaining,
    this.reviewDate,
    this.recommendations = const [],
  });
  final String phase;
  final String action;
  final int? remaining;
  final DateTime? reviewDate;
  final List<String> recommendations;

  String get countdown => remaining == null
      ? 'Sin fecha de revisión programada'
      : remaining! < 0
      ? 'Revisión pendiente'
      : remaining == 0
      ? 'Revisión hoy'
      : remaining == 1
      ? 'Falta 1 día'
      : 'Faltan $remaining días';

  factory CommercialGuidance.fromJson(
    Map<String, dynamic> context, {
    List<dynamic> recommendations = const [],
  }) {
    final rawPhase = context['fase'];
    if (rawPhase is! String) throw const FormatException('Fase inválida');
    final phase = ProductPhase.values
        .where((p) => p.matches(rawPhase))
        .firstOrNull;
    final action = context['proxima_accion'];
    final remaining = context['dias_restantes'];
    if (phase == null ||
        action is! String ||
        action.trim().isEmpty ||
        action.length > 500 ||
        (remaining != null && remaining is! int) ||
        recommendations.length > 3 ||
        recommendations.any(
          (s) => s is! String || s.isEmpty || s.length > 240,
        )) {
      throw const FormatException('Orientación comercial inválida');
    }
    return CommercialGuidance(
      phase: phase.label,
      action: action,
      remaining: remaining as int?,
      reviewDate: context['fecha_revision'] == null
          ? null
          : DateTime.parse(context['fecha_revision'] as String),
      recommendations: List<String>.from(recommendations),
    );
  }
}
