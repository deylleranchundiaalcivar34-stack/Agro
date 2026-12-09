import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../../data/models/agricultural_product.dart';
import '../../data/models/direct_purchase.dart';
import '../../data/models/product_quantity.dart';
import '../../data/services/direct_purchase_service.dart';
import '../../data/services/direct_purchase_slot.dart';

/// Persiste antes del envío y solo recupera por decisión explícita del comprador.
class DirectPurchaseViewModel extends ChangeNotifier {
  DirectPurchaseViewModel({
    required this.account,
    required this.productId,
    required this.slot,
    required this.readProduct,
    required this.readContact,
    required this.send,
    this.checkReceipt,
    required this.readNegotiation,
    required this.sessionActive,
    this.product,
    this.readProducer,
    this.enabled = commercialNegotiationEnabled,
    this.negotiated = false,
    String Function()? newKey,
  }) : _newKey = newKey ?? const Uuid().v4;

  final String account;
  final String productId;
  final DirectPurchaseSlot slot;
  final Future<AgriculturalProduct?> Function() readProduct;
  final Future<PurchaseContact> Function() readContact;
  final Future<CommercialReceipt> Function(DirectPurchaseAttempt) send;
  final Future<CommercialReceiptCheck> Function(DirectPurchaseAttempt)?
  checkReceipt;
  final Future<CommercialNegotiation> Function(String) readNegotiation;
  final bool Function() sessionActive;
  final Future<String?> Function(String)? readProducer;
  final bool enabled;
  final bool negotiated;
  final String Function() _newKey;

  AgriculturalProduct? product;
  PurchaseContact? contact;
  String? producer;
  DirectPurchaseAttempt? pending;
  CommercialReceipt? receipt;
  CommercialProposal? proposal;
  String? confirmedProductName;
  String? error;
  bool busy = false;
  bool _ready = false;
  bool journalReady = false;
  bool _disposed = false;
  bool _invalidated = false;

  bool get active => enabled && !_disposed && !_invalidated && sessionActive();
  bool eligible(AgriculturalProduct product) => negotiated
      ? canNegotiateProduct(product, account)
      : canRequestDirectPurchase(product, account);
  bool get canSubmit =>
      active &&
      !busy &&
      _ready &&
      pending == null &&
      receipt == null &&
      contact?.chatId != null &&
      product != null &&
      eligible(product!);

  Future<void> load() async {
    if (!active || busy || receipt != null) return;
    _start();
    _ready = false;
    journalReady = false;
    try {
      pending = await slot.read();
      if (!active) return;
      journalReady = true;
      if (pending == null) await _conditions();
    } catch (_) {
      error = 'No se pudo revisar el contacto o el registro local. No se envió ninguna solicitud.';
    } finally {
      _stop();
    }
  }

  Future<void> _conditions() async {
    _ready = false;
    final current = await readProduct();
    if (!active) return;
    product = current;
    contact = null;
    if (current == null || !eligible(current)) return;
    final access = await readContact();
    if (!active) return;
    final name = await readProducer?.call(current.producerId);
    if (!active) return;
    contact = access;
    producer = name;
    _ready = true;
  }

  String? validateQuantity(
    String? input,
    AgriculturalProduct reviewed, {
    String? price,
  }) {
    final validation = ProductQuantity.validate(input, unit: reviewed.unit);
    if (validation != null) return validation;
    final quantity = input!.trim().replaceAll(',', '.');
    if (double.parse(quantity) > reviewed.availableQuantity) {
      return 'La cantidad supera la disponibilidad actual.';
    }
    final cents = estimatePurchaseCents(
      quantity,
      price ?? reviewed.unitPrice.toStringAsFixed(4),
    );
    if (cents < BigInt.one || cents > BigInt.from(9999999999)) {
      return 'El importe debe estar entre 0,01 y 99.999.999,99 USD.';
    }
    return null;
  }

  Future<void> submit(
    AgriculturalProduct reviewed,
    String quantity,
    String observation, {
    String? proposedPrice,
  }) async {
    final price = proposedPrice?.trim().replaceAll(',', '.');
    if (negotiated && !isCommercialPrice(price)) return;
    if (!canSubmit ||
        !identical(reviewed, product) ||
        validateQuantity(quantity, reviewed, price: price) != null ||
        observation.trim().runes.length > 500) {
      return;
    }
    final chat = contact!.chatId!;
    _start();
    try {
      // La interfaz compara unidad y fase antes del envío. SQL comprueba el precio esperado.
      final current = await readProduct();
      if (!active) return;
      if (current == null ||
          !eligible(current) ||
          current.unit != reviewed.unit ||
          current.phaseId != reviewed.phaseId ||
          current.phaseName != reviewed.phaseName ||
          current.producerId != reviewed.producerId ||
          validateQuantity(quantity, current, price: price) != null) {
        error = 'Cambió la unidad, la fase o la disponibilidad. Revisa las condiciones y confirma otra vez.';
        await _conditions();
        return;
      }
      final currentContact = await readContact();
      if (!active) return;
      if (currentContact.chatId != chat) {
        contact = currentContact;
        error = 'La conversación cambió. Vuelve a confirmar cuando esté autorizada.';
        return;
      }

      final attempt = DirectPurchaseAttempt(
        account: account,
        productId: productId,
        productName: reviewed.name,
        chatId: chat,
        key: _newKey(),
        quantity: quantity.trim().replaceAll(',', '.'),
        unit: reviewed.unit!,
        reviewedPhase: reviewed.phaseName.trim().toLowerCase(),
        expectedPrice: price ?? reviewed.unitPrice.toStringAsFixed(4),
        observation: observation.trim(),
        operation: negotiated ? 'crear' : 'crear_directa',
      );
      await _persistAndSend(attempt);
    } catch (_) {
      error ??= 'No se pudieron consultar las condiciones actuales. Revisa tu conexión.';
    } finally {
      _stop();
    }
  }

  // Las respuestas usan el mismo diario y conservan la versión sobre la que actúa el usuario.
  Future<void> submitAction({
    required String action,
    required String chatId,
    required String productName,
    required CommercialNegotiation deal,
    required CommercialProposal version,
    AgriculturalProduct? terms,
    String? quantity,
    String? price,
    String observation = '',
  }) async {
    if (!active ||
        !journalReady ||
        busy ||
        pending != null ||
        receipt != null ||
        deal.chatId != chatId ||
        deal.productId != productId ||
        deal.currentProposalId != version.id ||
        version.status != 'pendiente' ||
        version.authorId == null ||
        (action == 'cancelar'
            ? version.authorId != account
            : version.authorId == account) ||
        ![
          'aceptar',
          'rechazar',
          'contraofertar',
          'cancelar',
        ].contains(action)) {
      return;
    }
    final normalizedPrice = price?.trim().replaceAll(',', '.');
    if (action == 'contraofertar' &&
        (terms == null ||
            terms.unit == null ||
            !isCommercialPrice(normalizedPrice) ||
            validateQuantity(quantity, terms, price: normalizedPrice) != null ||
            observation.trim().runes.length > 500)) {
      return;
    }
    if (action == 'aceptar' && (!deal.canAccept || version.phase == null)) {
      return;
    }
    _start();
    try {
      await _persistAndSend(
        DirectPurchaseAttempt(
          account: account,
          productId: productId,
          productName: productName,
          chatId: chatId,
          key: _newKey(),
          operation: action,
          negotiationId: deal.id,
          proposalId: version.id,
          version: version.version,
          quantity: quantity?.trim().replaceAll(',', '.') ?? version.quantity,
          unit: terms?.unit ?? version.unit,
          expectedPrice: normalizedPrice ?? version.price,
          reviewedPhase: terms?.phaseName.trim().toLowerCase() ?? version.phase,
          observation: observation.trim(),
        ),
      );
    } finally {
      _stop();
    }
  }

  Future<void> _persistAndSend(DirectPurchaseAttempt attempt) async {
    try {
      await slot.save(attempt);
    } catch (_) {
      _ready = false;
      journalReady = false;
      error = 'No se pudo guardar el intento. No se envió la operación.';
      return;
    }
    if (!active) return;
    pending = attempt;
    await _dispatch(attempt, fresh: true);
  }

  void releaseCompleted() {
    if (pending != null || busy) return;
    receipt = null;
    proposal = null;
  }

  Future<void> recover() async {
    final attempt = pending;
    if (!active ||
        busy ||
        attempt == null ||
        attempt.account != account ||
        attempt.productId != productId) {
      return;
    }
    _start();
    try {
      if (receipt == null && checkReceipt != null) {
        final CommercialReceiptCheck result;
        try {
          result = await checkReceipt!(attempt);
        } catch (_) {
          if (active) {
            error = 'No se pudo consultar el recibo. Se conservó el intento.';
          }
          return;
        }
        if (!active) return;
        switch (result.status) {
          case CommercialReceiptStatus.confirmed:
            final confirmed = result.receipt;
            if (confirmed == null) {
              error = 'El recibo confirmado está incompleto. Se conservó el intento.';
              return;
            }
            receipt = confirmed;
            confirmedProductName = attempt.productName;
          case CommercialReceiptStatus.conflict:
            error = 'El recibo corresponde a otros argumentos. Se conservó el intento.';
            return;
          case CommercialReceiptStatus.absent:
            break;
        }
      }
      if (receipt == null && !attempt.usesV2) {
        error = 'El intento legado aún no tiene un recibo confirmado. Se conservó para conciliación.';
        return;
      }
      await _dispatch(attempt, fresh: false);
    } finally {
      _stop();
    }
  }

  Future<void> _dispatch(
    DirectPurchaseAttempt attempt, {
    required bool fresh,
  }) async {
    if (receipt == null) {
      try {
        final result = await send(attempt);
        if (!active) return;
        receipt = result;
        confirmedProductName = attempt.productName;
      } on PurchaseFailure catch (failure) {
        if (!active) return;
        error = failure.message;
        // El conflicto de precio ocurre después de que SQL descartó un recibo con esa clave.
        if (failure.definitive && (fresh || failure.noReceipt)) {
          await _clear(attempt);
          if (active && pending == null && failure.refresh) {
            try {
              await _conditions();
            } catch (_) {
              error =
                  '${failure.message} No se pudieron recargar las condiciones.';
            }
          }
        }
        return;
      } catch (_) {
        if (active) error = 'No se recibió confirmación. Conserva y reintenta la solicitud original.';
        return;
      }
    }

    // Una respuesta confirmada nunca se convierte en un error de envío por fallar el detalle.
    try {
      final confirmed = receipt!;
      final detail = await readNegotiation(confirmed.negotiationId);
      if (!active) return;
      if (detail.id != confirmed.negotiationId ||
          detail.chatId != attempt.chatId ||
          detail.productId != attempt.productId ||
          (attempt.operation == 'crear_directa' &&
              detail.origin != 'precio_publicado') ||
          (attempt.operation == 'crear' && detail.origin != 'negociada')) {
        throw const FormatException('Comprobante de otra solicitud.');
      }
      proposal = detail.proposals.singleWhere(
        (item) =>
            item.id == confirmed.proposalId &&
            item.version == confirmed.version,
      );
      if (proposal!.unit != attempt.unit ||
          (proposal!.phase != null &&
              attempt.reviewedPhase != null &&
              proposal!.phase != attempt.reviewedPhase)) {
        error = 'El servidor registró la solicitud con otra unidad o fase. Revisa las condiciones del comprobante.';
      }
      await _clear(attempt);
    } catch (_) {
      if (active) error = 'Solicitud confirmada. No se pudo cargar el comprobante. Consulta de nuevo.';
    }
  }

  Future<void> _clear(DirectPurchaseAttempt attempt) async {
    try {
      await slot.remove(attempt.key);
      if (active) pending = null;
    } catch (_) {
      if (active) {
        error =
            '${error == null ? '' : '$error '}No se pudo limpiar el registro local.';
      }
    }
  }

  void _start() {
    busy = true;
    error = null;
    notifyListeners();
  }

  void _stop() {
    busy = false;
    if (!_disposed) notifyListeners();
  }

  void invalidateSession() {
    _invalidated = true;
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
