/// Calendario comercial del servidor para un alta; no representa caducidad.
class CommercialPeriodPreview {
  const CommercialPeriodPreview({
    required this.today,
    this.directSaleDays,
    this.alternativeChannelsDays,
  });

  final DateTime today;
  final int? directSaleDays;
  final int? alternativeChannelsDays;

  DateTime? reviewDate(DateTime? entry) {
    if (entry == null || directSaleDays == null) return null;
    // DateTime admite como máximo cien millones de días desde su época.
    if (directSaleDays! > 100000000) return null;
    try {
      return DateTime.utc(
        entry.year,
        entry.month,
        entry.day,
      ).add(Duration(days: directSaleDays!));
    } on ArgumentError {
      // Mantener el formulario disponible si la regla excede el calendario Dart.
      return null;
    }
  }

  factory CommercialPeriodPreview.fromJson(Map<String, dynamic> json) {
    int? days(String key) {
      final value = json[key];
      if (value == null) return null;
      if (value is! int || value < 0) {
        throw const FormatException('Plazo comercial inválido');
      }
      return value;
    }

    return CommercialPeriodPreview(
      today: DateTime.parse(json['hoy'] as String),
      directSaleDays: days('dias_venta_directa'),
      alternativeChannelsDays: days('dias_canales_alternativos'),
    );
  }
}
