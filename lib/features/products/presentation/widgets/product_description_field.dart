import 'package:flutter/material.dart';

/// Borrador separado: solo «Usar descripción» modifica el formulario.
class ProductDescriptionField extends StatefulWidget {
  const ProductDescriptionField({
    super.key,
    required this.controller,
    required this.identity,
    required this.generate,
    this.enabled = true,
  });
  final TextEditingController controller;
  final String? identity;
  final Future<String> Function() generate;
  final bool enabled;
  @override
  State<ProductDescriptionField> createState() =>
      _ProductDescriptionFieldState();
}

class _ProductDescriptionFieldState extends State<ProductDescriptionField> {
  final _draft = TextEditingController();
  final _attempted = <String>{};
  final _cache = <String, String>{};
  int _version = 0;
  bool _busy = false;
  String? _error;
  @override
  void initState() {
    super.initState();
    _schedule();
  }

  @override
  void didUpdateWidget(covariant ProductDescriptionField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.identity != widget.identity) {
      _version++;
      _busy = false;
      _draft.clear();
      _error = null;
      _schedule();
    }
  }

  void _schedule() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          widget.identity != null &&
          widget.controller.text.isEmpty) {
        final cached = _cache[widget.identity];
        if (cached != null) {
          setState(() => _draft.text = cached);
        } else if (!_attempted.contains(widget.identity)) {
          _generate();
        }
      }
    });
  }

  Future<void> _generate({bool regenerate = false}) async {
    final identity = widget.identity;
    if (!widget.enabled || identity == null || _busy) return;
    final version = ++_version;
    _attempted.add(identity);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final text = !regenerate && _cache.containsKey(identity)
          ? _cache[identity]!
          : await widget.generate();
      if (!mounted || version != _version) return;
      if (text.isEmpty || text.runes.length > 500) {
        throw const FormatException();
      }
      _cache[identity] = text;
      _draft.text = text;
    } catch (_) {
      if (mounted && version == _version) {
        _error = 'No disponible. Puedes escribir la descripción u omitirla.';
      }
    } finally {
      if (mounted && version == _version) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _version++;
    _draft.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      TextFormField(
        controller: widget.controller,
        enabled: widget.enabled,
        minLines: 1,
        maxLines: 5,
        maxLength: 500,
        decoration: const InputDecoration(
          labelText: 'Descripción (opcional)',
          helperText: 'Características, calidad o condiciones',
          helperMaxLines: 3,
        ),
        validator: (text) =>
            (text?.runes.length ?? 0) > 500 ? 'Máximo 500 caracteres.' : null,
      ),
      if (widget.identity != null)
        TextButton.icon(
          onPressed: widget.enabled && !_busy
              ? () => _generate(regenerate: true)
              : null,
          icon: Icon(
            _busy ? Icons.hourglass_top_rounded : Icons.auto_awesome_outlined,
          ),
          label: Text(_busy ? 'Preparando sugerencia…' : 'Generar descripción'),
        ),
      if (_error != null)
        Text(_error!, style: Theme.of(context).textTheme.bodySmall),
      if (_draft.text.isNotEmpty) ...[
        TextButton(
          onPressed: widget.enabled && !_busy
              ? () => setState(() {
                  _cache.remove(widget.identity);
                  _draft.clear();
                })
              : null,
          child: const Text('Descartar sugerencia'),
        ),
        TextFormField(
          controller: _draft,
          minLines: 2,
          maxLines: 5,
          maxLength: 500,
          enabled: widget.enabled && !_busy,
          decoration: const InputDecoration(
            labelText: 'Sugerencia de Gemini',
            helperText: 'Revísala antes de usarla.',
          ),
        ),
        ListenableBuilder(
          listenable: Listenable.merge([widget.controller, _draft]),
          builder: (context, _) => TextButton(
            onPressed:
                widget.enabled &&
                    !_busy &&
                    widget.controller.text.isEmpty &&
                    _draft.text.trim().isNotEmpty &&
                    _draft.text.runes.length <= 500
                ? () => setState(() {
                    widget.controller.text = _draft.text.trim();
                    _draft.clear();
                  })
                : null,
            child: const Text('Usar descripción'),
          ),
        ),
        const Text(
          'Si ya escribiste una descripción, se conserva. Borra ese texto solo si deseas usar la sugerencia.',
        ),
      ],
    ],
  );
}
