import '../../../../core/widgets/agro_select_field.dart';
import '../../../map/data/models/ecuador_administrative_catalog.dart';
import '../widgets/frequent_point_location.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import '../../../../core/behavior/device_features.dart';
import '../../../../core/widgets/permission_notice.dart';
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
  final _map = MapController();
  late final _name = TextEditingController(text: widget.point?.name);
  late LatLng? _point = widget.point?.coordinates ?? widget.initialCoordinates;
  late final _reference = TextEditingController(
    text: widget.point?.details.reference,
  );
  late final _minutes = TextEditingController(
    text: (widget.point?.details.visitMinutes ?? 0).toString(),
  );
  late String _type = widget.point?.details.type ?? 'otro';
  late String? _province = widget.point?.details.provinceCode;
  late String? _canton = widget.point?.details.cantonCode;
  List<EcuadorProvince> _catalog = [];
  bool _checking = true;
  @override
  void initState() {
    super.initState();
    _loadDetails();
  }

  Future<void> _loadDetails() async {
    final capabilities = widget.model.checkMetadata();
    try {
      final rows = await EcuadorAdministrativeCatalog.load();
      if (mounted) _catalog = rows;
    } catch (_) {}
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
  }

  Future<void> _useLocation() async {
    if (_locating || _saving) return;
    final features = DeviceFeatures.instance;
    if (!features.isEnabled(DeviceFeature.location)) {
      showPermissionNotice(context, 'Activa Ubicación para usar tu posición.');
      return;
    }
    final selectionVersion = _selectionVersion;
    setState(() {
      _locating = true;
      _mapError = null;
    });
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        if (mounted) {
          setState(() => _mapError = 'Activa la ubicación del teléfono.');
        }
        return;
      }
      var permission = await Geolocator.checkPermission();
      if (!mounted) return;
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (!mounted) return;
      if (permission != LocationPermission.always &&
          permission != LocationPermission.whileInUse) {
        showPermissionNotice(context, 'Permite el acceso a tu ubicación.');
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
    if (_saving || _locating || _checking) return;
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
      visitMinutes: int.parse(_minutes.text),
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
    if (saved) Navigator.pop(context);
  }

  @override
  void dispose() {
    _name.dispose();
    _reference.dispose();
    _minutes.dispose();
    _map.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ProfileSubpage(
    title: widget.point == null ? 'Nuevo punto' : 'Editar punto',
    child: Column(
      children: [
        Expanded(
          child: Form(
            key: _form,
            child: SingleChildScrollView(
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
                    decoration: const InputDecoration(
                      labelText: 'Nombre o alias',
                    ),
                    validator: (value) => (value?.trim().isEmpty ?? true)
                        ? 'Escribe un nombre.'
                        : null,
                  ),
                  const SizedBox(height: 12),
                  if (!_checking && !widget.model.metadataReady)
                    const Padding(
                      padding: EdgeInsets.only(bottom: 12),
                      child: Text(
                        'Campos ampliados en vista previa: pendientes de habilitación para guardarlos.',
                      ),
                    ),
                  AgroSelectField<String>(
                    initialValue: _type,
                    decoration: const InputDecoration(
                      labelText: 'Tipo de lugar',
                    ),
                    options: [
                      for (final e in placeTypes.entries)
                        AgroSelectOption(e.key, e.value),
                    ],
                    onChanged: _saving
                        ? null
                        : (v) => setState(() => _type = v ?? 'otro'),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _reference,
                    maxLength: 240,
                    enabled: !_saving,
                    decoration: const InputDecoration(
                      labelText: 'Referencia (opcional)',
                      hintText: 'Ej. Frente al parque central',
                    ),
                  ),
                  const SizedBox(height: 12),
                  const SizedBox(height: 8),
                  const Text(
                    'Toca el mapa para marcar el lugar. El punto es privado.',
                  ),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: _locating || _saving ? null : _useLocation,
                      icon: _locating
                          ? const SizedBox.square(
                              dimension: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.my_location),
                      label: const Text('Usar mi ubicación'),
                    ),
                  ),
                  if (_mapError case final error?)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        error,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    )
                  else
                    const SizedBox.shrink(),
                  SizedBox(
                    height: (MediaQuery.sizeOf(context).height * 0.32).clamp(
                      200.0,
                      320.0,
                    ),
                    child: IgnorePointer(
                      ignoring: _saving,
                      child: MapPointPicker(
                        controller: _map,
                        initialCenter: _point ?? const LatLng(-1.67, -78.65),
                        initialZoom: _point == null ? 8.5 : 15,
                        onMapReady: () => _mapReady = true,
                        onSelect: _select,
                        selectedPoint: _point,
                        showTiles: widget.showTiles,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    _point == null
                        ? 'Selecciona una ubicación'
                        : 'Ubicación seleccionada',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  const SizedBox(height: 12),
                  AgroSelectField<String>(
                    initialValue: _province,
                    decoration: const InputDecoration(
                      labelText: 'Provincia (opcional)',
                    ),
                    options: [
                      const AgroSelectOption(null, 'Sin especificar'),
                      for (final p in _catalog)
                        AgroSelectOption(p.code, p.name),
                    ],
                    onChanged: _saving
                        ? null
                        : (v) => setState(() {
                            _province = v;
                            _canton = null;
                          }),
                  ),
                  const SizedBox(height: 12),
                  AgroSelectField<String>(
                    initialValue: _canton,
                    decoration: const InputDecoration(
                      labelText: 'Cantón (opcional)',
                    ),
                    options: [
                      const AgroSelectOption(null, 'Sin especificar'),
                      for (final p in _catalog.where(
                        (p) => p.code == _province,
                      ))
                        for (final c in p.cantons)
                          AgroSelectOption(c.code, c.name),
                    ],
                    onChanged: _saving || _province == null
                        ? null
                        : (v) => setState(() => _canton = v),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _minutes,
                    enabled: !_saving,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Duración habitual de visita',
                      suffixText: 'min',
                    ),
                    validator: (v) {
                      final n = int.tryParse(v ?? '');
                      return n == null || n < 0 || n > 1440
                          ? 'Usa entre 0 y 1440 minutos.'
                          : null;
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_saveError case final error?)
                Text(
                  error,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              FilledButton(
                onPressed: _saving || _locating || _checking ? null : _save,
                child: _saving
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Guardar punto'),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}
