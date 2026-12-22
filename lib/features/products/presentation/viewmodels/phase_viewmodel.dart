import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/network/marketplace_revision.dart';
import '../../../../core/network/module_controls.dart';
import '../../data/models/agricultural_product.dart';
import '../../data/models/agricultural_type.dart';
import '../../data/models/phase_proposal.dart';
import '../../data/models/preorder_policy.dart';
import '../../data/repositories/phase_repository.dart';
import '../../../profile/data/models/profile_notification.dart';

/// Mantiene una única bandeja por sesión y descarta respuestas de la cuenta anterior.
class PhaseViewModel extends ChangeNotifier {
  PhaseViewModel(this.repository, {this.proposalsEnabled});
  final PhaseRepository repository;
  final bool? proposalsEnabled;
  String? _account;
  int _epoch = 0, _readVersion = 0;
  bool unavailable = false;
  bool inboxReady = false;
  String? error;
  String? syncError;
  Map<String, String> pending = const {};
  List<ProfileNotification> alerts = const [];
  int unread = 0;
  final _working = <String>{};
  final _keys = <String, String>{};
  final _autoRecoveredProducts = <String>{};
  Future<PhaseSyncResult?>? _syncInFlight;

  bool get proposalsActive => proposalsEnabled ?? assistedPhasesEnabled;
  bool get syncing => _syncInFlight != null;
  bool hasAutoRecovered(String productId) =>
      _autoRecoveredProducts.contains(productId);
  bool busy(String id) => _working.contains(id);
  bool owns(String id) => _account == id;

  Future<PreorderPolicy> preorderPolicy() async {
    final account = _account;
    if (account == null) throw StateError('Sesión no disponible');
    final policy = await repository.preorderPolicy(account);
    if (_account != account) throw StateError('Cambio de cuenta');
    return policy;
  }

  void setAccount(String? account) {
    if (account == _account) return;
    _epoch++;
    _readVersion++;
    _account = account;
    pending = const {};
    alerts = const [];
    unread = 0;
    error = null;
    syncError = null;
    unavailable = false;
    inboxReady = false;
    _working.clear();
    _keys.clear();
    _autoRecoveredProducts.clear();
    _syncInFlight = null;
    final epoch = _epoch;
    scheduleMicrotask(() {
      if (epoch != _epoch) return;
      notifyListeners();
      unawaited(refresh());
    });
  }

  // Con el control apagado se mantienen las consultas históricas de cosecha.
  static bool isRpcUnavailable(Object e) =>
      ModuleControls.agriculturalTypesDisabled(e) ||
      (e is PostgrestException && const {'PGRST202', '42883'}.contains(e.code));

  static String message(Object e) {
    if (ModuleControls.agriculturalTypesDisabled(e)) {
      return ModuleControls.agriculturalMessage;
    }
    if (e is PostgrestException) {
      return switch (e.code) {
        'PGRST202' || '42883' => 'Las propuestas todavía no están disponibles.',
        '42501' => 'No tienes acceso a esta operación.',
        '23514' => 'La publicación o referencia no cumple las condiciones requeridas para esta operación.',
        '40001' || '55000' => 'La información cambió en el servidor. Actualiza el producto antes de continuar.',
        '22023' || 'P0001' =>
          'Revisa los datos ingresados, las fechas o la referencia elegida.',
        _ =>
          'No se pudo confirmar la operación. Actualiza e inténtalo de nuevo.',
      };
    }
    if (e is StateError || e is FormatException) {
      return 'La publicación o el saldo cambió. Actualiza el producto.';
    }
    return 'No pudimos confirmar el resultado. Revisa tu conexión y vuelve a intentarlo.';
  }

  Future<List<AgriculturalTypeItem>> listAgriculturalTypes(
    int categoryId,
  ) async {
    final account = _account, epoch = _epoch;
    if (account == null) throw StateError('Sesión no disponible');
    final items = await repository.listAgriculturalTypes(account, categoryId);
    if (epoch != _epoch) throw StateError('Cambio de cuenta');
    return items;
  }

  Future<ProductPeriodStatus> inspectProductPeriod(String productId) async {
    final account = _account, epoch = _epoch;
    if (account == null) throw StateError('Sesión no disponible');
    final status = await repository.productPeriod(account, productId);
    if (epoch != _epoch) throw StateError('Cambio de cuenta');
    return status;
  }

  Future<RealHarvestInfo> consultHarvest(String productId) async {
    final account = _account, epoch = _epoch;
    if (account == null) throw StateError('Sesión no disponible');
    final info = await repository.consultHarvest(account, productId);
    if (epoch != _epoch) throw StateError('Cambio de cuenta');
    return info;
  }

  Future<RealHarvestInfo> confirmHarvest({
    required String productId,
    required DateTime realHarvestDate,
    required int expectedRevision,
    String? reason,
  }) async {
    final epoch = _epoch, account = _account;
    final opId = 'harvest:$productId';
    if (account == null || !_working.add(opId)) {
      throw StateError('Operación de cosecha en curso o sin sesión');
    }
    notifyListeners();
    try {
      final intent = jsonEncode([
        'confirm_harvest',
        productId,
        phaseDate(realHarvestDate),
        expectedRevision,
        reason?.trim(),
      ]);
      final key = _keys.putIfAbsent(intent, () => const Uuid().v4());
      final info = await repository.confirmHarvest(
        account,
        key: key,
        productId: productId,
        realHarvestDate: realHarvestDate,
        expectedRevision: expectedRevision,
        reason: reason,
      );
      if (epoch != _epoch) throw StateError('Cambio de cuenta');
      _keys.remove(intent);
      _autoRecoveredProducts.remove(productId);
      syncError = null;
      unawaited(refresh());
      return info;
    } finally {
      if (epoch == _epoch) {
        _working.remove(opId);
        notifyListeners();
      }
    }
  }

  Future<PhaseJson> classifyProduct({
    required String productId,
    required int? referenceId,
    required int expectedRevision,
  }) async {
    final epoch = _epoch, account = _account;
    final opId = 'classify:$productId';
    if (account == null || !_working.add(opId)) {
      throw StateError('Clasificación en curso o sin sesión');
    }
    notifyListeners();
    try {
      final intent = jsonEncode([
        'classify_product',
        productId,
        referenceId,
        expectedRevision,
      ]);
      final key = _keys.putIfAbsent(intent, () => const Uuid().v4());
      final result = await repository.classifyProduct(
        account,
        key: key,
        productId: productId,
        referenceId: referenceId,
        expectedRevision: expectedRevision,
      );
      if (epoch != _epoch) throw StateError('Cambio de cuenta');
      _keys.remove(intent);
      unawaited(refresh());
      return result;
    } finally {
      if (epoch == _epoch) {
        _working.remove(opId);
        notifyListeners();
      }
    }
  }

  Future<void> refresh() async {
    final account = _account;
    if (account == null || unavailable) return;
    final v = ++_readVersion;
    try {
      final result = await repository.inbox(account);
      if (v != _readVersion) return;
      pending = result.pending;
      alerts = result.alerts;
      inboxReady = true;
      unread = result.unread;
      error = null;
    } catch (e) {
      if (v != _readVersion) return;
      unavailable =
          e is PostgrestException &&
          const {'PGRST202', '42883'}.contains(e.code);
      if (unavailable || (e is PostgrestException && e.code == '42501')) {
        pending = const {};
        alerts = const [];
        unread = 0;
      }
      error = unavailable ? null : message(e);
    }
    notifyListeners();
  }

  /// Ejecuta `agro_sincronizar_mis_propuestas_fase` evitando llamadas concurrentes o ciclos.
  Future<PhaseSyncResult?> syncMyProposals({bool? enabledOverride}) async {
    final active = enabledOverride ?? proposalsActive;
    final account = _account;
    final epoch = _epoch;
    if (!active || account == null || unavailable) return null;
    final existing = _syncInFlight;
    if (existing != null) return existing;

    final future = _runSync(account: account, epoch: epoch);
    _syncInFlight = future;
    notifyListeners();
    try {
      return await future;
    } finally {
      if (identical(_syncInFlight, future)) {
        _syncInFlight = null;
        if (epoch == _epoch) notifyListeners();
      }
    }
  }

  Future<PhaseSyncResult?> _runSync({
    required String account,
    required int epoch,
  }) async {
    try {
      final result = await repository.syncMyProposals(account);
      if (epoch != _epoch) throw StateError('Cambio de cuenta');
      syncError = null;
      await refresh();
      return result;
    } catch (e) {
      if (epoch != _epoch) rethrow;
      if (e is PostgrestException &&
          const {'PGRST202', '42883'}.contains(e.code)) {
        unavailable = true;
        pending = const {};
        alerts = const [];
        unread = 0;
        syncError = null;
        return null;
      }
      if (e is PostgrestException && e.code == '42501') {
        syncError = null;
        return null;
      }
      syncError = message(e);
      rethrow;
    }
  }

  /// Recupera una vez por sesión una propuesta elegible cuya cosecha ya estaba confirmada.
  Future<void> recoverProposalIfNeeded(
    String productId, {
    bool? enabledOverride,
  }) async {
    final active = enabledOverride ?? proposalsActive;
    if (!active ||
        _account == null ||
        unavailable ||
        pending.containsKey(productId) ||
        !_autoRecoveredProducts.add(productId)) {
      return;
    }
    try {
      await syncMyProposals(enabledOverride: active);
    } catch (_) {
      // El error queda registrado en `syncError` para permitir reintento manual.
    }
  }

  Future<bool> markAlertRead(String id) async {
    final account = _account, epoch = _epoch;
    if (account == null || !alerts.any((a) => a.id == id)) return false;
    final remaining = await repository.mark(account, id);
    if (epoch != _epoch) return false;
    _readVersion++;
    alerts = [for (final a in alerts) a.id == id ? a.asRead() : a];
    unread = remaining;
    notifyListeners();
    return true;
  }

  // El destino se resuelve sin alterar la lectura. El detalle confirma su visualización.
  Future<PhaseTarget?> open(String reference) async {
    final account = _account, epoch = _epoch;
    if (account == null || unavailable || !_working.add('open:$reference')) {
      return null;
    }
    try {
      final result = await repository.resolve(account, reference);
      return epoch == _epoch ? result : null;
    } finally {
      if (epoch == _epoch) _working.remove('open:$reference');
    }
  }

  Future<PhaseProposal> detail(String product, String proposal) async {
    final account = _account, epoch = _epoch;
    if (account == null || unavailable) throw StateError('Sin acceso');
    final value = await repository.detail(account, proposal);
    if (epoch != _epoch ||
        value.owner != account ||
        value.id != proposal ||
        value.productId != product ||
        (value.evaluation.isNotEmpty &&
            (value.evaluation['id_productor'] != account ||
                value.evaluation['id_producto'] != product))) {
      throw StateError('Propuesta ajena');
    }
    return value;
  }

  Future<void> viewed(PhaseTarget target, PhaseProposal proposal) async {
    final account = _account, epoch = _epoch, id = target.notificationId;
    if (account != proposal.owner ||
        target.productId != proposal.productId ||
        target.proposalId != proposal.id ||
        !_working.add('read:$id')) {
      return;
    }
    try {
      final remaining = await repository.mark(proposal.owner, id);
      if (epoch != _epoch) return;
      _readVersion++;
      alerts = [for (final a in alerts) a.id == id ? a.asRead() : a];
      unread = remaining;
      notifyListeners();
    } finally {
      if (epoch == _epoch) _working.remove('read:$id');
    }
  }

  // Conservar UUID por intención dentro de la sesión. Nunca repetir automáticamente una escritura.
  Future<AgriculturalProduct?> decide(
    PhaseProposal proposal,
    AgriculturalProduct product,
    PhaseAction action, [
    PhaseJson values = const {},
  ]) async {
    final epoch = _epoch, account = _account, id = proposal.id;
    if (account == null ||
        account != proposal.owner ||
        account != product.producerId ||
        proposal.productId != product.id ||
        !_working.add(id)) {
      throw StateError('Operación no disponible');
    }
    notifyListeners();
    try {
      final args = {'p_propuesta': id, ...values};
      final intent = jsonEncode([action.verb, args]);
      final key = _keys.putIfAbsent(intent, () => const Uuid().v4());
      if (action == PhaseAction.accept) {
        final latest = await detail(product.id, id);
        if (!latest.matches(product) ||
            latest.revision != proposal.revision ||
            values['p_confirmado'] != true) {
          throw StateError('Revisar el lote');
        }
      }
      if (epoch != _epoch) throw StateError('Cambio de cuenta');
      final response = await repository.submit(account, action, {
        ...args,
        'p_clave': key,
      });
      if (epoch != _epoch) throw StateError('Cambio de cuenta');
      final row = action == PhaseAction.accept
          ? response['propuesta'] as PhaseJson
          : response;
      if (row['id_propuesta'] != id ||
          row['id_producto'] != product.id ||
          row['id_productor'] != account ||
          row['estado'] != action.state) {
        throw const FormatException();
      }
      AgriculturalProduct? updated;
      if (action == PhaseAction.accept) {
        final t = response['transicion'] as PhaseJson;
        final phase = proposal.data['id_fase_destino'] as int;
        final expectedPublished = product.isAlternativeChannels
            ? false
            : product.isPublished;
        final expectedQuantity =
            (values['p_cantidad'] as num?)?.toDouble() ??
            product.availableQuantity;
        final expectedPrice = (values['p_precio'] as num?)?.toDouble();
        if (t['id_producto'] != product.id ||
            t['id_productor'] != account ||
            t['id_fase_actual'] != phase ||
            t['fase_anterior'] != product.phaseId ||
            t['historial_registrado'] != true ||
            t['estado_publicacion'] != expectedPublished ||
            t['unidad_medida'] != product.unit?.value ||
            (t['cantidad_disponible'] as num?)?.toDouble() !=
                expectedQuantity ||
            (!product.isAlternativeChannels &&
                (t['precio_unitario'] as num?)?.toDouble() != expectedPrice)) {
          throw const FormatException();
        }
        MarketplaceRevision.invalidate();
        final change = product.isPresale
            ? product.withDirectSale
            : product.withAlternativeChannels;
        updated = product.isAlternativeChannels
            ? product.withOrganic(phaseId: phase)
            : change(
                phaseId: phase,
                quantity: (t['cantidad_disponible'] as num).toDouble(),
                price: (t['precio_unitario'] as num).toDouble(),
              );
      }
      _keys.remove(intent);
      if (pending[product.id] == id) pending = {...pending}..remove(product.id);
      unawaited(refresh());
      return updated;
    } finally {
      if (epoch == _epoch) {
        _working.remove(id);
        notifyListeners();
      }
    }
  }

  @override
  void dispose() {
    _epoch++;
    _readVersion++;
    _account = null;
    super.dispose();
  }
}
