# Conciliación local de migraciones — 2026-12-09

## Estado y límites

La conciliación inicial fue de solo lectura del proyecto Agro (`tatxjpawpldvlfsxozxd`). Tras la aprobación expresa del usuario se aplicó la revocación de TRUNCATE (`20261210000100`) y posteriormente las dos migraciones de avisos (`20261210001317` y `20261210001320`). No se reparó ni reejecutó el historial anterior.

Hay **42 versiones registradas remotamente y 42 archivos activos locales**. Los nombres y estados están en `historial_migraciones.json`.

## Seis versiones sin SQL original

| Versión | Nombre registrado |
| --- | --- |
| 20261204000000 | base_inventario |
| 20261204000001 | historial_inventario |
| 20261204000002 | recibo_inventario |
| 20261205000001 | ventas_externas |
| 20261208000000 | piloto_inventario_basico |
| 20261208000001 | piloto_ventas_externas |

En estas seis filas remotas, `statements` es NULL. Tampoco se encontraron los originales en el historial Git disponible, incluida la rama actualizada de Mirian. **No se recuperaron los originales**: no se atribuye SQL reconstruido a Mirian.

Se añadieron seis marcadores explícitos con las versiones y nombres registrados. Solo permiten verificar versiones ya presentes; fallan en una instalación nueva para impedir que se declare instalado un esquema inexistente. No se deben ejecutar ni registrar manualmente para saltarse esa protección.

`inventario_estado_vigente.sql` conserva una captura de las cuatro tablas de inventario, sus restricciones e índices, 22 definiciones actuales de funciones y cuatro triggers. Los cuerpos de las funciones se extrajeron con `pg_get_functiondef` y se conservan sin cambios, junto con propietarios y ACL. La captura no reproduce la secuencia histórica ni constituye una migración de reinstalación integral o un respaldo de datos. Su metadato JSON contiene hashes para detectar modificaciones.

**Pendiente real:** recuperar el SQL histórico desde una copia externa si existe, o aprobar en otra tarea una estrategia de reconstrucción inicial y validarla en una base vacía. No se garantiza todavía `db reset` desde cero.

## Scripts históricos y duplicados

Se movieron **13 scripts sin alterar sus bytes** a `supabase/historico_no_ejecutar/`. Se conservaron sus nombres originales y SHA-256. Esto elimina las versiones locales duplicadas `20261106` y `20261112` de la cola ejecutable, sin renumerar ninguna versión aplicada.

Doce scripts describen objetos ya representados por el esquema vigente; eso no significa que su texto se ejecutara exactamente ni que deba repetirse. Incluyen venta directa, unidades, fases, aprovechamiento y listados administrativos. El script `20261201000000_seguridad_tipos_usuario.sql` se distingue como propuesta histórica no ejecutada. Nada de ello autoriza cambios adicionales.

Se conservan los cambios comerciales y de inventario de Mirian; no se modificaron funciones, datos ni código Flutter.

## Migraciones comerciales aplicadas tras autorización

- `20261210001317_reintentos_push_por_dispositivo.sql`: aplicada y verificada (antes `20261209174338`).
- `20261210001320_avisos_comerciales_y_navegacion.sql`: aplicada y verificada (antes `20261209185401`).

La revocación ya fue aplicada y verificada: `20261210000100_revocar_truncate_roles_aplicacion.sql`. Se renombró el archivo preparado inicialmente como `20261209234159` para coincidir con la versión asignada por Supabase, sin cambiar su contenido SQL. Su comentario inicial describe el estado de preparación anterior al despliegue.

Los archivos locales conservan el SQL aplicado y usan las versiones asignadas por Supabase. Los marcadores históricos no deben ejecutarse manualmente ni sustituirse por DDL inventado.

## Permisos corregidos

La nueva migración retira únicamente TRUNCATE a `anon` y `authenticated` sobre:

- `public.alternativas_aprovechamiento`
- `public.chats_lecturas`
- `public.fotografias_producto`
- `public.perfiles_contacto_privados`
- `public.productos_favoritos`

Son diez concesiones directas. Se conservan SELECT, INSERT, UPDATE, DELETE, REFERENCES, TRIGGER, los permisos de service_role y todas las políticas RLS. TRUNCATE no está protegido por RLS: debe retirarse por ACL.

La revisión confirmó también concesiones amplias de REFERENCES/TRIGGER y DML para anon en estas tablas. Quedan identificadas para revisión separada; no se retiran sin analizar cada consumidor. No hay políticas para anon en estas cinco tablas: con la configuración observada, RLS bloquea sus filas.

La transacción comprueba roles, tablas y RLS antes de actuar; después verifica que no subsista TRUNCATE heredado. Cualquier fallo revierte todos sus cambios. No modifica permisos por defecto de tablas futuras ni otros objetos.

Recuperación: antes de COMMIT, cualquier error aborta la transacción. Una reversión deliberada podría restaurar exclusivamente las diez concesiones originales documentadas; no se incluye un script ejecutable que reabra automáticamente ese riesgo.

## Validación local

`test/conciliacion_permisos_sql_test.mjs` usa PGlite ya disponible, sin instalar paquetes:

```text
node test/conciliacion_permisos_sql_test.mjs <ruta-al-index.js-de-PGlite>
```

Pruebas satisfactorias:
- Unicidad de versiones; 42 registradas y ninguna pendiente.
- Integridad SHA-256 de 13 scripts archivados, seis marcadores y captura de funciones.
- Los seis marcadores rechazan una instalación sin historial y verifican, sin crear objetos, las versiones ya registradas.
- Políticas y cinco helpers reales capturados, con datos ficticios exclusivamente locales.
- Acceso de anon y sesiones authenticated de productor, comprador y administrador.
- Lectura de fotos visibles/propias, aislamiento de perfiles y favoritos y acceso al chat según participantes.
- Escrituras propias permitidas y escrituras ajenas rechazadas antes y después.
- Diez intentos locales de TRUNCATE rechazados con 42501; datos conservados.
- Resto de ACL y políticas idénticos; ejecución repetida idempotente.
- Rechazo si falta RLS o existe TRUNCATE heredado; rollback transaccional.

Estos tests no prueban todos los flujos Flutter. La verificación real en Supabase está registrada en `verificacion_truncate.json`: diez concesiones retiradas, resto de ACL y RLS idénticos, y conteos y huellas de registros iguales antes/después en las cinco tablas afectadas y las cuatro de inventario. No se compilaron aplicaciones ni se modificaron los módulos comerciales.

Los hashes verificables usan UTF-8 con saltos LF para funcionar tras checkout en Windows y Linux. El manifiesto conserva también el hash de los bytes originales archivados.

La verificación del despliegue comercial está en `verificacion_avisos_fcm.json`. `send-push` v14 conserva JWT y el código desplegado coincide con el local. Recuperación y límites: `../reversion/README.md`.

Refuerzo ORS autorizado posteriormente: migracion 20261210002458 y calculate-route v9. Detalles en verificacion_calculate_route.json; recuperacion en ../reversion/calculate-route_v8/README.md.

Optimización de consultas y caché: optimizacion_consultas.md. La migración de índices se aplicó como 20261210035127. Ambos índices están válidos y listos; solicitudes_contacto y productos_favoritos conservaron 12 y 9 filas, respectivamente. Reversión deliberada si se requiere: `DROP INDEX public.solicitudes_destinatario_reciente_idx; DROP INDEX public.favoritos_producto_idx;`, sin ejecutar de nuevo la migración.
