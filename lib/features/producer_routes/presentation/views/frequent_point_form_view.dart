import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_durations.dart';
import '../widgets/journey_feedback.dart';
import '../../../../core/widgets/agro_brand_loading.dart';
import '../widgets/journey_design.dart';

import 'dart:convert';

import '../widgets/visit_duration_selector.dart';
import '../../../map/data/services/administrative_area_resolver.dart';
import '../../../../core/widgets/agro_select_field.dart';
import '../../../map/data/models/ecuador_administrative_catalog.dart';
import '../widgets/frequent_point_location.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import '../../../../core/behavior/device_features.dart';
import '../../data/repositories/journey_location_source.dart';
import '../widgets/journey_location_notice.dart';
import '../../../../core/widgets/unsaved_changes_guard.dart';
import '../../../map/presentation/widgets/map_point_picker.dart';
import '../../../profile/presentation/widgets/profile_subpage.dart';
import '../../data/models/frequent_point.dart';
import '../viewmodels/frequent_points_viewmodel.dart';

class FrequentPointFormView extends StatefulWidget {
  const FrequentPointFormView({
    super.key,
    required this.model,
    required this.showTiles,
    this.point,
    this.initialCoordinates,
  });

  final FrequentPointsViewModel model;
  final FrequentPoint? point;
  final LatLng? initialCoordinates;
  final bool showTiles;

  @override
  State<FrequentPointFormView> createState() => _FrequentPointFormViewState();
}

class _FrequentPointFormViewState extends State<FrequentPointFormView> {
  final _form = GlobalKey<FormState>();
  final _saveMessage = GlobalKey();
  final _guard = GlobalKey<UnsavedChangesGuardState>();
  late String _baseline;
  String get _signature => jsonEncode([
    _name.text,
    _reference.text,
    _minutes,
    _type,
    _point?.latitude,
    _point?.longitude,
  ]);
  final _map = MapController();
  late final _name = TextEditingController(text: widget.point?.name);
  late LatLng? _point = widget.point?.coordinates ?? widget.initialCoordinates;
  late final _reference = TextEditingController(
    text: widget.point?.details.reference,
  );
  late int _minutes = widget.point?.details.visitMinutes ?? 0;
  late String _type = widget.point?.details.type ?? 'otro';
  late String? _province = widget.point?.details.provinceCode;
  late String? _canton = widget.point?.details.cantonCode;
  List<EcuadorProvince> _catalog = [];
  final _areaResolver = AdministrativeAreaResolver();
  final _catalogFuture = EcuadorAdministrativeCatalog.load();
  bool _resolvingArea = false;
  String? _areaStatus;
  int _areaRevision = 0;
  bool _checking = true;
  @override
  void initState() {
    super.initState();
    _baseline = _signature;
    _loadDetails();
  }

  Future<void> _loadDetails() async {
    final capabilities = widget.model.checkMetadata();
    try {
      final rows = await _catalogFuture;
      if (mounted) _catalog = rows;
    } catch (_) {}
    if (mounted && _point != null && _selectionVersion == 0) {
      _resolveArea(_point!);
    }
    await capabilities;
    if (mounted) setState(() => _checking = false);
  }

  bool _mapReady = false;
  bool _locating = false;
  bool _saving = false;
  int _selectionVersion = 0;
  String? _mapError;
  String? _saveError;

  void _select(LatLng point) {
    _selectionVersion++;
    FocusScope.of(context).unfocus();
    setState(() {
      _point = point;
      _province = null;
      _canton = null;
      _mapError = null;
    });
    _resolveArea(point);
  }

  Future<void> _resolveArea(LatLng point) async {
    final revision = ++_areaRevision;
    setState(() {
      _resolvingArea = true;
      _province = null;
      _canton = null;
      _areaStatus = 'Identificando provincia y cantón…';
    });
    try {
      final catalog = await _catalogFuture;
      final match = await _areaResolver.resolve(
        latitude: point.latitude,
        longitude: point.longitude,
      );
      if (!mounted || revision != _areaRevision) return;
      final province = catalog
          .where((p) => p.code == match?.provinceCode)
          .firstOrNull;
      final canton = province?.cantons
          .where((c) => c.code == match?.cantonCode)
          .firstOrNull;
      setState(() {
        _catalog = catalog;
        _province = canton == null ? null : province?.code;
        _canton = canton?.code;
        _areaStatus = canton == null
            ? 'No se pudo determinar la provincia y el cantón de este punto.'
            : null;
      });
    } catch (_) {
      if (mounted && revision == _areaRevision) {
        setState(
          () => _areaStatus = 'No se pudo identificar la división geográfica. No se asignaron datos.',
        );
      }
    } finally {
      if (mounted && revision == _areaRevision) {
        setState(() => _resolvingArea = false);
      }
    }
  }

  Future<void> _useLocation() async {
    if (_locating || _saving) return;
    final features = DeviceFeatures.instance;
    final selectionVersion = _selectionVersion;
    setState(() {
      _locating = true;
      _mapError = null;
    });
    try {
      final access = await JourneyLocationSource().access(request: true);
      if (!mounted) return;
      if (access != JourneyGpsAccess.allowed) {
        showJourneyLocationNotice(context, access);
        return;
      }
      if (!features.isEnabled(DeviceFeature.location) ||
          selectionVersion != _selectionVersion) {
        return;
      }
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 12),
        ),
      );
      if (!mounted ||
          selectionVersion != _selectionVersion ||
          !features.isEnabled(DeviceFeature.location)) {
        return;
      }
      final point = LatLng(position.latitude, position.longitude);
      _select(point);
      if (_mapReady) _map.move(point, 15);
    } catch (_) {
      if (mounted && selectionVersion == _selectionVersion) {
        setState(
          () => _mapError =
              'No se pudo obtener tu ubicación. Puedes tocar el mapa.',
        );
      }
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  Future<void> _save() async {
    if (_saving || _locating || _checking || _resolvingArea) return;
    FocusScope.of(context).unfocus();
    final nameValid = _form.currentState!.validate();
    final point = _point;
    if (point == null) {
      setState(() => _mapError = 'Selecciona un punto en el mapa.');
      return;
    }
    if (!nameValid) return;
    setState(() {
      _saving = true;
      _saveError = null;
    });
    final details = FrequentPointDetails(
      type: _type,
      reference: _reference.text.trim().isEmpty ? null : _reference.text.trim(),
      visitMinutes: _minutes,
      provinceCode: _province,
      cantonCode: _canton,
    );
    final previous = widget.point?.details ?? const FrequentPointDetails();
    final changed = details.toMap().toString() != previous.toMap().toString();
    if (!widget.model.metadataReady && changed) {
      setState(() {
        _saving = false;
        _saveError = 'Los campos ampliados requieren la migración pendiente de aprobación.';
      });
      _revealSaveError();
      return;
    }
    final saved = await widget.model.save(
      id: widget.point?.id,
      name: _name.text,
      coordinates: point,
      details: widget.model.metadataReady ? details : null,
    );
    if (!mounted) return;
    setState(() {
      _saving = false;
      if (!saved) _saveError = 'No se pudo guardar el punto. Intenta de nuevo.';
    });
    if (saved) {
      await _guard.currentState?.leave(saved: true);
    } else {
      _revealSaveError();
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _reference.dispose();
    _map.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      JourneyDesign(builder: _buildJourneyContent);

  void _revealSaveError() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _saveMessage.currentContext;
      if (mounted && target != null) {
        Scrollable.ensureVisible(
          target,
          duration: AppDurations.resolve(
            context,
            const Duration(milliseconds: 180),
          ),
        );
      }
    });
  }

  String get _areaLabel => _province == null
      ? 'Sin identificar'
      : [
          for (final p in _catalog.where((p) => p.code == _province)) ...[
            for (final c in p.cantons.where((c) => c.code == _canton)) c.name,
            p.name,
          ],
        ].join(', ');

  Widget _buildJourneyContent(BuildContext context) => UnsavedChangesGuard(
    key: _guard,
    isDirty: () => _signature != _baseline,
    isBusy: () => _saving,
    builder: (context, back) => ProfileSubpage(
      neutral: false,
      onBack: back,
      backEnabled: !_saving,
      title: widget.point == null ? 'Nuevo punto' : 'Editar punto',
      child: Column(
        children: [
          Expanded(
            child: Form(
              key: _form,
              child: SingleChildScrollView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextFormField(
                      controller: _name,
                      enabled: !_saving,
                      maxLength: 80,
                      maxLengthEnforcement: MaxLengthEnforcement.enforced,
                      textCapitalization: TextCapitalization.sentences,
                      textInputAction: TextInputAction.done,
                      decoration: const InputDecoration(
                        labelText: 'Nombre o alias',
                        counterText: '',
                      ),
                      validator: (value) => (value?.trim().isEmpty ?? true)
                          ? 'Escribe un nombre.'
                          : null,
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        Text(
                          'Ubicación',
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        TextButton.icon(
                          onPressed: _locating || _saving ? null : _useLocation,
                          icon: _locating
                              ? const SizedBox(
                                  width: 24,
                                  child: AgroBrandProgress(width: 24),
                                )
                              : const Icon(Icons.my_location),
                          label: const Text('Usar mi ubicación'),
                        ),
                      ],
                    ),
                    if (_mapError case final error?)
                      JourneyFeedback(error, isError: true),
                    SizedBox(
                      height: (MediaQuery.sizeOf(context).height * .36).clamp(
                        200.0,
                        320.0,
                      ),
                      child: IgnorePointer(
                        ignoring: _saving,
                        child: Semantics(
                          label: 'Seleccionar ubicación del punto',
                          hint:
                              'Toca el mapa para colocar o mover el marcador.',
                          child: MapPointPicker(
                            controller: _map,
                            initialCenter:
                                _point ?? const LatLng(-1.67, -78.65),
                            initialZoom: _point == null ? 8.5 : 15,
                            onMapReady: () => _mapReady = true,
                            onSelect: _select,
                            selectedPoint: _point,
                            showTiles: widget.showTiles,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Semantics(
                      container: true,
                      label: 'Provincia y cantón detectados automáticamente',
                      child: InputDecorator(
                        decoration: const InputDecoration(
                          labelText: 'Provincia y cantón',
                          enabled: false,
                          suffixIcon: Icon(
                            Icons.lock_outline,
                            color: AppColors.textSecondary,
                            size: 18,
                          ),
                        ),
                        child: Text(
                          _point == null
                              ? 'Selecciona un punto en el mapa'
                              : _areaLabel,
                        ),
                      ),
                    ),
                    if (_areaStatus case final status?)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          status,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                    const SizedBox(height: 16),
                    AgroSelectField<String>(
                      initialValue: _type,
                      decoration: InputDecoration(
                        labelText: 'Tipo de lugar',
                        prefixIcon: Icon(placeIcon(_type)),
                      ),
                      options: [
                        for (final e in placeTypes.entries)
                          AgroSelectOption(e.key, e.value),
                      ],
                      onChanged: _saving
                          ? null
                          : (v) => setState(() => _type = v ?? 'otro'),
                    ),
                    const SizedBox(height: 8),
                    ExpansionTile(
                      title: const Text('Referencia y duración'),
                      tilePadding: EdgeInsets.zero,
                      enabled: !_saving,
                      initiallyExpanded:
                          widget.point?.details.reference != null ||
                          _minutes > 0,
                      maintainState: true,
                      onExpansionChanged: (expanded) {
                        if (!expanded) FocusScope.of(context).unfocus();
                      },
                      children: [
                        TextFormField(
                          controller: _reference,
                          maxLength: 240,
                          enabled: !_saving,
                          minLines: 1,
                          maxLines: 3,
                          textCapitalization: TextCapitalization.sentences,
                          decoration: const InputDecoration(
                            labelText: 'Referencia (opcional)',
                            hintText: 'Ej. Frente al parque central',
                            counterText: '',
                          ),
                        ),
                        const SizedBox(height: 16),
                        VisitDurationSelector(
                          value: _minutes,
                          enabled: !_saving,
                          onChanged: (v) => setState(() => _minutes = v),
                        ),
                        const SizedBox(height: 8),
                      ],
                    ),
                    if (!_checking && !widget.model.metadataReady)
                      const JourneyFeedback(
                        'Los campos ampliados aún no se pueden guardar en el servidor.',
                        icon: Icons.info_outline,
                      ),
                    const SizedBox(height: 8),
                    Text(
                      'Lugar privado · solo tú puedes verlo.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    if (_saveError case final error?)
                      Padding(
                        key: _saveMessage,
                        padding: const EdgeInsets.only(top: 8),
                        child: JourneyFeedback(error, isError: true),
                      ),
                  ],
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: _saving || _locating || _checking || _resolvingArea
                    ? null
                    : _save,
                child: _saving
                    ? const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(
                            width: 24,
                            child: AgroBrandProgress(width: 24),
                          ),
                          SizedBox(width: 12),
                          Flexible(child: Text('Guardando…')),
                        ],
                      )
                    : const Text('Guardar punto'),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
