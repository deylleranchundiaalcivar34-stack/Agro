# Ajustes visuales de Usuarios — etapa 02

Se compactaron los contadores con colores del tema y distribución adaptable, conservando los valores y criterios existentes. El buscador oculta el contador visual y mantiene el límite de 200 caracteres. Las tarjetas muestran un avatar con iniciales del nombre y apellido disponibles, o «U» cuando faltan ambos; siguen mostrando sus datos y el acceso al detalle.

Los cambios se limitan a la vista y sus pruebas. No se modificaron consultas, seguridad ni migraciones. La prueba de widgets cubre pantalla estrecha, iniciales, valor alternativo y límite del buscador con servicio simulado; la revisión visual en teléfono queda pendiente.

Validación: `flutter test --no-pub test/admin_users_test.dart test/admin_navigation_test.dart test/source_text_policy_test.dart` aprobó 9 pruebas. La primera ejecución detectó desbordamientos en el filtro y la paginación a 320 píxeles; se ajustó su distribución y la repetición pasó. Las pruebas usan datos simulados.
`flutter analyze --no-pub`: sin incidencias.

Ajuste de etapa 03: las tarjetas presentan rol en verde y correo en una línea independiente, con fecha y detalle conservados. Queda pendiente la validación visual en teléfono con texto ampliado.
