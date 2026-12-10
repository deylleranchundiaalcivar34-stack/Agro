# Propuesta de migración de Recorridos

Conciliación: también se identificaron cuatro versiones comerciales ya registradas en producción (`20261209000001` a `20261209000004`) sin archivo local ni sentencias conservadas en el historial remoto. Se añadieron marcadores históricos explícitos, sin reaplicar SQL. No constituyen una base para reconstruir una base vacía.

Aplicada con autorización: `20261210203228_ampliar_puntos_y_guardar_borradores_privados.sql`. Versión local anterior: `20261210193737`.

- Puntos frecuentes: tipo (`tienda`, `mercado`, `finca`, `cliente`, `otro`), referencia opcional, visita de 0 a 1440 minutos y códigos opcionales de provincia/cantón del catálogo ecuatoriano existente. El cantón debe pertenecer al prefijo de su provincia. No se añade geocodificación ni se inventan ubicaciones de registros anteriores.
- Los registros anteriores conservan sus datos; reciben tipo `otro` y duración 0 (sin especificar). Las columnas geográficas y referencia quedan vacías.
- `salida_at` pasa a ser opcional exclusivamente en borradores. Los recorridos publicados y cancelados siguen requiriendo fecha.
- `rec01_guardar_borrador` guarda recorrido y 0–12 paradas en una transacción. Bloqueo por UUID, reintentos con el mismo UUID, orden contiguo y comprobación de propietario mediante las RLS y claves existentes. Solo edita borradores; las paradas quedan privadas. Al editar se reemplazan las paradas retiradas por su propietario y se invalida cualquier cálculo anterior del borrador.
- `rec01_capacidades` permite habilitar los nuevos campos y guardado cuando esté desplegado el esquema. Ambas RPC son exclusivas de productores autenticados, con seguridad del invocador. No se alteran RLS, roles ni tablas comerciales.

La aplicación habilita los campos ampliados y el guardado de borradores al detectar las RPC. Las consultas reales y la prueba transaccional reversible confirmaron los campos, borradores sin fecha, reintentos, atomicidad y aislamiento. Los conteos originales se conservaron. La reapertura desde la interfaz queda para la revisión manual del usuario.

Reversión operativa: ejecutar manualmente `supabase/reversion/deshabilitar_borradores_recorridos.sql` y volver al cliente anterior. Se cierran las nuevas RPC sin borrar información. No restaurar `NOT NULL` mientras existan borradores sin salida. Antes de cualquier aplicación remota se debe contrastar el esquema y preparar respaldo según las condiciones vigentes.
