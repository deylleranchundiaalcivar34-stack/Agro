# Diagnóstico de la transición orgánica

Se revisó feature/products-crud con los cambios locales anteriores presentes. No se ejecutó SQL ni se cambió la migración instalada.

## Contrato comparado

RPC pública: agro_pasar_a_aprovechamiento_organico(text,bigint,boolean).
Flutter envía únicamente p_id_producto (String → text; PostgreSQL lo convierte a UUID), p_fase_esperada (id_fase numérico → bigint) y p_confirmado (bool true). Los IDs de fase se resuelven por nombre. No se encontró desacuerdo con el SQL local instalado según el usuario.

RETURNS jsonb: un objeto, no una lista ni un JSON codificado como string. to_jsonb(actualizado) aporta id_producto/id_productor (UUID como strings JSON), id_fase_actual (número), cantidad_disponible/precio_unitario (números o null según columna), unidad_medida (texto o null) y estado_publicacion (boolean false). jsonb_build_object añade fase_anterior (número) e historial_registrado (boolean true). Flutter comprueba identidad, fases y valores conservados. Los números admiten int/double equivalentes y rechazan strings; los campos deben existir incluso cuando el valor conservado sea null.

## Hallazgo confirmado y cambios

El texto reportado por el teléfono pertenece al catch PostgrestException, no a la rama de respuesta JSON incompatible. Ese catch también cubre las lecturas previas del perfil, producto y fases, por lo que la existencia de la RPC no identifica todavía la operación que falla. No se ha confirmado una causa de permisos, RLS, triggers o historial remoto.

Ahora el servicio registra exclusivamente en kDebugMode: etapa, tipo de fallo, código y nombres de campos incompatibles. Nunca registra message/details/hint, respuesta, parámetros, IDs, tokens ni contenido del producto. La lectura del producto pide sólo las columnas utilizadas, en lugar de SELECT *, para no exigir acceso a columnas ajenas al contrato. La validación detecta campos ausentes y tipos numéricos incompatibles; una respuesta exitosa incompatible tiene su propio mensaje. Cambio de fase e historial siguen en una sola RPC.

## Dato pendiente

Reproducir una vez con flutter run en debug y compartir únicamente la línea que empieza:

[ProductService.agro_pasar_a_aprovechamiento_organico] PostgrestException; etapa=...; code=...; campos_incompatibles=no_evaluados.

Si aparece RPC completada con code=respuesta_incompatible, compartir esa línea con los nombres de campos. No reenviar automáticamente: una respuesta HTTP exitosa puede haber confirmado ya la transacción; actualizar primero el producto.

La consulta de solo lectura supabase/inspect_product_organic_utilization.sql permite comprobar definición realmente instalada, parámetros, dueño, EXECUTE para authenticated, nombres de fases y tipos de columnas sin invocar la RPC ni leer publicaciones. Si la etapa es llamada a la RPC y el código es P0001 o 42501, hará falta además el SQLSTATE y el texto del error correspondiente de los logs de PostgreSQL/Supabase, omitiendo IDs, valores de filas y datos de sesión. El código por sí solo no distingue las diferentes validaciones de la función. No probar la RPC desde SQL Editor como postgres: no representa la sesión JWT de la app y podría modificar datos.

## Validación local

- Suite completa de Productos: 160 pruebas aprobadas. Incluye ambas transiciones anteriores, orgánica, visibilidad y nuevos casos de diagnóstico.
- El SDK puede envolver el código PostgREST en el JSON de message con un código HTTP externo (caso reproducido en lectura de perfil). Se extrae sólo el código interno para diagnóstico, sin registrar el cuerpo.
- No hay una causa remota confirmada; hace falta la línea debug de la reproducción en el teléfono.
- Archivos de este ajuste: product_service.dart, product_organic_utilization_test.dart, este documento y supabase/inspect_product_organic_utilization.sql. Se conservaron los cambios locales previos. Sin migraciones ejecutadas, commit ni push.

## Seguimiento: 42501 en llamada a la RPC

El teléfono confirmó etapa=llamada a agro_pasar_a_aprovechamiento_organico y code=42501. En las migraciones locales se encontró una omisión: 20261106_product_direct_sale.sql concede UPDATE de id_fase_actual, cantidad_disponible y precio_unitario al dueño agro_direct_sale_executor, pero ninguna migración posterior le concede UPDATE de estado_publicacion. La RPC orgánica intenta actualizar esa columna. Las políticas dedicadas de UPDATE permiten filas del propietario y no restringen estado_publicacion.

Se preparó 20261112_product_organic_visibility_permission.sql, sin ejecutarlo: concede únicamente UPDATE (estado_publicacion) al dueño dedicado, tras comprobar contrato, SECURITY DEFINER, dueño y que los clientes no puedan asumirlo. No cambia políticas ni otorga nuevos accesos a authenticated/anon, ni reemplaza la RPC. El SQL anterior ya instalado se conserva intacto.

Pendiente confirmar el estado remoto con la última consulta de inspect_product_organic_utilization.sql. Si puede_cambiar_fase=true y puede_ocultar_publicacion=false, queda confirmada la falta de permiso en Supabase. Después de revisar y aplicar el parche, ambas deben ser true. Si la segunda ya es true, no atribuir el error a este permiso: se necesita el texto del error PostgreSQL redacted para distinguir RLS/autoría/JWT u otra dependencia.

Este seguimiento sólo modifica SQL y documentación. No se repitieron las pruebas Flutter porque no hubo cambios de Dart; la última validación permanece en 160 pruebas aprobadas y flutter analyze sin problemas. El parche no fue probado contra PostgreSQL remoto.
