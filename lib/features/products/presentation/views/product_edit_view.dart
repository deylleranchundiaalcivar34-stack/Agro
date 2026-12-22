import '../../../../core/widgets/agro_feedback.dart';
// Edicion completa o solo de cantidad de una publicacion perteneciente al productor activo.

import 'package:flutter/material.dart';

import 'package:go_router/go_router.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:provider/provider.dart';
import 'package:image_picker/image_picker.dart';

import '../widgets/agricultural_type_selector.dart';
import '../widgets/product_image_picker.dart';
import '../widgets/product_delete_button.dart';
import '../widgets/product_permanent_delete_button.dart';
import '../widgets/product_scaffold.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/network/agro_image_source.dart';
import '../../../../core/constants/app_routes.dart';
import '../../../../core/widgets/agro_page_app_bar.dart';
import '../../../../core/widgets/agro_select_field.dart';
import '../../../../core/widgets/agro_ui.dart';
import '../../../../core/widgets/skeleton_block.dart';
import '../../data/models/agricultural_product.dart';
import '../../data/models/agricultural_type.dart';
import '../../data/models/phase_proposal.dart';
import '../../data/models/product_quantity.dart';
import '../../data/models/product_unit.dart';
import '../../data/models/product_inventory.dart';
import '../../data/services/product_inventory_service.dart';
import '../widgets/product_quantity_fields.dart';
import '../../../auth/presentation/viewmodels/auth_viewmodel.dart';
import '../viewmodels/phase_viewmodel.dart';
import '../viewmodels/products_viewmodel.dart';

/// Edita una publicacion propia conservando su fase comercial.
class ProductEditView extends StatefulWidget {
  const ProductEditView({
    super.key,
    required this.productId,
    this.quantityOnly = false,
    this.informationOnly = false,
    this.inventoryAvailable = inventoryEnabled,
    this.typesEnabled,
  });
  final String productId;
  // Permite reutilizar la pantalla para una actualizacion limitada a cantidad y unidad.
  final bool quantityOnly;
  final bool informationOnly;
  final bool inventoryAvailable;
  final bool? typesEnabled;
  @override
  State<ProductEditView> createState() => _ProductEditViewState();
}

// Conserva los valores precargados y la fotografia nueva hasta confirmar el guardado.
class _ProductEditViewState extends State<ProductEditView> {
  final _key = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _description = TextEditingController();
  final _quantity = TextEditingController();
  final _price = TextEditingController();
  AgriculturalProduct? _product;
  String? _loadError;
  bool _legacyInventoryEdit = false;
  ProductUnit? _unit;
  int? _category;
  int? _initialReferenceId;
  int? _selectedReferenceId;
  int _periodRevision = 0;
  ProductPeriodStatus? _periodStatus;
  bool _classificationLoaded = false;
  XFile? _selectedImage;
  bool _isSelectingImage = false;
  DateTime? _harvest;

  bool get _typesEnabled => widget.typesEnabled ?? agriculturalTypesEnabled;
  @override
  void initState() {
    super.initState();
    // Carga las categorias que se mostraran en el selector del formulario.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load();
    });
  }

  @override
  void dispose() {
    // Libera los controladores asociados a los campos de texto.
    _name.dispose();
    _description.dispose();
    _quantity.dispose();
    _price.dispose();
    super.dispose();
  }

  /// Obtiene el producto, comprueba acceso y precarga los campos editables.
  Future<void> _load() async {
    setState(() {
      _loadError = null;
      _product = null;
    });
    try {
      final vm = context.read<ProductsViewModel>();
      if (!widget.quantityOnly) await vm.loadCategories();
      final product = await vm.getProduct(widget.productId);
      if (!mounted) return;
      final auth = context.read<AuthViewModel>();
      if (product == null ||
          product.producerId != auth.currentUser?.id ||
          auth.selectedRole != UserRole.producer) {
        throw StateError('Solo puedes editar tus publicaciones.');
      }
      if (!widget.quantityOnly &&
          !vm.categories.any((c) => c.id == product.categoryId)) {
        throw StateError(
          'No se pudieron cargar las categorias. Intenta de nuevo.',
        );
      }
      // Proteger el saldo también si la interfaz de movimientos está apagada.
      var legacyInventoryEdit = !widget.informationOnly && product.isPresale;
      if (!widget.informationOnly &&
          !product.isOrganic &&
          (widget.inventoryAvailable ||
              product.isDirectSale ||
              product.isAlternativeChannels)) {
        try {
          legacyInventoryEdit = !(await vm.readInventory(product.id))
              .incorporated;
        } on InventoryException catch (failure) {
          legacyInventoryEdit = product.isPresale && failure.unavailable;
        } catch (_) {
          legacyInventoryEdit = false;
        }
        if (!mounted) return;
      }
      ProductPeriodStatus? periodStatus;
      var classificationLoaded = false;
      if (_typesEnabled && !widget.quantityOnly && !product.isOrganic) {
        final phases = context.read<PhaseViewModel?>();
        if (phases != null) {
          try {
            periodStatus = await phases.inspectProductPeriod(widget.productId);
            classificationLoaded = true;
          } catch (_) {
            // Mantener la edición operativa aunque FASE-07.3 no esté instalada todavía.
          }
        }
        if (!mounted) return;
      }
      setState(() {
        _legacyInventoryEdit = legacyInventoryEdit;
        _product = product;
        _name.text = product.name;
        _description.text = product.description ?? '';
        _quantity.text = product.availableQuantity.toString();
        _price.text = product.unitPrice.toString();
        _unit = product.unit;
        _category = product.categoryId;
        _periodStatus = periodStatus;
        _initialReferenceId = periodStatus?.referencia;
        _selectedReferenceId = periodStatus?.referencia;
        _periodRevision = periodStatus?.revision ?? 0;
        _classificationLoaded = classificationLoaded;
        _harvest = product.estimatedHarvestDate;
      });
    } catch (_) {
      if (mounted) {
        setState(
          () => _loadError = 'No se pudo cargar la publicacion o no tienes permiso para editarla.',
        );
      }
    }
  }

  /// Permite conservar fechas historicas o lejanas ya presentes en la publicacion.
  Future<void> _pickDate() async {
    // La fecha de cosecha es opcional y se limita a los proximos cinco anos.
    final value = await showDatePicker(
      context: context,
      firstDate: _harvest != null && _harvest!.isBefore(DateTime.now())
          ? _harvest!
          : DateTime.now(),
      lastDate: DateTime(
        (_harvest?.year ?? DateTime.now().year) > DateTime.now().year + 5
            ? _harvest!.year + 1
            : DateTime.now().year + 5,
      ),
      initialDate: _harvest ?? DateTime.now(),
    );
    if (value != null && mounted) setState(() => _harvest = value);
  }

  /// Selecciona la operacion de cantidad o edicion completa y comunica su resultado.
  Future<void> _submit() async {
    // Bloquear tambien llamadas repetidas mientras se selecciona una imagen o se guarda.
    if (context.read<ProductsViewModel>().isSubmitting || _isSelectingImage) {
      return;
    }
    // El modo reducido evita enviar nombre, precio, categoria, estado y fotografias.
    if (widget.quantityOnly) {
      if (!_legacyInventoryEdit) return;
      if (!_key.currentState!.validate()) return;
      final vm = context.read<ProductsViewModel>();
      final ok = await vm.updateQuantity(
        widget.productId,
        ProductQuantity.parse(_quantity.text),
        unit: _unit,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showAgroSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          backgroundColor: ok ? AppColors.primary : AppColors.error,
          content: Text(
            ok
                ? 'Cantidad disponible actualizada correctamente'
                : vm.errorMessage ?? 'No se pudo actualizar la cantidad.',
          ),
        ),
      );
      if (ok) context.pop(true);
      return;
    }
    // Valida el formulario y delega la publicacion en el ViewModel.
    if (!_key.currentState!.validate() || _category == null) {
      if (_category == null) {
        ScaffoldMessenger.of(context).showAgroSnackBar(
          const SnackBar(content: Text('Selecciona una categoría.')),
        );
      }
      return;
    }
    // Un guardado de metadatos no vuelve a enviar el saldo leído.
    final product = _product!;
    final enteredQuantity = _legacyInventoryEdit
        ? ProductQuantity.parse(_quantity.text)
        : null;
    final stockEdited =
        enteredQuantity != null &&
        (enteredQuantity != product.availableQuantity || _unit != product.unit);
    final ok = await context.read<ProductsViewModel>().updateProduct(
      productId: widget.productId,
      isPublished: _product!.isPublished,
      name: _name.text,
      description: _description.text,
      image: _selectedImage,
      categoryId: _category!,
      quantity: stockEdited ? enteredQuantity : null,
      unit: _unit,
      price: double.parse(_price.text.replaceAll(',', '.')),
      harvest: _harvest,
    );
    if (!mounted) return;
    if (ok) {
      if (_typesEnabled &&
          _classificationLoaded &&
          _selectedReferenceId != _initialReferenceId) {
        final phases = context.read<PhaseViewModel?>();
        if (phases != null) {
          try {
            await phases.classifyProduct(
              productId: widget.productId,
              referenceId: _selectedReferenceId,
              expectedRevision: _periodRevision,
            );
          } catch (e) {
            if (!mounted) return;
            ScaffoldMessenger.of(context).showAgroSnackBar(
              SnackBar(
                content: Text(
                  'Publicación actualizada, pero no se pudo actualizar la clasificación (${PhaseViewModel.message(e)}).',
                ),
              ),
            );
            context.pop(true);
            return;
          }
        }
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showAgroSnackBar(
        SnackBar(content: Text('Publicacion actualizada correctamente')),
      );
      context.pop(true);
    } else {
      ScaffoldMessenger.of(context).showAgroSnackBar(
        SnackBar(
          content: Text(
            context.read<ProductsViewModel>().errorMessage ??
                'No se pudo guardar.',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    // Comprobar tambien la sesion si cambia mientras el formulario esta abierto.
    final producer = context.select<AuthViewModel, bool>(
      (auth) =>
          auth.selectedRole == UserRole.producer &&
          (_product == null || auth.currentUser?.id == _product!.producerId),
    );
    if (!producer) {
      return ProductScaffold(
        appBar: const AgroPageAppBar(title: 'Editar producto'),
        body: const Center(child: Text('Esta accion es para productores.')),
      );
    }
    // La edicion espera la carga inicial y ofrece reintento si no se pudo completar.
    if (_product == null && producer) {
      return ProductScaffold(
        appBar: const AgroPageAppBar(title: 'Editar producto'),
        body: Center(
          child: _loadError == null
              ? ListView(
                  padding: const EdgeInsets.all(16),
                  children: List.generate(
                    5,
                    (_) => const Padding(
                      padding: EdgeInsets.only(bottom: 16),
                      child: SkeletonBlock(height: 56),
                    ),
                  ),
                )
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(_loadError!),
                    TextButton(
                      onPressed: _load,
                      child: const Text('Reintentar'),
                    ),
                  ],
                ),
        ),
      );
    }
    if (widget.quantityOnly && !_legacyInventoryEdit) {
      return ProductScaffold(
        appBar: const AgroPageAppBar(title: 'Editar cantidad'),
        body: const Center(
          child: Text(
            'Consulta Inventario para gestionar la cantidad y la unidad.',
          ),
        ),
      );
    }
    if (widget.quantityOnly) return _quantityForm(context);
    final product = _product!;
    // Impide salir durante el guardado y bloquea la edicion simultanea de los campos.
    return PopScope(
      canPop: !context.watch<ProductsViewModel>().isSubmitting,
      child: ProductScaffold(
        backgroundColor: AppColors.background,
        appBar: const AgroPageAppBar(title: 'Editar producto'),
        body: Consumer<ProductsViewModel>(
          builder: (context, vm, _) => SafeArea(
            child: AbsorbPointer(
              absorbing: vm.isSubmitting,
              child: Form(
                key: _key,
                // Mantener campos y vista previa montados evita perder seleccion o validadores al desplazarse.
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Cabecera compacta: foto actual o nueva y opcion para deshacer el cambio local.
                      const ProductSectionHeading(
                        'Fotografía',
                        subtitle:
                            'Opcional · Usa una foto clara de tu producto.',
                      ),
                      ProductImagePicker(
                        productName: _product!.name,
                        initialImageUrl: _product!.imagenUrl,
                        enabled: !vm.isSubmitting,
                        onLoadingChanged: (loading) =>
                            setState(() => _isSelectingImage = loading),
                        onChanged: (image) =>
                            setState(() => _selectedImage = image),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'Fase actual: ${_product!.phaseName}. Se conservara al guardar.',
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                      const SizedBox(height: 24),
                      const ProductSectionHeading('Información del producto'),
                      TextFormField(
                        controller: _name,
                        textCapitalization: TextCapitalization.words,
                        decoration: const InputDecoration(
                          labelText: 'Nombre del producto',
                          helperText: 'Obligatorio',
                          hintText: 'Ej. Aguacate Hass',
                          prefixIcon: Icon(Icons.eco_outlined),
                        ),
                        validator: (v) => v == null || v.trim().length < 3
                            ? 'Escribe un nombre de al menos 3 caracteres.'
                            : null,
                      ),
                      const SizedBox(height: 16),
                      AgroSelectField<int>(
                        initialValue: _category,
                        decoration: const InputDecoration(
                          labelText: 'Categoría agrícola',
                          helperText: 'Obligatorio',
                          prefixIcon: Icon(Icons.category_outlined),
                        ),
                        options: [
                          for (final category in vm.categories)
                            AgroSelectOption(category.id, category.name),
                        ],
                        onChanged: vm.catalogueStatus == ProductsStatus.loading
                            ? null
                            : (value) => setState(() {
                                if (_category != value) {
                                  _selectedReferenceId = null;
                                }
                                _category = value;
                              }),
                        validator: (value) =>
                            value == null ? 'Selecciona una categoría.' : null,
                      ),
                      if (_typesEnabled && _classificationLoaded) ...[
                        const SizedBox(height: 16),
                        if (_periodStatus != null)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: AgroPanel(
                              color: AppColors.primarySurface,
                              child: Text(
                                'Regla efectiva actual: ${_periodStatus!.originLabel}'
                                '${_periodStatus!.duracion != null ? ' · Duración ${_periodStatus!.duracion} d' : ''}',
                              ),
                            ),
                          ),
                        AgriculturalTypeSelector(
                          categoryId: _category,
                          selectedReferenceId: _selectedReferenceId,
                          enabled: widget.typesEnabled,
                          readOnly: vm.isSubmitting,
                          clearIncompatibleOnLoad: _category != product.categoryId,
                          onChanged: (item) => setState(
                            () => _selectedReferenceId = item?.referencia,
                          ),
                        ),
                        if (_selectedReferenceId != _initialReferenceId)
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Text(
                              'Al cambiar el tipo agrícola, puede actualizarse la fecha estimada de revisión comercial sin reiniciar los días de fase ni alterar pedidos o reservas.',
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(color: AppColors.textSecondary),
                            ),
                          ),
                      ],
                      const SizedBox(height: 16),
                      // Un texto vacío elimina la descripción sin alterar la fase.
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
                      // Cantidad y unidad se validan juntas segun las reglas compartidas.
                      const ProductSectionHeading('Disponibilidad y precio'),
                      if (_legacyInventoryEdit)
                        ProductQuantityFields(
                          controller: _quantity,
                          unit: _unit,
                          onUnitChanged: (unit) => setState(() => _unit = unit),
                          enabled: !vm.isSubmitting,
                          label: _product!.quantityLabel,
                        )
                      else
                        const Text(
                          'Cantidad y unidad se gestionan desde Inventario.',
                        ),
                      const SizedBox(height: 16),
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
                      OutlinedButton.icon(
                        onPressed: _pickDate,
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
                      // Quitar una fecha opcional se transmite como NULL explicito al repositorio.
                      if (_harvest != null)
                        TextButton.icon(
                          onPressed: () => setState(() => _harvest = null),
                          icon: const Icon(Icons.event_busy_outlined),
                          label: const Text('Quitar fecha de cosecha'),
                        ),
                      if ((_product?.fotografias.length ?? 0) > 1) ...[
                        const SizedBox(height: 16),
                        Text(
                          'Otras fotografias (se conservan)',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final url in _product!.fotografias.skip(1))
                              SizedBox(
                                width: 96,
                                height: 72,
                                child: CachedNetworkImage(
                                  imageUrl: AgroImageSource.thumbnail(
                                    url,
                                    AgroImageSource.pixels(
                                      96,
                                      MediaQuery.devicePixelRatioOf(context),
                                    ),
                                  ),
                                  memCacheWidth: AgroImageSource.pixels(
                                    96,
                                    MediaQuery.devicePixelRatioOf(context),
                                  ),
                                  fit: BoxFit.cover,
                                  errorWidget: (_, _, _) =>
                                      const Icon(Icons.broken_image_outlined),
                                ),
                              ),
                          ],
                        ),
                      ],
                      if (!widget.informationOnly) ...[
                        const SizedBox(height: 24),
                        const Divider(),
                        const ProductSectionHeading('Publicación'),
                        Text(
                          product.isPublished
                              ? 'Visible en el catálogo'
                              : 'Oculta en el catálogo',
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                        if (!product.isOrganic) ...[
                          const SizedBox(height: 8),
                          ProductDeleteButton(
                            product: product,
                            onDeleted: () => setState(() {
                              _product = product.withVisibility(
                                !product.isPublished,
                              );
                            }),
                          ),
                        ],
                        const SizedBox(height: 16),
                        ProductPermanentDeleteButton(
                          product: product,
                          busy: vm.isSubmitting,
                          onConfirmed: (name) =>
                              vm.permanentlyDeleteProduct(product.id, name),
                          errorMessage: () => vm.errorMessage,
                          onDeleted: () =>
                              context.go('${AppRoutes.products}?mine=true'),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        // Las acciones respetan el area segura y suben sobre el teclado cuando aparece.
        bottomNavigationBar: Consumer<ProductsViewModel>(
          builder: (context, vm, _) => SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  FilledButton.icon(
                    onPressed: vm.isSubmitting || _isSelectingImage
                        ? null
                        : _submit,
                    icon: vm.isSubmitting
                        ? const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.save_outlined),
                    label: Text(
                      vm.isSubmitting ? 'Guardando...' : 'Guardar cambios',
                    ),
                  ),
                  TextButton(
                    onPressed: vm.isSubmitting ? null : () => context.pop(),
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

  /// Formulario reducido que muestra el contexto del lote y modifica cantidad y unidad.
  Widget _quantityForm(BuildContext context) {
    final vm = context.watch<ProductsViewModel>();
    final product = _product!;
    // Impide salir durante el guardado y bloquea la edicion simultanea de los campos.
    return PopScope(
      canPop: !vm.isSubmitting,
      child: ProductScaffold(
        backgroundColor: AppColors.background,
        appBar: const AgroPageAppBar(title: 'Actualizar cantidad'),
        body: SafeArea(
          child: AbsorbPointer(
            absorbing: vm.isSubmitting,
            child: Form(
              key: _key,
              child: ListView(
                padding: const EdgeInsets.all(24),
                children: [
                  Text(
                    product.name,
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Fase: ${product.phaseName}',
                    style: Theme.of(context).textTheme.bodyLarge,
                  ),
                  Text(
                    'Precio unitario: USD ${product.unitPrice.toStringAsFixed(2)}',
                  ),
                  Text(
                    '${product.quantityLabel} actual: ${product.quantityWithUnit}',
                  ),
                  if (product.harvestLabel != null)
                    Text('Cosecha estimada: ${product.harvestLabel}'),
                  const SizedBox(height: 24),
                  const ProductSectionHeading('Disponibilidad y precio'),
                  ProductQuantityFields(
                    controller: _quantity,
                    unit: _unit,
                    label: product.quantityLabel,
                    enabled: !vm.isSubmitting,
                    onUnitChanged: (unit) => setState(() => _unit = unit),
                  ),
                  const SizedBox(height: 24),
                  FilledButton.icon(
                    onPressed: vm.isSubmitting ? null : _submit,
                    icon: vm.isSubmitting
                        ? const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.save_outlined),
                    label: Text(
                      vm.isSubmitting ? 'Guardando...' : 'Guardar cantidad',
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: vm.isSubmitting ? null : () => context.pop(),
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

  /// Valida el precio sin permitir negativos ni valores no finitos.
  String? _nonNegative(String? v) {
    // El precio admite cero; se normaliza la coma decimal antes de analizarlo.
    final n = double.tryParse((v ?? '').replaceAll(',', '.'));
    return n == null || !n.isFinite || n < 0
        ? 'Ingresa un precio valido.'
        : null;
  }

  /// Formatea la fecha visible sin modificar su almacenamiento.
  String _date(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
}
