import '../../../../core/widgets/agro_feedback.dart';
import 'package:flutter/material.dart';

import '../../data/models/admin_statistics.dart';

class AdminStatisticsPeriodControl extends StatelessWidget {
  const AdminStatisticsPeriodControl({
    super.key,
    required this.range,
    required this.selectedDays,
    required this.onChanged,
  });

  final AdminReportRange range;
  final int? selectedDays;
  final void Function(AdminReportRange range, int? selectedDays) onChanged;

  Future<void> _chooseDates(BuildContext context) async {
    final now = AdminReportRange.ecuadorTime(DateTime.now());
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime(now.year, now.month, now.day),
      initialDateRange: DateTimeRange(start: range.start, end: range.end),
      helpText: 'Período de consulta',
      saveText: 'Aplicar',
    );
    if (picked == null || !context.mounted) return;
    final custom = AdminReportRange(picked.start, picked.end);
    if (custom.days > 366) {
      ScaffoldMessenger.of(context).showAgroSnackBar(
        const SnackBar(
          content: Text('Selecciona un período de hasta 366 días.'),
        ),
      );
      return;
    }
    onChanged(custom, null);
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final days in [7, 30, 90])
            ChoiceChip(
              label: Text('$days días'),
              selected: selectedDays == days,
              onSelected: (selected) {
                if (selected) onChanged(AdminReportRange.recent(days), days);
              },
            ),
          ActionChip(
            avatar: const Icon(Icons.date_range_outlined),
            label: const Text('Personalizado'),
            onPressed: () => _chooseDates(context),
          ),
        ],
      ),
      const SizedBox(height: 8),
      Text(
        '${range.label} · Ecuador continental',
        style: Theme.of(context).textTheme.bodyMedium,
      ),
    ],
  );
}

class AdminStatisticsFeedback extends StatelessWidget {
  const AdminStatisticsFeedback({
    super.key,
    required this.snapshot,
    required this.onRetry,
  });

  final AsyncSnapshot<Object?> snapshot;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    if (snapshot.connectionState != ConnectionState.done) {
      return const Padding(
        padding: EdgeInsets.all(32),
        child: Center(
          child: CircularProgressIndicator(semanticsLabel: 'Consultando datos'),
        ),
      );
    }

    final message = switch (snapshot.error) {
      AdminStatisticsFailure.unavailable =>
        'Los datos administrativos aún no están habilitados en Supabase.',
      AdminStatisticsFailure.forbidden => 'Se requiere una sesión con rol administrativo para consultar los datos.',
      _ => 'No se pudieron consultar los datos. Comprueba tu conexión e inténtalo de nuevo.',
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 8),
      child: Column(
        children: [
          const Icon(Icons.query_stats_outlined, size: 40),
          const SizedBox(height: 8),
          Text(message, textAlign: TextAlign.center),
          const SizedBox(height: 8),
          TextButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh),
            label: const Text('Reintentar'),
          ),
        ],
      ),
    );
  }
}
