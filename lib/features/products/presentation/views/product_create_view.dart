// Pantalla de alta: recoge datos y fotografia, valida y solicita publicar una preventa.

import 'dart:async';

import '../../data/models/product_initial_phase.dart';
import '../../data/models/product_name_suggestion.dart';
import '../../data/services/product_storage_service.dart';
import '../../../../core/services/agro_vision_service.dart';

import 'package:flutter/material.dart';

import '../widgets/product_scaffold.dart';

import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:image_picker/image_picker.dart';

import '../widgets/product_image_picker.dart';
import '../widgets/product_name_field.dart';
import '../../data/models/product_unit.dart';
import '../widgets/product_quantity_fields.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/analytics/usage_analytics.dart';
import '../../../../core/constants/app_routes.dart';
import '../../../../core/widgets/agro_page_app_bar.dart';
import '../../../../core/widgets/agro_select_field.dart';
import '../../../auth/presentation/viewmodels/auth_viewmodel.dart';
import '../viewmodels/products_viewmodel.dart';

/// Formulario para que un productor publique un lote en Preventa o Venta directa.
class ProductCreateView extends StatefulWidget {
  const ProductCreateView({super.key, this.visionService, this.storageService});

  final AgroVisionService? visionService;
  final ProductStorageService? storageService;

  @override
  State<ProductCreateView> createState() => _ProductCreateViewState();
}

// Estado local del formulario; la persistencia y los bloqueos compartidos viven en el ViewModel.
class _ProductCreateViewState extends State<ProductCreateView> {
  // Controladores, seleccion de unidad/categoria y fotografia pendiente de subir.
  final _key = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _description = TextEditingController();
  final _quantity = TextEditingController();
  final _price = TextEditingController();
  ProductInitialPhase _initialPhase = ProductInitialPhase.preorder;
  ProductUnit? _unit;
  int? _category;
  bool _searchingProduct = false;
  bool _categoryFromCatalogue = false;
  XFile? _selectedImage;
  bool _isSelectingImage = false;
  bool _isAnalyzingImage = false;
  bool _visionFoundNoProduct = false;
  String? _visionErrorMessage;
  int _visionRequestId = 0;
  List<AgroProductoDetectado> _visionSuggestions = const [];
  late final AgroVisionService _visionService;
  bool _ownsVisionService = false;
  DateTime? _harvest;
  @override
  void initState() {
    super.initState();
    final providedVision =
        widget.visionService ?? context.read<AgroVisionService?>();
    if (providedVision != null) {
      _visionService = providedVision;
    } else {
      _visionService = AgroVisionService();
      _ownsVisionService = true;
    }
    // Carga las categorias que se mostraran en el selector del formulario.
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => context.read<ProductsViewModel>().loadCatalogue(),
    );
  }

  @override
  void dispose() {
    // Libera los controladores asociados a los campos de texto y el detector visual.
    if (_ownsVisionService) {
      unawaited(_visionService.dispose());
    }
    _name.dispose();
    _description.dispose();
    _quantity.dispose();
    _price.dispose();
    super.dispose();
  }

  /// Analiza la fotografia elegida mediante Gemini.
  Future<void> _analyzeSelectedImage(XFile image, int requestId) async {
    setState(() {
      _isAnalyzingImage = true;
      _visionFoundNoProduct = false;
      _visionErrorMessage = null;
      _visionSuggestions = const [];
    });
    try {
      final vm = context.read<ProductsViewModel>();
      final detected = await _visionService.detectarProductoDesdeXFile(image);
      if (detected.isNotEmpty && vm.categories.isEmpty) {
        await vm.loadCategories();
      }
      if (!mounted || requestId != _visionRequestId) return;
      setState(() {
        _isAnalyzingImage = false;
        _visionSuggestions = detected;
        _visionFoundNoProduct = detected.isEmpty;
      });
      if (detected.isNotEmpty && _name.text.trim().isEmpty) {
        _applyVisionSuggestion(detected.first);
      }
    } catch (error) {
      if (!mounted || requestId != _visionRequestId) return;
      debugPrint('Gemini no pudo analizar la imagen: $error');
      setState(() {
        _isAnalyzingImage = false;
        _visionErrorMessage = error is AgroVisionException
            ? error.message
            : 'Unexpected error while contacting Gemini. Check Flutter output.';
      });
    }
  }

  /// Aplica una sugerencia detectada por IA rellenando nombre y categoria sugerida.
  void _applyVisionSuggestion(AgroProductoDetectado suggestion) {
    final vm = context.read<ProductsViewModel>();
    final name = suggestion.nombreEspanol;
    final detectedDescription = suggestion.descripcion?.trim() ?? '';
    if (_description.text.trim().isEmpty && detectedDescription.isNotEmpty) {
      _description.text = detectedDescription;
    }
    _name.value = TextEditingValue(
      text: name,
      selection: TextSelection.collapsed(offset: name.length),
    );

    int? resolvedCategoryId;
    final hintedCategory = suggestion.categoriaSugerida;
    if (hintedCategory != null && hintedCategory.isNotEmpty) {
      final normalizedHint = ProductNameSuggestion.normalizeQuery(
        hintedCategory,
      );
      for (final category in vm.categories) {
        final normalizedCategory = ProductNameSuggestion.normalizeQuery(
          category.name,
        );
        if (normalizedCategory == normalizedHint ||
            normalizedCategory.contains(normalizedHint) ||
            normalizedHint.contains(normalizedCategory)) {
          resolvedCategoryId = category.id;
          break;
        }
      }
    }

    setState(() {
      _category = resolvedCategoryId ?? _category;
      _categoryFromCatalogue = false;
    });
  }

  /// Abre el selector de la fecha opcional sin guardar cambios todavia.
  Future<void> _pickDate() async {
    // La fecha de cosecha es opcional y se limita a los proximos cinco anos.
    final value = await showDatePicker(
      context: context,
      firstDate: DateTime.now(),
      lastDate: DateTime(DateTime.now().year + 5),
      initialDate: _harvest ?? DateTime.now(),
    );
    if (value != null && mounted) setState(() => _harvest = value);
  }

  /// Evita envios simultaneos, valida los campos y muestra el resultado de la publicacion.
  Future<void> _submit() async {
    final vm = context.read<ProductsViewModel>();
    if (vm.isSubmitting ||
        vm.publicationRequiresReview ||
        _isSelectingImage ||
        _searchingProduct) {
      return;
    }
    // Valida el formulario y delega la publicacion en el ViewModel.
    if (!_key.currentState!.validate() || _category == null) {
      if (_category == null) {
        ScaffoldMessenger.of(context)
            .showSnackBar(value == null ? 'Selecciona una categoria.' : null);
      }
      return;
    }
    // La imagen sigue siendo local aqui; el repositorio coordina su subida y asociacion.
    final ok = await context.read<ProductsViewModel>().createPreorderProduct(
      initialPhase: _initialPhase,
      name: _name.text,
      description: _description.text,
      image: _selectedImage,
      categoryId: _category!,
      quantity: double.parse(_quantity.text.replaceAll(',', '.')),
      unit: _unit,
      price: double.parse(_price.text.replaceAll(',', '.')),
      estimatedHarvestDate: _harvest,
    );
    if (!mounted) return;
    if (ok) {
      context.read<UsageAnalytics?>()?.record(UsageEvent.publicationCreated);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.read<ProductsViewModel>().publicationWarning ??
                'Tu lote quedo publicado en ${_initialPhase.label}.',
          ),
        ),
      );
      context.go(AppRoutes.products);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.read<ProductsViewModel>().errorMessage ??
                'No se pudo publicar.',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    // Solo los productores pueden publicar preventas desde esta pantalla.
    final producer = context.select<AuthViewModel, bool>(
      (auth) => auth.selectedRole == UserRole.producer,
    );
    if (!producer) {
      return ProductScaffold(
        appBar: const AgroPageAppBar(title: 'Publicar producto'),
        body: const Center(child: Text('Esta accion es para productores.')),
      );
    }
    return ProductScaffold(
      backgroundColor: AppColors.background,
      appBar: const AgroPageAppBar(title: 'Publicar producto'),
      body: Consumer<ProductsViewModel>(
        builder: (context, vm, _) => SafeArea(
          child: Form(
            key: _key,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
              children: [
                Text(
                  'Un lote, informacion clara',
                  style: Theme.of(context).textTheme.headlineSmall
                      ?.copyWith(fontSize: 22, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 6),
                Text(
                  'Se mostrara en ${_initialPhase.label} a compradores con sesion iniciada.',
                  style: Theme.of(context).textTheme.bodyMedium
                      ?.copyWith(color: AppColors.textSecondary),
                ),
                const SizedBox(height: 24),
                AgroSelectField<ProductInitialPhase>(
                  initialValue: _initialPhase,
                  decoration: const InputDecoration(labelText: 'Fase inicial'),
                  options: [
                    for (final phase in ProductInitialPhase.values)
                      AgroSelectOption(phase, phase.label),
                  ],
                  onChanged: vm.isSubmitting
                      ? null
                      : (phase) {
                          if (phase != null) {
                            setState(() => _initialPhase = phase);
                          }
                        },
                ),
                const SizedBox(height: 24),
                // Identificacion del lote y categoria agricola para su clasificacion.
                const ProductSectionHeading(
                  'Informacion del producto',
                  subtitle: 'Los campos indicados como obligatorios deben completarse.',
                ),
                ProductNameField(
                  controller: _name,
                  search: vm.searchProductNames,
                  enabled: !vm.isSubmitting,
                  onNameChanged: () => setState(() {
                    _category = null;
                    _categoryFromCatalogue = false;
                  }),
                  onSearchingChanged: (searching) =>
                      setState(() => _searchingProduct = searching),
                  onCategoryResolved: (id) => setState(() {
                    _category = id;
                    _categoryFromCatalogue = true;
                  }),
                  onSuggestionSelected: () {
                    context.read<UsageAnalytics?>()?.record(
                      UsageEvent.autocompleteSelected,
                    );
                  },
                ),
                const SizedBox(height: 16),
                AgroSelectField<int>(
                  validator: (value) =>
                      value == null ? 'Selecciona una categoria.' : null,
                  initialValue: _category,
                  decoration: InputDecoration(
                    labelText: 'Categoria agricola',
                    helperText: _searchingProduct
                        ? 'Esperando el resultado de la busqueda...'
                        : _categoryFromCatalogue
                        ? 'Asignada por el catalogo agricola'
                        : 'Obligatorio',
                    helperMaxLines: 2,
                    prefixIcon: const Icon(Icons.category_outlined),
                  ),
                  options: [
                    for (final category in vm.categories)
                      AgroSelectOption(category.id, category.name),
                  ],
                  onChanged:
                      vm.isSubmitting ||
                          _searchingProduct ||
                          _categoryFromCatalogue ||
                          vm.catalogueStatus == ProductsStatus.loading
                      ? null
                      : (value) => setState(() => _category = value),
                ),
                const SizedBox(height: 16),
                // La descripcion es opcional y se comparte entre ambas fases iniciales.
                TextFormField(
                  controller: _description,
                  minLines: 2,
                  maxLines: 5,
                  maxLength: 500,
                  decoration: const InputDecoration(
                    labelText: 'Descripcion del producto',
                    helperText: 'Describe las caracteristicas, calidad o condiciones de tu producto',
                    helperMaxLines: 3,
                  ),
                  validator: (value) => (value?.runes.length ?? 0) > 500
                      ? 'Maximo 500 caracteres.'
                      : null,
                ),
                const SizedBox(height: 16),
                // Cantidad y unidad comparten la validacion con el formulario de edicion.
                const ProductSectionHeading('Disponibilidad y precio'),
                ProductQuantityFields(
                  controller: _quantity,
                  unit: _unit,
                  onUnitChanged: (unit) => setState(() => _unit = unit),
                  enabled: !vm.isSubmitting,
                ),
                const SizedBox(height: 16),
                // Precio unitario y fecha estimada de cosecha opcional.
                TextFormField(
                  controller: _price,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Precio unitario (USD)',
                    helperText: 'Obligatorio - Precio por unidad seleccionada',
                    prefixIcon: Icon(Icons.payments_outlined),
                    hintText: '0.00',
                  ),
                  validator: _nonNegative,
                ),
                const SizedBox(height: 16),
                if (_initialPhase == ProductInitialPhase.preorder)
                  OutlinedButton.icon(
                    onPressed: vm.isSubmitting ? null : _pickDate,
                    icon: const Icon(Icons.calendar_today_outlined),
                    label: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        _harvest == null
                            ? 'Fecha estimada de cosecha (opcional)'
                            : 'Cosecha estimada: ${_date(_harvest!)}',
                      ),
                    ),
                  ),
                const SizedBox(height: 16),
                // Seleccion y vista previa; se impide publicar mientras se lee la imagen.
                const ProductSectionHeading(
                  'Fotografia',
                  subtitle: 'Opcional - Una imagen clara ayuda a presentar tu producto.',
                ),
                ProductImagePicker(
                  enabled: !vm.isSubmitting,
                  storageService: widget.storageService,
                  onLoadingChanged: (loading) {
                    setState(() => _isSelectingImage = loading);
                  },
                  onChanged: (image) {
                    final requestId = ++_visionRequestId;
                    setState(() {
                      _selectedImage = image;
                      if (image == null) {
                        _isAnalyzingImage = false;
                        _visionFoundNoProduct = false;
                        _visionErrorMessage = null;
                        _visionSuggestions = const [];
                      }
                    });
                    if (image != null && _visionService.isSupported) {
                      unawaited(_analyzeSelectedImage(image, requestId));
                    }
                  },
                ),
                if (_isAnalyzingImage ||
                    _visionSuggestions.isNotEmpty ||
                    _visionFoundNoProduct ||
                    _visionErrorMessage != null) ...[
                  const SizedBox(height: 12),
                  _VisionSuggestionsBanner(
                    analyzing: _isAnalyzingImage,
                    suggestions: _visionSuggestions,
                    noProductFound: _visionFoundNoProduct,
                    errorMessage: _visionErrorMessage,
                    selectedName: _name.text,
                    enabled: !vm.isSubmitting,
                    onSelect: _applyVisionSuggestion,
                  ),
                ],
                const SizedBox(height: 16),
                // Un resultado incierto requiere revisar las publicaciones antes de repetir el alta.
                if (vm.publicationRequiresReview)
                  Text(
                    vm.errorMessage ??
                        'Revisa tus publicaciones antes de volver a publicar.',
                  ),
                FilledButton.icon(
                  onPressed:
                      vm.isSubmitting ||
                          _searchingProduct ||
                          _isSelectingImage ||
                          vm.publicationRequiresReview
                      ? null
                      : _submit,
                  icon: vm.isSubmitting
                      ? const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: AppColors.surface,
                          ),
                        )
                      : const Icon(Icons.publish_outlined),
                  label: Text(
                    vm.isSubmitting ? 'Publicando...' : 'Publicar producto',
                  ),
                ),
                TextButton(
                  onPressed: vm.isSubmitting
                      ? null
                      : () => context.go(AppRoutes.products),
                  child: const Text('Cancelar'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Admite precio cero y rechaza valores negativos o no finitos.
  String? _nonNegative(String? v) {
    // El precio admite cero; se normaliza la coma decimal antes de analizarlo.
    final n = double.tryParse((v ?? '').replaceAll(',', '.'));
    return n == null || !n.isFinite || n < 0
        ? 'Ingresa un precio valido.'
        : null;
  }

  /// Presenta fechas en formato dia/mes/ano sin alterar el valor seleccionado.
  String _date(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
}

class _VisionSuggestionsBanner extends StatelessWidget {
  const _VisionSuggestionsBanner({
    required this.analyzing,
    required this.suggestions,
    required this.noProductFound,
    required this.errorMessage,
    required this.selectedName,
    required this.enabled,
    required this.onSelect,
  });

  final bool analyzing;
  final List<AgroProductoDetectado> suggestions;
  final bool noProductFound;
  final String? errorMessage;
  final String selectedName;
  final bool enabled;
  final ValueChanged<AgroProductoDetectado> onSelect;

  @override
  Widget build(BuildContext context) {
    final normalizedSelected = ProductNameSuggestion.normalizeQuery(
      selectedName,
    );
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.primarySurface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.primary.withValues(alpha: 0.25)),
      ),
      child: analyzing
          ? Row(
              children: [
                const SizedBox.square(
                  dimension: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Analizando imagen con Gemini...',
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: AppColors.primaryDark,
                    ),
                  ),
                ),
              ],
            )
          : errorMessage != null
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.cloud_off_outlined, color: Colors.deepOrange),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    errorMessage!,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      fontSize: 13,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
              ],
            )
          : noProductFound
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(
                  Icons.warning_amber_rounded,
                  color: Colors.deepOrange,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'No pudimos identificar un producto agricola en esta imagen. '
                    'Prueba con una foto mas clara del producto o completa los datos manualmente.',
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      fontSize: 13,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.auto_awesome_outlined,
                      size: 18,
                      color: AppColors.primary,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'Producto detectado:',
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: AppColors.primaryDark,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    for (final item in suggestions)
                      ChoiceChip(
                        label: Text(' - %'),
                        selected:
                            ProductNameSuggestion.normalizeQuery(
                              item.nombreEspanol,
                            ) ==
                            normalizedSelected,
                        onSelected: enabled ? (_) => onSelect(item) : null,
                      ),
                  ],
                ),
              ],
            ),
    );
  }
}
