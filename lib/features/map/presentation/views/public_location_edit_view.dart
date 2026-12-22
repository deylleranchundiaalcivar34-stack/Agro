import '../../../../core/widgets/agro_feedback.dart';
import '../../../../core/widgets/agro_brand_loading.dart';
import '../../../producer_routes/presentation/widgets/journey_design.dart';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:geolocator/geolocator.dart';
import 'package:provider/provider.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/network/supabase_service.dart';
import '../../../auth/presentation/viewmodels/auth_viewmodel.dart';
import '../../data/models/ecuador_administrative_catalog.dart';
import '../../data/models/public_producer_location.dart';
import '../../data/repositories/public_location_repository.dart';
import '../../data/services/administrative_area_resolver.dart';
import '../widgets/map_point_picker.dart';
import '../../../profile/presentation/widgets/profile_subpage.dart';

class PublicLocationEditView extends StatefulWidget {
  const PublicLocationEditView({
    super.key,
    this.repository,
    this.showTiles = true,
  });
  final PublicLocationRepository? repository;
  final bool showTiles;
  @override
  State<PublicLocationEditView> createState() => _PublicLocationEditViewState();
}

class _PublicLocationEditViewState extends State<PublicLocationEditView> {
  late final _repository =
      widget.repository ??
      PublicLocationRepository(supabaseService: SupabaseService());
  final _resolver = AdministrativeAreaResolver();
  final _alias = TextEditingController();
  final _map = MapController();
  List<EcuadorProvince> _catalog = [];
  PublicProducerLocation? _saved;
  LatLng? _point;
  String? _province, _canton, _error;
  bool _loading = true,
      _busy = false,
      _resolving = false,
      _selecting = true,
      _ready = false;
  int _revision = 0;
  bool get _valid =>
      !_loading &&
      !_busy &&
      !_resolving &&
      _point != null &&
      _province != null &&
      _canton != null &&
      _alias.text.trim().isNotEmpty &&
      _alias.text.trim().length <= 80;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      _catalog = await EcuadorAdministrativeCatalog.load();
      final saved = await _repository.getMine();
      if (!mounted) return;
      _saved = saved;
      _alias.text =
          saved?.alias ?? context.read<AuthViewModel?>()?.displayName ?? '';
      if (saved != null) await _select(LatLng(saved.latitude, saved.longitude));
    } catch (_) {
      if (mounted) _error = 'No se pudo cargar tu ubicación comercial. Vuelve a abrir esta pantalla.';
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _select(LatLng point) async {
    final revision = ++_revision;
    // El esquema público conserva dos decimales: resolver y mostrar ese mismo punto.
    final published = LatLng(
      (point.latitude * 100).round() / 100,
      (point.longitude * 100).round() / 100,
    );
    setState(() {
      _point = published;
      _province = null;
      _canton = null;
      _selecting = false;
      _resolving = true;
      _error = null;
    });
    try {
      final match = await _resolver.resolve(
        latitude: published.latitude,
        longitude: published.longitude,
      );
      if (!mounted || revision != _revision) return;
      final province = _catalog
          .where((p) => p.code == match?.provinceCode)
          .firstOrNull;
      final canton = province?.cantons
          .where((c) => c.code == match?.cantonCode)
          .firstOrNull;
      setState(() {
        _province = province?.name;
        _canton = canton?.name;
        if (province == null || canton == null) _error = 'No hay información suficiente para este punto. Cambia la ubicación para guardar.';
      });
    } catch (_) {
      if (mounted && revision == _revision)
        setState(
          () => _error = 'No se pudo identificar este punto. Cambia la ubicación e inténtalo de nuevo.',
        );
    } finally {
      if (mounted && revision == _revision) setState(() => _resolving = false);
    }
  }

  void _clear() {
    _revision++;
    setState(() {
      _point = null;
      _province = null;
      _canton = null;
      _selecting = true;
      _resolving = false;
      _error = null;
    });
  }

  Future<void> _cancel() async {
    _clear();
    final saved = _saved;
    if (saved == null) return;
    _alias.text = saved.alias;
    await _select(LatLng(saved.latitude, saved.longitude));
    if (mounted && _ready) _map.move(_point!, 12);
  }

  Future<void> _current() async {
    if (_busy || !_selecting) return;
    final revision = _revision;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (!await Geolocator.isLocationServiceEnabled())
        throw StateError('Activa la ubicación del teléfono.');
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied)
        permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        throw StateError(
          'Permite la ubicación o selecciona un punto en el mapa.',
        );
      }
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          timeLimit: Duration(seconds: 20),
        ),
      );
      if (!mounted || revision != _revision) return;
      await _select(LatLng(position.latitude, position.longitude));
      if (mounted && _ready) _map.move(_point!, 12);
    } catch (error) {
      if (mounted && revision == _revision)
        setState(
          () => _error = error is StateError
              ? error.message.toString()
              : 'No se pudo obtener tu ubicación. Usa el mapa.',
        );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    if (!_valid) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final saved = await _repository.saveMineWithAdministrativeArea(
        alias: _alias.text.trim(),
        province: _province!,
        canton: _canton!,
        latitude: _point!.latitude,
        longitude: _point!.longitude,
      );
      if (!mounted) return;
      setState(() {
        _saved = saved;
        _selecting = false;
      });
      ScaffoldMessenger.of(context).showAgroSnackBar(
        const SnackBar(content: Text('Ubicación comercial guardada.')),
      );
    } catch (_) {
      if (mounted)
        setState(() => _error = 'No se pudo guardar. Revisa tu conexión.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _remove() async {
    setState(() => _busy = true);
    try {
      await _repository.removeMine();
      if (!mounted) return;
      _saved = null;
      _clear();
    } catch (_) {
      if (mounted)
        setState(() => _error = 'No se pudo retirar la ubicación comercial.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _field(String label, String? value) => TextFormField(
    key: ValueKey('$label:$value'),
    initialValue: value ?? 'Sin información',
    readOnly: true,
    style: Theme.of(context).textTheme.bodyMedium
        ?.copyWith(color: AppColors.textPrimary),
    decoration: InputDecoration(
      labelText: label,
      isDense: true,
      filled: true,
      fillColor: AppColors.divider.withValues(alpha: .35),
      suffixIcon: const Icon(
        Icons.lock_outline,
        size: 18,
        color: AppColors.textSecondary,
      ),
      border: const OutlineInputBorder(
        borderSide: BorderSide(color: AppColors.inputBorder),
      ),
      enabledBorder: const OutlineInputBorder(
        borderSide: BorderSide(color: AppColors.inputBorder),
      ),
      focusedBorder: const OutlineInputBorder(
        borderSide: BorderSide(color: AppColors.inputBorder),
      ),
    ),
  );

  @override
  void dispose() {
    _revision++;
    _alias.dispose();
    _map.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => JourneyDesign(builder: _buildContent);

  Widget _buildContent(BuildContext context) => ProfileSubpage(
    neutral: false,
    title: 'Mi ubicación comercial',
    child: _loading
        ? const Center(
            child: AgroBrandLoading('Cargando ubicación…', compact: true),
          )
        : Column(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'Tu punto comercial',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Elige un punto público aproximado. No cambia con tus desplazamientos ni con las paradas de Recorridos.',
                      ),
                      const SizedBox(height: 16),
                      TextField(
                        controller: _alias,
                        enabled: !_busy,
                        maxLength: 80,
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(
                          labelText: 'Nombre comercial',
                          border: OutlineInputBorder(),
                        ),
                      ),
                      _field('Provincia', _province),
                      const SizedBox(height: 8),
                      _field('Cantón', _canton),
                      const SizedBox(height: 8),
                      _field('Localidad', null),
                      const SizedBox(height: 8),
                      Text(
                        'Los límites locales no incluyen localidades. Provincia y cantón se obtienen del punto.',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      Wrap(
                        spacing: 8,
                        children: [
                          if (_selecting)
                            TextButton.icon(
                              onPressed: _busy ? null : _current,
                              icon: const Icon(Icons.my_location),
                              label: const Text('Usar mi ubicación actual'),
                            ),
                          if (!_selecting)
                            OutlinedButton.icon(
                              onPressed: _busy || _resolving
                                  ? null
                                  : () => setState(() => _selecting = true),
                              icon: const Icon(
                                Icons.edit_location_alt_outlined,
                              ),
                              label: const Text('Cambiar ubicación'),
                            ),
                          if (_selecting && _point != null)
                            TextButton(
                              onPressed: _busy ? null : _clear,
                              child: const Text('Quitar marcador'),
                            ),
                          if (_saved != null)
                            TextButton(
                              onPressed: _busy ? null : _cancel,
                              child: const Text('Cancelar'),
                            ),
                        ],
                      ),
                      SizedBox(
                        height: 300,
                        child: MapPointPicker(
                          controller: _map,
                          initialCenter: _point ?? const LatLng(-1.67, -78.65),
                          initialZoom: _point == null ? 7 : 12,
                          onMapReady: () => _ready = true,
                          onSelect: _select,
                          selectedPoint: _point,
                          readOnly: !_selecting || _busy,
                          showTiles: widget.showTiles,
                        ),
                      ),
                      const SizedBox(height: 8),
                      if (_resolving || _busy) const LinearProgressIndicator(),
                      Text(
                        _point == null
                            ? 'Toca el mapa para seleccionar.'
                            : 'Punto aproximado: ${_point!.latitude}, ${_point!.longitude}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      if (_error != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Text(
                            _error!,
                            style: const TextStyle(color: AppColors.error),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      ElevatedButton(
                        onPressed: _valid ? _save : null,
                        child: const Text('Guardar ubicación'),
                      ),
                      if (_saved != null)
                        TextButton(
                          onPressed: _busy ? null : _remove,
                          child: const Text('Retirar ubicación comercial'),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
  );
}
