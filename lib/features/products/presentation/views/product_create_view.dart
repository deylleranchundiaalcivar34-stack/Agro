// Pantalla de alta: recoge datos y fotografia, valida y solicita publicar una preventa.

import 'dart:async';

import '../../../../core/services/agro_vision_service.dart';
import '../../data/models/product_name_suggestion.dart';
import '../../data/services/product_storage_service.dart';
import '../../data/models/product_initial_phase.dart';

import 'package:flutter/material.dart';

import '../widgets/product_scaffold.dart';

import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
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
import '../../../../core/widgets/unsaved_changes_guard.dart';
import '../../../auth/presentation/viewmodels/auth_viewmodel.dart';
import '../viewmodels/products_viewmodel.dart';
import '../viewmodels/product_recognition_viewmodel.dart';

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
  late final ProductRecognitionViewModel _recognition;
  AgroVisionService? _ownedVisionService;
  DateTime? _harvest;
  bool get _dirty =>
      _name.text.isNotEmpty ||
      _description.text.isNotEmpty ||
      _quantity.text.isNotEmpty ||
      _price.text.isNotEmpty ||
      _category != null ||
      _unit != null ||
      _selectedImage != null ||
      _harvest != null ||
      _initialPhase != ProductInitialPhase.preorder;
  @override
  void initState() {
    super.initState();
    final vision =
        widget.visionService ??
        context.read<AgroVisionService?>() ??
        (_ownedVisionService = AgroVisionService());
    _recognition = ProductRecognitionViewModel(
      vision: vision,
      products: context.read<ProductsViewModel>(),
    );
    // Carga las categorias que se mostraran en el selector del formulario.
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => context.read<ProductsViewModel>().loadCatalogue(),
    );
  }

  @override
  void dispose() {
    _recognition.dispose();
    if (_ownedVisionService case final service?) unawaited(service.dispose());
    // Libera los controladores asociados a los campos de texto.
    _name.dispose();
    _description.dispose();
    _quantity.dispose();
    _price.dispose();
    super.dispose();
  }

  Future<void> _confirmRecognition(
    String name,
    int? categoryId,
    String? description,
  ) async {
    final imagePath = _selectedImage?.path;
    final changesExisting =
        (_name.text.trim().isNotEmpty &&
            ProductNameSuggestion.normalizeQuery(_name.text) !=
                ProductNameSuggestion.normalizeQuery(name)) ||
        (categoryId != null && _category != null && _category != categoryId) ||
        (description != null &&
            description.isNotEmpty &&
            _description.text.trim().isNotEmpty &&
            _description.text.trim() != description);
    if (changesExisting) {
      final replace = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Confirmar sugerencia'),
          content: const Text(
            'Esta sugerencia reemplazará datos que ya escribiste. Puedes corregirlos después.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Conservar mis datos'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Usar sugerencia'),
            ),
          ],
        ),
      );
      if (replace != true) return;
    }
    if (!mounted || imagePath != _selectedImage?.path) return;
    setState(() {
      _name.value = TextEditingValue(
        text: name,
        selection: TextSelection.collapsed(offset: name.length),
      );
      if (categoryId != null) {
        _category = categoryId;
        _categoryFromCatalogue = false;
      }
      if (description != null && description.isNotEmpty) {
        _description.text = description;
      }
    });
  }

  int? _categoryForHint(String? hint, ProductsViewModel products) {
    if (hint == null) return null;
    final normalized = ProductNameSuggestion.normalizeQuery(hint);
    for (final category in products.categories) {
      if (ProductNameSuggestion.normalizeQuery(category.name) == normalized) {
        return category.id;
      }
    }
    return null;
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
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Selecciona una categoria.')),
        );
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
    return UnsavedChangesGuard(
      isDirty: () => _dirty,
      isBusy: () =>
          context.read<ProductsViewModel>().isSubmitting || _isSelectingImage,
      builder: (context, back) => ProductScaffold(
        backgroundColor: AppColors.background,
        appBar: AgroPageAppBar(title: 'Publicar producto', onBack: back),
        body: Consumer<ProductsViewModel>(
          builder: (context, vm, _) => SafeArea(
            child: Form(
              key: _key,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
                children: [
                  Text(
                    'Un lote, informacion clara',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Se mostrara en ${_initialPhase.label} a compradores con sesion iniciada.',
                    style: GoogleFonts.inter(color: AppColors.textSecondary),
                  ),
                  const SizedBox(height: 24),
                  AgroSelectField<ProductInitialPhase>(
                    initialValue: _initialPhase,
                    decoration: const InputDecoration(
                      labelText: 'Fase inicial',
                    ),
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
                        value == null ? 'Selecciona una categoría.' : null,
                    initialValue: _category,
                    decoration: InputDecoration(
                      labelText: 'Categoría agrícola',
                      helperText: _searchingProduct
                          ? 'Esperando el resultado de la búsqueda…'
                          : _categoryFromCatalogue
                          ? 'Asignada por el catálogo agrícola'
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
                  // La descripción es opcional y se comparte entre ambas fases iniciales.
                  TextFormField(
                    controller: _description,
                    minLines: 2,
                    maxLines: 5,
                    maxLength: 500,
                    decoration: const InputDecoration(
                      labelText: 'Descripción del producto',
                      helperText: 'Describe las características, calidad o condiciones de tu producto',
                      helperMaxLines: 3,
                    ),
                    validator: (value) => (value?.runes.length ?? 0) > 500
                        ? 'Máximo 500 caracteres.'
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
                      helperText:
                          'Obligatorio · Precio por unidad seleccionada',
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
                    subtitle: 'Opcional · Una imagen clara ayuda a presentar tu producto.',
                  ),
                  ProductImagePicker(
                    enabled: !vm.isSubmitting,
                    storageService: widget.storageService,
                    onLoadingChanged: (loading) {
                      setState(() => _isSelectingImage = loading);
                    },
                    onChanged: (image) {
                      setState(() {
                        _selectedImage = image;
                      });
                      _recognition.selectImage(image);
                    },
                  ),
                  ListenableBuilder(
                    listenable: _recognition,
                    builder: (context, _) {
                      final detected = _recognition.detected;
                      if (!_recognition.analyzing &&
                          detected == null &&
                          !_recognition.noProduct &&
                          _recognition.errorMessage == null) {
                        return const SizedBox.shrink();
                      }
                      return Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (_recognition.analyzing)
                              const Text('Analizando imagen con Gemini...'),
                            if (_recognition.noProduct)
                              const Text(
                                'No se identificó un producto. Puedes completar los datos manualmente.',
                              ),
                            if (_recognition.errorMessage
                                case final message?) ...[
                              Text(message),
                              TextButton(
                                onPressed: vm.isSubmitting
                                    ? null
                                    : _recognition.retry,
                                child: const Text('Reintentar análisis'),
                              ),
                            ],
                            if (detected != null) ...[
                              const Text(
                                'Confirma el producto detectado o corrige los campos manualmente:',
                              ),
                              Wrap(
                                spacing: 8,
                                children: [
                                  ActionChip(
                                    label: Text(
                                      '${detected.nombreEspanol} · imagen',
                                    ),
                                    onPressed: vm.isSubmitting
                                        ? null
                                        : () => unawaited(
                                            _confirmRecognition(
                                              detected.nombreEspanol,
                                              _categoryForHint(
                                                detected.categoriaSugerida,
                                                vm,
                                              ),
                                              detected.descripcion,
                                            ),
                                          ),
                                  ),
                                  for (final match in _recognition.matches.take(
                                    3,
                                  ))
                                    ActionChip(
                                      label: Text(
                                        '${match.name} · ${match.category.name}',
                                      ),
                                      onPressed: vm.isSubmitting
                                          ? null
                                          : () => unawaited(
                                              _confirmRecognition(
                                                match.name,
                                                match.category.id,
                                                detected.descripcion,
                                              ),
                                            ),
                                    ),
                                ],
                              ),
                            ],
                          ],
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 16),
                  // Un resultado incierto requiere revisar las publicaciones antes de repetir el alta.
                  if (vm.publicationRequiresReview)
                    Text(
                      vm.errorMessage ?? 'Revisa tus publicaciones antes de volver a publicar.',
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
                    onPressed: vm.isSubmitting ? null : back,
                    child: const Text('Cancelar'),
                  ),
                ],
              ),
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
