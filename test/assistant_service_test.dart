import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:proyecto_agro/features/assistant/data/assistant_service.dart';
import 'package:proyecto_agro/features/assistant/presentation/assistant_viewmodel.dart';

void main() {
  test('respuestas de una sesión anterior no se entregan', () async {
    var owner = 'one';
    final pending = Completer<Map<String, dynamic>>();
    final service = AssistantService(
      account: () => owner,
      transport: (_) => pending.future,
    );
    final result = service.ask(
      owner: owner,
      role: 'buyer',
      question: 'Consulta',
      history: [],
    );
    owner = 'two';
    pending.complete({'answer': 'Privado'});
    await expectLater(result, throwsStateError);
  });
  test('serializa envíos y borra respuestas pendientes al limpiar', () async {
    var calls = 0;
    final pending = Completer<Map<String, dynamic>>();
    final service = AssistantService(
      account: () => 'one',
      transport: (body) {
        calls++;
        expect(body.containsKey('owner'), isFalse);
        return pending.future;
      },
    );
    final model = AssistantViewModel(service, owner: 'one', role: 'producer');
    final first = model.send('Mis productos');
    await model.send('Duplicada');
    expect(calls, 1);
    model.clear();
    pending.complete({'answer': 'Respuesta'});
    await first;
    expect(model.messages, isEmpty);
    model.dispose();
  });
  test('limita frecuencia, historial y conserva consulta ante error', () async {
    var now = DateTime(2030);
    var fail = false;
    final service = AssistantService(
      account: () => 'one',
      transport: (body) async {
        expect((body['history'] as List).length, lessThanOrEqualTo(8));
        if (fail) throw StateError('Sin conexión');
        return {'answer': 'Orientación'};
      },
    );
    final model = AssistantViewModel(
      service,
      owner: 'one',
      role: 'buyer',
      clock: () => now,
    );
    await model.send('Consulta');
    await model.send('Muy rápido');
    expect(model.messages.length, 2);
    expect(model.error, contains('Espera'));
    now = now.add(const Duration(seconds: 6));
    fail = true;
    await model.send('Consulta sin red');
    expect(model.messages.length, 2);
    expect(model.error, 'Sin conexión');
    model.dispose();
  });
}
