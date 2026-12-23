import '../widgets/agro_feedback.dart';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../constants/app_colors.dart';
import '../constants/agro_icons.dart';
import '../widgets/agro_ui.dart';
import 'usage_analytics.dart';

const _title = 'Estadísticas de uso';
const _purpose =
    'Agro+ usa estadísticas para mejorar el catálogo, el mapa y otras funciones.';
const _scope = 'Tu elección se guarda en este dispositivo.';

/// Solicita la primera decisión sin bloquear la navegación.
class UsageAnalyticsConsentBanner extends StatelessWidget {
  const UsageAnalyticsConsentBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final analytics = context.watch<UsageAnalytics?>();
    if (analytics == null ||
        !analytics.supported ||
        analytics.consent != null) {
      return const SizedBox.shrink();
    }

    final theme = Theme.of(context).textTheme;
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      color: AppColors.surface,
      elevation: 0,
      shape: AgroUi.panelShape,
      child: Padding(
        padding: const EdgeInsets.all(AgroUi.inset),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const ExcludeSemantics(
                  child: Icon(
                    AgroIcons.privacy,
                    size: AgroUi.icon,
                    color: AppColors.primary,
                  ),
                ),
                const SizedBox(width: AgroUi.gap),
                Expanded(
                  child: Text(
                    'Ayúdanos a mejorar AGRO+',
                    style: theme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AgroUi.gap),
            Text(
              'Compartir estadísticas es opcional. Ayuda a mejorar AGRO+ y puedes cambiar tu elección en Seguridad.',
              style: theme.bodyMedium,
            ),
            const SizedBox(height: AgroUi.inset),
            _ConsentActions(analytics: analytics),
          ],
        ),
      ),
    );
  }
}

/// Ajusta la preferencia guardada desde Seguridad.
class UsageAnalyticsPrivacySection extends StatelessWidget {
  const UsageAnalyticsPrivacySection({super.key});

  @override
  Widget build(BuildContext context) {
    final analytics = context.watch<UsageAnalytics?>();
    if (analytics == null || !analytics.supported) {
      return const SizedBox.shrink();
    }

    final consent = analytics.consent;
    const description = Text('$_purpose $_scope');
    return Padding(
      padding: const EdgeInsets.only(top: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Privacidad', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          Card(
            margin: EdgeInsets.zero,
            color: AppColors.surface,
            elevation: 0,
            shape: AgroUi.panelShape,
            clipBehavior: Clip.antiAlias,
            child: consent == null
                ? Padding(
                    padding: const EdgeInsets.all(AgroUi.inset),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          _title,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: AgroUi.gap),
                        description,
                        const SizedBox(height: AgroUi.inset),
                        _ConsentActions(analytics: analytics),
                      ],
                    ),
                  )
                : Column(
                    children: [
                      SwitchListTile.adaptive(
                        secondary: const Icon(
                          Icons.insights_outlined,
                          color: AppColors.primary,
                        ),
                        title: const Text(_title),
                        subtitle: description,
                        value: consent,
                        onChanged: analytics.changing
                            ? null
                            : (allowed) =>
                                  _saveConsent(context, analytics, allowed),
                      ),
                      if (analytics.changing) _consentProgress,
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

class _ConsentActions extends StatelessWidget {
  const _ConsentActions({required this.analytics});

  final UsageAnalytics analytics;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (analytics.changing) _consentProgress,
      LayoutBuilder(
        builder: (context, constraints) {
          final buttons = <Widget>[
            OutlinedButton(
              onPressed: analytics.changing
                  ? null
                  : () => _saveConsent(context, analytics, false),
              child: const Text('Continuar sin compartir'),
            ),
            FilledButton(
              onPressed: analytics.changing
                  ? null
                  : () => _saveConsent(context, analytics, true),
              child: const Text('Permitir estadísticas'),
            ),
          ];
          if (constraints.maxWidth < 560 ||
              MediaQuery.textScalerOf(context).scale(14) > 21) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                buttons[0],
                const SizedBox(height: AgroUi.spaceSm),
                buttons[1],
              ],
            );
          }
          return Wrap(
            alignment: WrapAlignment.start,
            spacing: AgroUi.spaceSm,
            runSpacing: AgroUi.spaceSm,
            children: buttons,
          );
        },
      ),
    ],
  );
}

const _consentProgress = LinearProgressIndicator(
  minHeight: 2,
  semanticsLabel: 'Guardando preferencia de estadísticas',
);

Future<void> _saveConsent(
  BuildContext context,
  UsageAnalytics analytics,
  bool allowed,
) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final saved = await analytics.setConsent(allowed);
  if (saved || messenger == null || !messenger.mounted) return;

  messenger.showAgroSnackBar(
    const SnackBar(
      behavior: SnackBarBehavior.floating,
      backgroundColor: AppColors.error,
      content: Text(
        'No se pudo guardar tu preferencia. Intenta de nuevo.',
        style: TextStyle(color: AppColors.surface),
      ),
    ),
  );
}
