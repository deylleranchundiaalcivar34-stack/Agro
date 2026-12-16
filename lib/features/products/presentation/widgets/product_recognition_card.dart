import 'package:flutter/material.dart';

import '../../../../core/constants/app_colors.dart';
import '../viewmodels/product_recognition_viewmodel.dart';

/// Presenta las sugerencias antes de que el productor decida aplicarlas.
class ProductRecognitionCard extends StatelessWidget {
  const ProductRecognitionCard({
    super.key,
    required this.recognition,
    required this.enabled,
    required this.onApply,
    this.categoryId,
  });

  final ProductRecognitionViewModel recognition;
  final bool enabled;
  final int? categoryId;
  final void Function(String, int?, String?) onApply;

  @override
  Widget build(BuildContext context) {
    final result = recognition.detected;
    final loading = recognition.analyzing;
    final error = recognition.errorMessage;
    final text = Theme.of(context).textTheme;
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
                          : result != null
                          ? 'Sugerencia de Gemini'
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
                Text(result.nombreEspanol, style: text.titleLarge),
                if (result.categoriaSugerida case final category?)
                  Text(
                    category,
                    style: text.bodyMedium?.copyWith(
                      color: AppColors.primaryDark,
                    ),
                  ),
                if (result.descripcion case final description?) ...[
                  const SizedBox(height: 8),
                  Text(description, style: text.bodyMedium),
                ],
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: enabled
                        ? () => onApply(
                            result.nombreEspanol,
                            categoryId,
                            result.descripcion,
                          )
                        : null,
                    icon: const Icon(Icons.check),
                    label: const Text('Usar esta sugerencia'),
                  ),
                ),
                if (recognition.matches.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text('También en nuestro catálogo', style: text.titleSmall),
                  for (final match in recognition.matches.take(3))
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(match.name),
                      subtitle: Text(match.category.name),
                      trailing: const Icon(Icons.chevron_right),
                      enabled: enabled,
                      onTap: enabled
                          ? () => onApply(
                              match.name,
                              match.category.id,
                              result.descripcion,
                            )
                          : null,
                    ),
                ],
                const SizedBox(height: 8),
                Text(
                  'La imagen puede dar resultados imprecisos. Revisa los datos; también puedes escribirlos manualmente.',
                  style: text.bodyMedium,
                ),
              ] else ...[
                Text(
                  error ?? 'No identificamos un producto con suficiente seguridad. Prueba una foto más clara o escribe los datos manualmente.',
                  style: text.bodyMedium,
                ),
                const SizedBox(height: 8),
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
