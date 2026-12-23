import '../../../../core/network/marketplace_revision.dart';
import 'catalogue_paging_viewmodel.dart';
// Estado compartido del modulo: catalogo, publicaciones y edicion de productos.

import '../../data/models/product_initial_phase.dart';

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';

import '../../data/models/agricultural_category.dart';
import '../../data/models/agricultural_product.dart';
import '../../data/models/product_name_suggestion.dart';
import '../../data/models/product_unit.dart';
import '../../data/models/product_inventory.dart';
import '../../data/models/publication_summary.dart';
import '../../data/models/product_inventory_history.dart';
import '../../data/models/direct_purchase.dart';
import '../../data/models/organic_offer.dart';
import '../../data/repositories/organic_offers_repository.dart';
import '../../data/services/product_inventory_service.dart';
import 'organic_offers_viewmodel.dart';
import 'product_inventory_viewmodel.dart';
import 'product_inventory_history_viewmodel.dart';
import 'direct_purchase_viewmodel.dart';
import '../../data/repositories/products_repository.dart';
import '../../data/models/preorder_policy.dart';
import '../../data/models/commercial_period_preview.dart';
import '../../data/models/commercial_guidance.dart';
import '../../data/services/product_storage_service.dart';
import '../../data/services/product_service.dart';

/// Estados que el catalogo traduce en carga, resultados, vacio o error.
enum ProductsStatus { idle, loading, ready, error }

/// Coordina el repositorio y notifica a las vistas sin realizar consultas desde los widgets.
class ProductsViewModel extends ChangeNotifier {
  ProductsViewModel({
    required this._productsRepository,
    bool? organicEnabled,
    OrganicOffersRepository? organicOffersRepository,
  }) : _organicEnabled = organicEnabled ?? organicOffersEnabled,
       _organicOffersRepositoryOverride = organicOffersRepository;

  static const _listTimeout = Duration(seconds: 12);
  final ProductsRepository _productsRepository;
  final bool _organicEnabled;
  final OrganicOffersRepository? _organicOffersRepositoryOverride;

  OrganicOffersRepository get organicOffersRepository =>
      _organicOffersRepositoryOverride ?? _productsRepository.organicOffers;

  bool get organicEnabled => _organicEnabled;

  Future<PreorderPolicy> preorderPolicy() =>
      _productsRepository.preorderPolicy();

  Future<CommercialGuidance?> commercialGuidance(String productId) =>
      _productsRepository.commercialGuidance(productId);
  Future<CommercialGuidance> requestCommercialGuidance(String productId) =>
      _productsRepository.requestCommercialGuidance(productId);

  Future<CommercialPeriodPreview?> previewCommercialPeriod(
    int categoryId, {
    int? referenceId,
  }) => _productsRepository.previewCommercialPeriod(
    categoryId,
    referenceId: referenceId,
  );

  OrganicOfferDetailViewModel createOrganicDetailViewModel(
    AgriculturalProduct product, {
    bool? enabledOverride,
  }) {
    final repo = organicOffersRepository;
    return OrganicOfferDetailViewModel(
      repository: repo,
      productId: product.id,
      ownerId: product.producerId,
      currentUserId: () => _productsRepository.currentUserId,
      enabledOverride: enabledOverride ?? _organicEnabled,
      onConfirmed: updateMyOrganicAvailability,
    );
  }

  OrganicCatalogViewModel createOrganicCatalogViewModel({
    bool? enabledOverride,
  }) {
    final repo = organicOffersRepository;
    return OrganicCatalogViewModel(
      repository: repo,
      currentUserId: () => _productsRepository.currentUserId,
      enabledOverride: enabledOverride ?? _organicEnabled,
    );
  }

  // Conserva los modelos activos y retira su acceso al cerrar sesión.
  final _inventoryModels =
      <String, (ProductInventoryViewModel, AgriculturalProduct)>{};
  String? _inventoryOwner;
  StreamSubscription<void>? _inventorySignOuts;
  int _inventoryGeneration = 0;

  Future<ProductInventory> readInventory(String productId) =>
      _productsRepository.readInventory(productId);

  Future<DateTime?> readPublicRealHarvestDate(String productId) =>
      _productsRepository.readPublicRealHarvestDate(productId);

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
      enabled: false,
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
    chatId,
    () => active() && account == _productsRepository.currentUserId,
  );

  // No declarar libre el diario si su lectura falló o cambió la cuenta.
  Future<bool> hasPendingDirectPurchase(
    String account,
    String productId,
  ) async {
    if (account != _productsRepository.currentUserId) {
      throw StateError('La sesión comercial cambió.');
    }
    final saved = await _productsRepository
        .purchaseJournal(account, productId)
        .read();
    if (account != _productsRepository.currentUserId) {
      throw StateError('La sesión comercial cambió.');
    }
    return saved != null;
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

  ProductInventoryViewModel inventoryFor(AgriculturalProduct product) {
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
    final productId = product.id;
    final generation = _inventoryGeneration;
    final model =
        _inventoryModels[productId]?.$1 ??
        ProductInventoryViewModel(
          productId: productId,
          journal: _productsRepository.inventoryJournal(owner, productId),
          writesEnabled: inventoryEnabled,
          externalEnabled: inventoryEnabled && externalSalesEnabled,
          phaseName: product.phaseName,
          checkHistoryV2: () async {
            _checkInventorySession(owner);
            await _productsRepository.readInventoryHistory(
              productId,
              InventoryHistoryFilter.externalSales,
              null,
              null,
              null,
            );
          },
          readCorrectedHundredths: (originalId, active) => _productsRepository
              .readExternalCorrections(productId, originalId, active),
          sessionActive: () =>
              generation == _inventoryGeneration &&
              owner == _productsRepository.currentUserId,
          receipt: (id, movement) {
            _checkInventorySession(owner);
            return _productsRepository.verifyInventory(id, movement);
          },
          read: (id) {
            _checkInventorySession(owner);
            return _productsRepository.readPublicationInventory(
              _inventoryModels[id]?.$2 ?? product,
            );
          },
          move: (id, movement) {
            _checkInventorySession(owner);
            return _productsRepository.moveInventory(id, movement);
          },
        );
    model.phaseName = product.phaseName;
    _inventoryModels[productId] = (model, product);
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
    for (final (model, _) in _inventoryModels.values) {
      model.dispose();
    }
    _inventoryModels.clear();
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
  String? _lastCreatedProductId;
  Completer<void>? _catalogueLoad;
  Future<void>? _categoryLoad;
  String? categoryError;
  bool get categoriesLoading => _categoryLoad != null;
  String? _catalogueOwner;
  DateTime? _catalogueAt;
  int _catalogueRevision = MarketplaceRevision.value;
  bool _disposed = false;

  CataloguePagingViewModel createCataloguePager({List<String>? productIds}) =>
      CataloguePagingViewModel(
        _productsRepository,
        productIds: productIds,
        seed:
            _catalogueStatus == ProductsStatus.ready &&
                _catalogueOwner == _productsRepository.currentUserId &&
                _catalogueRevision == MarketplaceRevision.value &&
                _catalogueAt != null &&
                DateTime.now().difference(_catalogueAt!) <
                    const Duration(seconds: 30)
            ? _products
            : null,
      );

  Future<void> loadCategories({bool force = false}) {
    if (_categoryLoad != null) return _categoryLoad!;
    if (force) _productsRepository.invalidateCategories();
    final owner = _productsRepository.currentUserId,
        revision = MarketplaceRevision.references;
    return _categoryLoad = (() async {
      try {
        final result = await _catalogueOperation(
          'getCategories / categorias_agricolas',
          _productsRepository.getCategories,
        ).timeout(_listTimeout);
        if (_disposed ||
            owner != _productsRepository.currentUserId ||
            revision != MarketplaceRevision.references) {
          return;
        }
        final same =
            _categories.length == result.length &&
            List.generate(
              result.length,
              (i) =>
                  _categories[i].id == result[i].id &&
                  _categories[i].name == result[i].name,
            ).every((v) => v);
        if (!same) _categories = List.unmodifiable(result);
        categoryError = null;
      } catch (_) {
        if (!_disposed && owner == _productsRepository.currentUserId) {
          categoryError = 'No se pudieron actualizar las categorias.';
        }
      } finally {
        _categoryLoad = null;
        if (!_disposed) notifyListeners();
      }
    })();
  }

  final _suggestionCache =
      <String, ({DateTime at, List<ProductNameSuggestion> options})>{};
  Timer? _suggestionDebounce;
  Completer<List<ProductNameSuggestion>>? _pendingSuggestions;
  String? _pendingSuggestionQuery;
  String? _suggestionOwner;
  int _suggestionReferenceRevision = MarketplaceRevision.references;

  // Lectura del estado publico; las operaciones inferiores controlan sus actualizaciones.
  ProductsStatus get catalogueStatus => _catalogueStatus;
  List<AgriculturalProduct> get products =>
      _catalogueOwner == _productsRepository.currentUserId &&
          _catalogueRevision == MarketplaceRevision.value
      ? _products
      : const [];
  List<AgriculturalCategory> get categories => _categories;

  /// Consulta referencias y alias aprobados sin alterar el autocompletado activo.
  Future<List<ProductNameSuggestion>> findRecognitionMatches(String name) =>
      _productsRepository
          .searchProductNames(ProductNameSuggestion.normalizeQuery(name))
          .timeout(const Duration(seconds: 4));
  String? get errorMessage => _errorMessage;
  String? get publicationWarning => _publicationWarning;
  bool get isSubmitting => _isSubmitting;
  bool get publicationRequiresReview => _publicationRequiresReview;
  ProductUploadException? get lastUploadError => _lastUploadError;
  String? get lastCreatedProductId => _lastCreatedProductId;

  /// Agrupa escritura rápida y conserva por unos minutos solo respuestas validadas.
  Future<List<ProductNameSuggestion>> searchProductNames(String input) {
    final query = ProductNameSuggestion.normalizeQuery(input);
    final owner = _productsRepository.currentUserId;
    if (owner != _suggestionOwner ||
        _suggestionReferenceRevision != MarketplaceRevision.references) {
      _suggestionReferenceRevision = MarketplaceRevision.references;
      _cancelSuggestionSearch();
      _suggestionCache.clear();
      _suggestionOwner = owner;
    }
    if (query == _pendingSuggestionQuery && _pendingSuggestions != null) {
      return _pendingSuggestions!.future;
    }
    _cancelSuggestionSearch();

    if (owner == null || query.length < 3) return Future.value(const []);

    final cached = _suggestionCache[query];
    if (cached != null &&
        DateTime.now().difference(cached.at) < const Duration(minutes: 1)) {
      return Future.value(cached.options);
    }

    final request = Completer<List<ProductNameSuggestion>>();
    _pendingSuggestionQuery = query;
    _pendingSuggestions = request;
    _suggestionDebounce = Timer(const Duration(milliseconds: 400), () async {
      List<ProductNameSuggestion> results;
      try {
        results = await _productsRepository
            .searchProductNames(query)
            .timeout(const Duration(seconds: 4));
        if (_pendingSuggestions != request) return;
        _suggestionCache.remove(query);
        _suggestionCache[query] = (at: DateTime.now(), options: results);
        if (_suggestionCache.length > 24) {
          _suggestionCache.remove(_suggestionCache.keys.first);
        }
      } on Exception {
        if (_pendingSuggestions != request) return;
        results = cached != null
            ? cached.options
            : _suggestionCache.values
                  .expand((entry) => entry.options)
                  .where(
                    (option) =>
                        ProductNameSuggestion.normalizeQuery(option.name)
                            .contains(query),
                  )
                  .fold<List<ProductNameSuggestion>>([], (list, option) {
                    if (!list.any((item) => item.name == option.name))
                      list.add(option);
                    return list;
                  })
                  .take(6)
                  .toList();
      }
      _pendingSuggestions = null;
      _pendingSuggestionQuery = null;
      request.complete(results);
    });
    return request.future;
  }

  void _cancelSuggestionSearch() {
    _suggestionDebounce?.cancel();
    _pendingSuggestions?.complete(const []);
    _pendingSuggestions = null;
    _pendingSuggestionQuery = null;
  }

  @override
  void dispose() {
    _disposed = true;
    _cancelSuggestionSearch();
    unawaited(_inventorySignOuts?.cancel());
    _disposeInventoryModels();
    super.dispose();
  }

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
  Map<String, PublicationSummary> _myPublicationSummaries = const {};
  Map<String, OrganicAvailability> _myOrganicAvailabilities = const {};
  bool _mySummariesLoading = false;
  ProductsStatus _myStatus = ProductsStatus.idle;
  String? _myOwnerId;
  String? _myError;
  String? _visibilityWarning;
  Completer<void>? _myLoad;
  DateTime? _myLoadedAt;
  int _myRevision = MarketplaceRevision.value;
  int? _myLoadingRevision;
  String? _myLoadingOwner;
  List<AgriculturalProduct> get myProducts =>
      _myOwnerId == _productsRepository.currentUserId &&
          _myRevision == MarketplaceRevision.value
      ? _myProducts
      : const [];
  Map<String, PublicationSummary> get myPublicationSummaries =>
      _myOwnerId == _productsRepository.currentUserId &&
          _myRevision == MarketplaceRevision.value
      ? _myPublicationSummaries
      : const {};
  Map<String, OrganicAvailability> get myOrganicAvailabilities =>
      _myOwnerId == _productsRepository.currentUserId &&
          _myRevision == MarketplaceRevision.value
      ? _myOrganicAvailabilities
      : const {};

  void updateMyOrganicAvailability(OrganicAvailability updated) {
    final owner = _productsRepository.currentUserId;
    if (owner == null || owner != _myOwnerId) return;
    _myOrganicAvailabilities = Map.unmodifiable({
      ..._myOrganicAvailabilities,
      updated.productId: updated,
    });
    if (!_disposed) notifyListeners();
  }

  bool get mySummariesLoading =>
      _myOwnerId == _productsRepository.currentUserId &&
      _myRevision == MarketplaceRevision.value &&
      _mySummariesLoading;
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
    final revision = MarketplaceRevision.value;
    if (_myLoad != null &&
        _myLoadingOwner == owner &&
        _myLoadingRevision == revision) {
      await _myLoad!.future;
      if (!_disposed &&
          _productsRepository.currentUserId == owner &&
          (force ||
              (_myStatus == ProductsStatus.idle &&
                  _myRevision != MarketplaceRevision.value))) {
        await loadMyPublications(force: force);
      }
      return;
    }
    if (_myOwnerId != owner) {
      _myProducts = const [];
      _myOrganicAvailabilities = const {};
      _myOwnerId = owner;
      _myStatus = ProductsStatus.idle;
    }
    if (!force &&
        _myStatus == ProductsStatus.ready &&
        _myRevision == MarketplaceRevision.value &&
        _myLoadedAt != null &&
        DateTime.now().difference(_myLoadedAt!) < const Duration(seconds: 30)) {
      return;
    }
    final completion = Completer<void>();
    _myLoad = completion;
    _myLoadingOwner = owner;
    _myLoadingRevision = revision;
    _myPublicationSummaries = const {};
    _myOrganicAvailabilities = const {};
    _mySummariesLoading = false;
    _myStatus = ProductsStatus.loading;
    _myError = null;
    notifyListeners();
    try {
      final rows = await _productsRepository.getMyProducts().timeout(
        _listTimeout,
      );
      if (!_disposed &&
          identical(_myLoad, completion) &&
          _productsRepository.currentUserId == owner &&
          _myOwnerId == owner &&
          revision == MarketplaceRevision.value) {
        _myProducts = rows;
        _myLoadedAt = DateTime.now();
        _myRevision = MarketplaceRevision.value;
        _myStatus = ProductsStatus.ready;
        if (owner != null &&
            rows.any(
              (product) =>
                  product.isDirectSale ||
                  product.isAlternativeChannels ||
                  product.isOrganic,
            )) {
          // Las tarjetas aparecen de inmediato; el resumen tiene su propia carga.
          _mySummariesLoading = true;
          notifyListeners();
          try {
            final summaries = await _productsRepository
                .getMyPublicationSummaries(owner, rows)
                .timeout(_listTimeout);
            if (!_disposed &&
                identical(_myLoad, completion) &&
                _productsRepository.currentUserId == owner &&
                revision == MarketplaceRevision.value) {
              _myPublicationSummaries = Map.unmodifiable(summaries);
            }
          } catch (error) {
            ProductsRepository.debugReadError(
              'loadMyPublicationSummaries',
              error,
            );
          }
          if (_organicEnabled) {
            final organicProducts = rows
                .where((p) => p.isOrganic && p.producerId == owner)
                .toList();
            if (organicProducts.isNotEmpty) {
              final availabilities = <String, OrganicAvailability>{};
              for (final organic in organicProducts) {
                if (_disposed ||
                    !identical(_myLoad, completion) ||
                    _productsRepository.currentUserId != owner ||
                    revision != MarketplaceRevision.value) {
                  break;
                }
                try {
                  final status = await organicOffersRepository
                      .readMyAvailability(organic.id)
                      .timeout(_listTimeout);
                  if (status != null) availabilities[organic.id] = status;
                } on OrganicOfferException catch (error) {
                  if (error.isUnavailable) break;
                } catch (error) {
                  ProductsRepository.debugReadError(
                    'readMyOrganicAvailability',
                    error,
                  );
                }
              }
              if (!_disposed &&
                  identical(_myLoad, completion) &&
                  _productsRepository.currentUserId == owner &&
                  revision == MarketplaceRevision.value &&
                  availabilities.isNotEmpty) {
                _myOrganicAvailabilities = Map.unmodifiable(availabilities);
              }
            }
          }
        }
      } else if (!_disposed &&
          identical(_myLoad, completion) &&
          _myOwnerId == owner) {
        _myStatus = ProductsStatus.idle;
        _myLoadedAt = null;
      }
    } catch (error, stackTrace) {
      if (kDebugMode) {
        // Mantiene el diagnostico sin imprimir cuerpos ni datos privados.
        ProductsRepository.debugReadError('loadMyPublications', error);
        debugPrintStack(stackTrace: stackTrace);
      }
      if (!_disposed && identical(_myLoad, completion) && _myOwnerId == owner) {
        _myStatus = ProductsStatus.error;
        _myError =
            'No pudimos cargar tus publicaciones. Intenta actualizar de nuevo.';
      }
    } finally {
      if (identical(_myLoad, completion)) {
        _myLoad = null;
        _mySummariesLoading = false;
      }
      completion.complete();
      if (!_disposed) notifyListeners();
    }
  }

  /// Conservar la separacion entre el catalogo publico y la lista del propietario.
  Future<void> _refreshLists() async {
    MarketplaceRevision.invalidate();
    await _catalogueLoad?.future;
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
  Future<void> loadCatalogue({bool force = false, Duration? timeout}) async {
    if (_disposed) return;
    if (_catalogueLoad != null) {
      if (_catalogueOwner == _productsRepository.currentUserId) {
        await _catalogueLoad!.future;
        if (!_disposed &&
            _catalogueStatus == ProductsStatus.idle &&
            _catalogueRevision != MarketplaceRevision.value) {
          await loadCatalogue(force: force, timeout: timeout);
        }
        return;
      }
      await _catalogueLoad!.future;
      if (!_disposed) await loadCatalogue(force: true, timeout: timeout);
      return;
    }
    final owner = _productsRepository.currentUserId;
    if (!force &&
        _catalogueStatus == ProductsStatus.ready &&
        _catalogueOwner == owner &&
        _catalogueRevision == MarketplaceRevision.value &&
        _catalogueAt != null &&
        DateTime.now().difference(_catalogueAt!) <
            const Duration(seconds: 30)) {
      return;
    }
    final completion = Completer<void>();
    _catalogueLoad = completion;
    final revision = MarketplaceRevision.value;
    if (_catalogueOwner != owner) _products = const [];
    _catalogueOwner = owner;
    _catalogueStatus = ProductsStatus.loading;
    _errorMessage = null;
    notifyListeners();
    unawaited(loadCategories(force: force));
    try {
      final result = await _catalogueOperation(
        'getPublishedProducts / productos y relaciones',
        _productsRepository.getPublishedProducts,
      ).timeout(timeout ?? _listTimeout);
      if (!_disposed &&
          owner == _productsRepository.currentUserId &&
          revision == MarketplaceRevision.value) {
        _products = List.unmodifiable(result);
        _catalogueStatus = ProductsStatus.ready;
        _catalogueAt = DateTime.now();
        _catalogueRevision = revision;
      } else if (!_disposed) {
        _catalogueStatus = ProductsStatus.idle;
      }
    } catch (_) {
      if (!_disposed && owner == _productsRepository.currentUserId) {
        // Conservar el resultado confirmado localmente si falla solo la relectura.
        _catalogueAt = null;
        _catalogueStatus = ProductsStatus.error;
        _errorMessage =
            'No pudimos cargar el catalogo. Intenta actualizarlo de nuevo.';
      }
    } finally {
      if (!_disposed) notifyListeners();
      _catalogueLoad = null;
      completion.complete();
    }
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
    int? commercialReferenceId,
  }) async {
    // Evita doble envio y nuevos intentos cuando una escritura requiere revision manual.
    if (_isSubmitting || _publicationRequiresReview) return false;
    _publicationWarning = null;
    _lastUploadError = null;
    _lastCreatedProductId = null;
    _isSubmitting = true;
    _errorMessage = null;
    notifyListeners();
    try {
      final productId = await _productsRepository.createPreorderProduct(
        initialPhase: initialPhase,
        name: name,
        description: description,
        image: image,
        categoryId: categoryId,
        quantity: quantity,
        price: price,
        unit: unit,
        estimatedHarvestDate: estimatedHarvestDate,
        commercialReferenceId: commercialReferenceId,
      );
      _lastCreatedProductId = productId;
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
        _lastCreatedProductId = error.productId;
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

  Future<AgriculturalProduct?> getPublishedProduct(String productId) =>
      _productsRepository.getPublishedProduct(productId);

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
      final owner = _productsRepository.currentUserId;
      final previous = products.where((p) => p.id == productId).firstOrNull;
      await _productsRepository.updateQuantity(productId, quantity, unit: unit);
      final expectedRevision = MarketplaceRevision.value + 1;
      await _refreshLists();
      // Si falla la lectura, se conserva únicamente la ficha con saldo confirmado.
      if (!_disposed &&
          previous != null &&
          owner == _productsRepository.currentUserId &&
          _catalogueStatus == ProductsStatus.error &&
          MarketplaceRevision.value == expectedRevision) {
        _products = [previous.withQuantity(quantity, unit: unit)];
        _catalogueRevision = expectedRevision;
      }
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
