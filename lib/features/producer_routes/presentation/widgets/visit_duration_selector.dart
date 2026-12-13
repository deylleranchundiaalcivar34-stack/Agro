import 'journey_design.dart';

import 'package:flutter/material.dart';

/// Selector compartido por lugares guardados y paradas privadas.
class VisitDurationSelector extends StatelessWidget {
  const VisitDurationSelector({
    super.key,
    required this.value,
    required this.onChanged,
    this.enabled = true,
  });
  final int value;
  final ValueChanged<int> onChanged;
  final bool enabled;
  static const presets = [0, 5, 10, 15, 20, 30];
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text('Duración de visita', style: Theme.of(context).textTheme.titleSmall),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final minutes in presets)
            ChoiceChip(
              label: Text('$minutes min'),
              selected: value == minutes,
              onSelected: enabled ? (_) => onChanged(minutes) : null,
            ),
          ChoiceChip(
            label: Text(
              presets.contains(value)
                  ? 'Personalizar'
                  : '$value min · personalizada',
            ),
            selected: !presets.contains(value),
            onSelected: !enabled
                ? null
                : (_) async {
                    final picked = await showJourneyDialog<int>(
                      context: context,
                      builder: (_) => _CustomDuration(value: value),
                    );
                    if (picked != null && context.mounted) onChanged(picked);
                  },
          ),
        ],
      ),
    ],
  );
}

class _CustomDuration extends StatefulWidget {
  const _CustomDuration({required this.value});
  final int value;
  @override
  State<_CustomDuration> createState() => _CustomDurationState();
}

class _CustomDurationState extends State<_CustomDuration> {
  late final _text = TextEditingController(text: widget.value.toString());
  final _form = GlobalKey<FormState>();
  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: const Text('Duración personalizada'),
    content: Form(
      key: _form,
      child: TextFormField(
        controller: _text,
        autofocus: true,
        keyboardType: TextInputType.number,
        decoration: const InputDecoration(
          labelText: 'Minutos',
          suffixText: 'min',
        ),
        validator: (v) {
          final n = int.tryParse(v ?? '');
          return n == null || n < 0 || n > 1440
              ? 'Usa entre 0 y 1440 minutos.'
              : null;
        },
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancelar'),
      ),
      FilledButton(
        onPressed: () {
          if (_form.currentState!.validate()) {
            Navigator.pop(context, int.parse(_text.text));
          }
        },
        child: const Text('Aplicar'),
      ),
    ],
  );
}
