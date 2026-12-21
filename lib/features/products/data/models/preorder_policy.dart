import 'phase_proposal.dart';

/// Plazo comercial, no una predicción de conservación de la cosecha.
class PreorderPolicy {
  const PreorderPolicy({this.maxDays = 15});
  final int maxDays;

  DateTime lastDate(DateTime today) =>
      DateTime(today.year, today.month, today.day + maxDays);

  String? validate(DateTime? date, {DateTime? today}) {
    if (date == null) return 'Selecciona la fecha estimada de disponibilidad.';
    final start = today ?? phaseToday();
    final day = DateTime(date.year, date.month, date.day);
    if (day.isBefore(start) || day.isAfter(lastDate(start))) {
      return 'Elige una fecha entre hoy y los próximos $maxDays días.';
    }
    return null;
  }
}
