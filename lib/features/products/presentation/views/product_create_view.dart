// Pantalla de alta: recoge datos y fotografia, valida y solicita publicar una preventa.

import 'dart:async';

import '../../../../core/services/agro_vision_service.dart';
import '../../data/models/product_name_suggestion.dart';
import '../../data/services/product_storage_service.dart';
import '../../data/models/product_initial_phase.dart';

import 'package:flutter/material.dart';

import '../widgets/product_scaffold.dart';

import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:image_picker/image_picker.dart';

import '../widgets/product_image_picker.dart';
import '../widgets/product_recognition_card.dart';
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
  const ProductCreateView({
    super.key,
    this.visionService,
    this.storageService,
    this.connectionCheck,
  });

  final Future<bool> Function()? connectionCheck;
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
  ProductInitialPhase _initialPhase = ProductInitialPhase.directSale;
  ProductUnit? _unit;
  int? _category;
  bool _searchingProduct = false;
  bool _checkingConnection = false;
  bool _categoryFromCatalogue = false;
  bool _identityLocked = false;
  bool _identityFromImage = false;
  int _nameGeneration = 0;
  String? _imageDescription;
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
      _initialPhase != ProductInitialPhase.directSale;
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
    _recognition.addListener(() {
      if (mounted) setState(() {});
    });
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
    if (categoryId == null || _recognition.rejected) return;
    final imagePath = _selectedImage?.path;
    final changesExisting =
        (_name.text.trim().isNotEmpty &&
            ProductNameSuggestion.normalizeQuery(_name.text) !=
                ProductNameSuggestion.normalizeQuery(name)) ||
        (_category != null && _category != categoryId) ||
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
      _category = categoryId;
      _categoryFromCatalogue = true;
      _identityLocked = true;
      _identityFromImage = true;
      _nameGeneration++;
      _searchingProduct = false;
      if (description != null && description.isNotEmpty) {
        _description.text = description;
        _imageDescription = description;
      }
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Sugerencia aplicada. Revisa los datos antes de publicar.',
        ),
      ),
    );
  }

  void _correctIdentity() {
    setState(() {
      _identityLocked = false;
      _identityFromImage = false;
      _category = null;
      _categoryFromCatalogue = false;
      _nameGeneration++;
    });
  }

  Future<void> _registerUnknown() async {
    if (_recognition.hasPhoto && _recognition.rejected) return;
    final products = context.read<ProductsViewModel>();
    final name = _name.text.trim();
    if (name.length < 3) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Escribe primero el nombre del producto.'),
        ),
      );
      return;
    }
    await products.loadCategories();
    if (!mounted) return;
    if (products.categories.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'No hay categorías disponibles en este dispositivo. Conserva tus datos y conecta a internet para cargar el catálogo.',
          ),
        ),
      );
      return;
    }
    int? category;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: const Text('Registrar producto manualmente'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Usa esta opción si “$name” no aparece en el catálogo. Confirma su categoría para esta publicación.',
              ),
              const SizedBox(height: 16),
              AgroSelectField<int>(
                initialValue: category,
                decoration: const InputDecoration(
                  labelText: 'Categoría agrícola',
                ),
                options: [
                  for (final item in products.categories)
                    AgroSelectOption(item.id, item.name),
                ],
                onChanged: (value) => update(() => category = value),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: category == null
                  ? null
                  : () => Navigator.pop(context, true),
              child: const Text('Confirmar producto'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || confirmed != true || _name.text.trim() != name) return;
    setState(() {
      _category = category;
      _categoryFromCatalogue = false;
      _identityLocked = true;
      _identityFromImage = false;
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
    if (_checkingConnection ||
        vm.isSubmitting ||
        vm.publicationRequiresReview ||
        _isSelectingImage ||
        _searchingProduct) {
      return;
    }
    if (_recognition.hasPhoto && !_recognition.photoValidated) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'La foto no está validada. Reintenta el análisis, cámbiala o elimínala para continuar.',
          ),
        ),
      );
      return;
    }
    setState(() => _checkingConnection = true);
    final online =
        await (widget.connectionCheck?.call() ?? _recognition.hasConnection());
    if (!mounted) return;
    setState(() => _checkingConnection = false);
    if (!online) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Sin conexión. Conservamos tus datos; vuelve a intentar publicar cuando tengas internet.',
          ),
        ),
      );
      return;
    }
    // La foto puede cambiar mientras se comprueba la conexión.
    if (_recognition.hasPhoto && !_recognition.photoValidated) return;
    // Valida el formulario y delega la publicacion en el ViewModel.
    if (!_key.currentState!.validate() ||
        _category == null ||
        !_identityLocked) {
      if (_category == null || !_identityLocked) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Selecciona un producto del catálogo o confirma el registro manual.',
            ),
          ),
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
        bottomNavigationBar: Consumer<ProductsViewModel>(
          builder: (context, vm, _) => Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: FilledButton.icon(
              onPressed:
                  _checkingConnection ||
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
          ),
        ),
        body: Consumer<ProductsViewModel>(
          builder: (context, vm, _) => SafeArea(
            child: Form(
              key: _key,
              autovalidateMode: AutovalidateMode.onUserInteraction,
              child: SingleChildScrollView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Seleccion y vista previa; se impide publicar mientras se lee la imagen.
                    const Text(
                      'Foto opcional · Buena luz, producto completo y fondo sencillo.',
                    ),
                    const SizedBox(height: 8),
                    ProductImagePicker(
                      enabled: !vm.isSubmitting,
                      storageService: widget.storageService,
                      onLoadingChanged: (loading) {
                        setState(() => _isSelectingImage = loading);
                      },
                      onChanged: (image) {
                        setState(() {
                          if (_selectedImage?.path == image?.path) return;
                          if (_identityFromImage) {
                            _name.clear();
                            _category = null;
                            _categoryFromCatalogue = false;
                            _identityLocked = false;
                            _identityFromImage = false;
                            _nameGeneration++;
                          }
                          if (_imageDescription != null &&
                              _description.text == _imageDescription) {
                            _description.clear();
                          }
                          _imageDescription = null;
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
                        return ProductRecognitionCard(
                          recognition: _recognition,
                          enabled: !vm.isSubmitting,
                          onApply: (name, category, description) => unawaited(
                            _confirmRecognition(name, category, description),
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: 16),
                    // Identificacion del lote y categoria agricola para su clasificacion.
                    ProductSectionHeading(
                      'Información del producto',
                      subtitle: _identityLocked
                          ? 'Producto confirmado'
                          : 'Busca por nombre o selecciona una sugerencia.',
                    ),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed:
                            vm.isSubmitting ||
                                (_recognition.hasPhoto && _recognition.rejected)
                            ? null
                            : _identityLocked
                            ? _correctIdentity
                            : _registerUnknown,
                        icon: Icon(
                          _identityLocked
                              ? Icons.edit_outlined
                              : Icons.add_circle_outline,
                        ),
                        label: Text(
                          _identityLocked
                              ? 'Corregir producto'
                              : 'Mi producto no está en el catálogo',
                        ),
                      ),
                    ),
                    ProductNameField(
                      key: ValueKey(_nameGeneration),
                      controller: _name,
                      readOnly: _identityLocked,
                      search: vm.searchProductNames,
                      enabled: !vm.isSubmitting,
                      onNameChanged: () => setState(() {
                        _category = null;
                        _categoryFromCatalogue = false;
                      }),
                      onSearchingChanged: (searching) =>
                          setState(() => _searchingProduct = searching),
                      onCategoryResolved: (id) => setState(() {
                        if (_identityLocked) return;
                        _category = id;
                        _categoryFromCatalogue = true;
                      }),
                      onSuggestionSelected: () {
                        setState(() {
                          _identityLocked = true;
                          _identityFromImage = false;
                        });
                        context.read<UsageAnalytics?>()?.record(
                          UsageEvent.autocompleteSelected,
                        );
                      },
                    ),
                    const SizedBox(height: 16),
                    AgroSelectField<int>(
                      readOnly: true,
                      validator: (value) => value == null
                          ? 'Confirma un producto para asignar su categoría.'
                          : null,
                      initialValue: _category,
                      decoration: InputDecoration(
                        labelText: 'Categoría agrícola',
                        helperText: _searchingProduct
                            ? 'Esperando el resultado de la búsqueda…'
                            : _categoryFromCatalogue
                            ? 'Asignada por el catálogo agrícola'
                            : _identityLocked
                            ? 'Confirmada manualmente'
                            : 'Se asigna al confirmar el producto',
                        helperMaxLines: 2,
                        prefixIcon: const Icon(Icons.category_outlined),
                        suffixIcon: const Icon(Icons.lock_outline, size: 18),
                      ),
                      options: [
                        for (final category in vm.categories)
                          AgroSelectOption(category.id, category.name),
                      ],
                      onChanged: null,
                    ),
                    const SizedBox(height: 16),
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
                    const SizedBox(height: 8),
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
                      decoration: InputDecoration(
                        labelText: 'Precio unitario (USD)',
                        helperText: _unit == null
                            ? 'Selecciona la unidad de medida'
                            : 'USD por ',
                        prefixIcon: const Icon(Icons.payments_outlined),
                        hintText: '0.00',
                      ),
                      validator: _nonNegative,
                    ),
                    const SizedBox(height: 16),
                    // La descripción es opcional y se comparte entre ambas fases iniciales.
                    TextFormField(
                      controller: _description,
                      minLines: 1,
                      maxLines: 5,
                      maxLength: 500,
                      decoration: const InputDecoration(
                        labelText: 'Descripción (opcional)',
                        helperText: 'Características, calidad o condiciones',
                        helperMaxLines: 3,
                      ),
                      validator: (value) => (value?.runes.length ?? 0) > 500
                          ? 'Máximo 500 caracteres.'
                          : null,
                    ),
                    const SizedBox(height: 16),
                    // Un resultado incierto requiere revisar las publicaciones antes de repetir el alta.
                    if (vm.publicationRequiresReview)
                      Text(
                        vm.errorMessage ?? 'Revisa tus publicaciones antes de volver a publicar.',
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
