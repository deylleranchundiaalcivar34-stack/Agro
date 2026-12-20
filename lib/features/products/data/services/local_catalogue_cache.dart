import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Solo referencias/categorías ya recibidas del servidor; no fotografías ni claves.
class LocalCatalogueCache {
  static Future<void> _writes = Future.value();

  static Future<void> save(
    String owner,
    String query,
    List<Map<String, dynamic>> rows,
  ) => _writes = _writes.then((_) => _save(owner, query, rows));

  static Future<void> _save(
    String owner,
    String query,
    List<Map<String, dynamic>> rows,
  ) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final key = 'agro_catalogue_v1_$owner';
      final entries =
          jsonDecode(prefs.getString(key) ?? '{}') as Map<String, dynamic>;
      entries.remove(query);
      entries[query] = {
        'at': DateTime.now().millisecondsSinceEpoch,
        'rows': rows,
      };
      while (entries.length > 25) {
        entries.remove(entries.keys.first);
      }
      await prefs.setString(key, jsonEncode(entries));
    } catch (_) {
      /* El almacenamiento local no debe impedir una consulta válida. */
    }
  }

  static Future<List<Map<String, dynamic>>> read(
    String owner,
    String query,
  ) async {
    try {
      await _writes;
      final prefs = await SharedPreferences.getInstance();
      final entries = jsonDecode(
        prefs.getString('agro_catalogue_v1_$owner') ?? '{}',
      ) as Map<String, dynamic>;
      final entry = entries[query] as Map<String, dynamic>?;
      if (entry == null ||
          DateTime.now().millisecondsSinceEpoch - (entry['at'] as int) >
              const Duration(days: 7).inMilliseconds)
        return [];
      return (entry['rows'] as List)
          .map((row) => Map<String, dynamic>.from(row as Map))
          .toList();
    } catch (_) {
      return [];
    }
  }
}
