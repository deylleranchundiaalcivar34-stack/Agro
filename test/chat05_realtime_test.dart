import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:proyecto_agro/features/chat/data/repositories/chat_realtime.dart';
import 'package:proyecto_agro/features/chat/utils/chat_notification_route.dart';

void main() {
  test(
    'agrupa eventos durante la carga y recupera la sala al reconectar',
    () async {
      final invalidations = StreamController<void>(sync: true);
      final firstLoad = Completer<List<String>>();
      final firstSnapshot = Completer<void>();
      final interrupted = Completer<void>();
      final reconnected = Completer<void>();
      final snapshots = <List<String>>[];
      final errors = <Object>[];
      var loads = 0;
      final subscription =
          liveChatSnapshots(invalidations.stream, () async {
            switch (++loads) {
              case 1:
                return firstLoad.future;
              case 2:
                throw StateError('Conexión interrumpida');
              default:
                return ['m1', 'm2', 'solicitud:aceptada'];
            }
          }).listen(
            (rows) {
              snapshots.add(rows);
              if (snapshots.length == 1) firstSnapshot.complete();
              if (snapshots.length == 2) reconnected.complete();
            },
            onError: (Object failure) {
              errors.add(failure);
              interrupted.complete();
            },
          );

      invalidations.add(null);
      invalidations.add(null);
      firstLoad.complete(['m1']);
      await firstSnapshot.future;
      await interrupted.future;
      expect(loads, 2);
      expect(errors, hasLength(1));
      invalidations.add(null);
      await reconnected.future;
      expect(snapshots.last, ['m1', 'm2', 'solicitud:aceptada']);
      expect(loads, 3);
      await subscription.cancel();
      expect(invalidations.hasListener, isFalse);
      await invalidations.close();
    },
  );

  test(
    'abre la solicitud visible y mantiene enlaces antiguos por hilo',
    () async {
      const conversation = 'c0000000-0000-0000-0000-000000000000';
      const request = 'd0000000-0000-0000-0000-000000000000';
      expect(
        await chatNotificationRoute(
          kind: 'negotiation',
          requestId: request,
          resolveRequest: (_) async => conversation,
        ),
        '/chat/$conversation?solicitud=$request',
      );
      expect(
        await chatNotificationRoute(
          kind: 'purchase',
          chatId: conversation,
          purchaseId: 'compra-1',
        ),
        '/chat/$conversation?compra=compra-1',
      );
      expect(
        await chatNotificationRoute(
          kind: 'negotiation',
          requestId: request,
          negotiationId: 'negociacion-1',
          resolveRequest: (_) async => conversation,
        ),
        '/chat/$conversation?solicitud=$request&negociacion=negociacion-1',
      );
      expect(
        await chatNotificationRoute(kind: 'purchase', chatId: conversation),
        isNull,
      );
      expect(
        await chatNotificationRoute(kind: 'message', chatId: 'hilo-historico'),
        '/chat/hilo-historico',
      );
      expect(
        await chatNotificationRoute(
          kind: 'contact_response',
          requestId: request,
          chatId: 'id-del-aviso',
          resolveRequest: (id) async {
            expect(id, request);
            return conversation;
          },
        ),
        '/chat/$conversation?solicitud=$request',
      );
      expect(
        await chatNotificationRoute(
          kind: 'contact_request',
          requestId: request,
          resolveRequest: (_) async => null,
        ),
        '/chat/requests',
      );
      expect(
        await chatNotificationRoute(
          kind: 'contact_request',
          requestId: request,
        ),
        '/chat/requests',
      );
    },
  );
}
