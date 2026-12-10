import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/constants/app_colors.dart';
import '../../core/widgets/agro_ui.dart';
import 'splash_view.dart';

/// Mantiene la imagen nativa durante operaciones breves. Nunca retrasa la salida.
class StartupLoadingView extends StatefulWidget {
  const StartupLoadingView({
    super.key,
    this.errorMessage,
    this.onRetry,
    this.sessionAvailable = true,
  });
  final bool sessionAvailable;
  final String? errorMessage;
  final VoidCallback? onRetry;

  @override
  State<StartupLoadingView> createState() => _StartupLoadingViewState();
}

class _StartupLoadingViewState extends State<StartupLoadingView> {
  Timer? _indicator;
  Timer? _slowStart;
  bool _showPreparation = false;
  bool _waiting = false;

  @override
  void initState() {
    super.initState();
    // Umbral de presentación; no participa en recuperar sesión ni en navegar.
    _indicator = Timer(const Duration(milliseconds: 300), () {
      if (mounted) setState(() => _showPreparation = true);
    });
    _slowStart = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _waiting = true);
    });
  }

  @override
  void dispose() {
    _indicator?.cancel();
    _slowStart?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if ((_showPreparation && widget.sessionAvailable) ||
        widget.errorMessage != null) {
      return SplashView(
        autoNavigate: false,
        errorMessage: widget.errorMessage,
        onRetry: widget.onRetry,
      );
    }
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: AgroUi.lightSystemBars,
      child: Scaffold(
        backgroundColor: AppColors.background,
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Image.asset(
                'assets/images/logotipo_transparente.png',
                width: 112,
                height: 112,
                cacheWidth: (112 * MediaQuery.devicePixelRatioOf(context))
                    .ceil(),
                semanticLabel: 'Logo de Agro+',
              ),
              if (_waiting) ...[
                const SizedBox(height: 16),
                const Text('Comprobando sesión…'),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
