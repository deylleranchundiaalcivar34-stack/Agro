import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/network/supabase_service.dart';
import '../../../products/data/models/organic_offer.dart'
    show organicDeliveriesEnabled, organicOffersEnabled;
import '../models/unified_chat.dart'
    show comp01Enabled, neg01Enabled, ped01Enabled;

/// Comparte un canal por sesión; la RLS de las tablas filtra su entrega.
class ChatRealtime {
  ChatRealtime._(this._service, this._account);

  static final _feeds = Expando<ChatRealtime>();
  static int _nextChannel = 0;
  final SupabaseService _service;
  final String _account;
  RealtimeChannel? _channel;
  StreamSubscription<AuthState>? _auth;
  Timer? _backup;
  Timer? _burst;
  bool _online = false;
  late final _events = StreamController<void>.broadcast(
    onListen: _start,
    onCancel: _stop,
  );
  late final Stream<void> _stream = _events.stream;

  static Stream<void> changes(SupabaseService service, String account) {
    final current = _feeds[service.client];
    if (current != null &&
        current._account == account &&
        !current._events.isClosed) {
      return current._stream;
    }
    final next = ChatRealtime._(service, account);
    _feeds[service.client] = next;
    return next._stream;
  }

  void _start() {
    // Un lector retenido tras cambiar de sesión no puede abrir otro canal.
    if (_service.currentUser?.id != _account) {
      unawaited(_events.close());
      return;
    }
    final channel = _service.client.channel('agro-chat05:${_nextChannel++}');
    _channel = channel;
    for (final table in [
      'mensajes',
      'solicitudes_contacto',
      'chats_lecturas',
      'chat04_lecturas',
      'conversaciones_privadas',
      if (neg01Enabled || comp01Enabled || ped01Enabled)
        'neg01_actualizaciones',
      if (organicOffersEnabled && organicDeliveriesEnabled)
        'org07_actualizaciones',
    ]) {
      for (final event in [
        PostgresChangeEvent.insert,
        PostgresChangeEvent.update,
      ]) {
        channel.onPostgresChanges(
          event: event,
          schema: 'public',
          table: table,
          callback: (_) => _invalidate(channel),
        );
      }
    }
    channel.subscribe((status, _) {
      if (_channel != channel) return;
      _online = status == RealtimeSubscribeStatus.subscribed;
      if (_online) _invalidate(channel);
    });
    _backup = Timer.periodic(const Duration(seconds: 30), (_) {
      if (!_online) _invalidate(channel);
    });
    _auth = _service.authStateChanges.listen((state) {
      if (state.event == AuthChangeEvent.signedOut ||
          _service.currentUser?.id != _account) {
        _stop();
        unawaited(_events.close());
      }
    });
  }

  void _invalidate(RealtimeChannel channel) {
    if (_channel != channel || _events.isClosed || _burst != null) return;
    _burst = Timer(const Duration(milliseconds: 120), () {
      _burst = null;
      if (_channel == channel &&
          _service.currentUser?.id == _account &&
          !_events.isClosed) {
        _events.add(null);
      }
    });
  }

  void _stop() {
    final channel = _channel;
    _channel = null;
    _online = false;
    _backup?.cancel();
    _burst?.cancel();
    _burst = null;
    unawaited(_auth?.cancel());
    _auth = null;
    if (channel != null) {
      unawaited(
        _service.client
            .removeChannel(channel)
            .then<void>((_) {}, onError: (Object _) {}),
      );
    }
  }
}

/// Relee al iniciar y al reconectar, agrupando cambios durante una consulta.
Stream<T> liveChatSnapshots<T>(
  Stream<void> changes,
  Future<T> Function() load,
) {
  return Stream<T>.multi((output) {
    var pending = false;
    var busy = false;
    var cancelled = false;
    Timer? retry;
    Future<void> refresh() async {
      pending = true;
      if (busy) return;
      busy = true;
      while (pending && !cancelled) {
        pending = false;
        try {
          final snapshot = await load();
          if (!cancelled) {
            retry?.cancel();
            retry = null;
            output.add(snapshot);
          }
        } catch (error, stack) {
          if (!cancelled) {
            output.addError(error, stack);
            retry ??= Timer(const Duration(seconds: 30), () {
              retry = null;
              unawaited(refresh());
            });
          }
        }
      }
      busy = false;
    }

    final subscription = changes.listen(
      (_) => unawaited(refresh()),
      onDone: () {
        cancelled = true;
        retry?.cancel();
        output.close();
      },
    );
    output.onCancel = () {
      cancelled = true;
      retry?.cancel();
      return subscription.cancel();
    };
    unawaited(refresh());
  });
}
