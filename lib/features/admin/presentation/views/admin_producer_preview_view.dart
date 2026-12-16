import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_routes.dart';
import '../../../../core/widgets/agro_page_app_bar.dart';
import '../../../map/presentation/views/map_view.dart';
import '../../../products/presentation/views/products_catalog_view.dart';

/// Supervisa la vista pública sin activar las rutas del mercado.
class AdminProducerPreviewView extends StatefulWidget {
  const AdminProducerPreviewView({super.key});

  @override
  State<AdminProducerPreviewView> createState() =>
      _AdminProducerPreviewViewState();
}

class _AdminProducerPreviewViewState extends State<AdminProducerPreviewView> {
  var _tab = 0;
  var _openedMap = false;

  @override
  Widget build(BuildContext context) => AdminPreviewFrame(
    child: Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: SizedBox(
            width: double.infinity,
            child: SegmentedButton<int>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(
                  value: 0,
                  icon: Icon(Icons.grid_view_outlined),
                  label: Text('Catálogo'),
                ),
                ButtonSegment(
                  value: 1,
                  icon: Icon(Icons.map_outlined),
                  label: Text('Mapa'),
                ),
              ],
              selected: {_tab},
              onSelectionChanged: (selection) => setState(() {
                _tab = selection.single;
                _openedMap |= _tab == 1;
              }),
            ),
          ),
        ),
        Expanded(
          child: IndexedStack(
            index: _tab,
            children: [
              const ProductsCatalogView(preview: true),
              if (_openedMap)
                TickerMode(
                  enabled: _tab == 1,
                  child: const MapView(preview: true),
                ),
            ],
          ),
        ),
      ],
    ),
  );
}

/// Mantiene visible el alcance de supervisión también en el detalle.
class AdminPreviewFrame extends StatelessWidget {
  const AdminPreviewFrame({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.background,
    appBar: const AgroPageAppBar(
      title: 'Vista previa del productor',
      showBackButton: false,
    ),
    body: SafeArea(
      top: false,
      child: Column(
        children: [
          ColoredBox(
            color: AppColors.primarySurface,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Solo consulta',
                      style: Theme.of(context).textTheme.labelLarge,
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () => context.go(AppRoutes.adminHome),
                    icon: const Icon(Icons.arrow_back_rounded),
                    label: const Text('Administración'),
                  ),
                ],
              ),
            ),
          ),
          Expanded(child: child),
        ],
      ),
    ),
  );
}
