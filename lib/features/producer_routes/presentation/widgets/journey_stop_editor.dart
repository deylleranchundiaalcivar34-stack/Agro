import 'visit_duration_selector.dart';

import 'package:flutter/material.dart';

import '../../data/models/producer_journey.dart';

class JourneyStopEditor extends StatefulWidget {
  const JourneyStopEditor({super.key, required this.stop});
  final JourneyStop stop;
  @override
  State<JourneyStopEditor> createState() => _JourneyStopEditorState();
}

class _JourneyStopEditorState extends State<JourneyStopEditor> {
  late final _name = TextEditingController(text: widget.stop.name);
  late int _minutes = widget.stop.visitMinutes;
  final _form = GlobalKey<FormState>();
  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: const Text('Datos de la parada'),
    content: Form(
      key: _form,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextFormField(
            controller: _name,
            maxLength: 80,
            decoration: const InputDecoration(labelText: 'Nombre o alias'),
            validator: (v) =>
                (v?.trim().isEmpty ?? true) ? 'Escribe un nombre.' : null,
          ),
          const SizedBox(height: 12),
          VisitDurationSelector(
            value: _minutes,
            onChanged: (v) => setState(() => _minutes = v),
          ),
          const SizedBox(height: 12),
          Text(
            '${widget.stop.point.latitude.toStringAsFixed(5)}, ${widget.stop.point.longitude.toStringAsFixed(5)}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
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
            Navigator.pop(
              context,
              widget.stop.copyWith(
                name: _name.text.trim(),
                visitMinutes: _minutes,
              ),
            );
          }
        },
        child: const Text('Usar parada'),
      ),
    ],
  );
}
