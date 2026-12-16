import '../../../core/constants/app_routes.dart';

/// Construye la ruta de un aviso sin confiar en información de producto.
Future<String?> chatNotificationRoute({
  required String? kind,
  String? chatId,
  String? requestId,
  String? purchaseId,
  String? negotiationId,
  Future<String?> Function(String)? resolveRequest,
}) async {
  final request =
      kind == 'contact_request' ||
      kind == 'contact_response' ||
      kind == 'negotiation';
  final purchase = kind == 'purchase';
  if (!request && !purchase && kind != 'message') return null;
  if (purchase && (purchaseId == null || purchaseId.isEmpty)) return null;
  if (request && resolveRequest == null) return AppRoutes.contactRequests;
  var room = chatId;
  if (request && requestId != null && requestId.isNotEmpty) {
    try {
      room = await resolveRequest!(requestId);
    } catch (_) {
      return AppRoutes.contactRequests;
    }
  }
  if (room == null || room.isEmpty) {
    return request ? AppRoutes.contactRequests : null;
  }
  return Uri(
    pathSegments: [...AppRoutes.chatList.split('/'), room],
    queryParameters: request && requestId != null
        ? {'solicitud': requestId, 'negociacion': ?negotiationId}
        : purchase
        ? {'compra': purchaseId!}
        : null,
  ).toString();
}
