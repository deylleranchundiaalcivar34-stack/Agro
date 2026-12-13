import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/network/supabase_service.dart';
import '../models/shared_journey.dart';
import 'journey_schedule_repository.dart';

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
  Future<Map<String, dynamic>> list() async =>
      Map<String, dynamic>.from(await _rpc('rec05_listar', {}));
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
