import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import '../../../../core/behavior/device_features.dart';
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
  });

  final FrequentPointsViewModel model;
  final FrequentPoint? point;
  final bool showTiles;

  @override
  State<FrequentPointFormView> createState() => _FrequentPointFormViewState();
}

class _FrequentPointFormViewState extends State<FrequentPointFormView> {
  final _form = GlobalKey<FormState>();
  final _map = MapController();
  late final _name = TextEditingController(text: widget.point?.name);
  late LatLng? _point = widget.point?.coordinates;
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
      _mapError = null;
    });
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
      // Respeta la preferencia guardada antes de solicitar ubicación.
      await features.load();
      if (!mounted || selectionVersion != _selectionVersion) return;
      if (!features.isEnabled(DeviceFeature.location)) {
        setState(() => _mapError = 'Activa Ubicación para usar tu posición.');
        return;
      }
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
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('Permite el acceso a tu ubicación.'),
            action: SnackBarAction(
              label: 'Abrir permisos',
              onPressed: Geolocator.openAppSettings,
            ),
          ),
        );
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
    if (_saving || _locating) return;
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
    final saved = await widget.model.save(
      id: widget.point?.id,
      name: _name.text,
      coordinates: point,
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
                    height: (MediaQuery.sizeOf(context).height * 0.4).clamp(
                      224.0,
                      420.0,
                    ),
                    child: IgnorePointer(
                      ignoring: _saving,
                      child: MapPointPicker(
                        controller: _map,
                        initialCenter: _point ?? const LatLng(-1.67, -78.65),
                        initialZoom: widget.point == null ? 8.5 : 15,
                        onMapReady: () => _mapReady = true,
                        onSelect: _select,
                        selectedPoint: _point,
                        showTiles: widget.showTiles,
                      ),
                    ),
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
                onPressed: _saving || _locating ? null : _save,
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
