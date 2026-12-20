# Configuración pública de compilación

`lib/core/constants/public_configuration.dart` contiene la URL y la clave pública
anon de Agro. No contiene secretos ni se empaqueta `.env`.

Funcionan directamente `flutter run --release` y `flutter build apk --release`.
`--dart-define=SUPABASE_URL=...` y `--dart-define=SUPABASE_ANON_KEY=...`
(o `--dart-define-from-file`) siguen teniendo prioridad, también en GitHub Actions.
Para otro proyecto, sobrescribir ambos valores. Una clave pública no concede
permisos de servidor: el acceso sigue sujeto a autenticación y RLS.

Gemini, ORS y claves de servicio permanecen en el servidor. FCM no se modifica.
Una configuración inválida requiere corregir la compilación; un error de conexión
permite reintentar. No se muestran detalles técnicos o credenciales en los errores.
