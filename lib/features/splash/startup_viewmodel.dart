import 'dart:async';

import 'package:flutter/foundation.dart';

enum StartupStatus { idle, loading, ready, error }

/// Indica que la compilación no recibió la configuración pública requerida.
class MissingStartupConfiguration implements Exception {
  const MissingStartupConfiguration();
}

/// Coordina el arranque sin imponer una duración mínima de presentación.
class StartupViewModel extends ChangeNotifier {
  StartupViewModel({
    required this.initialize,
    required this.restoreSession,
    required this.prepareHome,
    this.serviceTimeout = const Duration(seconds: 12),
    this.sessionTimeout = const Duration(seconds: 10),
    this.homeTimeout = const Duration(seconds: 8),
  });
  final Future<void> Function() initialize;
  final Future<void> Function() restoreSession;
  final Future<void> Function() prepareHome;
  final Duration serviceTimeout, sessionTimeout, homeTimeout;
  StartupStatus status = StartupStatus.idle;
  String? errorMessage;
  Future<void>? _pending;
  bool _disposed = false;
  Future<void> start() =>
      _pending ??= _start().whenComplete(() => _pending = null);
  Future<void> _start() async {
    status = StartupStatus.loading;
    errorMessage = null;
    notifyListeners();
    try {
      await initialize().timeout(serviceTimeout);
      if (_disposed) return;
      await restoreSession().timeout(sessionTimeout);
      if (_disposed) return;
      try {
        await prepareHome().timeout(homeTimeout);
      } on Exception {
        /* Carga degradada. */
      }
      if (!_disposed) status = StartupStatus.ready;
    } on Object catch (error) {
      if (_disposed) return;
      status = StartupStatus.error;
      errorMessage = error is MissingStartupConfiguration
          ? 'Falta la configuración pública de Supabase en esta compilación.'
          : 'No pudimos preparar tu sesión. Revisa tu conexión e inténtalo otra vez.';
    }
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
