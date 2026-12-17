import 'dart:async';

import 'package:flutter/material.dart';

import '../../../weather/data/models/weather_forecast.dart';
import '../../../weather/data/repositories/open_meteo_hourly_repository.dart';
import '../../data/models/producer_journey.dart';
import '../viewmodels/journey_weather_viewmodel.dart';
import '../../../../core/constants/app_colors.dart';

/// Un lote por pantalla; el modelo y repositorio conservan caché y límites.
class JourneyWeatherScope extends StatefulWidget {
  const JourneyWeatherScope({
    super.key,
    required this.readStops,
    required this.readArrivals,
    required this.child,
    this.changes,
    this.live = false,
    this.repository,
  });
  final List<JourneyStop> Function() readStops;
  final List<DateTime?> Function() readArrivals;
  final Widget child;
  final Listenable? changes;
  final bool live;
  final OpenMeteoHourlyRepository? repository;
  @override
  State<JourneyWeatherScope> createState() => _JourneyWeatherScopeState();
}

class _JourneyWeatherScopeState extends State<JourneyWeatherScope>
    with WidgetsBindingObserver {
  late final model = JourneyWeatherViewModel(
    widget.repository ?? OpenMeteoHourlyRepository.shared,
  );
  Timer? _timer;
  bool _scheduled = false;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.changes?.addListener(_schedule);
    // También renueva una planificación abierta; el modelo limita las descargas.
    _timer = Timer.periodic(const Duration(minutes: 1), (_) => _schedule());
    _schedule();
  }

  void _schedule() {
    if (_scheduled || !mounted) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (mounted &&
          TickerMode.valuesOf(context).enabled &&
          (WidgetsBinding.instance.lifecycleState == null ||
              WidgetsBinding.instance.lifecycleState ==
                  AppLifecycleState.resumed)) {
        model.update(widget.readStops(), widget.readArrivals());
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _schedule();
  }

  @override
  void didUpdateWidget(covariant JourneyWeatherScope oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.changes != widget.changes) {
      oldWidget.changes?.removeListener(_schedule);
      widget.changes?.addListener(_schedule);
    }
    _schedule();
  }

  @override
  void dispose() {
    widget.changes?.removeListener(_schedule);
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    model.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      _WeatherData(notifier: model, child: widget.child);
}

class _WeatherData extends InheritedNotifier<JourneyWeatherViewModel> {
  const _WeatherData({required super.notifier, required super.child});
}

class JourneyWeatherLine extends StatelessWidget {
  const JourneyWeatherLine({
    super.key,
    required this.index,
    this.hideUnavailable = false,
    this.detailed = false,
  });
  final int index;
  final bool hideUnavailable, detailed;
  @override
  Widget build(BuildContext context) {
    final model = context
        .dependOnInheritedWidgetOfExactType<_WeatherData>()
        ?.notifier;
    if (model == null) return const SizedBox.shrink();
    final row = index < model.rows.length ? model.rows[index] : null;
    final weather = row?.weather;
    if (hideUnavailable && weather == null) return const SizedBox.shrink();
    final parts = <String>[
      if (weather?.temperature != null) '${weather!.temperature!.round()} °C',
      if (weather?.code != null) weatherConditionLabel(weather!.code),
      if (weather?.rainProbability != null)
        'Lluvia ${weather!.rainProbability!.round()}%',
      if (row?.forecast?.stale(model.now) == true) 'Guardado',
    ];
    final unavailable = row?.status == JourneyWeatherStatus.missingTime
        ? 'Clima disponible al definir la salida'
        : 'Sin pronóstico para ese horario';
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            weather?.storm == true
                ? Icons.thunderstorm_outlined
                : weather?.wet == true
                ? Icons.water_drop_outlined
                : weather?.code == 0
                ? Icons.wb_sunny_outlined
                : Icons.cloud_outlined,
            size: 18,
            color: AppColors.textSecondary,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              parts.isNotEmpty
                  ? detailed
                        ? parts
                              .join(' · ')
                              .replaceFirst(
                                ' · Lluvia ',
                                '\nProbabilidad de lluvia ',
                              )
                        : parts.join(' · ')
                  : model.loading
                  ? 'Consultando clima…'
                  : unavailable,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        ],
      ),
    );
  }
}
