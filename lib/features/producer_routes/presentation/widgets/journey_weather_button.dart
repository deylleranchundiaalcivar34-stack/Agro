import 'journey_design.dart';

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/widgets/agro_brand_loading.dart';
import '../../../../core/widgets/agro_page_app_bar.dart';
import '../../../weather/data/models/hourly_forecast.dart';
import '../../../weather/data/models/weather_forecast.dart';
import '../../../weather/data/repositories/open_meteo_hourly_repository.dart';
import '../../data/models/producer_journey.dart';
import '../../data/models/journey_schedule.dart';
import '../viewmodels/journey_weather_viewmodel.dart';

class JourneyWeatherButton extends StatelessWidget {
  const JourneyWeatherButton({
    super.key,
    required this.readStops,
    required this.readArrivals,
    this.changes,
    this.clock,
    this.live = false,
    this.repository,
  });
  final List<JourneyStop> Function() readStops;
  final List<DateTime?> Function() readArrivals;
  final Listenable? changes;
  final DateTime Function()? clock;
  final bool live;
  final OpenMeteoHourlyRepository? repository;
  @override
  Widget build(BuildContext context) => TextButton.icon(
    icon: const Icon(Icons.cloud_outlined),
    label: const Text('Clima por parada'),
    onPressed: () => Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => JourneyWeatherView(
          readStops: readStops,
          readArrivals: readArrivals,
          changes: changes,
          clock: clock,
          live: live,
          repository: repository,
        ),
      ),
    ),
  );
}

class JourneyWeatherView extends StatefulWidget {
  const JourneyWeatherView({
    super.key,
    required this.readStops,
    required this.readArrivals,
    this.changes,
    this.clock,
    this.live = false,
    this.repository,
  });
  final List<JourneyStop> Function() readStops;
  final List<DateTime?> Function() readArrivals;
  final Listenable? changes;
  final DateTime Function()? clock;
  final bool live;
  final OpenMeteoHourlyRepository? repository;
  @override
  State<JourneyWeatherView> createState() => _JourneyWeatherViewState();
}

class _JourneyWeatherViewState extends State<JourneyWeatherView>
    with WidgetsBindingObserver {
  late final model = JourneyWeatherViewModel(
    widget.repository ?? OpenMeteoHourlyRepository.shared,
    clock: widget.clock,
  );
  Timer? timer;
  bool foreground = true, visible = true;
  @override
  void initState() {
    super.initState();
    foreground =
        WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    WidgetsBinding.instance.addObserver(this);
    widget.changes?.addListener(_sync);
    if (widget.live) {
      timer = Timer.periodic(const Duration(minutes: 1), (_) => _sync());
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _sync());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    visible = TickerMode.valuesOf(context).enabled;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    foreground = state == AppLifecycleState.resumed;
    if (foreground) _sync();
  }

  void _sync({bool refresh = false}) {
    if (mounted && foreground && visible) {
      model.update(widget.readStops(), widget.readArrivals(), refresh: refresh);
    }
  }

  @override
  void dispose() {
    widget.changes?.removeListener(_sync);
    WidgetsBinding.instance.removeObserver(this);
    timer?.cancel();
    model.dispose();
    super.dispose();
  }

  Future<void> link(String url) async {
    try {
      if (await launchUrl(Uri.parse(url))) return;
    } catch (_) {
      /* El enlace no impide consultar el pronóstico. */
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No se pudo abrir el enlace.')),
      );
    }
  }

  IconData weatherIcon(HourlyWeather w) => w.storm
      ? Icons.thunderstorm_outlined
      : w.wet
      ? Icons.umbrella_outlined
      : const [71, 73, 75, 77, 85, 86].contains(w.code)
      ? Icons.ac_unit
      : w.code == 0
      ? Icons.wb_sunny_outlined
      : Icons.cloud_outlined;
  Widget card(JourneyStopWeather r, int index) => Card(
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${String.fromCharCode(65 + index)} · ${r.stop.name}',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          if (r.arrival != null)
            Text('Llegada: ${EcuadorClock.format(r.arrival)} · Ecuador'),
          if (r.weather case final w?) ...[
            Row(
              children: [
                Icon(
                  weatherIcon(w),
                  color: w.recommendations.isEmpty
                      ? AppColors.primary
                      : AppColors.warning,
                ),
                const SizedBox(width: 8),
                Expanded(child: Text(weatherConditionLabel(w.code))),
              ],
            ),
            Wrap(
              spacing: 14,
              runSpacing: 4,
              children: [
                Text(
                  'Temperatura: ${w.temperature?.toStringAsFixed(1) ?? '—'} °C',
                ),
                Text(
                  'Lluvia: ${w.rainProbability?.round().toString() ?? '—'}%',
                ),
                Text('Viento: ${w.windKmh?.toStringAsFixed(1) ?? '—'} km/h'),
              ],
            ),
            Text('Referencia horaria: ${EcuadorClock.format(w.time)}'),
            for (final advice in w.recommendations)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(advice),
              ),
            if (r.forecast != null)
              Text(
                'Consultado: ${EcuadorClock.format(r.forecast!.fetchedAt)} · Ecuador',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            if (r.forecast?.stale(model.now) == true)
              const Text(
                'Dato guardado sin actualizar. No representa una consulta reciente.',
                style: TextStyle(color: AppColors.warningText),
              ),
          ] else
            Text(switch (r.status) {
              JourneyWeatherStatus.missingTime => 'Asigna una salida y calcula la ruta para estimar esta llegada.',
              JourneyWeatherStatus.outsideHorizon => 'Fecha fuera del horizonte disponible de hasta 16 días. Consulta más cerca de la salida.',
              JourneyWeatherStatus.past =>
                'Horario pasado: no se consulta el historial meteorológico.',
              _ => model.loading ? 'Consultando pronóstico…' : 'Pronóstico no disponible para esta hora. Reintenta actualizar.',
            }),
        ],
      ),
    ),
  );
  @override
  Widget build(BuildContext context) =>
      JourneyDesign(builder: _buildJourneyContent);

  Widget _buildJourneyContent(BuildContext context) => ListenableBuilder(
    listenable: model,
    builder: (context, _) => Scaffold(
      appBar: AgroPageAppBar(
        title: 'Clima por parada',
        onBack: () => Navigator.pop(context),
        actions: [
          IconButton(
            tooltip: 'Actualizar pronóstico',
            icon: const Icon(Icons.refresh),
            onPressed: model.loading ? null : () => _sync(refresh: true),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Text(
              'Pronóstico horario orientativo, no una alerta oficial. Las recomendaciones generales deben adaptarse al producto.',
            ),
            if (model.loading)
              const AgroBrandLoading('Consultando pronóstico…', compact: true),
            if (model.error != null)
              Text(
                model.error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            if (model.rows.isEmpty)
              const Text('Añade paradas para consultar el pronóstico.'),
            for (var i = 0; i < model.rows.length; i++) card(model.rows[i], i),
            Wrap(
              spacing: 8,
              children: [
                TextButton(
                  onPressed: () => link('https://open-meteo.com/'),
                  child: const Text('Datos de Open-Meteo'),
                ),
                TextButton(
                  onPressed: () =>
                      link('https://creativecommons.org/licenses/by/4.0/'),
                  child: const Text('CC BY 4.0'),
                ),
              ],
            ),
            Text(
              'Valores horarios seleccionados; etiquetas y recomendaciones elaboradas por AGRO+. Sin envío de nombres ni referencias personales.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    ),
  );
}
