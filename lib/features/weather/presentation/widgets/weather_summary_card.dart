import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/widgets/agro_ui.dart';
import '../../../../core/widgets/agro_page_app_bar.dart';
import '../../../../core/widgets/skeleton_block.dart';
import '../../../../core/router/navigation.dart';
import '../../../../core/constants/app_routes.dart';
import '../../../../core/network/supabase_service.dart';
import '../../../map/data/repositories/public_location_repository.dart';
import '../../data/models/weather_forecast.dart';
import '../../data/repositories/open_meteo_weather_repository.dart';
import '../viewmodels/weather_viewmodel.dart';

/// Presenta un resumen del clima disponible.
class WeatherSummaryCard extends StatelessWidget {
  const WeatherSummaryCard({super.key, this.compact = false});

  final bool compact;

  @override
  Widget build(BuildContext context) {
    final content = _WeatherSummaryCardContent(compact: compact);
    if (context.read<WeatherViewModel?>() != null) return content;
    return ChangeNotifierProvider(
      create: (_) => WeatherViewModel(
        locationRepository: PublicLocationRepository(
          supabaseService: SupabaseService(),
        ),
        weatherRepository: OpenMeteoWeatherRepository(),
      )..load(),
      child: content,
    );
  }
}

class _WeatherSummaryCardContent extends StatelessWidget {
  const _WeatherSummaryCardContent({this.compact = false});

  final bool compact;

  @override
  Widget build(BuildContext context) {
    final viewModel = context.watch<WeatherViewModel>();
    final theme = Theme.of(context);
    final forecast = viewModel.forecast;
    if (compact) {
      final loading =
          !viewModel.hasLoaded || (viewModel.isLoading && forecast == null);
      return AgroPanel(
        padding: const EdgeInsets.all(AgroUi.gap),
        onTap: () => pushPageOnce(
          context,
          AgroPageRoute<void>(
            builder: (_) => ChangeNotifierProvider.value(
              value: viewModel,
              child: const Scaffold(
                appBar: AgroPageAppBar(title: 'Pronóstico'),
                body: SafeArea(
                  child: SingleChildScrollView(
                    padding: EdgeInsets.all(16),
                    child: _WeatherSummaryCardContent(),
                  ),
                ),
              ),
            ),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.wb_cloudy_outlined,
                  size: 20,
                  color: AppColors.primaryDark,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text('Clima', style: theme.textTheme.titleSmall),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (loading)
              Semantics(
                label: 'Consultando el clima de tu zona',
                child: const SkeletonBlock(height: 30),
              )
            else if (forecast != null) ...[
              Text(
                '${forecast.temperatureCelsius.round()} °C',
                style: theme.textTheme.titleLarge?.copyWith(
                  color: AppColors.primaryDark,
                  fontWeight: FontWeight.w800,
                ),
              ),
              Text(
                weatherConditionLabel(forecast.weatherCode),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 4),
              Text(
                viewModel.location?.placeName ?? 'Zona aproximada',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall,
              ),
              if (forecast.isStale)
                Text('Pronóstico guardado', style: theme.textTheme.labelSmall),
            ] else
              Text(
                viewModel.errorMessage != null
                    ? 'Clima no disponible'
                    : 'Registra tu zona',
                style: theme.textTheme.bodySmall,
              ),
            const SizedBox(height: 4),
            Text(
              loading || forecast != null ? 'Ver pronóstico' : 'Ver opciones',
              style: theme.textTheme.labelMedium?.copyWith(
                color: AppColors.primaryDark,
              ),
            ),
          ],
        ),
      );
    }
    return AgroPanel(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.wb_cloudy_outlined, color: AppColors.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Clima de tu zona',
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Actualizar pronóstico',
                onPressed:
                    viewModel.isLoading ||
                        !viewModel.hasLoaded ||
                        viewModel.location == null
                    ? null
                    : viewModel.refresh,
                icon: const Icon(Icons.refresh_rounded),
                visualDensity: VisualDensity.compact,
              ),
            ],
          ),
          if (!viewModel.hasLoaded || (viewModel.isLoading && forecast == null))
            const Padding(
              padding: EdgeInsets.only(top: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Consultando el clima de tu zona…'),
                  SizedBox(height: 16),
                  SizedBox(
                    height: 64,
                    width: double.infinity,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: AppColors.surfaceVariant,
                        borderRadius: BorderRadius.all(Radius.circular(12)),
                      ),
                    ),
                  ),
                ],
              ),
            )
          else if (viewModel.location == null && viewModel.errorMessage != null)
            _Unavailable(
              message: viewModel.errorMessage,
              onRetry: viewModel.refresh,
            )
          else if (viewModel.location == null)
            _LocationRequired(onTap: () => _openPublicLocation(context))
          else if (forecast != null)
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: Text(
                '${forecast.temperatureCelsius.round()} °C · ${weatherConditionLabel(forecast.weatherCode)}',
                style: theme.textTheme.titleSmall,
              ),
              subtitle: Text(
                '${viewModel.location!.placeName}${forecast.days.isEmpty ? '' : ' · Lluvia ${forecast.days.first.precipitationProbability}%'}${forecast.isStale ? ' · Guardado' : ''}',
                style: theme.textTheme.bodyMedium,
              ),
              children: [
                _ForecastContent(
                  forecast: forecast,
                  placeName: viewModel.location!.placeName,
                  onRetry: viewModel.refresh,
                ),
              ],
            )
          else
            _Unavailable(
              message: viewModel.errorMessage,
              onRetry: viewModel.refresh,
            ),
          if (forecast != null) ...[
            const SizedBox(height: 10),
            Text(
              'Pronóstico de Open-Meteo · Actualizado ${_timeLabel(forecast.fetchedAt)}',
              style: theme.textTheme.labelSmall?.copyWith(
                color: AppColors.textSecondary,
              ),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: InkWell(
                onTap: () => launchUrl(
                  Uri.parse('https://open-meteo.com/'),
                  mode: LaunchMode.externalApplication,
                ),
                child: Text(
                  'Datos meteorológicos por Open-Meteo',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: AppColors.primaryDark,
                    decoration: TextDecoration.underline,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  static void _openPublicLocation(BuildContext context) =>
      context.go(AppRoutes.publicLocation);

  static String _timeLabel(DateTime dateTime) {
    final local = dateTime.toLocal();
    final hour = local.hour.toString().padLeft(2, '0');
    final minute = local.minute.toString().padLeft(2, '0');
    return '$hour:$minute';
  }
}

/// Solicita una ubicacion para consultar el clima.
class _LocationRequired extends StatelessWidget {
  const _LocationRequired({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 6),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Registra tu zona aproximada para consultar su pronóstico.',
          style: TextStyle(color: AppColors.textSecondary),
        ),
        TextButton(onPressed: onTap, child: const Text('Registrar zona')),
      ],
    ),
  );
}

/// Presenta los datos del pronostico.
class _ForecastContent extends StatelessWidget {
  const _ForecastContent({
    required this.forecast,
    required this.placeName,
    required this.onRetry,
  });

  final WeatherForecast forecast;
  final String placeName;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final textScale = MediaQuery.textScalerOf(context).scale(1);
    final today = forecast.days.first;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          placeName,
          style: theme.textTheme.bodySmall?.copyWith(
            color: AppColors.textSecondary,
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              '${forecast.temperatureCelsius.round()}°',
              style: theme.textTheme.displaySmall?.copyWith(
                color: AppColors.primaryDark,
                fontWeight: FontWeight.w700,
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _weatherDescription(forecast.weatherCode),
                  style: theme.textTheme.titleSmall,
                ),
                Text(
                  'Humedad ${forecast.relativeHumidity}%',
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
            Text(
              '${today.precipitationProbability}% lluvia',
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (var index = 0; index < forecast.days.length; index++)
              Container(
                width: 112 * textScale,
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
                decoration: BoxDecoration(
                  color: AppColors.surfaceVariant,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _dayLabel(forecast.days[index].date, index),
                      style: theme.textTheme.labelSmall,
                    ),
                    Text(
                      '${forecast.days[index].minimumCelsius.round()}° / ${forecast.days[index].maximumCelsius.round()}°',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: AppColors.textPrimary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      '${forecast.days[index].precipitationProbability}% lluvia',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
        if (forecast.isStale)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Wrap(
              spacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                const Text(
                  'Mostrando el último pronóstico guardado.',
                  style: TextStyle(color: AppColors.warning),
                ),
                TextButton(onPressed: onRetry, child: const Text('Reintentar')),
              ],
            ),
          ),
      ],
    );
  }

  static String _dayLabel(DateTime date, int index) {
    if (index == 0) return 'Hoy';
    if (index == 1) return 'Mañana';
    const names = ['lun', 'mar', 'mié', 'jue', 'vie', 'sáb', 'dom'];
    return names[date.weekday - 1];
  }

  static String _weatherDescription(int code) => weatherConditionLabel(code);
}

/// Informa que el pronostico no esta disponible.
class _Unavailable extends StatelessWidget {
  const _Unavailable({required this.message, required this.onRetry});

  final String? message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        message ?? 'No pudimos cargar el pronóstico ahora.',
        style: const TextStyle(color: AppColors.textSecondary),
      ),
      TextButton(onPressed: onRetry, child: const Text('Reintentar')),
    ],
  );
}
