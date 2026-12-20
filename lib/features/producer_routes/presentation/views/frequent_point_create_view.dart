import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

import '../../data/repositories/frequent_points_repository.dart';
import '../viewmodels/frequent_points_viewmodel.dart';
import 'frequent_point_form_view.dart';

/// La acción del mapa reutiliza el mismo formulario y libera su modelo al salir.
class FrequentPointCreateView extends StatefulWidget {
  const FrequentPointCreateView({super.key, this.coordinates});
  final LatLng? coordinates;
  @override
  State<FrequentPointCreateView> createState() =>
      _FrequentPointCreateViewState();
}

class _FrequentPointCreateViewState extends State<FrequentPointCreateView> {
  late final _model = FrequentPointsViewModel(FrequentPointsRepository());
  @override
  void dispose() {
    _model.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FrequentPointFormView(
    model: _model,
    showTiles: true,
    initialCoordinates: widget.coordinates,
  );
}
