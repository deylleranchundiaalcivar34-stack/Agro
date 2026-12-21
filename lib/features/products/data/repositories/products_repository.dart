import '../services/local_catalogue_cache.dart';

import 'dart:async';

import '../../../../core/network/marketplace_revision.dart';
// Acceso a datos del catalogo y coordinacion del alta de preventas con fotografia.

import '../models/product_initial_phase.dart';
import '../models/product_phase.dart';
import '../models/preorder_policy.dart';
import '../models/commercial_period_preview.dart';
import '../models/commercial_guidance.dart';
import '../models/product_inventory.dart';
import '../models/product_inventory_history.dart';
import '../services/product_inventory_service.dart';
import '../services/organic_offers_service.dart';
import 'organic_offers_repository.dart';
import '../services/direct_purchase_service.dart';
import '../services/direct_purchase_slot.dart';
import '../services/direct_purchase_pending_platform.dart'
    if (dart.library.io) '../services/direct_purchase_pending_native.dart';
import '../../../profile/data/repositories/public_contact_profile_repository.dart';
import '../services/inventory_pending_slot.dart';
import '../services/inventory_pending_platform.dart'
    if (dart.library.io) '../services/inventory_pending_native.dart';

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/network/supabase_service.dart';
import '../models/agricultural_category.dart';
import '../models/agricultural_product.dart';
import '../models/product_name_suggestion.dart';
import '../models/product_quantity.dart';
import '../models/product_unit.dart';
import '../models/publication_summary.dart';
import '../models/product_result_filter.dart';

import 'package:image_picker/image_picker.dart';

import '../services/product_storage_service.dart';
import '../services/product_service.dart';
import '../../../auth/data/repositories/profile_repository.dart';

/// Distingue errores de validacion, creacion incierta y guardado parcial de fotografias.
class ProductPublicationException implements Exception {
  const ProductPublicationException(
    this.message, {
    this.productId,
    this.requiresReview = false,
  });
  final String message;
  // Un ID conocido indica que el producto ya se creo; requiresReview bloquea reintentos inciertos.
  final String? productId;
  final bool requiresReview;
}

/// Fuente de datos para el catalogo y las publicaciones del marketplace.
/// Las vistas delegan sus operaciones; no consultan Supabase directamente.
class ProductsRepository {
  ProductsRepository({
    required this._supabaseService,
    ProductStorageService? storageService,
  }) : _storageService = storageService ?? ProductStorageService();

  final SupabaseService _supabaseService;
  final ProductStorageService _storageService;
  String? get currentUserId => _supabaseService.currentUser?.id;

  // Las operaciones de inventario usan únicamente el contrato RPC.
  late final _inventory = ProductInventoryService(_supabaseService);

  // La negociación solo reutiliza conversaciones autorizadas; su diario es independiente.
  late final directPurchases = DirectPurchaseService(_supabaseService);

  // Las ofertas orgánicas operan exclusivamente mediante las RPC de ORG-03 cuando el flag está activo.
  late final organicOffers = OrganicOffersRepository(
    supabaseService: _supabaseService,
    service: OrganicOffersService(_supabaseService),
  );

  DirectPurchaseSlot purchaseJournal(String account, String productId) =>
      directPurchaseSlot(account, productId);

  Future<String?> readPurchaseProducer(String producerId) async {
    try {
      final profiles = await PublicContactProfileRepository(
        supabaseService: _supabaseService,
      ).getMany([producerId]);
      return profiles[producerId]?.displayName;
    } catch (_) {
      return null;
    }
  }

  Future<ProductInventory> readInventory(String productId) =>
      _inventory.read(productId);

  /// Completa el saldo reservado con la misma lectura autorizada de HAB-03.1.
  Future<ProductInventory> readPublicationInventory(
    AgriculturalProduct product,
  ) async {
    final account = currentUserId;
    final stock = await readInventory(product.id);
    if (account == null ||
        account != product.producerId ||
        !stock.incorporated ||
        stock.organicQuantity != null ||
        stock.reserved != null) {
      return stock;
    }
    try {
      final summaries = await getMyPublicationSummaries(account, [
        product,
      ]).timeout(const Duration(seconds: 5));
      final summary = summaries[product.id];
      if (summary != null &&
          summary.unit == stock.unit &&
          (summary.available == null || summary.available == stock.quantity)) {
        return stock.withReserved(summary.reserved);
      }
    } catch (error) {
      debugReadError('saldo reservado de la publicación', error);
    }
    // El saldo libre conserva su lectura aunque el reservado sea desconocido.
    return stock;
  }

  // Consulta paginada del mismo libro que alimenta el saldo.
  Future<InventoryHistoryPage> readInventoryHistory(
    String productId,
    InventoryHistoryFilter filter,
    DateTime? from,
    DateTime? until,
    String? cursor,
  ) => _inventory.history(productId, filter, from, until, cursor);

  // Lee todas las páginas autorizadas de correcciones para comprobar el límite mostrado.
  Future<int> readExternalCorrections(
    String productId,
    String originalId,
    bool Function() active,
  ) => _inventory.correctedHundredths(productId, originalId, active);

  Future<void> moveInventory(String productId, InventoryMovement movement) =>
      _inventory.move(productId, movement);

  // Separar el diario de la sesión y usar la misma RPC de recibos en cada ruta.
  InventoryPendingSlot inventoryJournal(String account, String productId) =>
      inventoryPendingSlot(account, productId);

  Future<InventoryReceipt> verifyInventory(
    String productId,
    InventoryMovement movement,
  ) => _inventory.verify(productId, movement);

  Stream<AuthState> get inventorySignOuts => _supabaseService.authStateChanges
      .where((state) => state.event == AuthChangeEvent.signedOut);

  /// Delega la transicion en el mismo servicio, sin duplicar escrituras ni historial.
  Future<int> transitionToDirectSale(
    String productId, {
    required double quantity,
    required double price,
    required ProductUnit unit,
  }) => ProductService(supabaseService: _supabaseService)
      .transitionToDirectSale(
        productId,
        quantity: quantity,
        price: price,
        unit: unit,
      );

  /// La segunda transicion tambien se confirma exclusivamente mediante su RPC.
  Future<int> transitionToAlternativeChannels(
    String productId, {
    required double quantity,
    required double price,
    required ProductUnit unit,
  }) => ProductService(supabaseService: _supabaseService)
      .transitionToAlternativeChannels(
        productId,
        quantity: quantity,
        price: price,
        unit: unit,
      );

  Future<int> transitionToOrganic(String productId) =>
      ProductService(supabaseService: _supabaseService)
          .transitionToOrganic(productId);

  Future<List<Map<String, dynamic>>> getOrganicRecommendations(
    int categoryId,
  ) async {
    final rows = await _supabaseService.client
        .from('alternativas_aprovechamiento')
        .select('titulo_recomendacion, descripcion_proceso, id_categoria')
        .or('id_categoria.eq.$categoryId,id_categoria.is.null')
        .order('titulo_recomendacion');
    final recommendations = List<Map<String, dynamic>>.from(rows);
    final specific = recommendations
        .where((row) => row['id_categoria'] == categoryId)
        .toList();
    if (specific.isNotEmpty) return specific;
    // Una recomendación general sólo sirve de respaldo si no hay específicas.
    return recommendations
        .where((row) => row['id_categoria'] == null)
        .take(1)
        .toList();
  }

  /// Lista privada del productor: no filtrar estado para incluir visibles y ocultos.
  Future<List<AgriculturalProduct>> getMyProducts() async {
    final userId = _requireUserId();
    final profile = await _readOperation(
      'getMyProducts / perfil y rol',
      () =>
          ProfileRepository(supabaseService: _supabaseService)
              .getCurrentProfile(),
    );
    // Esta ampliación se limita a la lectura propia, filtrada por el UID y RLS.
    if (profile == null ||
        profile.id != userId ||
        (profile.role != 'producer' && profile.role != 'admin')) {
      throw const ProductEditException('Esta seccion es para productores.');
    }
    // Identifica la lectura privada sin registrar el identificador del propietario.
    return _readOperation('getMyProducts / productos y relaciones', () async {
      final rows = await _withOptionalUnit(
        (select) async => await _supabaseService.client
            .from('productos')
            .select(select)
            .eq('id_productor', userId)
            .order('created_at', ascending: false),
      );
      return rows.map((row) => AgriculturalProduct.fromMap(row)).toList();
    });
  }

  // Lee el resumen privado en lotes acotados. Solo la ausencia de la RPC
  // permite recurrir a las lecturas de pedidos ya expuestas por PED-01.
  Future<Map<String, PublicationSummary>> getMyPublicationSummaries(
    String account,
    List<AgriculturalProduct> products,
  ) async {
    const pageSize = 50;
    final candidates = [
      for (final product in products)
        if (product.producerId == account &&
            (product.isDirectSale ||
                product.isAlternativeChannels ||
                product.isOrganic))
          product,
    ];
    final summaries = <String, PublicationSummary>{};
    var hasBatchRpc = true;
    for (var start = 0; start < candidates.length; start += pageSize) {
      if (currentUserId != account) return const {};
      final page = candidates.skip(start).take(pageSize);
      final ownProducts = {for (final product in page) product.id: product};
      try {
        if (hasBatchRpc) {
          try {
            final rows = await _supabaseService.client.rpc(
              'agro_resumir_mis_publicaciones',
              params: {'p_productos': ownProducts.keys.toList()},
            ) as List;
            for (final row in rows.whereType<Map<String, dynamic>>()) {
              final product = ownProducts[row['id_producto']];
              if (product != null &&
                  row['id_fase_actual'] == product.phaseId &&
                  row['id_productor'] == account) {
                summaries[product.id] = PublicationSummary.fromMap(row);
              }
            }
            continue;
          } on PostgrestException catch (error) {
            final (code, _) = _postgrestFields(error);
            if (code != 'PGRST202' && code != '42883') rethrow;
            hasBatchRpc = false;
          }
        }
        if (currentUserId != account) return const {};
        summaries.addAll(await _readLegacyPublicationOrders(account, page));
      } catch (error) {
        // La lista sigue disponible aunque este lote no tenga resumen.
        debugReadError('resumen de mis publicaciones', error);
      }
    }
    return currentUserId == account ? summaries : const {};
  }

  // PED-01 conserva la cantidad inicial hasta entrar en conciliación de una
  // cancelación. En ese estado, el remanente solo se conoce desde el libro.
  Future<Map<String, PublicationSummary>> _readLegacyPublicationOrders(
    String account,
    Iterable<AgriculturalProduct> products,
  ) async {
    final commercial = {
      for (final product in products)
        if (product.isDirectSale || product.isAlternativeChannels)
          product.id: product,
    };
    if (commercial.isEmpty) return const {};
    const activeStates = [
      'confirmado',
      'en_preparacion',
      'en_entrega',
      'con_incidencia',
      'cancelacion_solicitada',
    ];
    final response = await _supabaseService.client
        .from('detalles_pedido')
        .select(
          'id_producto,cantidad_solicitada,unidad_pactada,'
          'pedidos!inner(id_pedido,id_productor,id_negociacion,estado_pedido)',
        )
        .inFilter('id_producto', commercial.keys.toList())
        .eq('pedidos.id_productor', account)
        .not('pedidos.id_negociacion', 'is', null)
        .inFilter('pedidos.estado_pedido', activeStates)
        .limit(1000)
        .count(CountOption.exact);
    if (response.count != response.data.length) return const {};

    final active = {for (final id in commercial.keys) id: <String, double?>{}};
    for (final row in response.data) {
      final product = commercial[row['id_producto']];
      final order = row['pedidos'];
      if (product == null || order is! Map || order['id_pedido'] is! String) {
        return const {};
      }
      if (order['id_productor'] != account ||
          order['id_negociacion'] is! String ||
          !activeStates.contains(order['estado_pedido'])) {
        return const {};
      }
      final unit = ProductUnit.fromValue(row['unidad_pactada']);
      final quantity = PublicationSummary.quantity(row['cantidad_solicitada']);
      final amount =
          unit != null &&
              unit == product.unit &&
              order['estado_pedido'] != 'cancelacion_solicitada' &&
              quantity != null &&
              quantity > 0
          ? quantity
          : null;
      final orders = active[product.id]!;
      final id = order['id_pedido'] as String;
      orders[id] = orders.containsKey(id) && orders[id] != amount
          ? null
          : amount;
    }
    return active.map(
      (id, orders) => MapEntry(
        id,
        PublicationSummary(
          unit: commercial[id]!.unit,
          activeOrders: orders.length,
          reserved: orders.values.any((amount) => amount == null)
              ? null
              : PublicationSummary.quantity(
                  orders.values.fold<double>(0, (sum, amount) => sum + amount!),
                ),
        ),
      ),
    );
  }

  /// La misma comprobacion de rol y propiedad protege ambos cambios de visibilidad.
  Future<void> setVisibility(String productId, bool visible) =>
      ProductService(supabaseService: _supabaseService)
          .setVisibility(productId, visible);

  Future<void> permanentlyDeleteProduct(String productId, String name) =>
      ProductService(supabaseService: _supabaseService)
          .permanentlyDeleteProduct(productId, name);

  // Campos y alias comunes del catalogo y detalle; las fotografias son una relacion hija.
  static const _productSelect = '''
    id_producto, id_productor, id_categoria, id_fase_actual,
    nombre_producto, descripcion, cantidad_disponible, precio_unitario,
    fecha_estimada_cosecha, estado_publicacion,
    categoria:categorias_agricolas(nombre_categoria),
    fase:fases_comercializacion(nombre_fase),
    fotografias_producto(id_fotografia, url_fotografia)
  ''';

  // La unidad es opcional en lectura durante el despliegue de migraciones.
  // Cada reintento retira solo la columna ausente y conserva filtros y relaciones.
  Future<T> _withOptionalUnit<T>(
    Future<T> Function(String select) query,
  ) async {
    final optional = ['unidad_medida'];
    while (true) {
      try {
        return await query([...optional, _productSelect].join(', '));
      } on PostgrestException catch (error) {
        final (code, message) = _postgrestFields(error);
        final missing = optional
            .where(
              (column) =>
                  RegExp('column productos\\.$column does not exist')
                      .hasMatch(message),
            )
            .firstOrNull;
        // No silenciar permisos, relaciones ni otras columnas requeridas.
        if (code != '42703' || missing == null) rethrow;
        optional.remove(missing);
        if (kDebugMode) {
          debugPrint(
            '[ProductsRepository] productos.$missing no existe (42703). '
            'Se consulta sin esa columna; no se modifica el esquema.',
          );
        }
      }
    }
  }

  // Recupera solo codigo y mensaje cuando maybeSingle envuelve el error en JSON.
  static (String?, String) _postgrestFields(PostgrestException error) {
    if (RegExp(r'^[45]\d{2}$').hasMatch(error.code ?? '')) {
      try {
        final body = jsonDecode(error.message);
        if (body is Map &&
            body['code'] is String &&
            body['message'] is String) {
          return (body['code'] as String, body['message'] as String);
        }
      } on FormatException {
        // Conserva el error original si no es una respuesta JSON estructurada.
      }
    }
    return (error.code, error.message);
  }

  // El diagnostico solo admite codigos y mensajes publicos predefinidos.
  static void debugReadError(String operation, Object error) {
    if (!kDebugMode) return;
    if (error is PostgrestException) {
      final (rawCode, rawMessage) = _postgrestFields(error);
      final code = RegExp(r'^[A-Z0-9]{5}$|^[45]\d{2}$').hasMatch(rawCode ?? '')
          ? rawCode
          : 'REMOTE_ERROR';
      final permission = RegExp(
        r'^permission denied for table (usuarios|productos|categorias_agricolas)(?:\s|$)',
      ).firstMatch(rawMessage);
      final message = permission == null
          ? 'Error remoto de lectura'
          : 'permission denied for table ${permission.group(1)}';
      debugPrint('[ProductsRead] $operation: code=$code; message=$message');
    } else {
      final code = error is FormatException
          ? 'CLIENT_RESPONSE'
          : 'CLIENT_ERROR';
      debugPrint('[ProductsRead] $operation: code=$code');
    }
  }

  // Conserva la excepcion original para que el ViewModel gestione el estado de error.
  Future<T> _readOperation<T>(
    String operation,
    Future<T> Function() action,
  ) async {
    try {
      return await action();
    } catch (error) {
      debugReadError(operation, error);
      rethrow;
    }
  }

  /// Carga las categorias ordenadas que utilizan los filtros y formularios.
  /// Recupera solo las sugerencias aprobadas devueltas por la función.
  Future<List<ProductNameSuggestion>> searchProductNames(String query) async {
    final owner = currentUserId;
    List<Map<String, dynamic>> rows;
    try {
      final response = await _supabaseService.client
          .rpc<List<dynamic>>(
            'agro_buscar_productos_referencia',
            params: {'p_busqueda': query},
          )
          .timeout(const Duration(seconds: 3));
      rows = response
          .take(6)
          .map((row) => Map<String, dynamic>.from(row as Map))
          .toList();
      if (owner != null)
        await LocalCatalogueCache.save(owner, 'name:$query', rows);
    } on Exception {
      rows = owner == null
          ? []
          : await LocalCatalogueCache.read(owner, 'name:$query');
      if (rows.isEmpty) rethrow;
    }
    return List.unmodifiable(rows.map(ProductNameSuggestion.fromMap));
  }

  Future<List<AgriculturalCategory>>? _categoriesRequest;
  List<AgriculturalCategory>? _cachedCategories;
  DateTime? _categoriesAt;
  String? _categoriesAccount;
  int _referenceRevision = MarketplaceRevision.references,
      _categoryGeneration = 0;

  void invalidateCategories() {
    _categoriesAt = null;
    _categoriesRequest = null;
    _categoryGeneration++;
  }

  Future<List<AgriculturalCategory>> getCategories() async {
    final account = currentUserId;
    if (_categoriesAccount != account ||
        _referenceRevision != MarketplaceRevision.references) {
      _referenceRevision = MarketplaceRevision.references;
      _categoryGeneration++;
      _cachedCategories = null;
      _categoriesAt = null;
      _categoriesRequest = null;
      _categoriesAccount = account;
    }
    if (_cachedCategories != null &&
        _categoriesAt != null &&
        DateTime.now().difference(_categoriesAt!) <
            const Duration(minutes: 5)) {
      return _cachedCategories!;
    }
    if (_categoriesRequest != null) return _categoriesRequest!;
    final generation = _categoryGeneration,
        revision = MarketplaceRevision.references;
    final request = _readCategories();
    _categoriesRequest = request;
    try {
      final result = await request;
      if (currentUserId == account &&
          generation == _categoryGeneration &&
          revision == MarketplaceRevision.references) {
        _cachedCategories = List.unmodifiable(result);
        _categoriesAt = DateTime.now();
      }
      return result;
    } finally {
      if (identical(_categoriesRequest, request)) _categoriesRequest = null;
    }
  }

  Future<List<AgriculturalCategory>> _readCategories() async {
    final owner = currentUserId;
    List<Map<String, dynamic>> rows;
    try {
      final response = await _supabaseService.client
          .from('categorias_agricolas')
          .select()
          .order('nombre_categoria')
          .timeout(const Duration(seconds: 3));
      rows = response.map((row) => Map<String, dynamic>.from(row)).toList();
      if (owner != null)
        await LocalCatalogueCache.save(owner, 'categories', rows);
    } on Exception {
      rows = owner == null
          ? []
          : await LocalCatalogueCache.read(owner, 'categories');
      if (rows.isEmpty) rethrow;
    }
    return rows.map(AgriculturalCategory.fromMap).toList();
  }

  /// Consulta publicaciones activas, sus relaciones y el orden de creacion descendente.
  static const cataloguePageSize = 24;

  /// Primera pagina reutilizada por Inicio; no descarga el catalogo completo.
  Future<List<AgriculturalProduct>> getPublishedProducts() =>
      getCataloguePage(excludedProducer: currentUserId);

  /// Filtra antes de paginar; solicita una fila adicional para detectar continuidad.
  Future<List<AgriculturalProduct>> getCataloguePage({
    int offset = 0,
    String query = '',
    String? category,
    ProductPhase? phase,
    String? excludedProducer,
    List<String>? productIds,
  }) async {
    if (offset < 0) throw ArgumentError.value(offset, 'offset');
    if (productIds != null && !ProductResultFilter.valid(productIds))
      return const [];
    final text = query.trim();
    final matchingCategories = text.isEmpty
        ? const <int>[]
        : await _matchingCategoryIds(text);
    final rows = await _withOptionalUnit((select) async {
      var projection = category == null
          ? select
          : select.replaceFirst(
              'categoria:categorias_agricolas(',
              'categoria:categorias_agricolas!inner(',
            );
      if (phase != null) {
        projection = projection.replaceFirst(
          'fase:fases_comercializacion(',
          'fase:fases_comercializacion!inner(',
        );
      }
      var request = _supabaseService.client
          .from('productos')
          .select(projection)
          .eq('estado_publicacion', true);
      if (excludedProducer != null) {
        request = request.neq('id_productor', excludedProducer);
      }
      if (productIds != null)
        request = request.inFilter('id_producto', productIds);
      if (category != null) {
        request = request.eq('categoria.nombre_categoria', category);
      }
      if (phase != null) request = request.eq('fase.nombre_fase', phase.label);
      if (text.isNotEmpty) {
        final literal = text
            .replaceAll(r'\', r'\\')
            .replaceAll('%', r'\%')
            .replaceAll('_', r'\_');
        final quoted = literal.replaceAll(r'\', r'\\').replaceAll('"', r'\"');
        final categories = matchingCategories.isEmpty
            ? ''
            : ',id_categoria.in.(${matchingCategories.join(',')})';
        request = request.or('nombre_producto.ilike."%$quoted%"$categories');
      }
      return await request
          .order('created_at', ascending: false)
          .order('id_producto', ascending: false)
          .range(offset, offset + cataloguePageSize);
    });
    return (rows as List)
        .map((r) => AgriculturalProduct.fromMap(r as Map<String, dynamic>))
        .toList();
  }

  Future<List<int>> _matchingCategoryIds(String query) async {
    // Categoria y busqueda por su nombre se conservan tambien en paginas posteriores.
    List<AgriculturalCategory> rows;
    try {
      rows = await getCategories();
    } catch (_) {
      rows = _cachedCategories ?? const [];
    }
    return rows
        .where((c) => c.name.toLowerCase().contains(query.toLowerCase()))
        .map((c) => c.id)
        .toList();
  }

  /// Loads only available publications from producers with a public map zone.
  /// Avoids transferring the full catalog when opening the map.
  Future<List<AgriculturalProduct>> getPublishedProductsForProducers(
    Iterable<String> producerIds,
  ) async {
    final ids = producerIds
        .map((id) => id.trim())
        .where((id) => id.isNotEmpty)
        .toSet()
        .toList(growable: false);
    if (ids.isEmpty) return const [];

    final rows = await _withOptionalUnit(
      (select) async => await _supabaseService.client
          .from('productos')
          .select(select)
          .inFilter('id_productor', ids)
          .eq('estado_publicacion', true)
          .gt('cantidad_disponible', 0)
          .order('created_at', ascending: false),
    );
    return (rows as List)
        .map((row) => AgriculturalProduct.fromMap(row as Map<String, dynamic>))
        .toList();
  }

  /// Lists active marketplace items for one producer without loading others.
  Future<List<AgriculturalProduct>> getPublishedProductsForProducer(
    String producerId,
  ) async {
    if (producerId.trim().isEmpty) return const [];
    final rows = await _withOptionalUnit(
      (select) async => await _supabaseService.client
          .from('productos')
          .select(select.replaceFirst('fase:fases_comercializacion(',
            'fase:fases_comercializacion!inner('))
          .eq('id_productor', producerId)
          .eq('estado_publicacion', true)
          .inFilter('fase.nombre_fase', ['Preventa','Venta directa','Canales alternativos'])
          .gt('cantidad_disponible', 0)
          .order('created_at', ascending: false),
    );
    return (rows as List)
        .map((row) => AgriculturalProduct.fromMap(row as Map<String, dynamic>))
        .toList();
  }

  /// Busca un lote por ID; una publicacion inactiva solo se devuelve a su propietario.
  Future<AgriculturalProduct?> getProduct(String productId) =>
      _readProduct(productId, publishedOnly: false);

  Future<AgriculturalProduct?> getPublishedProduct(String productId) =>
      _readProduct(productId, publishedOnly: true);

  Future<AgriculturalProduct?> _readProduct(
    String productId, {
    required bool publishedOnly,
  }) async {
    final row = await _withOptionalUnit((select) async {
      final query = _supabaseService.client
          .from('productos')
          .select(select)
          .eq('id_producto', productId);
      return (publishedOnly ? query.eq('estado_publicacion', true) : query)
          .maybeSingle();
    });
    if (row == null) return null;
    if (row['estado_publicacion'] != true &&
        (publishedOnly ||
            row['id_productor'] != _supabaseService.currentUser?.id)) {
      return null;
    }
    final base = AgriculturalProduct.fromMap(row);
    if (!publishedOnly || base.isOrganic || base.realHarvestDate != null) {
      return base;
    }
    final realHarvestDate = await readPublicRealHarvestDate(base.id);
    return realHarvestDate == null
        ? base
        : base.withRealHarvestDate(realHarvestDate);
  }

  /// Consulta acotada de fecha_real_cosecha confirmada (segura si la RPC aún no existe).
  Future<DateTime?> readPublicRealHarvestDate(String productId) async {
    try {
      final raw = await _supabaseService.client
          .rpc(
            'agro_consultar_fecha_cosecha_publica',
            params: {'p_producto': productId},
          )
          .timeout(const Duration(seconds: 5));
      if (raw is Map && raw['fecha_real_cosecha'] is String) {
        return DateTime.tryParse(raw['fecha_real_cosecha'] as String);
      }
      return null;
    } on PostgrestException catch (error) {
      if (error.code == 'PGRST202' || error.code == '42883') return null;
      debugReadError('fecha real de cosecha', error);
      return null;
    } on Object catch (error) {
      debugReadError('fecha real de cosecha', error);
      return null;
    }
  }

  /// Delega la retirada logica en el servicio que comprueba sesion, rol y propiedad.
  Future<void> deleteProduct(String productId) =>
      ProductService(supabaseService: _supabaseService)
          .deleteProduct(productId);

  /// Guarda cantidad y unidad sin modificar el resto de la publicacion.
  Future<void> updateQuantity(
    String productId,
    double quantity, {
    ProductUnit? unit,
  }) =>
      ProductService(supabaseService: _supabaseService)
          .updateQuantity(productId, quantity, unit: unit);

  /// Recupera el modelo actual y delega una edicion que conserva su fase comercial.
  Future<void> updateProduct({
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
    // Rechazar accesos directos sin sesion o sin unidad antes de consultar el producto.
    final userId = _supabaseService.currentUser?.id;
    if (userId == null) {
      throw const ProductEditException('Inicia sesion como productor.');
    }
    if (quantity != null && unit == null) {
      throw const ProductEditException('Selecciona la unidad de medida.');
    }
    if (description != null && description.runes.length > 500) {
      throw const ProductEditException(
        'La descripción admite hasta 500 caracteres.',
      );
    }
    final service = ProductService(
      supabaseService: _supabaseService,
      storageService: _storageService,
    );
    final current = await service.getProductById(productId);
    if (current.idProductor != userId) {
      throw const ProductEditException('Solo puedes editar tus publicaciones.');
    }
    final updated = await service.updateProduct(
      current.copyWith(
        nombreProducto: name,
        descripcion: description?.trim(),
        clearDescripcion: description != null && description.trim().isEmpty,
        idCategoria: categoryId,
        cantidadDisponible: quantity,
        unidadMedida: unit,
        precioUnitario: price,
        estadoPublicacion: isPublished,
        fechaEstimadaCosecha: harvest,
        clearHarvestDate: harvest == null,
      ),
      image: image,
      updateInventoryFields: quantity != null,
    );
    // Confirma el texto devuelto para no anunciar un guardado que no se conservó.
    if (description != null &&
        updated.descripcion !=
            (description.trim().isEmpty ? null : description.trim())) {
      throw const ProductEditException(
        'No se pudo confirmar la descripción. Revisa la publicación.',
      );
    }
  }

  Future<CommercialGuidance?> commercialGuidance(String productId) async {
    final owner = _requireUserId();
    try {
      final data = await _supabaseService.client.rpc('agro_contexto_revision_comercial',
        params: {'p_producto': productId}).timeout(const Duration(seconds: 18));
      if (_requireUserId() != owner) throw StateError('Cambio de cuenta');
      return CommercialGuidance.fromJson(Map<String, dynamic>.from(data as Map));
    } on PostgrestException catch (e) {
      if (!const {'PGRST202', '42883', '55000'}.contains(e.code)) rethrow;
      return null;
    }
  }

  Future<CommercialGuidance> requestCommercialGuidance(String productId) async {
    final owner = _requireUserId();
    final response = await _supabaseService.client.functions.invoke('agro-assistant',
      body: {'operation': 'commercial_guidance', 'role': 'producer', 'productId': productId})
      .timeout(const Duration(seconds: 35));
    if (_requireUserId() != owner) throw StateError('Cambio de cuenta');
    final data = Map<String, dynamic>.from(response.data as Map);
    return CommercialGuidance.fromJson(Map<String, dynamic>.from(data['context'] as Map),
      recommendations: data['recommendations'] as List);
  }

  /// Consulta el calendario comercial para una nueva publicación.
  Future<CommercialPeriodPreview?> previewCommercialPeriod(
    int categoryId, {
    int? referenceId,
  }) async {
    final account = _requireUserId();
    try {
      final row = await _supabaseService.client
          .rpc(
            'agro_previsualizar_plazo_comercial',
            params: {'p_categoria': categoryId, 'p_referencia': referenceId},
          )
          .timeout(const Duration(seconds: 18));
      if (_requireUserId() != account) throw StateError('Cambio de cuenta');
      return CommercialPeriodPreview.fromJson(
        Map<String, dynamic>.from(row as Map),
      );
    } on PostgrestException catch (e) {
      // Compatibilidad con el servidor antes del despliegue de ETAPA 2.
      if (!const {'PGRST202', '42883'}.contains(e.code)) rethrow;
      return null;
    }
  }

  /// Consulta únicamente el plazo comercial autorizado para Preventa.
  Future<PreorderPolicy> preorderPolicy() async {
    try {
      final days = await _supabaseService.client
          .rpc('agro_plazo_preventa')
          .timeout(const Duration(seconds: 18));
      if (days is! int || days < 1 || days > 365) {
        throw const FormatException('Plazo de Preventa inválido');
      }
      return PreorderPolicy(maxDays: days);
    } on PostgrestException catch (e) {
      // Compatibilidad mientras la migración local aún no está desplegada.
      if (!const {'PGRST202', '42883'}.contains(e.code)) rethrow;
      return const PreorderPolicy();
    }
  }

  /// Valida, resuelve la fase inicial, sube la imagen y registra producto y URL en ese orden.
  Future<String> createPreorderProduct({
    ProductInitialPhase initialPhase = ProductInitialPhase.preorder,
    required String name,
    String? description,
    required int categoryId,
    required double quantity,
    required double price,
    ProductUnit? unit,
    DateTime? estimatedHarvestDate,
    int? commercialReferenceId,
    XFile? image,
  }) async {
    final userId = _requireUserId();
    final profile = await ProfileRepository(supabaseService: _supabaseService)
        .getCurrentProfile();
    if (profile == null || profile.id != userId || profile.role != 'producer') {
      throw const ProductPublicationException(
        'Solo las cuentas productoras pueden publicar productos.',
      );
    }
    if (name.trim().length < 3 || !price.isFinite || price < 0) {
      throw const ProductPublicationException(
        'Revisa el nombre y el precio del producto.',
      );
    }
    if (description != null && description.runes.length > 500) {
      throw const ProductPublicationException(
        'La descripción admite hasta 500 caracteres.',
      );
    }
    if (unit == null) {
      throw const ProductPublicationException(
        'Selecciona la unidad de medida.',
      );
    }
    final quantityError = ProductQuantity.validate(
      quantity.toString(),
      unit: unit,
    );
    if (quantityError != null) throw ProductPublicationException(quantityError);
    if (initialPhase == ProductInitialPhase.preorder) {
      if (estimatedHarvestDate == null) {
        throw const ProductPublicationException(
          'Selecciona la fecha estimada de disponibilidad.',
        );
      }
      final policy = await preorderPolicy();
      final error = policy.validate(estimatedHarvestDate);
      if (error != null) throw ProductPublicationException(error);
    }

    // Consultar capacidad antes de enviar la nueva columna a servidores anteriores.
    final commercialPolicy = commercialReferenceId == null
        ? null
        : await previewCommercialPeriod(
            categoryId,
            referenceId: commercialReferenceId,
          );

    // Identificar la fase inicial por nombre.
    final phase = await _supabaseService.client
        .from('fases_comercializacion')
        .select('id_fase')
        .eq('nombre_fase', initialPhase.label)
        .single();

    // Subir la fotografia a Cloudinary, si se selecciono una.
    String? imageUrl;

    if (image != null) {
      try {
        imageUrl = await _storageService.subirImagen(image);
      } on ProductUploadException {
        rethrow;
      } catch (_) {
        throw const ProductUploadException(
          'No se pudo subir la fotografia. Revisa tu conexion e intenta de nuevo.',
        );
      }
    }

    // Estas operaciones no forman una transaccion conjunta con Cloudinary.
    // Registrar el producto y recuperar su identificador.
    late String productId;
    try {
      final product = await _supabaseService.client
          .from('productos')
          .insert({
            'id_productor': userId,
            'id_categoria': categoryId,
            if (commercialPolicy != null)
              'referencia_plazo_comercial': commercialReferenceId,
            'id_fase_actual': phase['id_fase'],
            'nombre_producto': name.trim(),
            'descripcion': description == null || description.trim().isEmpty
                ? null
                : description.trim(),
            'cantidad_disponible': quantity,
            'unidad_medida': unit.value,
            'precio_unitario': price,
            'fecha_estimada_cosecha':
                (initialPhase == ProductInitialPhase.preorder
                        ? estimatedHarvestDate
                        : null)
                    ?.toIso8601String()
                    .split('T')
                    .first,
            'estado_publicacion': true,
          })
          .select('id_producto, descripcion')
          .single();

      productId = product['id_producto'].toString();
      final expectedDescription =
          description == null || description.trim().isEmpty
          ? null
          : description.trim();
      if (expectedDescription != null &&
          product['descripcion'] != expectedDescription) {
        throw ProductPublicationException(
          'El producto se guardó, pero no se pudo confirmar la descripción. Revisa la publicación.',
          productId: productId,
        );
      }
    } on ProductPublicationException {
      rethrow;
    } catch (_) {
      throw const ProductPublicationException(
        'No se pudo confirmar la creacion del producto. Revisa tus publicaciones antes de reintentar.',
        requiresReview: true,
      );
    }

    // Si falla esta segunda escritura, el ID permite advertir que el producto ya existe.
    // Asociar la fotografia al producto en Supabase.
    if (imageUrl != null) {
      try {
        await _supabaseService.client.from('fotografias_producto').insert({
          'id_producto': productId,
          'url_fotografia': imageUrl,
        });
      } catch (_) {
        throw ProductPublicationException(
          'El producto se guardo, pero no se pudo confirmar la asociacion de la fotografia. '
          'Revisa la publicacion antes de reintentar.',
          productId: productId,
        );
      }
    }
    return productId;
  }

  /// Impide realizar operaciones de escritura cuando ya no hay una sesion disponible.
  String _requireUserId() {
    final userId = _supabaseService.currentUser?.id;
    if (userId == null) throw StateError('La sesion ya no esta disponible.');
    return userId;
  }
}
