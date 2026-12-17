import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/services.dart';

abstract final class NativeForegroundNotifications {
  static const _channel = MethodChannel('agro/foreground_notifications');
  static Future<void> initialize(
    void Function(Map<String, dynamic>) onTap,
  ) async {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'tap' && call.arguments is Map) {
        onTap(Map<String, dynamic>.from(call.arguments as Map));
      }
    });
    final initial = await _channel.invokeMapMethod<String, dynamic>('initial');
    if (initial != null) onTap(initial);
  }

  static Future<void> show(RemoteMessage message) async {
    await _channel.invokeMethod('show', {
      'id': message.data['event_id'] ?? message.messageId,
      'title': message.notification?.title ?? 'Novedad en AGRO+',
      'body': message.notification?.body ?? 'Tienes una nueva notificación.',
      'data': message.data,
    });
  }
}
