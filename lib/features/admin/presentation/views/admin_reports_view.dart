import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/network/supabase_service.dart';
import '../../data/models/admin_statistics.dart';
import '../../data/services/admin_report_encoder.dart';
import '../../data/services/admin_report_files.dart';
import '../../data/services/admin_statistics_service.dart';
import '../widgets/admin_statistics_controls.dart';

class AdminReportsView extends StatefulWidget {
  const AdminReportsView({super.key, this.loader});
  final AdminStatisticsLoader? loader;

  @override
  State<AdminReportsView> createState() => _AdminReportsViewState();
}

class _AdminReportsViewState extends State<AdminReportsView> {
  late AdminReportRange _range = AdminReportRange.recent(30);
  int? _selectedDays = 30;
  AdminReportType _type = AdminReportType.users;
  AdminReportFormat _format = AdminReportFormat.xlsx;
  bool _exporting = false;
  late Future<AdminStatistics> _request = _fetch(_range);

  Future<AdminStatistics> _fetch(AdminReportRange range) =>
      (widget.loader ?? AdminStatisticsService(SupabaseService()).fetch)(range);

  void _reload(AdminReportRange range, int? days) {
    setState(() {
      _range = range;
      _selectedDays = days;
      _request = _fetch(range);
    });
  }

  Future<void> _export(AdminReport report, {required bool share}) async {
    if (_exporting) return;
    final format = _format;
    final range = _type.isSnapshot ? null : _range;
    final generatedAt = DateTime.now();
    final date = AdminReportRange.isoDate(
      AdminReportRange.ecuadorTime(generatedAt),
    );
    final name = 'AGRO+-${_type.name}-$date.${format.name}';

    setState(() => _exporting = true);
    try {
      final data = AdminReportEncoder.encode(
        report,
        range,
        generatedAt,
        format,
      );
      final completed = await (share
          ? AdminReportFiles.share(name, format, data)
          : AdminReportFiles.save(name, format, data));
      if (mounted && completed && !share) {
        _showMessage('Reporte guardado.');
      }
    } on PlatformException {
      if (mounted) {
        _showMessage('Android no pudo completar la exportación.');
      }
    } on MissingPluginException {
      if (mounted) {
        _showMessage('La exportación de archivos está disponible en Android.');
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 800),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DropdownButtonFormField<AdminReportType>(
                initialValue: _type,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Tipo de reporte',
                  border: OutlineInputBorder(),
                ),
                items: [
                  for (final type in AdminReportType.values)
                    DropdownMenuItem(value: type, child: Text(type.label)),
                ],
                onChanged: _exporting
                    ? null
                    : (value) {
                        if (value != null) setState(() => _type = value);
                      },
              ),
              const SizedBox(height: 16),
              if (_type.isSnapshot)
                const Text('Inventario actual del catálogo agrícola.')
              else
                AdminStatisticsPeriodControl(
                  range: _range,
                  selectedDays: _selectedDays,
                  onChanged: _reload,
                ),
              const SizedBox(height: 16),
              DropdownButtonFormField<AdminReportFormat>(
                initialValue: _format,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Formato de archivo',
                  border: OutlineInputBorder(),
                ),
                items: [
                  for (final format in AdminReportFormat.values)
                    DropdownMenuItem(value: format, child: Text(format.label)),
                ],
                onChanged: _exporting
                    ? null
                    : (value) {
                        if (value != null) setState(() => _format = value);
                      },
              ),
              const SizedBox(height: 24),
              FutureBuilder(
                future: _request,
                builder: (context, snapshot) {
                  final data = snapshot.data;
                  if (snapshot.connectionState != ConnectionState.done ||
                      snapshot.hasError ||
                      data == null) {
                    return AdminStatisticsFeedback(
                      snapshot: snapshot,
                      onRetry: () => _reload(_range, _selectedDays),
                    );
                  }
                  final report = _type.build(data);
                  final canExport =
                      !kIsWeb &&
                      defaultTargetPlatform == TargetPlatform.android;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (_exporting)
                        const LinearProgressIndicator(
                          semanticsLabel: 'Preparando reporte',
                        ),
                      if (canExport)
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            FilledButton.icon(
                              onPressed: _exporting
                                  ? null
                                  : () => _export(report, share: false),
                              icon: const Icon(Icons.save_alt_outlined),
                              label: const Text('Guardar'),
                            ),
                            OutlinedButton.icon(
                              onPressed: _exporting
                                  ? null
                                  : () => _export(report, share: true),
                              icon: const Icon(Icons.share_outlined),
                              label: const Text('Compartir'),
                            ),
                          ],
                        )
                      else
                        const Text(
                          'Abre Agro+ en Android para guardar o compartir el archivo.',
                        ),
                      const SizedBox(height: 16),
                      _ReportPreview(report: report),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ),
    ],
  );
}

class _ReportPreview extends StatelessWidget {
  const _ReportPreview({required this.report});
  final AdminReport report;

  @override
  Widget build(BuildContext context) {
    final totals = report.totals;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Vista previa',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            if (report.scope case final scope?) ...[
              const SizedBox(height: 4),
              Text(scope),
            ],
            const SizedBox(height: 8),
            if (report.rows.isEmpty)
              const Text('No hay resultados para los filtros seleccionados.')
            else ...[
              if (report.rows.length > 5)
                Text('Primeras 5 filas de ${report.rows.length}.'),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: DataTable(
                  horizontalMargin: 0,
                  columnSpacing: 24,
                  columns: [
                    for (final (index, header) in report.headers.indexed)
                      DataColumn(
                        label: Text(header),
                        numeric: report.rows.first[index] is int,
                      ),
                  ],
                  rows: [
                    for (final row in report.rows.take(5))
                      DataRow(
                        cells: [
                          for (final value in row) DataCell(Text('$value')),
                        ],
                      ),
                    if (totals != null)
                      DataRow(
                        cells: [
                          for (final value in totals)
                            DataCell(
                              Text(
                                '$value',
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                        ],
                      ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
