/// Representa una notificacion del perfil.
class ProfileNotification {
  const ProfileNotification({
    required this.id,
    required this.title,
    required this.message,
    required this.isRead,
    this.createdAt,
    this.referenceType,
    this.referenceId,
  });

  final String id;
  final String title;
  final String message;
  final bool isRead;
  final DateTime? createdAt;
  final String? referenceType;
  final String? referenceId;

  factory ProfileNotification.fromMap(Map<String, dynamic> map) =>
      ProfileNotification(
        id: map['id_notificacion'] as String? ?? '',
        title: map['titulo'] as String? ?? 'Notificación',
        message: map['mensaje_cuerpo'] as String? ?? '',
        isRead: map['leida'] as bool? ?? false,
        createdAt: DateTime.tryParse(map['creada_en'] as String? ?? ''),
        referenceType: map['referencia_tipo'] as String?,
        referenceId: map['referencia_id'] as String?,
      );

  ProfileNotification asRead() => ProfileNotification(
    id: id,
    title: title,
    message: message,
    isRead: true,
    createdAt: createdAt,
    referenceType: referenceType,
    referenceId: referenceId,
  );
}
