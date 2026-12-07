import 'dart:async';

import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../constants/app_routes.dart';

enum UsageEvent {
  catalogSearch('catalog_search'),
  productView('product_view'),
  mapFilterUsed('map_filter_used'),
  autocompleteSelected('autocomplete_selected'),
  publicationCreated('publication_created');

  const UsageEvent(this.eventName);
  final String eventName;
}

enum UsageScreen {
  home('inicio'),
  catalog('catalogo'),
  product('detalle_producto'),
  map('mapa'),
  create('publicar');

  const UsageScreen(this.screenName);
  final String screenName;
}

/// Preferencia local para este dispositivo. Los métodos de eventos solo aceptan
/// valores predefinidos y nunca reenvían rutas, texto de búsqueda ni IDs.
class UsageAnalytics extends ChangeNotifier {
  factory UsageAnalytics({
    required bool sdkAvailable,
    required Future<bool?> Function() readPreference,
    required Future<void> Function(bool?) writePreference,
    required Future<void> Function(bool) configureCollection,
    required Future<void> Function(UsageEvent) logEvent,
    required Future<void> Function(UsageScreen) logScreen,
  }) => UsageAnalytics._(
    sdkAvailable,
    readPreference,
    writePreference,
    configureCollection,
    logEvent,
    logScreen,
  );

  UsageAnalytics._(
    this._sdkAvailable,
    this._readPreference,
    this._writePreference,
    this._configureCollection,
    this._logEvent,
    this._logScreen,
  );

  factory UsageAnalytics.firebase() {
    const key = 'analytics_consent_v1';
    final preferences = SharedPreferencesAsync();
    return UsageAnalytics(
      sdkAvailable:
          !kIsWeb &&
          defaultTargetPlatform == TargetPlatform.android &&
          Firebase.apps.isNotEmpty,
      readPreference: () => preferences.getBool(key),
      writePreference: (allowed) => allowed == null
          ? preferences.remove(key)
          : preferences.setBool(key, allowed),
      configureCollection: (enabled) async {
        final analytics = FirebaseAnalytics.instance;
        if (!enabled) await analytics.setAnalyticsCollectionEnabled(false);
        await analytics.setConsent(
          analyticsStorageConsentGranted: enabled,
          adStorageConsentGranted: false,
          adUserDataConsentGranted: false,
          adPersonalizationSignalsConsentGranted: false,
        );
        if (enabled) await analytics.setAnalyticsCollectionEnabled(true);
      },
      logEvent: (event) =>
          FirebaseAnalytics.instance.logEvent(name: event.eventName),
      logScreen: (screen) => FirebaseAnalytics.instance.logScreenView(
        screenName: screen.screenName,
        screenClass: 'AgroApp',
      ),
    );
  }

  final bool _sdkAvailable;
  final Future<bool?> Function() _readPreference;
  final Future<void> Function(bool?) _writePreference;
  final Future<void> Function(bool) _configureCollection;
  final Future<void> Function(UsageEvent) _logEvent;
  final Future<void> Function(UsageScreen) _logScreen;
  Future<void> _pending = Future<void>.value();
  bool _ready = false;
  bool _marketplace = false;
  bool _changing = false;
  bool _disposed = false;
  bool? _nativeEnabled;
  bool? _consent;
  ({UsageScreen screen, String key})? _visit;
  ({UsageScreen screen, String key})? _recorded;

  bool get supported => _sdkAvailable && _ready;
  bool get changing => _changing;
  bool? get consent => _consent;
  bool get canRecord =>
      !_disposed &&
      !_changing &&
      _marketplace &&
      _consent == true &&
      _nativeEnabled == true;

  Future<void> restore() async {
    if (!_sdkAvailable || _ready) return;
    try {
      _consent = await _readPreference();
    } catch (_) {
      // Si la preferencia no se puede leer, permanece sin consentimiento.
    }
    if (_disposed) return;
    _ready = true;
    notifyListeners();
    await _enqueue(_syncCollection);
  }

  void setMarketplaceSession(bool enabled) {
    if (_marketplace == enabled) return;
    _marketplace = enabled;
    if (!enabled) {
      _visit = null;
      _recorded = null;
    }
    if (supported) unawaited(_enqueue(_syncCollection));
  }

  Future<bool> setConsent(bool allowed) async {
    if (!supported || _changing || _disposed) return false;
    final previous = _consent;
    _changing = true;
    if (!allowed) {
      _consent = false;
      _recorded = null;
    }
    notifyListeners();
    var success = false;
    await _enqueue(() async {
      if (!allowed) {
        // Deshabilita el SDK aunque falle el guardado, y conserva el rechazo
        // en el dispositivo aunque el SDK no esté disponible.
        try {
          await _syncCollection();
        } finally {
          await _writePreference(false);
        }
      } else {
        await _writePreference(true);
        _consent = true;
        try {
          await _syncCollection();
        } catch (_) {
          _consent = previous;
          try {
            await _writePreference(previous);
          } finally {
            if (previous != true) await _syncCollection();
          }
          rethrow;
        }
      }
      success = true;
    });
    _changing = false;
    if (!_disposed) {
      notifyListeners();
      _recordCurrentScreen();
    }
    return success;
  }

  Future<void> _enqueue(Future<void> Function() operation) {
    _pending = _pending
        .then((_) async {
          if (!_disposed) await operation();
        })
        .catchError((Object _) {
          // Un fallo de Analytics no debe bloquear la aplicación ni la cola.
        });
    return _pending;
  }

  Future<void> _syncCollection() async {
    final enabled = _marketplace && _consent == true;
    if (_nativeEnabled == enabled) return;
    // Cierra inmediatamente el acceso a los eventos si cambia el permiso.
    _nativeEnabled = false;
    try {
      await _configureCollection(enabled);
      _nativeEnabled = enabled;
    } catch (_) {
      _nativeEnabled = null;
      rethrow;
    }
    _recordCurrentScreen();
  }

  void observeRoute(Uri uri) {
    if (!_marketplace) return;
    final path = uri.path;
    final screen = switch (path) {
      AppRoutes.home => UsageScreen.home,
      AppRoutes.products when uri.queryParameters['mine'] != 'true' =>
        UsageScreen.catalog,
      AppRoutes.map => UsageScreen.map,
      AppRoutes.productCreate => UsageScreen.create,
      _
          when uri.pathSegments.length == 2 &&
              uri.pathSegments.first == 'products' &&
              path != AppRoutes.products =>
        UsageScreen.product,
      _ => null,
    };
    if (screen == null) {
      _visit = null;
      _recorded = null;
      return;
    }
    _visit = (screen: screen, key: path);
    _recordCurrentScreen();
  }

  void _recordCurrentScreen() {
    final current = _visit;
    if (!canRecord || current == null || _recorded == current) return;
    _recorded = current;
    unawaited(_record(() => _logScreen(current.screen)));
  }

  void record(UsageEvent event) {
    if (!canRecord) return;
    unawaited(_record(() => _logEvent(event)));
  }

  Future<void> _record(Future<void> Function() submit) async {
    try {
      await submit();
    } catch (_) {
      // Evita reintentos que duplicarían eventos ante respuestas inciertas.
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
