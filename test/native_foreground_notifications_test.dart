import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:proyecto_agro/core/notifications/native_foreground_notifications.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('canal nativo conserva destino y un identificador estable', () async {
    const channel = MethodChannel('agro/foreground_notifications');
    final calls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          return null;
        });
    await NativeForegroundNotifications.initialize((_) {});
    await NativeForegroundNotifications.show(
      const RemoteMessage(
        messageId: 'message',
        data: {
          'event_id': 'event',
          'kind': 'visit_request',
          'visit_request_id': 'visit',
        },
        notification: RemoteNotification(title: 'Visita', body: 'Aceptada'),
      ),
    );
    expect(calls.last.method, 'show');
    expect(calls.last.arguments['id'], 'event');
    expect(calls.last.arguments['data']['visit_request_id'], 'visit');
    expect(calls.last.arguments['title'], 'Novedad en AGRO+');
    expect(calls.last.arguments['body'], isNot(contains('Aceptada')));
    await NativeForegroundNotifications.clear();
    expect(calls.last.method, 'clear');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });
}
