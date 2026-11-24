# Eliminación definitiva de productos (pendiente de aplicar)

No se ha ejecutado esta migración ni ninguna eliminación real.

## Instalación autorizada

1. Revisar `migrations/20261106_product_permanent_delete.sql` en una base de pruebas con el esquema real. Confirmar los nombres de columnas de usuarios/tipos_usuario y el rol `producer`, las cinco FK y la fase 1 = Preventa. No ejecutar además la antigua propuesta de `docs/proposals`.
2. Aplicar como administrador `postgres`, solo después de autorizarlo. Las funciones de lectura y guardia pertenecen a postgres para inspeccionar todas las dependencias aun con RLS. `row_security=off` hace fallar las consultas si el propietario no puede omitir RLS; no desactiva las políticas de los clientes. Se fija search_path vacío y se revoca EXECUTE público/anónimo.
3. Mantener RLS de productos habilitado. Revisar las políticas SELECT para productos propios y perfiles/tipos; la RPC de eliminación es SECURITY INVOKER y requiere esos permisos. Las nuevas políticas DELETE permisiva y restrictiva exigen propietario y rol persistido. No ampliar SELECT de tablas comerciales al cliente.
4. Probar con datos desechables: propietario, ajeno, anónimo, cero/una/múltiples filas de historial, fase distinta, cada dependencia comercial, rechazo de RLS, trigger deshabilitado y actividad concurrente. Revisar también otros triggers existentes. Los bloqueos de tablas comerciales son conservadores y pueden causar esperas; se limita lock_timeout a 3 segundos. Un rechazo conserva el producto.
5. Recargar la caché del esquema de PostgREST si las RPC no aparecen. Consultar como productor `agro_producto_delete_estado(p_id_producto)`; debe devolver version=1 y allowed según el producto. Esta consulta no elimina datos. Flutter falla de forma cerrada si no existe o devuelve un resultado inválido.

La RPC destructiva vuelve a verificar la instalación y obtiene el ID mediante DELETE RETURNING; comprueba además que no queda el producto antes de devolver éxito. El trigger vuelve a validar las dependencias bajo bloqueos en la misma transacción. No hay fallback a DELETE desde Flutter. El consentimiento por nombre también autoriza descartar exclusivamente la única fila inicial de Preventa.

## Cloudinary

CASCADE elimina las filas de fotografías, no los archivos físicos. Queda pendiente un backend/Edge Function con credenciales privadas, public_id validado y una cola durable con reintentos. Debe capturar los identificadores antes de perder las filas de fotografías, confirmar la transacción y limpiar solo recursos sin referencias compartidas. No incluir secretos de Cloudinary en Flutter.

Referencia de seguridad: https://supabase.com/docs/guides/database/functions y https://www.postgresql.org/docs/current/ddl-rowsecurity.html
