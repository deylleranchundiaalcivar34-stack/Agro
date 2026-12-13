import 'package:flutter/material.dart';

/// Unifica el regreso del sistema y de la barra, sin salir durante un envío.
class UnsavedChangesGuard extends StatefulWidget {
  const UnsavedChangesGuard({
    super.key,
    required this.isDirty,
    required this.isBusy,
    required this.builder,
  });
  final bool Function() isDirty, isBusy;
  final Widget Function(BuildContext, VoidCallback) builder;
  @override
  State<UnsavedChangesGuard> createState() => UnsavedChangesGuardState();
}

class UnsavedChangesGuardState extends State<UnsavedChangesGuard> {
  bool _allow = false, _asking = false;
  Future<void> leave({bool saved = false, Object? result}) async {
    if (_asking || (!saved && widget.isBusy())) return;
    if (!saved && widget.isDirty()) {
      _asking = true;
      final discard = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('¿Descartar cambios?'),
          content: const Text('Los cambios sin guardar se perderán.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Seguir editando'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Descartar'),
            ),
          ],
        ),
      );
      _asking = false;
      if (!mounted || discard != true || widget.isBusy()) return;
    }
    if (!mounted) return;
    setState(() => _allow = true);
    await WidgetsBinding.instance.endOfFrame;
    if (mounted) Navigator.of(context).pop(result);
  }

  @override
  Widget build(BuildContext context) => PopScope<Object?>(
    canPop: _allow,
    onPopInvokedWithResult: (didPop, result) {
      if (!didPop) leave(result: result);
    },
    child: widget.builder(context, () => leave()),
  );
}
