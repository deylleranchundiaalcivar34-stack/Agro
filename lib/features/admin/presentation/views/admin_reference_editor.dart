import 'package:flutter/material.dart';

import '../../data/models/admin_catalog_reference.dart';

class AdminReferenceEditor extends StatefulWidget {
  const AdminReferenceEditor({
    super.key,
    this.reference,
    required this.categories,
    required this.onSave,
  });

  final AdminCatalogReference? reference;
  final Map<int, String> categories;
  final Future<String?> Function(AdminCatalogReference) onSave;

  @override
  State<AdminReferenceEditor> createState() => _AdminReferenceEditorState();
}

class _AdminReferenceEditorState extends State<AdminReferenceEditor> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.reference?.name);
  late final _variety = TextEditingController(text: widget.reference?.variety);
  late final _scientific = TextEditingController(
    text: widget.reference?.scientificName,
  );
  late final _source = _SourceFields(widget.reference?.source);
  late final _aliases = [
    for (final alias in widget.reference?.aliases ?? const <CatalogAlias>[])
      _AliasFields(alias),
  ];
  final _removedAliases = <_AliasFields>[];
  late int? _category = widget.reference?.categoryId;
  late ReferenceStatus _status =
      widget.reference?.status ?? ReferenceStatus.pending;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _variety.dispose();
    _scientific.dispose();
    _source.dispose();
    for (final alias in [..._aliases, ..._removedAliases]) {
      alias.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    if (_saving || !_form.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    final error = await widget.onSave(
      AdminCatalogReference(
        id: widget.reference?.id,
        version: widget.reference?.version,
        name: _name.text.trim(),
        categoryId: _category!,
        variety: _optionalValue(_variety),
        scientificName: _optionalValue(_scientific),
        source: _source.value,
        status: _status,
        aliases: [for (final alias in _aliases) alias.value],
      ),
    );
    if (!mounted) return;
    if (error == null) {
      Navigator.of(context).pop(true);
      return;
    }
    setState(() {
      _saving = false;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: AlertDialog(
      scrollable: true,
      title: Text(
        widget.reference == null ? 'Nueva referencia' : 'Editar referencia',
      ),
      content: SizedBox(
        width: 480,
        child: Form(
          key: _form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _field(_name, 'Nombre principal', 120, validator: _validateName),
              const SizedBox(height: 16),
              DropdownButtonFormField<int>(
                initialValue: _category,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Categoría'),
                items: [
                  for (final category in widget.categories.entries)
                    DropdownMenuItem(
                      value: category.key,
                      child: Text(
                        category.value,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: _saving
                    ? null
                    : (value) => setState(() => _category = value),
                validator: (value) =>
                    value == null ? 'Selecciona una categoría.' : null,
              ),
              const SizedBox(height: 16),
              _field(_variety, 'Variedad (opcional)', 120),
              const SizedBox(height: 16),
              _field(_scientific, 'Nombre científico (opcional)', 120),
              const SizedBox(height: 16),
              ..._sourceFields(_source),
              const SizedBox(height: 16),
              DropdownButtonFormField<ReferenceStatus>(
                initialValue: _status,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Estado de validación',
                ),
                items: [
                  for (final status in ReferenceStatus.values)
                    DropdownMenuItem(value: status, child: Text(status.label)),
                ],
                onChanged: _saving
                    ? null
                    : (value) => setState(() => _status = value ?? _status),
              ),
              const SizedBox(height: 8),
              const Text(
                'Solo las referencias aprobadas aparecen en el autocompletado.',
              ),
              const SizedBox(height: 24),
              Text('Sinónimos', style: Theme.of(context).textTheme.titleMedium),
              for (final alias in _aliases) _aliasFields(alias),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: _saving
                      ? null
                      : () => setState(
                          () => _aliases.add(
                            _AliasFields(
                              CatalogAlias(name: '', source: _source.value),
                            ),
                          ),
                        ),
                  icon: const Icon(Icons.add),
                  label: const Text('Agregar sinónimo'),
                ),
              ),
              if (_error case final error?)
                Text(
                  error,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              if (_saving) const LinearProgressIndicator(),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: _saving ? null : _submit,
          child: const Text('Guardar'),
        ),
      ],
    ),
  );

  Widget _aliasFields(_AliasFields alias) => Card.outlined(
    key: ObjectKey(alias),
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          Align(
            alignment: Alignment.centerRight,
            child: IconButton(
              tooltip: 'Retirar sinónimo',
              icon: const Icon(Icons.delete_outline),
              onPressed: _saving
                  ? null
                  : () => setState(() {
                      _aliases.remove(alias);
                      _removedAliases.add(alias);
                    }),
            ),
          ),
          _field(
            alias.name,
            'Nombre alternativo',
            120,
            validator: _validateName,
          ),
          const SizedBox(height: 16),
          ..._sourceFields(alias.source),
        ],
      ),
    ),
  );

  List<Widget> _sourceFields(_SourceFields source) => [
    _field(
      source.name,
      'Fuente',
      200,
      validator: (value) => (value?.trim().isEmpty ?? true)
          ? 'Ingresa la fuente de información.'
          : null,
    ),
    const SizedBox(height: 16),
    _field(
      source.url,
      'URL de la fuente (opcional)',
      2048,
      keyboard: TextInputType.url,
      validator: _validateUrl,
    ),
    const SizedBox(height: 16),
    _field(source.originalName, 'Nombre en la fuente (opcional)', 200),
  ];

  Widget _field(
    TextEditingController controller,
    String label,
    int maxLength, {
    TextInputType? keyboard,
    FormFieldValidator<String>? validator,
  }) => TextFormField(
    controller: controller,
    enabled: !_saving,
    maxLength: maxLength,
    keyboardType: keyboard,
    textCapitalization: keyboard == TextInputType.url
        ? TextCapitalization.none
        : TextCapitalization.sentences,
    decoration: InputDecoration(
      labelText: label,
      errorMaxLines: 3,
      counterText: '',
    ),
    validator: validator,
  );

  static String? _validateName(String? value) =>
      (value?.trim().runes.length ?? 0) < 3
      ? 'Ingresa al menos 3 caracteres.'
      : null;

  static String? _validateUrl(String? value) {
    final text = value?.trim() ?? '';
    if (text.isEmpty) return null;
    final uri = Uri.tryParse(text);
    if (uri == null ||
        !['http', 'https'].contains(uri.scheme) ||
        uri.host.isEmpty ||
        RegExp(r'\s').hasMatch(text)) {
      return 'Ingresa una URL web válida.';
    }
    return null;
  }
}

String? _optionalValue(TextEditingController controller) {
  final value = controller.text.trim();
  return value.isEmpty ? null : value;
}

class _SourceFields {
  _SourceFields(CatalogSource? source)
    : name = TextEditingController(text: source?.name),
      url = TextEditingController(text: source?.url),
      originalName = TextEditingController(text: source?.originalName);

  final TextEditingController name;
  final TextEditingController url;
  final TextEditingController originalName;

  CatalogSource get value => CatalogSource(
    name: name.text.trim(),
    url: _optionalValue(url),
    originalName: _optionalValue(originalName),
  );

  void dispose() {
    name.dispose();
    url.dispose();
    originalName.dispose();
  }
}

class _AliasFields {
  _AliasFields(CatalogAlias alias)
    : name = TextEditingController(text: alias.name),
      source = _SourceFields(alias.source);

  final TextEditingController name;
  final _SourceFields source;

  CatalogAlias get value =>
      CatalogAlias(name: name.text.trim(), source: source.value);

  void dispose() {
    name.dispose();
    source.dispose();
  }
}
