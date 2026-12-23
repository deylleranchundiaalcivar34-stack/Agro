import 'package:supabase_flutter/supabase_flutter.dart';

/// PostgreSQL comparte 55000 entre varios errores. Solo DETAIL identifica el control.
abstract final class ModuleControls {
  static bool agriculturalTypesDisabled(Object error) =>
      error is PostgrestException &&
      error.code == '55000' &&
      error.details == 'FASE073_DESHABILITADA';

  static bool organicOffersDisabled(Object error) =>
      error is PostgrestException &&
      error.code == '55000' &&
      error.details == 'ORG03_DESHABILITADA';

  static bool organicDeliveriesDisabled(Object error) =>
      error is PostgrestException &&
      error.code == '55000' &&
      error.details == 'ORG07_DESHABILITADA';

  static const agriculturalMessage =
      'Los tipos agrícolas están desactivados en el servidor.';
  static const organicMessage =
      'Las ofertas de aprovechamiento orgánico están desactivadas en el servidor.';
  static const organicDeliveriesMessage =
      'Las entregas de aprovechamiento orgánico están desactivadas en el servidor.';
}
