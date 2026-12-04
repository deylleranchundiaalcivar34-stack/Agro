# Implementación administrativa: etapa 02 (RF-ADM02)

## Alcance y contrato

La pantalla consulta `agro_admin_listar_usuarios` con la sesión actual. Presenta nombre, correo, rol y registro; detalle de solo lectura, búsqueda, filtro, actualización, errores y paginación de 25. Los contadores se calculan sobre todos los usuarios que coinciden con la búsqueda, antes del filtro de rol; el total y la página aplican ambos criterios. El orden descendente por fecha e identificador es estable ante empates, pero inserciones o eliminaciones simultáneas pueden desplazar páginas al usar OFFSET. No se incorporaron operaciones de gestión.

La migración local crea una función SECURITY DEFINER con `search_path` vacío, nombres calificados, parámetros acotados, comprobación de `auth.uid()` y rol desde tablas, y EXECUTE para authenticated solamente. No concede SELECT general a clientes ni cambia políticas. Debe instalarla el propietario de `public.usuarios`, sujeto a las comprobaciones de propietario/RLS del script; esta cuenta será también propietaria de la función. Esa elección evita recursión RLS pero confiere a la función la capacidad de lectura del propietario: revisar si el propietario es superusuario o BYPASSRLS y si sus privilegios y la definición son aceptables. No se ha comprobado el esquema remoto ni la ejecución de la función. La función no es un sustituto de auditar todos los caminos de cambio de rol.

## Riesgo de roles y edición de perfil

Según los resultados remotos aportados por el usuario, la política `usuarios_update_self` exige `private.is_assignable_role(id_tipo_usuario)` y esa función devuelve false para admin. Por ello, una actualización del perfil que conserve el rol admin parece rechazada por WITH CHECK; verificar con sesión administrativa real antes de afirmarlo como resultado observado. `ProfileRepository.updateCurrentData` actualiza nombres y empresa; `updateCurrentRole` permite seleccionar producer o buyer y envía `id_tipo_usuario`. Con los grants y la política descritos, una actualización propia hacia uno de esos roles podría satisfacer el WITH CHECK y degradar una cuenta administrativa, sujeto a triggers, otras políticas o RPC aún no inspeccionados. No se ha corregido. El repositorio y ViewModel rechazan asignar admin desde la app, pero eso no prueba que todos los mecanismos del servidor lo impidan. Revisar trigger de alta, funciones SECURITY DEFINER, privilegios de columnas, políticas permisivas adicionales y ejecución directa con sesiones reales.

## Revisión e instalación posterior

1. Revisar el SQL y ejecutar por separado la sección de inspección de `agents/inspeccion_admin_etapa_02.sql` con autorización, sin registrar datos personales. Confirmar tipos de columnas, propietario, FORCE RLS, políticas, ACL, triggers, funciones, versión de migración y que no exista otra función con la misma firma. Revisar también SELECT del propietario sobre `tipos_usuario` y compatibilidad de sus políticas. Comparar conteos con un método autorizado.
2. En un entorno de pruebas y previa autorización explícita para ejecutar SQL, aplicar `supabase/migrations/20261125000000_admin_listar_usuarios.sql` como propietario de usuarios con los privilegios revisados. La transacción falla de manera conservadora si no se cumplen las precondiciones. No desactivar RLS. Registrar la migración conforme al flujo del proyecto y revisar el propietario y ACL resultantes; refrescar la caché de esquema de PostgREST si procede.
3. Usar las sesiones reales independientes de administrador, productor, comprador y anónimo descritas en el archivo de inspección. Confirmar que solo admin obtiene resultados; verificar los tres roles, búsqueda, totales, filtro, páginas y límites, y los códigos de error. Revisar que ningún cliente pueda alterar su rol hasta admin por ningún mecanismo. Validar también en teléfono carga, error, actualización, búsqueda y detalle.
4. Para revertir en pruebas, evaluar dependencias y, con autorización, retirar la función mediante `DROP FUNCTION public.agro_admin_listar_usuarios(text,text,integer,integer)`; no altera políticas anteriores. No ejecutar este paso de forma automática.

Las pruebas Flutter usan servicio simulado y no demuestran autorización de la RPC, comportamiento RLS, identidad del propietario ni datos remotos. No se ejecutó SQL en Supabase.

## Validación local

`flutter analyze --no-pub`: sin incidencias. `flutter test --no-pub test/admin_users_test.dart test/admin_navigation_test.dart`: 7 pruebas aprobadas, con servicio y autenticación simulados. La autorización en base de datos y la migración no se han ejecutado ni verificado; el guion de inspección y pruebas queda pendiente de autorización y ejecución en Supabase.
