import 'package:flutter/material.dart';

import '../../data/repositories/quick_replies_service.dart';

class QuickReplyBar extends StatefulWidget {
  const QuickReplyBar({
    super.key,
    required this.owner,
    required this.role,
    required this.chatId,
    required this.contextId,
    required this.draft,
    this.requestId,
    this.onInserted,
    this.service,
  });
  final String owner, role, chatId, contextId;
  final String? requestId;
  final TextEditingController draft;
  final VoidCallback? onInserted;
  final QuickRepliesService? service;
  @override
  State<QuickReplyBar> createState() => _QuickReplyBarState();
}

class _QuickReplyBarState extends State<QuickReplyBar> {
  late final _service = widget.service ?? QuickRepliesService();
  List<String> _smart = const [];
  bool _busy = false;
  String? _notice;
  int _revision = 0;
  DateTime? _requestedAt;

  @override
  void didUpdateWidget(QuickReplyBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if ((
          oldWidget.owner,
          oldWidget.chatId,
          oldWidget.contextId,
          oldWidget.role,
        ) !=
        (widget.owner, widget.chatId, widget.contextId, widget.role)) {
      _revision++;
      _smart = const [];
      _busy = false;
      _notice = null;
    }
  }

  Future<void> _generate() async {
    if (_busy) return;
    if (_requestedAt != null &&
        DateTime.now().difference(_requestedAt!).inSeconds < 15) {
      setState(
        () => _notice = 'Espera unos segundos antes de consultar otra vez.',
      );
      return;
    }
    _requestedAt = DateTime.now();
    final revision = ++_revision;
    setState(() {
      _busy = true;
      _notice = null;
    });
    try {
      final result = await _service.suggest(
        owner: widget.owner,
        role: widget.role,
        chatId: widget.chatId,
        requestId: widget.requestId,
      );
      if (mounted && revision == _revision) setState(() => _smart = result);
    } catch (_) {
      if (mounted && revision == _revision) {
        setState(() {
          _smart = const [];
          _notice = 'IA no disponible. Puedes usar las respuestas habituales.';
        });
      }
    } finally {
      if (mounted && revision == _revision) setState(() => _busy = false);
    }
  }

  Future<void> _insert(String text) async {
    final original = widget.draft.value;
    if (original.text.isNotEmpty) {
      final replace = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('¿Reemplazar el borrador?'),
          content: const Text(
            'Tienes un mensaje sin enviar. Puedes conservarlo.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Conservar'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Reemplazar'),
            ),
          ],
        ),
      );
      if (!mounted || replace != true || widget.draft.value != original) return;
    }
    widget.draft.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    widget.onInserted?.call();
  }

  @override
  Widget build(BuildContext context) {
    final suggestions = _smart.isNotEmpty
        ? _smart
        : widget.role == 'producer'
        ? [
            '¿Qué cantidad necesitas?',
            'Podemos coordinar por este chat.',
            'Voy a revisar tu propuesta.',
          ]
        : [
            '¿Sigue disponible?',
            '¿Podemos conversar sobre el precio?',
            '¿Dónde podríamos encontrarnos?',
          ];
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(
              child: SizedBox(
                height: 48,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.only(left: 12),
                  itemCount: suggestions.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 6),
                  itemBuilder: (context, index) => Center(
                    child: ActionChip(
                      tooltip: 'Insertar y editar antes de enviar',
                      label: Text(suggestions[index]),
                      onPressed: () => _insert(suggestions[index]),
                    ),
                  ),
                ),
              ),
            ),
            IconButton(
              onPressed: _busy ? null : _generate,
              tooltip: 'Sugerencias con Gemini · comparte el último mensaje y la propuesta',
              icon: _busy
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Icon(
                      Icons.auto_awesome_outlined,
                      color: Theme.of(context).colorScheme.primary,
                    ),
            ),
          ],
        ),
        if (_notice != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Text(_notice!, style: Theme.of(context).textTheme.bodySmall),
          ),
      ],
    );
  }
}
