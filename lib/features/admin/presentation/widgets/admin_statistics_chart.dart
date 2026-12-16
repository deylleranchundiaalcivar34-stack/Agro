import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../../core/constants/app_colors.dart';
import '../../data/models/admin_statistics.dart';

class AdminBreakdown extends StatefulWidget {
  const AdminBreakdown({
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
  State<AdminBreakdown> createState() => _AdminBreakdownState();
}

class _AdminBreakdownState extends State<AdminBreakdown> {
  AdminCount? _selected;
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final values = widget.values.where((item) => item.total > 0).toList();
    final max = values.fold<int>(1, (max, item) => math.max(max, item.total));
    final selected = _selected;
    return AdminChartCard(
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

class AdminChartCard extends StatelessWidget {
  const AdminChartCard({
    super.key,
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
