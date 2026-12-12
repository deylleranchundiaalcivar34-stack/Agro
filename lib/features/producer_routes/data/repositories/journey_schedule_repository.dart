import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/network/supabase_service.dart';
import '../models/journey_schedule.dart';

class SchedulingUnavailable implements Exception {}

class JourneyScheduleRepository {
  JourneyScheduleRepository({SupabaseService? service})
    : _service = service ?? SupabaseService();
  final SupabaseService _service;
  Future<dynamic> _rpc(String name, Map<String, dynamic> params) async {
    final owner = _service.currentUser?.id;
    if (owner == null) throw StateError('Inicia sesión.');
    try {
      final result = await _service.client
          .rpc(name, params: params)
          .timeout(const Duration(seconds: 12));
      if (_service.currentUser?.id != owner) {
        throw StateError('La sesión cambió.');
      }
      return result;
    } on PostgrestException catch (e) {
      if (e.code == 'PGRST202' || e.code == '42883') {
        throw SchedulingUnavailable();
      }
      if (['23505', '23514', '40001', '42501'].contains(e.code)) {
        throw StateError(e.message);
      }
      rethrow;
    }
  }

  Future<JourneySchedulesData> load() async {
    final data = Map<String, dynamic>.from(
      await _rpc('rec03_listar_programaciones', {}),
    );
    return JourneySchedulesData(
      [
        for (final r in data['programaciones'])
          JourneySchedule.fromMap(Map<String, dynamic>.from(r)),
      ],
      [
        for (final r in data['ejecuciones'])
          JourneyExecution.fromMap(Map<String, dynamic>.from(r)),
      ],
    );
  }

  Future<List<String>> save(
    JourneySchedule value, {
    bool acceptConflicts = false,
  }) async {
    final response = Map<String, dynamic>.from(
      await _rpc(
        'rec03_guardar_programacion',
        value.params(acceptConflicts: acceptConflicts),
      ),
    );
    if (response['saved'] == true) return [];
    return [
      for (final c in response['conflicts'] as List) c['titulo'] as String,
    ];
  }

  Future<void> changeState(JourneySchedule value, String state) => _rpc(
    'rec03_estado_programacion',
    {'p_id': value.id, 'p_estado': state, 'p_version': value.version},
  );

  Future<ExecutionReading> execution({String? id}) async =>
      ExecutionReading.fromMap(
        Map<String, dynamic>.from(
          await _rpc('rec04_consultar_ejecucion', {'p_id': id}),
        ),
      );

  Future<ExecutionReading> startExecution(Map<String, dynamic> params) async =>
      ExecutionReading.fromMap(
        Map<String, dynamic>.from(
          await _rpc('rec04_iniciar_ejecucion', params),
        ),
      );

  Future<ExecutionReading> operateExecution(
    Map<String, dynamic> params,
  ) async => ExecutionReading.fromMap(
    Map<String, dynamic>.from(await _rpc('rec04_operar_ejecucion', params)),
  );
}
