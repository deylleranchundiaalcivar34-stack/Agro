import '../../../../core/network/supabase_service.dart';

/// El evento confirmado en el servidor fija destinatario y permisos.
Future<void> sendCommercialPush(
  SupabaseService service,
  String account,
  String kind,
  String operationId,
) async {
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
  } catch (_) {
    // Un fallo de transporte no revierte el acuerdo ni duplica su evento.
  }
}
