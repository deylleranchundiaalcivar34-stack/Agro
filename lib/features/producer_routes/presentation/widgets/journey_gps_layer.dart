import '../../../../core/constants/app_colors.dart';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../viewmodels/journey_tracking_viewmodel.dart';

/// Solo anima esta capa; las lecturas GPS no reconstruyen el mapa base.
class JourneyGpsLayer extends StatefulWidget {
  const JourneyGpsLayer({
    super.key,
    required this.model,
    required this.onAnimatedPosition,
  });
  final JourneyTrackingViewModel model;
  final ValueChanged<LatLng> onAnimatedPosition;
  @override
  State<JourneyGpsLayer> createState() => _JourneyGpsLayerState();
}

class _JourneyGpsLayerState extends State<JourneyGpsLayer>
    with SingleTickerProviderStateMixin {
  late final _animation = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 550),
  )..addListener(_frame);
  LatLng? _from, _target, _point;
  bool _reduced = false;
  @override
  void initState() {
    super.initState();
    widget.model.addListener(_changed);
    _point = _target = widget.model.position;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduced = MediaQuery.disableAnimationsOf(context);
  }

  void _frame() {
    if (_target == null || _from == null) return;
    final t = Curves.easeOutCubic.transform(_animation.value);
    _point = LatLng(
      _from!.latitude + (_target!.latitude - _from!.latitude) * t,
      _from!.longitude + (_target!.longitude - _from!.longitude) * t,
    );
    if (mounted) setState(() {});
    if (widget.model.followCamera && widget.model.fresh) {
      widget.onAnimatedPosition(_point!);
    }
  }

  void _changed() {
    final next = widget.model.position;
    if (next == null) {
      _animation.stop();
      _point = _target = null;
      if (mounted) setState(() {});
    } else if (next != _target) {
      _from = _point ?? next;
      _target = next;
      if (_reduced) {
        _animation.stop();
        _point = next;
        if (mounted) setState(() {});
        if (widget.model.followCamera && widget.model.fresh) {
          widget.onAnimatedPosition(next);
        }
      } else {
        _animation.forward(from: 0);
      }
    } else if (mounted) {
      setState(() {});
    }
  }

  @override
  void dispose() {
    widget.model.removeListener(_changed);
    _animation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MarkerLayer(
    markers: [
      if (_point != null)
        Marker(
          point: _point!,
          width: 32,
          height: 32,
          child: Semantics(
            label: widget.model.fresh
                ? 'Tu ubicación actual'
                : 'Última ubicación conocida',
            child: Container(
              key: const Key('journey-current-position'),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color:
                    (widget.model.fresh
                            ? AppColors.info
                            : AppColors.textSecondary)
                        .withValues(alpha: .2),
              ),
              padding: const EdgeInsets.all(6),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: widget.model.fresh
                      ? AppColors.info
                      : AppColors.textSecondary,
                  border: Border.all(color: AppColors.surface, width: 2),
                ),
              ),
            ),
          ),
        ),
    ],
  );
}
