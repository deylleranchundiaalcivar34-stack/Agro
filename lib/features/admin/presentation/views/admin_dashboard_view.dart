import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_routes.dart';
import '../../../../core/network/supabase_service.dart';
import '../../data/models/admin_statistics.dart';
import '../../data/services/admin_statistics_service.dart';
import '../widgets/admin_statistics_controls.dart';

/// Resumen acumulado y actividad reciente consultados desde PostgreSQL.
class AdminDashboardView extends StatefulWidget {
  const AdminDashboardView({super.key, this.loader, this.loadAvailableTotals});
  final AdminStatisticsLoader? loader;
  final Future<Map<String, int>> Function()? loadAvailableTotals;

  @override
  State<AdminDashboardView> createState() => _AdminDashboardViewState();
}

typedef _DashboardResult = ({AdminStatistics? full, Map<String, int> counts});

class _AdminDashboardViewState extends State<AdminDashboardView> {
  late AdminReportRange _range = AdminReportRange.recent(30);
  int? _selectedDays = 30;
  late Future<_DashboardResult> _request = _fetch(_range);

  Future<_DashboardResult> _fetch(AdminReportRange range) async {
    final service = AdminStatisticsService(SupabaseService());
    try {
      final data = await (widget.loader ?? service.fetch)(range);
      return (full: data, counts: data.totals);
    } on AdminStatisticsFailure catch (failure) {
      if (failure != AdminStatisticsFailure.unavailable) rethrow;
      final fallback =
          widget.loadAvailableTotals ??
          (widget.loader == null ? service.fetchAvailableTotals : null);
      final counts = await fallback?.call() ?? const <String, int>{};
      if (counts.isEmpty) rethrow;
      return (full: null, counts: counts);
    }
  }

  void _changePeriod(AdminReportRange range, int? days) {
    setState(() {
      _range = range;
      _selectedDays = days;
      _request = _fetch(range);
    });
  }

  Future<void> _refresh() async {
    _changePeriod(_range, _selectedDays);
    try {
      await _request;
    } catch (_) {
      // FutureBuilder presenta el error de la consulta.
    }
  }

  @override
  Widget build(BuildContext context) => RefreshIndicator(
    onRefresh: _refresh,
    child: ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(16),
      children: [
        Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 960),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Resumen administrativo',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: () => context.go(AppRoutes.adminReports),
                  icon: const Icon(Icons.file_download_outlined),
                  label: const Text('Abrir reportes'),
                ),
                const SizedBox(height: 24),
                FutureBuilder(
                  future: _request,
                  builder: (context, snapshot) {
                    final available =
                        snapshot.connectionState == ConnectionState.done
                        ? snapshot.data
                        : null;
                    if (available != null && available.full == null) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Estos son los totales actuales. Los gráficos por período estarán disponibles cuando se habilite la consulta histórica.',
                          ),
                          const SizedBox(height: 16),
                          _Totals(counts: available.counts),
                        ],
                      );
                    }
                    final full = available?.full;
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        AdminStatisticsPeriodControl(
                          range: _range,
                          selectedDays: _selectedDays,
                          onChanged: _changePeriod,
                        ),
                        const SizedBox(height: 24),
                        if (full == null)
                          AdminStatisticsFeedback(
                            snapshot: snapshot,
                            onRetry: _refresh,
                          )
                        else
                          _Overview(key: ObjectKey(full), data: full),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}

class _Overview extends StatelessWidget {
  const _Overview({super.key, required this.data});
  final AdminStatistics data;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Totals(counts: data.totals),
        const SizedBox(height: 24),
        Text('Actividad del período', style: theme.textTheme.titleLarge),
        const SizedBox(height: 8),
        _TrendCard(data: data),
        _Breakdown(
          title: 'Publicaciones por fase',
          values: data.phases,
          unit: 'publicaciones',
          description:
              'Fase actual de las publicaciones creadas en el período.',
        ),
        _Breakdown(
          title: 'Publicaciones por categoría',
          values: data.categories,
          unit: 'publicaciones',
        ),
        _ProvinceBreakdown(provinces: data.provinces),
        _Breakdown(
          title: 'Productos más publicados',
          values: data.products,
          unit: 'publicaciones',
          description:
              'Hasta 10 nombres con más publicaciones creadas en el período.',
        ),
      ],
    );
  }
}

class _Totals extends StatelessWidget {
  const _Totals({required this.counts});
  final Map<String, int> counts;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final details = [
      ('Productores', 'productores'),
      ('Compradores', 'compradores'),
      ('Administradores', 'administradores'),
      ('Publicaciones visibles con stock', 'disponibles'),
      ('Referencias del catálogo', 'referencias'),
      ('Sinónimos registrados', 'sinonimos'),
    ].where((item) => counts.containsKey(item.$2)).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Totales acumulados', style: theme.textTheme.titleLarge),
        const SizedBox(height: 8),
        LayoutBuilder(
          builder: (context, constraints) {
            final minCard = MediaQuery.textScalerOf(context).scale(134);
            final columns = ((constraints.maxWidth + 8) / (minCard + 8))
                .floor()
                .clamp(1, 4);
            final width = (constraints.maxWidth - 8 * (columns - 1)) / columns;
            return Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final item in [
                  ('Usuarios registrados', 'usuarios', Icons.people_outline),
                  (
                    'Publicaciones',
                    'publicaciones',
                    Icons.inventory_2_outlined,
                  ),
                  (
                    'Publicaciones visibles',
                    'visibles',
                    Icons.visibility_outlined,
                  ),
                  (
                    'Categorías agrícolas',
                    'categorias',
                    Icons.category_outlined,
                  ),
                ])
                  if (counts.containsKey(item.$2))
                    SizedBox(
                      width: width,
                      child: _Total(
                        value: counts[item.$2]!,
                        label: item.$1,
                        icon: item.$3,
                      ),
                    ),
              ],
            );
          },
        ),
        const SizedBox(height: 8),
        if (details.isNotEmpty)
          Card(
            margin: EdgeInsets.zero,
            child: ExpansionTile(
              title: const Text('Ver otros indicadores'),
              childrenPadding: const EdgeInsets.all(16),
              children: [
                for (final item in details)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      children: [
                        Expanded(child: Text(item.$1)),
                        const SizedBox(width: 8),
                        Text(counts[item.$2]!.toString()),
                      ],
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

class _Total extends StatelessWidget {
  const _Total({required this.value, required this.label, required this.icon});
  final int value;
  final String label;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    child: Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: AppColors.primaryDark),
            const SizedBox(height: 8),
            Text(
              '$value',
              style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w700,
                color: AppColors.primaryDark,
              ),
            ),
            Text(label, style: Theme.of(context).textTheme.bodyMedium),
          ],
        ),
      ),
    ),
  );
}

class _TrendCard extends StatefulWidget {
  const _TrendCard({required this.data});
  final AdminStatistics data;

  @override
  State<_TrendCard> createState() => _TrendCardState();
}

class _TrendCardState extends State<_TrendCard> {
  bool _users = true;
  int? _selected;

  String _shortDate(DateTime date) => '${date.day}/${date.month}';

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    final count = _users ? data.periodUsers : data.periodListings;
    final previous = data.previousTotal(_users ? 'usuarios' : 'publicaciones');
    final unit = _users ? 'registros' : 'publicaciones';
    final size = data.daily.length <= 30
        ? 1
        : data.daily.length <= 180
        ? 7
        : 14;
    final groups = <AdminCount>[];
    for (var index = 0; index < data.daily.length; index += size) {
      final end = math.min(index + size, data.daily.length);
      final days = data.daily.sublist(index, end);
      final firstDate = _shortDate(days.first.date);
      final lastDate = _shortDate(days.last.date);
      groups.add(
        AdminCount(
          firstDate == lastDate ? firstDate : '$firstDate–$lastDate',
          days.fold<int>(
            0,
            (sum, day) => sum + (_users ? day.users : day.listings),
          ),
        ),
      );
    }
    final max = groups.fold<int>(1, (max, group) => math.max(max, group.total));

    return _ChartCard(
      title: 'Evolución de registros y publicaciones',
      controls: Wrap(
        spacing: 8,
        children: [
          ChoiceChip(
            label: const Text('Registros'),
            selected: _users,
            onSelected: (_) {
              setState(() {
                _users = true;
                _selected = null;
              });
            },
          ),
          ChoiceChip(
            label: const Text('Publicaciones'),
            selected: !_users,
            onSelected: (_) {
              setState(() {
                _users = false;
                _selected = null;
              });
            },
          ),
        ],
      ),
      children: [
        Text('Período seleccionado: $count · Período anterior: $previous'),
        const SizedBox(height: 4),
        const Text('Ambos períodos tienen la misma duración.'),
        const SizedBox(height: 8),
        if (count == 0)
          Text('No hay $unit en el período seleccionado.')
        else ...[
          const Text('Desliza y toca una barra para consultar su valor.'),
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final (index, group) in groups.indexed)
                  Semantics(
                    button: true,
                    selected: _selected == index,
                    label: '${group.label}, ${group.total} $unit',
                    onTap: () => setState(() => _selected = index),
                    excludeSemantics: true,
                    child: Tooltip(
                      message: '${group.total} $unit',
                      child: InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () => setState(() => _selected = index),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 8,
                          ),
                          child: Column(
                            children: [
                              SizedBox(
                                width: 24,
                                height: 88,
                                child: Align(
                                  alignment: Alignment.bottomCenter,
                                  child: FractionallySizedBox(
                                    heightFactor: math.max(
                                      0.025,
                                      group.total / max,
                                    ),
                                    widthFactor: 1,
                                    child: DecoratedBox(
                                      decoration: BoxDecoration(
                                        color: _selected == index
                                            ? AppColors.primaryDark
                                            : AppColors.primary,
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 4),
                              SizedBox(
                                width: MediaQuery.textScalerOf(context)
                                    .scale(size == 1 ? 48 : 68),
                                child: Text(
                                  group.label,
                                  textAlign: TextAlign.center,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (_selected case final index?)
            Semantics(
              liveRegion: true,
              child: Text(
                '${groups[index].label} · ${groups[index].total} $unit',
              ),
            ),
        ],
      ],
    );
  }
}

class _ProvinceBreakdown extends StatefulWidget {
  const _ProvinceBreakdown({required this.provinces});
  final List<AdminProvinceStatistics> provinces;

  @override
  State<_ProvinceBreakdown> createState() => _ProvinceBreakdownState();
}

class _ProvinceBreakdownState extends State<_ProvinceBreakdown> {
  bool _showProducers = true;

  @override
  Widget build(BuildContext context) {
    final values =
        [
          for (final province in widget.provinces)
            AdminCount(
              province.name,
              _showProducers ? province.producers : province.listings,
            ),
        ]..sort((first, second) {
          final byCount = second.total.compareTo(first.total);
          return byCount == 0 ? first.label.compareTo(second.label) : byCount;
        });

    return _Breakdown(
      key: ValueKey(_showProducers),
      title: 'Distribución por provincia',
      description: _showProducers
          ? 'Productores registrados en el período por su provincia pública actual.'
          : 'Publicaciones creadas en el período por la provincia pública actual del productor.',
      values: values,
      unit: _showProducers ? 'productores' : 'publicaciones',
      controls: Wrap(
        spacing: 8,
        children: [
          ChoiceChip(
            label: const Text('Productores'),
            selected: _showProducers,
            onSelected: (_) {
              setState(() => _showProducers = true);
            },
          ),
          ChoiceChip(
            label: const Text('Publicaciones'),
            selected: !_showProducers,
            onSelected: (_) {
              setState(() => _showProducers = false);
            },
          ),
        ],
      ),
    );
  }
}

class _Breakdown extends StatefulWidget {
  const _Breakdown({
    super.key,
    required this.title,
    required this.values,
    required this.unit,
    this.description,
    this.controls,
  });
  final String title;
  final String? description;
  final List<AdminCount> values;
  final String unit;
  final Widget? controls;

  @override
  State<_Breakdown> createState() => _BreakdownState();
}

class _BreakdownState extends State<_Breakdown> {
  AdminCount? _selected;
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final values = widget.values.where((item) => item.total > 0).toList();
    final max = values.fold<int>(1, (max, item) => math.max(max, item.total));
    final selected = _selected;
    return _ChartCard(
      title: widget.title,
      controls: widget.controls,
      children: [
        if (widget.description case final text?) ...[
          Text(text),
          const SizedBox(height: 8),
        ],
        if (values.isEmpty)
          const Text('No hay resultados en el período seleccionado.')
        else ...[
          if (selected != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  '${selected.label} · ${selected.total} ${widget.unit}',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ),
            ),
          for (final item in _expanded ? values : values.take(5))
            Semantics(
              button: true,
              selected: identical(item, _selected),
              label: '${item.label}, ${item.total} ${widget.unit}',
              onTap: () => setState(() => _selected = item),
              excludeSemantics: true,
              child: InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () => setState(() => _selected = item),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Expanded(child: Text(item.label)),
                          const SizedBox(width: 8),
                          Text('${item.total}'),
                        ],
                      ),
                      const SizedBox(height: 4),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: LinearProgressIndicator(
                          value: item.total / max,
                          minHeight: 8,
                          color: identical(item, _selected)
                              ? AppColors.primaryDark
                              : AppColors.primary,
                          backgroundColor: AppColors.primarySurface,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          if (values.length > 5)
            TextButton(
              onPressed: () => setState(() => _expanded = !_expanded),
              child: Text(
                _expanded ? 'Ver menos' : 'Ver todos (${values.length})',
              ),
            ),
        ],
      ],
    );
  }
}

class _ChartCard extends StatelessWidget {
  const _ChartCard({
    required this.title,
    required this.children,
    this.controls,
  });
  final String title;
  final List<Widget> children;
  final Widget? controls;

  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.only(bottom: 16),
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          if (controls case final actions?) ...[
            actions,
            const SizedBox(height: 8),
          ],
          ...children,
        ],
      ),
    ),
  );
}
