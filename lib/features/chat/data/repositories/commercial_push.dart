import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/network/supabase_service.dart';

/// El evento confirmado en el servidor fija destinatario y permisos.
Future<void> sendCommercialPush(
  SupabaseService service,
  String account,
  String kind,
  String operationId,
) async {
  // El servidor reserva cada dispositivo. Un reintento usa la misma referencia.
  for (var attempt = 0; attempt < 2; attempt++) {
    if (service.currentUser?.id != account) return;
    try {
      await service.client.functions.invoke(
        'send-push',
        body: {
          'event_type': kind,
          'reference_id': operationId,
          'contract': 'chat05',
        },
      );
      return;
    } on FunctionException catch (error) {
      if (error.status != 429 && error.status < 500) return;
    } catch (_) {
      // Las entregas confirmadas quedan deduplicadas aunque se pierda la respuesta.
    }
    if (attempt == 0) await Future<void>.delayed(const Duration(seconds: 2));
  }
}
