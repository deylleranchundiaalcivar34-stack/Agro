import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/network/supabase_service.dart';
import '../models/shared_journey.dart';
import 'journey_schedule_repository.dart';

class JourneySharingAccessDenied implements Exception {}

class JourneySharingRepository {
  JourneySharingRepository({SupabaseService? service})
    : _service = service ?? SupabaseService();
  final SupabaseService _service;
  Future<dynamic> _rpc(String name, Map<String, dynamic> params) async {
    final owner = _service.currentUser?.id;
    if (owner == null) throw StateError('Inicia sesión.');
    try {
      final result = await _service.client
          .rpc(name, params: params)
          .timeout(const Duration(seconds: 10));
      if (_service.currentUser?.id != owner) {
        throw StateError('La sesión cambió.');
      }
      return result;
    } on PostgrestException catch (e) {
      if (['PGRST202', '42883'].contains(e.code)) throw SchedulingUnavailable();
      if (e.code == '42501') throw JourneySharingAccessDenied();
      if (['23514', '40001', '42501'].contains(e.code)) {
        throw StateError(e.message);
      }
      rethrow;
    }
  }

  Future<JourneyShareAuthorization?> authorization(String execution) async {
    final r = await _rpc('rec05_mi_autorizacion', {'p_ejecucion': execution});
    return r == null
        ? null
        : JourneyShareAuthorization.fromMap(Map<String, dynamic>.from(r));
  }

  Future<JourneyShareAuthorization> save(
    String execution, {
    int? version,
    required bool active,
    required bool location,
    required String title,
    required List<Map<String, dynamic>> points,
  }) async => JourneyShareAuthorization.fromMap(
    Map<String, dynamic>.from(
      await _rpc('rec05_configurar', {
        'p_ejecucion': execution,
        'p_version': version,
        'p_activo': active,
        'p_ubicacion': location,
        'p_titulo': title,
        'p_puntos': points,
      }),
    ),
  );

  /// Revoca usando la autorización persistida, nunca un formulario incompleto.
  Future<void> revoke(String execution) async {
    final current = await authorization(execution);
    if (current == null || (!current.active && !current.location)) return;
    await save(
      execution,
      version: current.version,
      active: false,
      location: false,
      title: current.title,
      points: current.selection,
    );
  }

  Future<bool> session(
    String execution,
    int version,
    String token,
    bool active,
  ) async =>
      await _rpc('rec05_sesion', {
        'p_ejecucion': execution,
        'p_version': version,
        'p_sesion': token,
        'p_activa': active,
      }) ==
      true;
  Future<bool> position(
    String execution,
    int version,
    String token,
    double lat,
    double lon,
    double accuracy,
    DateTime captured,
  ) async =>
      await _rpc('rec05_posicion', {
        'p_ejecucion': execution,
        'p_version': version,
        'p_sesion': token,
        'p_lat': lat,
        'p_lon': lon,
        'p_precision': accuracy,
        'p_capturada': captured.toUtc().toIso8601String(),
      }) ==
      true;
  final _publicNames = <String, (String?, DateTime)>{};
  String? _namesOwner;
  Future<Map<String, dynamic>> list() async {
    final owner = _service.currentUser?.id;
    final data = Map<String, dynamic>.from(await _rpc('rec05_listar', {}));
    if (_namesOwner != owner) {
      _publicNames.clear();
      _namesOwner = owner;
    }
    final rows = [
      for (final row in data['recorridos']) Map<String, dynamic>.from(row),
    ];
    final uuid = RegExp(
      r'^[0-9a-fA-F]{8}-(?:[0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12}$',
    );
    if (rows.any((row) => !uuid.hasMatch(row['productor'] as String? ?? ''))) {
      // El contrato antiguo entregaba nombres, que no identifican al propietario.
      throw SchedulingUnavailable();
    }
    final now = DateTime.now();
    final ids = rows.map((r) => r['productor'] as String).toSet();
    final missing = ids
        .where(
          (id) =>
              _publicNames[id] == null ||
              now.difference(_publicNames[id]!.$2) > const Duration(minutes: 5),
        )
        .toList();
    if (missing.isNotEmpty) {
      try {
        final profiles = await _service.client
            .from('perfiles_contacto_publicos')
            .select('id_usuario,nombre_publico')
            .inFilter('id_usuario', missing)
            .timeout(const Duration(seconds: 3));
        if (_service.currentUser?.id != owner)
          throw StateError('La sesión cambió.');
        for (final id in missing) {
          _publicNames[id] = (null, now);
        }
        for (final profile in profiles) {
          final name = (profile['nombre_publico'] as String?)?.trim();
          _publicNames[profile['id_usuario'] as String] = (
            name == null || name.isEmpty ? null : name,
            now,
          );
        }
        while (_publicNames.length > 64) {
          _publicNames.remove(_publicNames.keys.first);
        }
      } catch (_) {
        // Evita repetir una consulta fallida en cada señal GPS.
        if (_service.currentUser?.id == owner) {
          for (final id in missing) {
            _publicNames[id] = (null, now);
          }
          while (_publicNames.length > 64) {
            _publicNames.remove(_publicNames.keys.first);
          }
        }
      }
    }
    if (_service.currentUser?.id != owner)
      throw StateError('La sesión cambió.');
    return {
      ...data,
      'recorridos': [
        for (final row in rows)
          {...row, 'nombre_productor': _publicNames[row['productor']]?.$1},
      ],
    };
  }

  Stream<JourneySharingSignal> changes({
    String topic = 'agro-recorridos-compartidos',
  }) {
    late StreamController<JourneySharingSignal> events;
    RealtimeChannel? channel;
    events = StreamController(
      onListen: () {
        try {
          channel = _service.client.channel(
            topic,
            opts: const RealtimeChannelConfig(private: true),
          );
          channel!
              .onBroadcast(
                event: 'cambio',
                callback: (data) {
                  if (!events.isClosed) {
                    events.add(
                      JourneySharingSignal(
                        id: data['id'] as String?,
                        version: data['version'] as int?,
                        revoked: data['revocada'] == true,
                      ),
                    );
                  }
                },
              )
              .subscribe((status, error) {
                if (!events.isClosed &&
                    status == RealtimeSubscribeStatus.subscribed) {
                  events.add(const JourneySharingSignal());
                }
                if (!events.isClosed &&
                    (status == RealtimeSubscribeStatus.channelError ||
                        status == RealtimeSubscribeStatus.timedOut ||
                        status == RealtimeSubscribeStatus.closed)) {
                  events.add(const JourneySharingSignal(disconnected: true));
                }
              });
        } catch (_) {
          if (!events.isClosed) {
            events.add(const JourneySharingSignal(disconnected: true));
          }
        }
      },
      onCancel: () async {
        if (channel != null) await _service.client.removeChannel(channel!);
      },
    );
    return events.stream;
  }
}
