import 'package:flutter_test/flutter_test.dart';
import 'package:proyecto_agro/features/admin/presentation/viewmodels/admin_commercial_rules_viewmodel.dart';
import 'package:proyecto_agro/features/products/data/services/organic_offers_service.dart';
import 'package:proyecto_agro/features/products/presentation/viewmodels/phase_viewmodel.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  // Un mensaje parecido o el detalle de otro módulo no bastan para desactivarlo.
  test('55000 ajeno, controles cruzados y conflictos conservan su significado', () {
    for (final detail in [null, 'OTRO_ESTADO', 'ORG03_DESHABILITADA']) {
      final e = PostgrestException(
        code: '55000',
        details: detail,
        message: 'FASE073_DESHABILITADA',
      );
      expect(PhaseViewModel.isRpcUnavailable(e), isFalse);
      expect(PhaseViewModel.message(e), contains('Actualiza'));
    }
    for (final detail in [null, 'OTRO_ESTADO', 'FASE073_DESHABILITADA']) {
      final failure = OrganicOffersService.mapFailure(
        PostgrestException(
          code: '55000',
          details: detail,
          message: 'ORG03_DESHABILITADA',
        ),
      );
      expect(failure.isUnavailable, isFalse);
      expect(failure.preserveRetryKey, isTrue);
    }
    const conflict = PostgrestException(
      code: '40001',
      details: 'FASE073_DESHABILITADA',
      message: 'Conflicto',
    );
    expect(PhaseViewModel.isRpcUnavailable(conflict), isFalse);
    expect(OrganicOffersService.mapFailure(conflict).isRevisionConflict, isTrue);
  });

  // El rechazo de FASE-07.3 debe distinguirse de una revisión desactualizada.
  test('FASE073_DESHABILITADA informa indisponibilidad del módulo', () {
    const error = PostgrestException(
      code: '55000',
      details: 'FASE073_DESHABILITADA',
      message: 'La automatización por tipos agrícolas está desactivada.',
    );
    expect(
      PhaseViewModel.isRpcUnavailable(error),
      isTrue,
      reason: PhaseViewModel.message(error),
    );
    expect(PhaseViewModel.message(error), contains('desactivados'));
    // Las reglas históricas de administración siguen disponibles.
    expect(AdminCommercialRulesViewModel.mapError(error), contains('desactivados'));
    expect(AdminCommercialRulesViewModel.isUnavailableError(error), isFalse);
  });

  // El servidor rechazó la operación antes de ejecutarla. No hay resultado incierto.
  test('ORG03_DESHABILITADA comunica que el módulo no está disponible', () {
    final failure = OrganicOffersService.mapFailure(
      const PostgrestException(
        code: '55000',
        details: 'ORG03_DESHABILITADA',
        message: 'Las ofertas de aprovechamiento orgánico están desactivadas.',
      ),
    );
    expect(
      (failure.isUnavailable, failure.preserveRetryKey),
      (true, false),
      reason: failure.message,
    );
    expect(failure.message, contains('desactivadas'));
  });
}
