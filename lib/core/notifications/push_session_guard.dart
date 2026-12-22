/// Scope de sesión y eventos recibidos; no concede acceso a registros del servidor.
class PushSessionGuard {
  String? account;
  final _seen = <String>{};
  bool setAccount(String? value) {
    if (account == value) return false;
    account = value;
    _seen.clear();
    return true;
  }

  bool allows(Map<String, dynamic> data, String? current) =>
      current != null &&
      current == account &&
      (!data.containsKey('recipient_id') || data['recipient_id'] == current);

  bool acceptForeground(
    Map<String, dynamic> data,
    String? current, {
    String? messageId,
  }) {
    if (!allows(data, current)) return false;
    final id = data['event_id'] ?? messageId;
    if (id is String && id.isNotEmpty) {
      if (!_seen.add(id)) return false;
      if (_seen.length > 100) _seen.remove(_seen.first);
    }
    return true;
  }
}
