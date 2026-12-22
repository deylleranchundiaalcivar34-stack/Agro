import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:proyecto_agro/core/notifications/push_session_guard.dart';
import 'package:proyecto_agro/features/profile/data/repositories/notification_destination.dart';
import 'package:proyecto_agro/features/profile/data/models/profile_notification.dart';

void main() {
  const owner = '00000000-0000-0000-0000-000000000001';
  const other = '00000000-0000-0000-0000-000000000002';
  const ref = '00000000-0000-0000-0000-000000000003';
  ProfileNotification item(String type, {String id = ref}) =>
      ProfileNotification(
        id: 'notice',
        title: 'Aviso',
        message: 'Detalle',
        isRead: false,
        referenceType: type,
        referenceId: id,
      );
  test(
    'push exige sesión, destinatario correcto y evento único por cuenta',
    () {
      final gate = PushSessionGuard();
      final data = {'recipient_id': owner, 'event_id': 'event'};
      expect(gate.acceptForeground(data, null), isFalse);
      gate.setAccount(owner);
      expect(gate.acceptForeground({'recipient_id': other}, owner), isFalse);
      expect(gate.acceptForeground(data, owner), isTrue);
      expect(gate.acceptForeground(data, owner), isFalse);
      gate.setAccount(other);
      expect(gate.acceptForeground(data, other), isFalse);
      gate.setAccount(null);
      expect(gate.allows({}, null), isFalse);
    },
  );
  test('un push descartado de otra cuenta no consume la deduplicación del destinatario', () {
    final gate = PushSessionGuard()..setAccount(owner);
    expect(
      gate.acceptForeground({'event_id': 'same', 'recipient_id': other}, owner),
      isFalse,
    );
    expect(
      gate.acceptForeground({'event_id': 'same', 'recipient_id': owner}, owner),
      isTrue,
    );
  });
  test('visita eliminada o ajena no abre una ruta de visitas', () async {
    final resolver = NotificationDestination.withLookup(
      account: () => owner,
      lookup: (_, _) async => [],
    );
    await expectLater(
      resolver.resolve(item('visita_comercial'), owner),
      throwsStateError,
    );
  });
  test(
    'destino autorizado usa IDs vigentes y conserva solicitudes seleccionadas',
    () async {
      final resolver = NotificationDestination.withLookup(
        account: () => owner,
        lookup: (_, _) async => [
          {'id_solicitud': ref},
        ],
      );
      expect(
        await resolver.resolve(item('visita_comercial'), owner),
        '/profile/visitas?solicitud=$ref',
      );
      final chat = NotificationDestination.withLookup(
        account: () => owner,
        lookup: (_, _) async => other,
      );
      expect(await chat.resolve(item('chat'), owner), '/chat/$other');
    },
  );
  test(
    'cambio de cuenta durante resolución impide abrir información anterior',
    () async {
      var account = owner;
      final pending = Completer<dynamic>();
      final resolver = NotificationDestination.withLookup(
        account: () => account,
        lookup: (_, _) => pending.future,
      );
      final result = resolver.resolve(item('chat'), owner);
      account = other;
      pending.complete(ref);
      await expectLater(result, throwsStateError);
    },
  );
  test(
    'producto público ajeno no sirve como alerta privada de revisión',
    () async {
      final resolver = NotificationDestination.withLookup(
        account: () => owner,
        lookup: (_, _) async => {'id_producto': ref, 'id_productor': other},
      );
      await expectLater(
        resolver.resolve(item('revision_comercial'), owner),
        throwsStateError,
      );
    },
  );
  test(
    'referencias malformadas no provocan consultas ni rutas externas',
    () async {
      var calls = 0;
      final resolver = NotificationDestination.withLookup(
        account: () => owner,
        lookup: (_, _) async {
          calls++;
          return null;
        },
      );
      await expectLater(
        resolver.resolve(item('chat', id: 'https://invalid.test'), owner),
        throwsStateError,
      );
      expect(calls, 0);
    },
  );
}
