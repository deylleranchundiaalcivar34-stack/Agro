/// Representa exclusivamente los datos de lectura administrativa autorizados.
class AdminUser {
  const AdminUser({
    required this.id,
    required this.firstName,
    required this.lastName,
    required this.email,
    required this.role,
    required this.registeredAt,
  });
  final String id, firstName, lastName, email, role;
  final DateTime? registeredAt;
  String get name => '$firstName $lastName'.trim().isEmpty
      ? 'Sin nombre'
      : '$firstName $lastName'.trim();
  String get roleLabel => switch (role) {
    'producer' => 'Productor',
    'buyer' => 'Comprador',
    'admin' => 'Administrador',
    _ => role,
  };
  factory AdminUser.fromMap(Map<String, dynamic> m) => AdminUser(
    id: m['id'] as String,
    firstName: m['nombres'] as String? ?? '',
    lastName: m['apellidos'] as String? ?? '',
    email: m['correo'] as String? ?? '',
    role: m['rol'] as String,
    registeredAt: m['fecha_registro'] == null
        ? null
        : DateTime.parse(m['fecha_registro'] as String),
  );
}

/// Incluye los totales de toda la búsqueda, no solo de la página.
class AdminUsersPage {
  const AdminUsersPage({
    required this.users,
    required this.total,
    required this.counts,
  });
  final List<AdminUser> users;
  final int total;
  final Map<String, int> counts;
  factory AdminUsersPage.fromMap(Map<String, dynamic> m) {
    final counts = Map<String, dynamic>.from(m['contadores'] as Map);
    return AdminUsersPage(
      users: (m['usuarios'] as List)
          .map((e) => AdminUser.fromMap(Map<String, dynamic>.from(e as Map)))
          .toList(),
      total: (m['total'] as num).toInt(),
      counts: {
        for (final role in ['producer', 'buyer', 'admin'])
          role: (counts[role] as num).toInt(),
      },
    );
  }
}
