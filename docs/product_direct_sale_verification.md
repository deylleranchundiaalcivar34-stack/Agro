# Revisión de Preventa → Venta directa

Propuesta local, no aplicada. Usar primero una base de staging y productos de
prueba propios. No ejecutar las pruebas de escritura sobre publicaciones reales.

## Archivos y contrato

- `supabase/migrations/20261106_product_direct_sale.sql`: instalación única,
  transaccional. No crea un trigger de transición ni deduplica por fecha.
- `supabase/inspect_product_phase_transition.sql`: inspección de solo lectura,
  incluidas ACL por tabla/columna y membresías transitivas de clientes.
- Flutter conserva la firma RPC y el JSON de respuesta. El PATCH de edición omite
  `id_fase_actual` e `id_productor`; el INSERT de creación conserva ambos campos.
- UPDATE normal permitido: `id_categoria`, `nombre_producto`,
  `cantidad_disponible`, `unidad_medida`, `precio_unitario`,
  `fecha_estimada_cosecha`, `estado_publicacion`. La edición de fotos usa su tabla
  existente y no cambia sus permisos.

## Condiciones antes de instalar

1. Ejecutar la inspección y revisar IDs reales, defaults, triggers y políticas.
2. El trigger inicial debe seguir activo y su función debe insertar con permisos
   propios (`SECURITY DEFINER` y dueño autorizado). La migración no modifica ese
   trigger. Si es INVOKER, se detiene: falta revisar su definición completa y
   preparar su adaptación con un dueño limitado antes de retirar INSERT al cliente.
   La búsqueda por el texto de la función es una comprobación conservadora;
   revisar también funciones auxiliares que pudiera invocar.
3. Si una ACL de un rol padre permite UPDATE de fase o INSERT de historial,
   la migración aborta sin persistir cambios. Revisar la consulta de ACL y
   membresías; preparar REVOKE sobre el rol otorgado real y grants por columna
   para sus demás consumidores. No se revocan roles compartidos automáticamente.
4. La propuesta aborta si la RPC, su nuevo dueño o el trigger de la propuesta
   anterior ya existen. En ese caso hace falta una migración incremental revisada.
5. Confirmar que no haya otras funciones DEFINER expuestas que escriban fase o
   historial. Revocar acceso directo a tablas no cierra esas entradas alternativas.
6. Desplegar el cambio Flutter junto con la migración: clientes anteriores que
   manden la fase en UPDATE dejarán de poder editar, aunque envíen el mismo valor.

## Verificación de permisos después de instalar en staging

Ejecutar como administrador; todos los valores de acceso directo deben ser false.
SELECT de historial se conserva. No usar el administrador como prueba de bloqueo
de escrituras: el administrador puede omitir ACL/RLS.

```sql
SELECT r.rol,
  pg_catalog.has_table_privilege(r.rol, 'public.productos', 'UPDATE') AS update_tabla,
  pg_catalog.has_column_privilege(r.rol, 'public.productos', 'id_fase_actual', 'UPDATE') AS update_fase,
  pg_catalog.has_any_column_privilege(r.rol, 'public.historial_fases_producto', 'INSERT') AS insert_historial
FROM (VALUES ('anon'), ('authenticated')) r(rol);

SELECT pg_catalog.has_column_privilege('authenticated', 'public.productos', c.columna, 'UPDATE') AS permitido,
       c.columna
FROM (VALUES ('id_categoria'), ('nombre_producto'), ('cantidad_disponible'),
             ('unidad_medida'), ('precio_unitario'), ('fecha_estimada_cosecha'),
             ('estado_publicacion')) c(columna);
-- Los siete permisos de edición deben ser true; RLS sigue limitando las filas.
```

## Pruebas funcionales

Usar dos productores A/B y un comprador C con sesiones reales y JWT de staging.
Registrar antes el producto, sus fotos y todas sus filas de historial por UUID.
No hace falta subir fotos nuevas.

| Prueba | Resultado esperado |
|---|---|
| Crear preventa como A | Una fila inicial de historial; confirma que su trigger sigue funcionando tras REVOKE. |
| Editar como A | Nombre, categoría, precio y fecha se guardan; PATCH no contiene fase/propietario. |
| Actualizar cantidad y ocultar/mostrar | Funcionan con los grants por columna y RLS existentes. |
| Cambiar relación de foto en staging | Sigue funcionando sin modificar permisos de fotos. |
| PATCH directo de fase como A | Permiso denegado, incluso si se manda el valor actual; producto e historial intactos. |
| POST directo a historial como A | Permiso denegado; ninguna fila nueva. |
| RPC de A sobre preventa propia | Cambia fase, cantidad y precio; conserva unidad, visibilidad y fotos; exactamente un UUID nuevo en historial con la fase real de Venta directa. |
| Repetir RPC | Rechazo por fase; ninguna fila adicional. |
| RPC como B sobre producto de A | Rechazo; ningún cambio ni historial. |
| RPC como comprador C o sin sesión | Rechazo; ningún cambio. |
| Unidad distinta, cantidad inválida, precio negativo o disponibilidad false | Rechazo; ningún cambio. |
| Fallo de INSERT de historial inducido solo en fixture aislada | UPDATE del producto también revierte. No modificar triggers de producción para probarlo. |

Para simular JWT desde SQL, usar un bloque independiente para cada caso,
sustituir los UUID y terminar con ROLLBACK. Tras un error, ejecutar ROLLBACK
antes del siguiente caso. Preferir además comprobar los mismos casos por REST.

```sql
BEGIN;
SELECT pg_catalog.set_config('request.jwt.claims',
  '{"sub":"UUID_PRODUCTOR_A","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
-- Ejecutar AQUÍ una sola operación de la matriz, con UUID e IDs reales.
ROLLBACK;
```

## Dos solicitudes concurrentes

Usar dos conexiones PostgreSQL independientes, no dos consultas secuenciales
del SQL Editor. Crear una preventa de staging exclusiva de A. Guardar el conjunto
inicial de UUID de historial. Consultar IDs reales, sin asumir 0/1/2.

Conexión A (reemplazar UUID e ID_PREVENTA antes de ejecutar):

```sql
BEGIN;
SELECT pg_catalog.set_config('request.jwt.claims',
  '{"sub":"UUID_PRODUCTOR_A","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
SELECT public.agro_pasar_a_venta_directa(
  'UUID_PRODUCTO', 5::numeric, 3::numeric, 'kg', ID_PREVENTA::bigint, true);
-- Mantener la transacción abierta brevemente.
```

Conexión B: ejecutar el mismo bloque mientras A sigue abierta. La llamada debe
esperar. Confirmar A con `COMMIT` antes de los cinco segundos de lock_timeout.
B debe rechazar por fase; terminar B con `ROLLBACK`. Debe existir exactamente
una fila nueva de historial y los valores enviados por A.

Repetir con otra preventa manteniendo A abierta más de cinco segundos: B debe
fallar por timeout y no escribir. Repetir con ROLLBACK en A: B puede completar,
con una sola fila nueva al confirmar B. Comprobar también la respuesta JSON
contra las verificaciones Flutter.

## Evidencia y límites

Las pruebas Flutter usan HTTP simulado: no demuestran ACL, RLS, ejecución SQL,
defaults ni concurrencia de PostgreSQL. Registrar por separado los resultados
de staging y las definiciones efectivas de funciones, triggers y grants.
