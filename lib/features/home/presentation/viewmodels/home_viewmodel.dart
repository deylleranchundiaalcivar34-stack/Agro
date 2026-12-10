import '../../../../core/network/marketplace_revision.dart';

import 'package:flutter/foundation.dart';

import '../../../../core/network/supabase_service.dart';
import '../../data/repositories/home_summary_repository.dart';

/// Describe un indicador presentado en el inicio.
class HomeMetricItem {
  final String label;
  final String value;
  final String change;
  final bool isPositive;

  const HomeMetricItem({
    required this.label,
    required this.value,
    required this.change,
    required this.isPositive,
  });
}

/// Coordina la carga y el estado del resumen de inicio.
class HomeViewModel extends ChangeNotifier {
  final SupabaseService supabaseService;
  final Future<HomeSummary> Function() _summaryLoader;
  late final Future<void> initialLoad;

  HomeViewModel({
    required this.supabaseService,
    Future<HomeSummary> Function()? summaryLoader,
  }) : _summaryLoader =
           summaryLoader ??
           HomeSummaryRepository(supabaseService: supabaseService).load {
    _loadInitialData();
    initialLoad = refresh();
  }

  bool _isLoading = false;
  bool _disposed = false;
  String? _errorMessage;
  Future<void>? _pendingRefresh;
  DateTime? _loadedAt;
  int _revision = MarketplaceRevision.value;
  List<HomeMetricItem> _metrics = [];

  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;
  String get summaryLabel => _isLoading
      ? 'Actualizando'
      : _errorMessage != null
      ? 'Sin conexion'
      : 'Datos del catalogo';
  List<HomeMetricItem> get metrics => _metrics;

  String get userName {
    final user = supabaseService.currentUser;
    final metadataName = user?.userMetadata?['full_name'] as String?;
    if (metadataName != null && metadataName.trim().isNotEmpty) {
      return metadataName.trim();
    }
    return 'Productor';
  }

  String get userInitial {
    final name = userName;
    return name.isNotEmpty ? name[0].toUpperCase() : 'A';
  }

  String get dynamicGreeting {
    final hour = DateTime.now().hour;
    if (hour < 12) {
      return '¡Buenos dias!';
    } else if (hour < 18) {
      return '¡Buenas tardes!';
    } else {
      return '¡Buenas noches!';
    }
  }

  Future<void> refresh({bool force = true}) {
    if (_disposed) return Future.value();
    if (!force &&
        _loadedAt != null &&
        _revision == MarketplaceRevision.value &&
        DateTime.now().difference(_loadedAt!) < const Duration(seconds: 30)) {
      return Future.value();
    }
    if (_pendingRefresh != null) return _pendingRefresh!;
    late final Future<void> request;
    request = _refreshSummary().whenComplete(() {
      _pendingRefresh = null;
    });
    _pendingRefresh = request;
    return request;
  }

  Future<void> _refreshSummary() async {
    final revision = MarketplaceRevision.value;
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final summary = await _summaryLoader().timeout(
        const Duration(seconds: 8),
      );
      if (_disposed) return;
      if (revision != MarketplaceRevision.value) {
        _loadedAt = null;
        _errorMessage = 'Los datos cambiaron. Actualiza el resumen.';
        _loadInitialData(message: 'Actualiza el resumen');
        return;
      }
      _loadedAt = DateTime.now();
      _revision = revision;
      _metrics = [
        HomeMetricItem(
          label: 'Lotes disponibles',
          value: '${summary.availableLots}',
          change: 'En el catalogo',
          isPositive: true,
        ),
        HomeMetricItem(
          label: 'Nuevos en 7 dias',
          value: '${summary.recentLots}',
          change: 'Publicados recientemente',
          isPositive: true,
        ),
        HomeMetricItem(
          label: 'Categorias agricolas',
          value: '${summary.categories}',
          change: 'Para explorar',
          isPositive: true,
        ),
      ];
    } catch (_) {
      if (_disposed) return;
      _errorMessage = 'No se pudo actualizar el resumen.';
      _loadInitialData(message: 'Desliza para reintentar');
    } finally {
      if (!_disposed) {
        _isLoading = false;
        notifyListeners();
      }
    }
  }

  void _loadInitialData({String message = 'Consultando catalogo'}) {
    _metrics = [
      HomeMetricItem(
        label: 'Lotes disponibles',
        value: '—',
        change: message,
        isPositive: true,
      ),
      HomeMetricItem(
        label: 'Nuevos en 7 dias',
        value: '—',
        change: message,
        isPositive: true,
      ),
      HomeMetricItem(
        label: 'Categorias agricolas',
        value: '—',
        change: message,
        isPositive: true,
      ),
    ];
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
