import 'package:latlong2/latlong.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/network/supabase_service.dart';
import '../models/frequent_point.dart';

class FrequentPointInUse implements Exception {
  const FrequentPointInUse();
}

class FrequentPointsRepository {
  FrequentPointsRepository({SupabaseService? service})
    : _service = service ?? SupabaseService();

  final SupabaseService _service;
  static const _columns = '*';

  Future<bool> supportsDetails() async {
    try {
      return await _service.client
              .rpc('rec01_capacidades')
              .timeout(const Duration(seconds: 8)) ==
          true;
    } on Object {
      return false;
    }
  }

  String get _producerId {
    final user = _service.currentUser;
    if (user == null) throw StateError('La sesión ha terminado.');
    return user.id;
  }

  SupabaseQueryBuilder get _table => _service.client.from('puntos_frecuentes');

  Future<List<FrequentPoint>> listMine() async {
    final rows = await _table
        .select(_columns)
        .eq('id_productor', _producerId)
        .order('nombre');
    return rows.map(FrequentPoint.fromMap).toList();
  }

  Future<FrequentPoint> save({
    String? id,
    required String name,
    required LatLng coordinates,
    FrequentPointDetails? details,
  }) async {
    final owner = _producerId;
    final values = {
      'nombre': name.trim(),
      'latitud': coordinates.latitude,
      'longitud': coordinates.longitude,
      ...?details?.toMap(),
    };
    final write = id == null
        ? _table.insert({...values, 'id_productor': owner})
        : _table.update(values).eq('id_punto', id).eq('id_productor', owner);
    return FrequentPoint.fromMap(await write.select(_columns).single());
  }

  Future<void> remove(String id) async {
    try {
      final row = await _table
          .delete()
          .eq('id_punto', id)
          .eq('id_productor', _producerId)
          .select('id_punto')
          .maybeSingle();
      if (row == null) throw StateError('El punto ya no está disponible.');
    } on PostgrestException catch (error) {
      if (error.code == '23503') throw const FrequentPointInUse();
      rethrow;
    }
  }
}
