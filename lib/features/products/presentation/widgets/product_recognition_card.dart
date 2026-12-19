import 'package:flutter/material.dart';

import '../../../../core/constants/app_colors.dart';
import '../../data/models/product_name_suggestion.dart';
import '../viewmodels/product_recognition_viewmodel.dart';

/// Presenta las sugerencias antes de que el productor decida aplicarlas.
class ProductRecognitionCard extends StatelessWidget {
  const ProductRecognitionCard({
    super.key,
    required this.recognition,
    required this.enabled,
    required this.onApply,
    this.currentName = "",
    this.currentCategory,
    this.onKeep,
  });

  final ProductRecognitionViewModel recognition;
  final bool enabled;
  final String currentName;
  final int? currentCategory;
  final VoidCallback? onKeep;
  final void Function(String, int?, String?) onApply;

  @override
  Widget build(BuildContext context) {
    final result = recognition.rejected ? null : recognition.detected;
    final loading = recognition.analyzing;
    final error = recognition.errorMessage;
    final text = Theme.of(context).textTheme;
    final match = recognition.matches.firstOrNull;
    final differs =
        match != null &&
        currentName.trim().isNotEmpty &&
        (ProductNameSuggestion.normalizeQuery(currentName) !=
                ProductNameSuggestion.normalizeQuery(match.name) ||
            (currentCategory != null && currentCategory != match.category.id));
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Semantics(
        container: true,
        liveRegion: true,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppColors.surfaceVariant,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.divider),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    error != null
                        ? Icons.info_outline
                        : Icons.auto_awesome_outlined,
                    color: error != null ? AppColors.error : AppColors.primary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      loading
                          ? 'Analizando tu foto'
                          : recognition.offline
                          ? 'Reconocimiento sin conexión'
                          : recognition.rejected
                          ? 'Fotografía no admitida'
                          : result != null
                          ? recognition.photoValidated
                                ? 'Foto reconocida · confirma el producto'
                                : 'Foto pendiente de validar'
                          : 'Revisa tu fotografía',
                      style: text.titleSmall,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (loading) ...[
                Text(
                  'Buscamos el producto y sus coincidencias en el catálogo. Puedes seguir completando los datos.',
                  style: text.bodyMedium,
                ),
                const SizedBox(height: 16),
                const LinearProgressIndicator(
                  semanticsLabel: 'Reconocimiento en curso',
                ),
              ] else if (result != null) ...[
                Text(
                  match?.name ?? result.nombreEspanol,
                  style: text.titleMedium,
                ),
                if (match != null) ...[
                  Text(match.category.name, style: text.bodyMedium),
                  if (differs) ...[
                    const SizedBox(height: 8),
                    Text(
                      'La foto sugiere otro producto. Tu selección “$currentName” se conserva hasta que decidas cambiarla.',
                      style: text.bodyMedium,
                    ),
                  ],
                  const SizedBox(height: 8),
                  FilledButton.tonal(
                    onPressed: enabled
                        ? () => onApply(match.name, match.category.id, null)
                        : null,
                    child: const Text('Usar sugerencia'),
                  ),
                  if (differs && onKeep != null)
                    TextButton(
                      onPressed: enabled ? onKeep : null,
                      child: const Text('Conservar selección'),
                    ),
                ] else
                  Text(
                    'Sin coincidencias en el catálogo. Busca por nombre o confirma el producto manualmente.',
                    style: text.bodyMedium,
                  ),
              ] else ...[
                Text(
                  (recognition.rejected
                          ? 'Cambia o elimina la foto. El registro manual no valida una imagen rechazada.'
                          : error) ??
                      'No identificamos el producto. Usa buena luz, enfoca el producto completo o confirma sus datos manualmente.',
                  style: text.bodyMedium,
                ),
                const SizedBox(height: 8),
                if (!recognition.rejected)
                  Text(
                    'Puedes confirmar el producto manualmente. Para reintentar, usa buena luz y enfoca un solo producto.',
                    style: text.bodyMedium,
                  ),
                TextButton.icon(
                  onPressed: enabled ? recognition.retry : null,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Volver a analizar'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
