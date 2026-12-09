/// Formats chat timestamps for Ecuador continental (America/Guayaquil, UTC-5).
/// Stored instants remain unchanged; only the displayed wall time is shifted.
abstract final class ChatTimestampFormatter {
  static const Duration _ecuadorOffset = Duration(hours: -5);

  /// Supabase guarda los mensajes en UTC en una columna sin zona horaria.
  static DateTime parseMessageTime(String value) {
    final timestamp = value.trim();
    final withZone = RegExp(r'[T ].*(?:[zZ]|[+-]\d{2}(?::?\d{2})?)$');
    return DateTime.parse(
      withZone.hasMatch(timestamp) ? timestamp : '${timestamp}Z',
    );
  }

  static DateTime _inEcuador(DateTime timestamp) =>
      timestamp.toUtc().add(_ecuadorOffset);

  static String time(DateTime timestamp) {
    final ecuadorTime = _inEcuador(timestamp);
    return '${ecuadorTime.hour.toString().padLeft(2, '0')}:'
        '${ecuadorTime.minute.toString().padLeft(2, '0')}';
  }

  /// Muestra la fecha y la hora en Ecuador continental.
  static String dateTimeLabel(DateTime timestamp) {
    final local = _inEcuador(timestamp);
    return '${local.day.toString().padLeft(2, '0')}/'
        '${local.month.toString().padLeft(2, '0')}/${local.year} · ${time(timestamp)}';
  }

  /// Shows the time for today's conversations and the Ecuadorian date otherwise.
  static String listLabel(DateTime timestamp, {DateTime? now}) {
    final ecuadorTime = _inEcuador(timestamp);
    final ecuadorNow = _inEcuador(now ?? DateTime.now());
    final isToday =
        ecuadorTime.year == ecuadorNow.year &&
        ecuadorTime.month == ecuadorNow.month &&
        ecuadorTime.day == ecuadorNow.day;

    if (isToday) return time(timestamp);
    return '${ecuadorTime.day.toString().padLeft(2, '0')}/'
        '${ecuadorTime.month.toString().padLeft(2, '0')}';
  }
}
