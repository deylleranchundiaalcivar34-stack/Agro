// Estado compartido del modulo: catalogo, publicaciones y edicion de productos.

import '../../data/models/product_initial_phase.dart';

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';

import '../../data/models/agricultural_category.dart';
import '../../data/models/agricultural_product.dart';
import '../../data/models/product_unit.dart';
import '../../data/models/product_inventory.dart';
import '../../data/models/product_inventory_history.dart';
import '../../data/models/direct_purchase.dart';
import '../../data/services/product_inventory_service.dart';
import 'product_inventory_viewmodel.dart';
import 'product_inventory_history_viewmodel.dart';
import 'direct_purchase_viewmodel.dart';
import '../../data/repositories/products_repository.dart';
import '../../data/services/product_storage_service.dart';
import '../../data/services/product_service.dart';

/// Estados que el catalogo traduce en carga, resultados, vacio o error.
enum ProductsStatus { idle, loading, ready, error }

/// Coordina el repositorio y notifica a las vistas sin realizar consultas desde los widgets.
class ProductsViewModel extends ChangeNotifier {
  ProductsViewModel({required this._productsRepository});

  final ProductsRepository _productsRepository;

  // Conserva los modelos activos y retira su acceso al cerrar sesión.
  final _inventoryModels = <String, ProductInventoryViewModel>{};
  String? _inventoryOwner;
  StreamSubscription<void>? _inventorySignOuts;
  int _inventoryGeneration = 0;

  Future<ProductInventory> readInventory(String productId) =>
      _productsRepository.readInventory(productId);

  // El detalle conserva el ámbito de cuenta al abrir y recuperar una solicitud.
  DirectPurchaseViewModel directPurchaseFor(
    String account,
    String productId, {
    required bool Function() eligibleSession,
    AgriculturalProduct? product,
    bool negotiated = false,
  }) {
    final service = _productsRepository.directPurchases;
    return DirectPurchaseViewModel(
      account: account,
      productId: productId,
      product: product,
      negotiated: negotiated,
      slot: _productsRepository.purchaseJournal(account, productId),
      sessionActive: () =>
          eligibleSession() && account == _productsRepository.currentUserId,
      readProduct: () => _productsRepository.getProduct(productId),
      readContact: () => service.contact(productId, account),
      readProducer: _productsRepository.readPurchaseProducer,
      send: service.submit,
      checkReceipt: service.checkReceipt,
      readNegotiation: service.read,
    );
  }

  Future<List<CommercialNegotiation>> readChatNegotiations(
    String account,
    String chatId,
    bool Function() active,
  ) => _productsRepository.directPurchases.readChat(
    chatId, () => active() && account == _productsRepository.currentUserId,
  );

  Future<bool> hasPendingDirectPurchase(String account, String productId) async {
    try {
      return account == _productsRepository.currentUserId &&
          await _productsRepository.purchaseJournal(account, productId).read() != null &&
          account == _productsRepository.currentUserId;
    } catch (_) {
      return false;
    }
  }

  // Vincula la lectura de la pantalla a la cuenta que abrió Inventario.
  ProductInventoryHistoryViewModel inventoryHistoryFor(String productId) {
    final owner = _productsRepository.currentUserId;
    return ProductInventoryHistoryViewModel(
      readStock: () {
        _checkInventorySession(owner);
        return readInventory(productId);
      },
      readHistory: (filter, from, until, cursor) {
        _checkInventorySession(owner);
        return _productsRepository.readInventoryHistory(
          productId,
          filter,
          from,
          until,
          cursor,
        );
      },
    );
  }

  ProductInventoryViewModel inventoryFor(String productId, {String? phaseName}) {
    final owner = _productsRepository.currentUserId;
    if (owner == null) {
      throw StateError('La sesión de inventario no está activa.');
    }
    _inventorySignOuts ??= _productsRepository.inventorySignOuts.listen(
      (_) => _disposeInventoryModels(),
    );
    if (owner != _inventoryOwner) {
      _disposeInventoryModels();
      _inventoryOwner = owner;
    }
    final generation = _inventoryGeneration;
    final model = _inventoryModels.putIfAbsent(
      productId,
      () => ProductInventoryViewModel(
        productId: productId,
        journal: _productsRepository.inventoryJournal(owner, productId),
        externalEnabled: inventoryEnabled && externalSalesEnabled,
        phaseName: phaseName,
        checkHistoryV2: () async {
          _checkInventorySession(owner);
          await _productsRepository.readInventoryHistory(
            productId, InventoryHistoryFilter.all, null, null, null,
          );
        },
        readCorrectedHundredths: (originalId, active) =>
            _productsRepository.readExternalCorrections(productId, originalId, active),
        sessionActive: () =>
            generation == _inventoryGeneration &&
            owner == _productsRepository.currentUserId,
        receipt: (id, movement) {
          _checkInventorySession(owner);
          return _productsRepository.verifyInventory(id, movement);
        },
        read: (id) {
          _checkInventorySession(owner);
          return readInventory(id);
        },
        move: (id, movement) {
          _checkInventorySession(owner);
          return _productsRepository.moveInventory(id, movement);
        },
      ),
    );
    model.phaseName = phaseName;
    return model;
  }

  Future<void> refreshInventoryProducts() => _refreshLists();

  void _checkInventorySession(String? owner) {
    if (owner == null || owner != _productsRepository.currentUserId) {
      throw const InventoryException(
        'La sesión de inventario ya no está activa.',
      );
    }
  }

  void _disposeInventoryModels() {
    _inventoryGeneration++;
    for (final model in _inventoryModels.values) {
      model.dispose();
    }
    _inventoryModels.clear();
  }

  @override
  void dispose() {
    unawaited(_inventorySignOuts?.cancel());
    _disposeInventoryModels();
    super.dispose();
  }

  // Datos en memoria, mensajes y bloqueos utilizados por las pantallas del modulo.
  ProductsStatus _catalogueStatus = ProductsStatus.idle;
  List<AgriculturalProduct> _products = const [];
  List<AgriculturalCategory> _categories = const [];
  String? _errorMessage;
  String? _publicationWarning;
  bool _isSubmitting = false;
  bool _publicationRequiresReview = false;
  ProductUploadException? _lastUploadError;
  Completer<void>? _catalogueLoad;

  // Lectura del estado publico; las operaciones inferiores controlan sus actualizaciones.
  ProductsStatus get catalogueStatus => _catalogueStatus;
  List<AgriculturalProduct> get products => _products;
  List<AgriculturalCategory> get categories => _categories;
  String? get errorMessage => _errorMessage;
  String? get publicationWarning => _publicationWarning;
  bool get isSubmitting => _isSubmitting;
  bool get publicationRequiresReview => _publicationRequiresReview;
  ProductUploadException? get lastUploadError => _lastUploadError;

  /// Publica en memoria unicamente una transicion confirmada con historial por la RPC.
  Future<AgriculturalProduct?> transitionToDirectSale(
    AgriculturalProduct product, {
    required double quantity,
    required double price,
  }) => _transitionCommercialPhase(
    product,
    quantity: quantity,
    price: price,
    alternative: false,
  );

  /// Solo actualiza detalle y listas despues de confirmar el historial remoto.
  Future<AgriculturalProduct?> transitionToAlternativeChannels(
    AgriculturalProduct product, {
    required double quantity,
    required double price,
  }) => _transitionCommercialPhase(
    product,
    quantity: quantity,
    price: price,
    alternative: true,
  );

  Future<List<Map<String, dynamic>>> getOrganicRecommendations(
    int categoryId,
  ) => _productsRepository.getOrganicRecommendations(categoryId);

  Future<AgriculturalProduct?> transitionToOrganic(
    AgriculturalProduct product,
  ) async {
    if (_isSubmitting) return null;
    _isSubmitting = true;
    _errorMessage = null;
    final owner = _productsRepository.currentUserId;
    notifyListeners();
    try {
      final phaseId = await _productsRepository.transitionToOrganic(product.id);
      if (owner != _productsRepository.currentUserId) {
        throw const ProductPhaseException(
          'La sesión cambió. Actualiza tus publicaciones.',
        );
      }
      final updated = product.withOrganic(phaseId: phaseId);
      _products = _products.where((p) => p.id != product.id).toList();
      _myProducts = _myProducts
          .map((p) => p.id == product.id ? updated : p)
          .toList();
      notifyListeners();
      await _refreshLists();
      return updated;
    } on ProductPhaseException catch (error) {
      _errorMessage = error.message;
      return null;
    } catch (_) {
      _errorMessage =
          'No se pudo confirmar el cambio. Actualiza antes de reintentar.';
      return null;
    } finally {
      _isSubmitting = false;
      notifyListeners();
    }
  }

  Future<AgriculturalProduct?> _transitionCommercialPhase(
    AgriculturalProduct product, {
    required double quantity,
    required double price,
    required bool alternative,
  }) async {
    if (_isSubmitting) return null;
    _isSubmitting = true;
    _errorMessage = null;
    final owner = _productsRepository.currentUserId;
    notifyListeners();
    try {
      // No inventar una unidad para productos historicos sin clasificar.
      if (product.unit == null) {
        throw const ProductPhaseException(
          'Registra primero la unidad del producto mediante Editar.',
        );
      }
      final transition = alternative
          ? _productsRepository.transitionToAlternativeChannels
          : _productsRepository.transitionToDirectSale;
      final phaseId = await transition(
        product.id,
        quantity: quantity,
        price: price,
        unit: product.unit!,
      );
      if (_productsRepository.currentUserId != owner) {
        throw const ProductPhaseException(
          'La sesion cambio. Actualiza tus publicaciones.',
        );
      }
      final withPhase = alternative
          ? product.withAlternativeChannels
          : product.withDirectSale;
      final updated = withPhase(
        phaseId: phaseId,
        quantity: quantity,
        price: price,
      );
      _products = _products
          .map((p) => p.id == product.id ? updated : p)
          .toList();
      _myProducts = _myProducts
          .map((p) => p.id == product.id ? updated : p)
          .toList();
      notifyListeners();
      await _refreshLists();
      return updated;
    } on ProductPhaseException catch (error) {
      _errorMessage = error.message;
      return null;
    } catch (_) {
      _errorMessage = 'No se pudo confirmar el cambio. Revisa tu conexion y actualiza el producto antes de reintentar.';
      return null;
    } finally {
      _isSubmitting = false;
      notifyListeners();
    }
  }

  // La lista privada se vincula a la sesion para no mostrar publicaciones de una cuenta anterior.
  List<AgriculturalProduct> _myProducts = const [];
  ProductsStatus _myStatus = ProductsStatus.idle;
  String? _myOwnerId;
  String? _myError;
  String? _visibilityWarning;
  Completer<void>? _myLoad;
  String? _myLoadingOwner;
  List<AgriculturalProduct> get myProducts =>
      _myOwnerId == _productsRepository.currentUserId ? _myProducts : const [];
  ProductsStatus get myStatus => _myOwnerId == _productsRepository.currentUserId
      ? _myStatus
      : ProductsStatus.idle;
  String? get myError =>
      _myOwnerId == _productsRepository.currentUserId ? _myError : null;
  String? get visibilityWarning => _visibilityWarning;

  // La busqueda y los filtros no cambian los indicadores de la lista completa.
  int get myPublicationsTotal => myProducts.length;
  int get myPublicationsVisible =>
      myProducts.where((p) => p.isPublished).length;
  int get myPublicationsHidden => myPublicationsTotal - myPublicationsVisible;

  /// Carga privada con control de solicitudes simultaneas y de cambios de sesion.
  Future<void> loadMyPublications({bool force = false}) async {
    final owner = _productsRepository.currentUserId;
    if (_myLoad != null && _myLoadingOwner == owner) {
      await _myLoad!.future;
      if (force) await loadMyPublications(force: true);
      return;
    }
    if (_myOwnerId != owner) {
      _myProducts = const [];
      _myOwnerId = owner;
      _myStatus = ProductsStatus.idle;
    }
    if (!force && _myStatus == ProductsStatus.ready) return;
    final completion = Completer<void>();
    _myLoad = completion;
    _myLoadingOwner = owner;
    _myStatus = ProductsStatus.loading;
    _myError = null;
    notifyListeners();
    try {
      final rows = await _productsRepository.getMyProducts();
      if (_productsRepository.currentUserId == owner && _myOwnerId == owner) {
        _myProducts = rows;
        _myStatus = ProductsStatus.ready;
      }
    } catch (error, stackTrace) {
      if (kDebugMode) {
        // Mantiene el diagnostico sin imprimir cuerpos ni datos privados.
        ProductsRepository.debugReadError('loadMyPublications', error);
        debugPrintStack(stackTrace: stackTrace);
      }
      if (_myOwnerId == owner) {
        _myStatus = ProductsStatus.error;
        _myError =
            'No pudimos cargar tus publicaciones. Intenta actualizar de nuevo.';
      }
    } finally {
      if (identical(_myLoad, completion)) _myLoad = null;
      completion.complete();
      notifyListeners();
    }
  }

  /// Conservar la separacion entre el catalogo publico y la lista del propietario.
  Future<void> _refreshLists() async {
    await loadCatalogue(force: true);
    if (_myOwnerId != null) await loadMyPublications(force: true);
  }

  /// Registra que consulta o mapeo fallo y su traza, unicamente durante el desarrollo.
  Future<T> _catalogueOperation<T>(
    String operation,
    Future<T> Function() action,
  ) async {
    try {
      return await action();
    } catch (error, stackTrace) {
      if (kDebugMode) {
        ProductsRepository.debugReadError(operation, error);
        debugPrintStack(
          label: '[ProductsCatalogue] $operation',
          stackTrace: stackTrace,
        );
      }
      rethrow;
    }
  }

  /// Reutiliza la carga en curso y permite forzar un refresco explicito.
  Future<void> loadCatalogue({bool force = false}) async {
    if (_catalogueStatus == ProductsStatus.loading) {
      await _catalogueLoad?.future;
      if (force) await loadCatalogue(force: true);
      return;
    }
    if (!force && _catalogueStatus == ProductsStatus.ready) {
      return;
    }
    final completion = Completer<void>();
    _catalogueLoad = completion;
    _catalogueStatus = ProductsStatus.loading;
    _errorMessage = null;
    notifyListeners();
    try {
      // Productos y categorias se consultan en paralelo y se aplican si ambas cargas terminan bien.
      final results = await Future.wait([
        _catalogueOperation(
          'getPublishedProducts / productos y relaciones',
          _productsRepository.getPublishedProducts,
        ),
        _catalogueOperation(
          'getCategories / categorias_agricolas',
          _productsRepository.getCategories,
        ),
      ]);
      _products = results[0] as List<AgriculturalProduct>;
      _categories = results[1] as List<AgriculturalCategory>;
      _catalogueStatus = ProductsStatus.ready;
    } catch (error) {
      if (kDebugMode) {
        ProductsRepository.debugReadError('loadCatalogue', error);
      }
      _catalogueStatus = ProductsStatus.error;
      _errorMessage =
          'No pudimos cargar el catalogo. Intenta actualizarlo de nuevo.';
    }
    completion.complete();
    notifyListeners();
  }

  /// Publica una preventa y distingue fallos de subida, creacion incierta y guardado parcial.
  Future<bool> createPreorderProduct({
    ProductInitialPhase initialPhase = ProductInitialPhase.preorder,
    required String name,
    String? description,
    XFile? image,
    required int categoryId,
    required double quantity,
    required double price,
    ProductUnit? unit,
    DateTime? estimatedHarvestDate,
  }) async {
    // Evita doble envio y nuevos intentos cuando una escritura requiere revision manual.
    if (_isSubmitting || _publicationRequiresReview) return false;
    _publicationWarning = null;
    _lastUploadError = null;
    _isSubmitting = true;
    _errorMessage = null;
    notifyListeners();
    try {
      await _productsRepository.createPreorderProduct(
        initialPhase: initialPhase,
        name: name,
        description: description,
        image: image,
        categoryId: categoryId,
        quantity: quantity,
        price: price,
        unit: unit,
        estimatedHarvestDate: estimatedHarvestDate,
      );
      await _refreshLists();
      if (_catalogueStatus == ProductsStatus.error) {
        _publicationWarning = 'El producto se guardo, pero no se pudo actualizar el catalogo. Recarga tus publicaciones; no vuelvas a publicarla.';
      }
      return true;
    } on ProductUploadException catch (error) {
      _lastUploadError = error;
      _errorMessage = error.message;
      return false;
    } on ProductPublicationException catch (error) {
      _publicationRequiresReview = error.requiresReview;
      // El producto ya existe: devolver exito con advertencia evita que el formulario lo duplique.
      if (error.productId != null) {
        await _refreshLists();
        _publicationWarning = error.message;
        return true;
      }
      _errorMessage = error.message;
      return false;
    } catch (_) {
      _errorMessage = 'No se pudo publicar el producto. Intenta de nuevo.';
      return false;
    } finally {
      _isSubmitting = false;
      notifyListeners();
    }
  }

  /// Obtiene el detalle actualizado sin reemplazar toda la lista del catalogo.
  Future<AgriculturalProduct?> getProduct(String productId) {
    return _productsRepository.getProduct(productId);
  }

  /// Compatibilidad con llamadas anteriores: siempre es ocultacion logica, nunca borrado.
  Future<bool> deleteProduct(String productId) =>
      setVisibility(productId, false);

  /// Cambia unicamente la visibilidad y mantiene sincronizadas las dos listas.
  Future<bool> setVisibility(String productId, bool visible) async {
    if (_isSubmitting) return false;
    _isSubmitting = true;
    _errorMessage = null;
    _visibilityWarning = null;
    notifyListeners();
    try {
      await _productsRepository.setVisibility(productId, visible);
      final known = [
        ..._products,
        ...myProducts,
      ].where((p) => p.id == productId).firstOrNull;
      _products = _products.where((p) => p.id != productId).toList();
      if (visible && known != null) {
        _products = [..._products, known.withVisibility(true)];
      }
      _myProducts = _myProducts
          .map((p) => p.id == productId ? p.withVisibility(visible) : p)
          .toList();
      notifyListeners();
      await _refreshLists();
      if (_catalogueStatus == ProductsStatus.error ||
          _myStatus == ProductsStatus.error) {
        _visibilityWarning = 'El producto se actualizo, pero no se pudieron refrescar todas las listas. Intenta actualizarlas.';
      }
      return true;
    } catch (error, stackTrace) {
      if (kDebugMode) {
        debugPrint('[ProductsViewModel.setVisibility] $error');
        debugPrintStack(stackTrace: stackTrace);
      }
      _errorMessage = 'No se pudo confirmar el cambio de visibilidad. Revisa tus publicaciones antes de reintentar.';
      return false;
    } finally {
      _isSubmitting = false;
      notifyListeners();
    }
  }

  /// Aplica la cantidad confirmada localmente aunque falle el refresco posterior.
  Future<bool> updateQuantity(
    String productId,
    double quantity, {
    ProductUnit? unit,
  }) async {
    if (_isSubmitting) return false;
    _isSubmitting = true;
    _errorMessage = null;
    notifyListeners();
    try {
      await _productsRepository.updateQuantity(productId, quantity, unit: unit);
      _products = _products
          .map(
            (product) => product.id == productId
                ? product.withQuantity(quantity, unit: unit)
                : product,
          )
          .toList();
      notifyListeners();
      await _refreshLists();
      return true;
    } on ProductEditException catch (error) {
      _errorMessage = error.message;
      return false;
    } catch (_) {
      _errorMessage = 'No se pudo actualizar la cantidad. Intenta nuevamente.';
      return false;
    } finally {
      _isSubmitting = false;
      notifyListeners();
    }
  }

  /// Guarda cambios completos y vuelve a consultar el catalogo para mostrar datos actuales.
  Future<bool> updateProduct({
    required String productId,
    required String name,
    String? description,
    required int categoryId,
    required double? quantity,
    required double price,
    ProductUnit? unit,
    required bool isPublished,
    DateTime? harvest,
    XFile? image,
  }) async {
    if (_isSubmitting) return false;
    _isSubmitting = true;
    _lastUploadError = null;
    _errorMessage = null;
    notifyListeners();
    try {
      await _productsRepository.updateProduct(
        productId: productId,
        name: name,
        description: description,
        categoryId: categoryId,
        quantity: quantity,
        price: price,
        unit: unit,
        isPublished: isPublished,
        harvest: harvest,
        image: image,
      );
      await _refreshLists();
      return true;
    } on ProductEditException catch (error) {
      await _refreshLists();
      _errorMessage = error.message;
      return false;
    } on ProductUploadException catch (error) {
      _lastUploadError = error;
      _errorMessage = error.message;
      return false;
    } catch (error, stackTrace) {
      // El diagnostico real ayuda a revisar permisos o conectividad sin mostrar datos internos.
      if (kDebugMode) {
        debugPrint('[ProductsViewModel.updateProduct] $error');
        debugPrintStack(stackTrace: stackTrace);
      }
      _errorMessage = 'No se pudo confirmar la actualizacion. Revisa la publicacion antes de reintentar.';
      return false;
    } finally {
      _isSubmitting = false;
      notifyListeners();
    }
  }

  Future<bool> permanentlyDeleteProduct(String productId, String name) async {
    if (_isSubmitting) return false;
    _isSubmitting = true;
    _errorMessage = null;
    notifyListeners();
    try {
      await _productsRepository.permanentlyDeleteProduct(productId, name);
      _products = _products.where((p) => p.id != productId).toList();
      _myProducts = _myProducts.where((p) => p.id != productId).toList();
      await _refreshLists();
      return true;
    } on ProductPermanentDeleteException catch (error) {
      _errorMessage = error.message;
      return false;
    } catch (_) {
      _errorMessage = 'No se pudo confirmar la eliminacion. Revisa tu conexion y la publicacion. Puedes utilizar «Ocultar producto».';
      return false;
    } finally {
      _isSubmitting = false;
      notifyListeners();
    }
  }
}
