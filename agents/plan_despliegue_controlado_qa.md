# Agro+ · QA.1 a QA.3 · Plan de despliegue controlado

Preparación técnica del 7 de diciembre de 2026 en `C:\Users\saqui\Desktop\Proyecto_agro+\Agro`, rama `feature/products-crud`, HEAD `e3330f3`, igual a la referencia local `origin/feature/products-crud`. El estado inicial contiene 22 archivos rastreados modificados y 42 migraciones locales, de las cuales nueve están sin seguimiento. Se conservan el diff histórico, RF-ADM06.3.1 y los cambios de los demás integrantes. El despliegue compartido sigue bloqueado por conciliación de historial, ACL y pruebas del control de exposición de las escrituras.

## Alcance vigente · Inventario básico B1–B3 en Android

### Ventas externas · piloto de Mango

Evidencia reportada del teléfono con Supabase. Mango, unidad, venta directa, apertura 20 → entrada 25 → pérdida 23 → ajuste 20. B1–B3, piloto básico y retiro acotado de TRUNCATE aplicados. El historial remoto reportado tiene 30 versiones, incluida `recorridos_privados`. Sigue sin respaldo recuperable confirmado. Concurrencia, recuperación de recibos, filtros, persistencia y aislamiento entre productores siguen pendientes en el entorno real.

C2 depende del libro B1 y del historial B2. Usa el mismo producto y el mismo libro, y agrega detalle y recibo propios. C1/C3/C4/C5 cubren negociación, compra directa y sus firmas; quedan fuera. El lote `ventas-piloto` combina C2 y su guardia nueva en una transacción. Las dos escrituras pasan por `private.agro_inventario_exigir_piloto`; las autorizaciones básicas se conservan y las ventas parten sin permisos para ningún producto. El lector V1 conserva el contrato para productos sin ventas externas y pide actualizar el cliente en productos con ellas. El candidato usa V2 y mantiene compra directa y negociación apagadas. Reutilizar la pantalla existente. El precio y la fecha se pueden ingresar y el servidor calcula el total cuando se informa el precio. El formulario admite observaciones opcionales y la corrección agrega un asiento vinculado cuando se confirma recuperación de stock físico.

**Instalación manual.** Verificar en una sesión de lectura que siguen presentes B1–B3, el piloto básico y corte vacío, que C2 y las otras migraciones C siguen ausentes y que el dueño del libro y de la tabla piloto es el instalador. Resolver cualquier deriva nueva con el equipo, preservando `recorridos_privados`. Desde Agro, generar primero el ensayo reversible y revisar su salida en SQL Editor. Luego, si se autoriza la ventana, generar la variante con COMMIT. Pegar cada salida completa. C2 sola concede EXECUTE a los escritores sin restricción por piloto. Tras el COMMIT verificar los objetos y registrar las dos versiones que imprime el manifiesto, `20261205000001` y `20261208000001`, mediante la vía de registro aprobada. Conservar el bloque exacto para futuras reconstrucciones. Aplicar el bloque C completo después requerirá reconciliar que C2 ya estará instalada.

```powershell
node agents/lotes_despliegue_qa_03.cjs ventas-piloto
node agents/lotes_despliegue_qa_03.cjs ventas-piloto --emitir-commit
```

En una sesión nueva, verificar antes de habilitar Mango. Antes del lote, `ventas` debe ser NULL; después debe existir, con V2 disponible y la tabla sin asientos nuevos. No deben aparecer los objetos de negociación.

```sql
BEGIN READ ONLY;
SELECT current_user AS instalador,
       to_regclass('public.movimientos_inventario') AS libro,
       to_regclass('private.agro_inventario_piloto') AS piloto,
       to_regclass('private.ventas_externas') AS ventas,
       to_regclass('private.negociaciones_comerciales') AS negociaciones,
       (SELECT count(*) FROM private.agro_inventario_corte) AS corte,
       to_regprocedure('public.agro_listar_movimientos_inventario_v2(uuid,text[],timestamptz,timestamptz,bigint,integer)') AS historial_v2;
SELECT version FROM supabase_migrations.schema_migrations
WHERE version IN ('20261204000000','20261204000001','20261204000002','20261208000000',
  '20261205000000','20261205000001','20261205000002','20261205000003','20261206000000','20261208000001')
ORDER BY version;
SELECT id_actor,id_producto,operacion,vence_en
FROM private.agro_inventario_piloto WHERE operacion IN ('venta_externa','correccion_venta_externa');
ROLLBACK;
```

**Autorizar solo Mango.** Sustituir los UUID por los del productor y del producto piloto ya incorporado. No volver a abrir Mango. El bloque exige una autorización básica vigente del mismo titular y un último asiento conciliado. La corrección se autoriza por separado. Retirar esa fila si se desea validar únicamente el registro inicial.

```sql
BEGIN;
DO $mango$
DECLARE
  actor CONSTANT uuid := '<UUID_PRODUCTOR>';
  mango CONSTANT uuid := '<UUID_MANGO>';
BEGIN
  PERFORM FROM public.productos p
  JOIN public.fases_comercializacion f ON f.id_fase=p.id_fase_actual
  JOIN LATERAL (
    SELECT saldo_posterior, unidad_medida FROM public.movimientos_inventario
    WHERE id_producto=mango ORDER BY id_movimiento DESC LIMIT 1
  ) m ON true
  WHERE p.id_producto=mango AND p.id_productor=actor
    AND lower(btrim(f.nombre_fase))='venta directa'
    AND p.unidad_medida=m.unidad_medida AND p.unidad_medida='unidad'
    AND p.cantidad_disponible=m.saldo_posterior
  FOR UPDATE OF p;
  IF NOT FOUND OR EXISTS (SELECT FROM private.agro_inventario_corte) OR NOT EXISTS (
    SELECT FROM private.agro_inventario_piloto a
    WHERE a.id_actor=actor AND a.id_producto=mango
      AND a.operacion IN ('entrada','ajuste','perdida') AND a.vence_en>clock_timestamp()
  ) THEN RAISE EXCEPTION 'Mango requiere titular autorizado, corte vacío y saldo conciliado'; END IF;
  INSERT INTO private.agro_inventario_piloto(id_actor,id_producto,operacion,vence_en)
  VALUES (actor,mango,'venta_externa',clock_timestamp()+interval '2 hours'),
         (actor,mango,'correccion_venta_externa',clock_timestamp()+interval '2 hours')
  ON CONFLICT (id_actor,id_producto,operacion) DO UPDATE SET vence_en=excluded.vence_en;
END
$mango$;
COMMIT;
```

La autorización básica tiene vencimiento. Si ha caducado, revisar al titular y renovar únicamente el permiso básico de ese producto según el procedimiento aprobado. Para desactivar ventas externas conservar las autorizaciones básicas y eliminar solo las filas de venta y corrección para los UUID piloto.

```sql
DELETE FROM private.agro_inventario_piloto
WHERE id_actor='<UUID_PRODUCTOR>'::uuid AND id_producto='<UUID_MANGO>'::uuid
  AND operacion IN ('venta_externa','correccion_venta_externa');
```

**Android.** Desde Agro, con el identificador de `flutter devices`:

```powershell
flutter run -d "<ID_ANDROID>" --dart-define=AGRO_INVENTORY_ENABLED=true --dart-define=AGRO_EXTERNAL_SALES_ENABLED=true --dart-define=AGRO_COMMERCIAL_NEGOTIATION_ENABLED=false
```

1. En Inventario de Mango, registrar 2 unidades a 1,50, fecha válida, canal Feria y una observación. Si el saldo sigue en 20, esperar total 3,00 y saldo 18. Verificar el asiento mediante el filtro de ventas.
2. Intentar vender por encima del saldo. Esperar rechazo y saldo sin cambios. Ensayar un reintento del mismo UUID con respuesta incierta en el producto piloto y conciliar por recibo. Usar dos sesiones para probar dos descuentos que juntos exceden el saldo.
3. Corregir una unidad solo si se confirma retorno físico. Esperar saldo 19 bajo el supuesto anterior y un asiento separado con referencia a la venta. Probar un producto propio sin permiso y el JWT de otro productor. Deben rechazarse las escrituras. Retirar las autorizaciones externas al terminar.

### Piloto restringido · 8 de diciembre de 2026

B1–B3 se instalaron desde SQL Editor y su registro se hizo manualmente allí después de fallar la autenticación directa. El equipo confirmó 28 versiones, libro y corte vacíos, tres lecturas autorizadas, tres escritores cerrados y coincidencia de las seis huellas de triggers previos a B1. C permanece ausente. Flutter V1/V2 conserva el análisis limpio y las 29 pruebas focalizadas aprobadas. **No se obtuvo un respaldo recuperable.** El usuario aceptó explícitamente continuar con ese riesgo. Mantener el piloto en productos sintéticos y conservar recibos y libro durante una parada.

#### Orden de ejecución manual

1. **Revisar TRUNCATE por separado.** En PowerShell desde la raíz ejecutar `node agents/lotes_despliegue_qa_03.cjs truncate`. Pegar la salida completa de ROLLBACK en SQL Editor. El lote coteja la ACL por relación y aborta si queda TRUNCATE por acceso directo, herencia o SET ROLE. El alcance es la lista de 15 relaciones de QA.1; conserva otros privilegios y los permisos de mantenimiento. Tras revisar los consumidores y el ensayo, generar la variante `node agents/lotes_despliegue_qa_03.cjs truncate --emitir-commit` y ejecutar el bloque completo como acción manual autorizada. No aplicar TRUNCATE a ninguna tabla.
2. **Instalar el control del piloto.** Pegar completo [el SQL de la nueva migración](../supabase/migrations/20261208000000_piloto_inventario_basico.sql) en SQL Editor como el dueño del libro. El COMMIT deja la lista vacía, corte vacío y las tres firmas de Flutter protegidas. Si hay un conflicto de ACL, el instalador debe detenerse. Verificar sus objetos desde otra sesión y registrar solo `20261208000000` por la vía acordada por el equipo, conservando el SQL exacto y su huella. El registro y el DDL son acciones distintas.
3. **Incorporar un único producto ficticio y habilitar sus operaciones.** Confirmar por separado que el perfil es de productor y que el producto ficticio está en venta directa o canales alternativos. El bloque siguiente comprueba titularidad y apertura nueva y limita la vigencia a dos horas. Sustituir ambos UUID. Para autorizar otro producto, revisar primero su titular, saldo y entorno.

```sql
BEGIN;
DO $alta$
DECLARE
  productor CONSTANT uuid := '<UUID_PRODUCTOR>';
  producto CONSTANT uuid := '<UUID_PRODUCTO_FICTICIO>';
BEGIN
  IF NOT EXISTS (
    SELECT FROM public.usuarios u JOIN public.tipos_usuario t USING (id_tipo_usuario)
    WHERE u.id_usuario=productor AND lower(btrim(t.nombre_tipo)) IN ('producer','productor')
  ) THEN RAISE EXCEPTION 'El perfil indicado no corresponde a un productor'; END IF;
  PERFORM FROM public.productos p WHERE p.id_producto=producto AND p.id_productor=productor FOR UPDATE;
  IF NOT FOUND OR EXISTS (SELECT FROM private.agro_inventario_corte)
     OR EXISTS (SELECT FROM public.movimientos_inventario m WHERE m.id_producto=producto) THEN
    RAISE EXCEPTION 'Producto ajeno, ya incorporado o corte general activo';
  END IF;
  PERFORM private.agro_inventario_abrir(producto,productor,'Apertura piloto Android',gen_random_uuid());
  INSERT INTO private.agro_inventario_piloto(id_actor,id_producto,operacion,vence_en)
  SELECT productor,producto,o.operacion,clock_timestamp()+interval '2 hours'
  FROM (VALUES ('entrada'),('ajuste'),('perdida')) AS o(operacion);
END
$alta$;
COMMIT;
```

4. **Verificar piloto y conciliación** desde otra sesión. Para los productos comerciales del piloto, el saldo del producto debe igualar al último asiento y el corte debe ser cero. Repetir después de Android y tras retirar la autorización.

```sql
BEGIN READ ONLY;
SELECT count(*) AS corte_global FROM private.agro_inventario_corte;
SELECT p.oid::regprocedure AS firma,p.prosecdef,
       has_function_privilege('authenticated',p.oid,'EXECUTE') AS autenticado,
       has_function_privilege('anon',p.oid,'EXECUTE') AS anonimo
FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
WHERE (n.nspname='public' AND p.proname IN ('agro_registrar_entrada_inventario',
  'agro_ajustar_inventario_libre','agro_registrar_perdida_inventario'))
  OR (n.nspname='private' AND p.proname IN ('agro_inventario_exigir_piloto',
  'agro_inventario_mover','agro_inventario_abrir'));
SELECT a.id_actor,a.id_producto,a.operacion,a.vence_en,a.vence_en>clock_timestamp() AS vigente,
       p.id_productor=a.id_actor AS titular, p.cantidad_disponible AS saldo,
       m.saldo_posterior AS ultimo_saldo
FROM private.agro_inventario_piloto a JOIN public.productos p USING (id_producto)
LEFT JOIN LATERAL (
  SELECT saldo_posterior FROM public.movimientos_inventario m
  WHERE m.id_producto=p.id_producto ORDER BY id_movimiento DESC LIMIT 1
) m ON true
ORDER BY a.id_producto,a.operacion;
ROLLBACK;
```

5. **Android.** Tomar el identificador con `flutter devices` y ejecutar desde Agro:

```powershell
flutter run -d "<ID_ANDROID>" --dart-define=AGRO_INVENTORY_ENABLED=true --dart-define=AGRO_EXTERNAL_SALES_ENABLED=false --dart-define=AGRO_COMMERCIAL_NEGOTIATION_ENABLED=false
```

Con la cuenta piloto, abrir Inventario, consultar saldo y registrar una entrada, un ajuste y una pérdida. Consultar el historial V1 y comprobar que el saldo corresponde al último movimiento. Intentar una pérdida superior al saldo y verificar rechazo sin asiento. Simular una respuesta incierta tras el envío y comprobar que la consulta del recibo o el reintento con el UUID original obtienen un solo asiento. Repetir con un producto propio sin autorización y con otro productor, incluida una invocación directa por API con su sesión real. El acceso al saldo y a los recibos de un tercero debe ser rechazado.

6. **Desactivar al terminar.** Retirar las filas de autorización. Para cierre total, retirar además EXECUTE de las tres RPC. Mantener los recibos disponibles al titular. No borrar el libro ni restaurar saldos a mano.

```sql
BEGIN;
DELETE FROM private.agro_inventario_piloto
WHERE id_actor = '<UUID_PRODUCTOR>'::uuid AND id_producto = '<UUID_PRODUCTO_FICTICIO>'::uuid;
COMMIT;

-- Cierre total de la ventana, ejecutar únicamente si se quiere detener todo el piloto.
BEGIN;
REVOKE EXECUTE ON FUNCTION public.agro_registrar_entrada_inventario(uuid,numeric,text,uuid),
  public.agro_ajustar_inventario_libre(uuid,numeric,text,uuid),
  public.agro_registrar_perdida_inventario(uuid,numeric,text,uuid) FROM authenticated;
DELETE FROM private.agro_inventario_piloto;
COMMIT;
```

#### Comprobaciones críticas y evidencia

El ensayo nuevo en PGlite instaló solo B más el piloto. Confirmó el rechazo inicial por TRUNCATE, la instalación tras el retiro acotado, la denegación con lista vacía y el aislamiento por titular, producto y operación. Probó las tres escrituras, UUID repetido con mismo asiento, `23505` al cambiar argumentos, `23514` por saldo negativo y en PATCH incorporado, PATCH permitido sin incorporación, vencimiento, revocación y recibo conservado para el titular con rechazo a otro productor. La evidencia nueva corresponde a un catálogo sintético.

Quedan dos carreras nativas con las sesiones A/B/V de [las pruebas QA de inventario](pruebas_inventario_qa.md). Usar dos productos desechables con saldo inicial 5 y la autorización piloto. En el primero, A registra una pérdida de 4 y retiene el COMMIT; B intenta un ajuste de −2. V confirma la espera; al confirmar A, B debe recibir `23514` y V debe ver saldo 1. En el segundo, enviar en A y B la misma entrada con igual UUID y argumentos; A confirma después de observar la espera de B. Exigir el mismo identificador de asiento y un solo incremento. Completar la carrera apertura/PATCH de N-02 con un producto sin incorporar y verificar contención en ambos órdenes. Ejecutar en PostgreSQL local con identidades sintéticas; verificar por separado aislamiento con JWT de dos productores reales de prueba y el recorrido Android antes de ampliar el piloto.

Para ambas carreras nativas, usar este preámbulo en A y B en el fixture local. La sesión V debe observar a B mediante `pg_blocking_pids` antes de confirmar A. Sustituir producto, actor y clave con valores sintéticos. La primera carrera usa claves distintas. La segunda conserva los cuatro argumentos idénticos en ambas sesiones.

```sql
BEGIN;
SET LOCAL lock_timeout = '15s';
SELECT pg_backend_pid();
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','<UUID_PRODUCTOR_SINTETICO>',true);
-- Carrera de saldo, sesión A:
SELECT public.agro_registrar_perdida_inventario('<UUID_PRODUCTO>',4,'QA saldo',gen_random_uuid());
-- Carrera de saldo, sesión B, ejecutar esta llamada en lugar de la anterior:
-- SELECT public.agro_ajustar_inventario_libre('<UUID_PRODUCTO>',-2,'QA saldo',gen_random_uuid());
-- Carrera de UUID, en A y B, ejecutar esta llamada en lugar de las anteriores:
-- SELECT public.agro_registrar_entrada_inventario('<OTRO_UUID_PRODUCTO>',2,'QA UUID','<MISMO_UUID_CLAVE>');
-- Desde V: SELECT pg_blocking_pids(<PID_B>);
-- Confirmar A. Confirmar B si resulta exitosa o ejecutar ROLLBACK tras el rechazo.
```

### Ventana final de instalación cerrada

**Cotejo.** Se verificó el SHA-256 de QA.1 (`ee42d0a584033ec0b39b752e3103b780ffae40b1dd3462ddce6806d9233e90cf`). El resumen final reportado coincide con QA.1 en PostgreSQL 17.11, el conteo de 25 versiones, la ausencia de B/C y la presencia de privilegios legados. Coincide con H2 en la unicidad de fases, los saldos compatibles y la capacidad del instalador. QA.2/H1 documentan cinco versiones remotas sin homónimo local. Se preservan sus entradas y los objetos del equipo. El resumen final no incluye el conjunto de 25 identificadores ni las huellas actuales. La igualdad de versiones y definiciones queda por confirmar con el JSON final completo. El bloque B1 vuelve a exigir las versiones exactas y compara el CHECK, las funciones y los triggers relevantes contra QA.1. Cualquier diferencia requiere revisión de la definición activa y del responsable antes de instalar.

**Instalador.** QA.1 registra a `postgres` como dueño de `productos`; la salida final confirma CREATE, TRIGGER y REFERENCES y la ausencia de SET/USAGE sobre el ejecutor. B1 se instala con los derechos de `postgres`, comprueba la propiedad de `productos` y concede al ejecutor acceso a un auxiliar nuevo cuyo dueño es el propio instalador. Las RPC de fase existentes conservan su dueño. B2/B3 requieren que ese mismo rol siga siendo dueño del libro con RLS.

**Respaldo y ventana.** En Dashboard → Database → Backups, identificar el respaldo recuperable anterior a la ventana o el punto PITR disponible. Registrar hora UTC, alcance, retención, responsable, tiempo de restauración y pérdida tolerable. Si el punto disponible supera la pérdida tolerable, obtener un respaldo lógico consistente autorizado y comprobar que el equipo pueda restaurarlo, incluidos esquema, datos, permisos, roles y registro de versiones. La copia de base de datos contiene metadatos de Storage y los archivos requieren su propia cobertura. Coordinar una ventana sin despliegues simultáneos. Antes de confirmar, revisar los event triggers del entorno y el impacto de la nueva validación de solicitudes, que opera aun con corte vacío. [Respaldos de Supabase](https://supabase.com/docs/guides/platform/backups)

#### Generar y pegar cada bloque

Ejecutar desde PowerShell en la raíz de Agro. Preparar primero `$lote = 'b1'`. El comando copia SQL completo al portapapeles y solo lee archivos locales. Pegar el bloque completo en SQL Editor después de cerrar las puertas de la ventana. Repetir con `b2` y después `b3`, cada una tras verificar y registrar la anterior.

```powershell
$lote = 'b1' # Repetir con b2 y b3 en ese orden.
$preceden = @{ b1 = @(); b2 = @('20261204000000'); b3 = @('20261204000000','20261204000001') }
if (!$preceden.ContainsKey($lote)) { throw 'Lote fuera del alcance B1–B3' }
$captura = 'agents/.agents/resultado_inspeccion_pre_despliegue_qa_01.csv'
$hash = (Get-FileHash -LiteralPath $captura -Algorithm SHA256).Hash
if ($hash -ne 'ee42d0a584033ec0b39b752e3103b780ffae40b1dd3462ddce6806d9233e90cf') {
    throw 'La captura base difiere de QA.1.'
}
$qa = (Import-Csv -LiteralPath $captura -Encoding UTF8).inspeccion_pre_despliegue_qa_01 | ConvertFrom-Json
$versiones = (@($qa.historial_migraciones.versiones) + @($preceden[$lote]) |
    Sort-Object | ForEach-Object { "'$_'" }) -join ','
$pre = @'
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';
DO $historial$
BEGIN
  IF session_user <> 'postgres' OR current_user <> 'postgres' OR
    ARRAY(SELECT version::text FROM supabase_migrations.schema_migrations ORDER BY version::text)
    IS DISTINCT FROM ARRAY[__VERSIONES__]::text[]
  THEN RAISE EXCEPTION 'Revisar el instalador o el conjunto exacto de versiones'; END IF;
END
$historial$;
'@.Replace('__VERSIONES__', $versiones)
if ($lote -eq 'b1') {
    $pre += @'

-- Bloquea los cambios incompatibles mientras se contrasta el catálogo de partida.
LOCK TABLE public.productos, public.solicitudes_contacto IN SHARE ROW EXCLUSIVE MODE;
DO $base$
BEGIN
  IF NOT EXISTS (SELECT FROM pg_constraint WHERE conrelid='public.productos'::regclass
    AND conname='productos_cantidad_disponible_positiva' AND convalidated
    AND md5(pg_get_constraintdef(oid))='b8b4a2dae63eccd4986863b1934d9b05')
  OR EXISTS (
    SELECT FROM (VALUES
      ('public.agro_pasar_a_venta_directa(text,numeric,numeric,text,bigint,boolean)','agro_direct_sale_executor','c7bdae8f8a760a1a834050dd81bdd2ad'),
      ('public.agro_pasar_a_canales_alternativos(text,numeric,numeric,text,bigint,boolean)','agro_direct_sale_executor','730c1dce28fec9d93284ee7e16c6fbc6'),
      ('public.agro_pasar_a_aprovechamiento_organico(text,bigint,boolean)','agro_direct_sale_executor','67d28b257e62d1b7369c4718f1665f2b'),
      ('public.agro_impedir_venta_organica()','postgres','08f210ba2fe8eaca2d3d265b357bdf18'),
      ('private.notify_contact_request()','postgres','19b3638730edaf6626dbd4f612def611'),
      ('agro_direct_sale_private.jwt_user_id()','postgres','5d514464959ca50a0800bb64fdeb5039'),
      ('private.has_role(text)','postgres','b9056def62f8864e9c3b4f5ab8692586'),
      ('auth.uid()','supabase_auth_admin','ea3b41bf29e2ad573067939329aa088e')
    ) e(firma,dueno,huella)
    LEFT JOIN pg_proc p ON p.oid=to_regprocedure(e.firma)
    WHERE pg_get_userbyid(p.proowner)::text IS DISTINCT FROM e.dueno
       OR md5(pg_get_functiondef(p.oid)) IS DISTINCT FROM e.huella
  ) OR (
    SELECT array_agg(CASE WHEN t.tgenabled='O' THEN md5(pg_get_triggerdef(t.oid))
                         ELSE 'estado_distinto:' || t.tgname END ORDER BY md5(pg_get_triggerdef(t.oid)))
    FROM pg_trigger t WHERE NOT t.tgisinternal
      AND t.tgrelid IN ('public.productos'::regclass,'public.solicitudes_contacto'::regclass)
  ) IS DISTINCT FROM ARRAY[
    '3f96d11de2763d4754aac7cad907b625','72c2f81094e40e7b204e7f3dcf7f8fa9',
    '7433d83e74b9ae3a1a8c5975ef9da6ef','9d9b7b8e7a8b653b2903bc4083a0e940',
    'b48a79dab41a78781909d8eecc34ba2e','d40159a63d2cfcd4bbc4c51ba8196392'
  ]::text[] THEN RAISE EXCEPTION 'Huella o propietario distinto de QA.1'; END IF;
END
$base$;
'@
}
$post = @'
DO $cerrado$
BEGIN
  IF EXISTS (SELECT FROM private.agro_inventario_corte)
     OR EXISTS (SELECT FROM public.movimientos_inventario)
     OR EXISTS (
       SELECT FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
       CROSS JOIN pg_roles c CROSS JOIN pg_roles d
       WHERE n.nspname='public' AND p.proname IN ('agro_registrar_entrada_inventario',
           'agro_ajustar_inventario_libre','agro_registrar_perdida_inventario')
         AND c.rolname IN ('anon','authenticated','service_role','authenticator','agro_direct_sale_executor')
         AND (has_function_privilege(c.oid,p.oid,'EXECUTE')
           OR (pg_has_role(c.oid,d.oid,'SET') AND has_function_privilege(d.oid,p.oid,'EXECUTE')))
     ) THEN RAISE EXCEPTION 'El corte, el libro o el cierre de escritores cambiaron'; END IF;
END
$cerrado$;
'@
$encoding = [Console]::OutputEncoding
try {
    [Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)
    $salida = & node agents/lotes_despliegue_qa_03.cjs $lote --emitir-commit
    if ($LASTEXITCODE -ne 0) { throw 'No se generó el lote.' }
} finally { [Console]::OutputEncoding = $encoding }
$sql = $salida -join [Environment]::NewLine
$inicio = 'SET LOCAL search_path = pg_catalog, pg_temp;'
if ([regex]::Matches($sql,[regex]::Escape($inicio)).Count -ne 1 -or
    [regex]::Matches($sql,'(?m)^COMMIT;\r?$').Count -ne 1) { throw 'Límites del lote inesperados' }
$sql = $sql.Replace($inicio,$inicio + [Environment]::NewLine + $pre + [Environment]::NewLine)
$sql = [regex]::Replace($sql,'(?m)^COMMIT;\r?$',{ param($m) $post + [Environment]::NewLine + $m.Value })
Set-Clipboard -Value $sql
```

**Registro.** SQL Editor ejecuta el DDL y el manifiesto del generador identifica el lote. Después de verificar el COMMIT y sus objetos en una sesión nueva, registrar únicamente esa versión con el mecanismo oficial de Supabase desde el checkout enlazado al proyecto correcto. La ventana debe cubrir tanto la instalación como el registro. Si el registro falla después del DDL, detenerse y reconciliar ese lote con el responsable. Reejecutar su DDL o iniciar el siguiente lote en ese estado puede provocar conflictos. [Registro tras cambios manuales](https://supabase.com/docs/guides/deployment/database-migrations)

Guardar los tres bloques realmente ejecutados junto a los manifiestos y la evidencia de COMMIT. B1 aplicado por sí solo desde el archivo original concede EXECUTE a `authenticated`; el lote de esta ventana retira ese permiso antes de confirmar. El registro de versión no reproduce ese cierre. La reconstrucción o una rama de prueba debe usar el lote controlado o un cierre equivalente revisado. Acordar esa ruta antes de permitir reproducciones automáticas del historial.

| Orden | Resultado esperado antes de registrar | Registro después de verificar |
| --- | --- | --- |
| B1 | Libro, secuencia y corte presentes. Libro y corte vacíos. Consulta propia disponible, apertura reservada a mantenimiento y tres escritores cerrados. | `supabase migration repair --status applied 20261204000000 --remote` |
| B2 | Se suma el historial V1 autenticado. El corte y los cierres siguen vigentes. | `supabase migration repair --status applied 20261204000001 --remote` |
| B3 | Se suma el recibo autenticado. Libro y corte siguen vacíos y ningún escritor cliente se abre. | `supabase migration repair --status applied 20261204000002 --remote` |

#### Verificación posterior en una sesión nueva

```sql
BEGIN READ ONLY;
SET LOCAL search_path = pg_catalog, pg_temp;
SELECT (SELECT count(*) FROM private.agro_inventario_corte) AS corte,
       (SELECT count(*) FROM public.movimientos_inventario) AS libro,
       (SELECT relrowsecurity AND relowner = 'postgres'::regrole
        FROM pg_class WHERE oid = 'public.movimientos_inventario'::regclass) AS libro_rls_dueno,
       to_regclass('public.movimientos_inventario_id_movimiento_seq') IS NOT NULL AS secuencia,
       (SELECT array_agg(version::text ORDER BY version::text)
        FROM supabase_migrations.schema_migrations
        WHERE version::text IN ('20261204000000','20261204000001','20261204000002')) AS registradas;
WITH firmas(nombre) AS (VALUES
 ('public.agro_consultar_inventario(uuid)'),
 ('public.agro_listar_movimientos_inventario(uuid,text[],timestamptz,timestamptz,bigint,integer)'),
 ('public.agro_verificar_movimiento_inventario(uuid,uuid,text,numeric,text)'),
 ('public.agro_registrar_entrada_inventario(uuid,numeric,text,uuid)'),
 ('public.agro_ajustar_inventario_libre(uuid,numeric,text,uuid)'),
 ('public.agro_registrar_perdida_inventario(uuid,numeric,text,uuid)'))
SELECT nombre,to_regprocedure(nombre) IS NOT NULL AS existe,
       has_function_privilege('authenticated',to_regprocedure(nombre),'EXECUTE') AS autenticado,
       has_function_privilege('anon',to_regprocedure(nombre),'EXECUTE') AS anonimo
FROM firmas ORDER BY nombre;
ROLLBACK;
```

**Puertas.** Para la instalación cerrada, confirmar igualdad de versiones y huellas relevantes, respaldo recuperable, ventana sin despliegues concurrentes y operador autorizado para registrar cada COMMIT. Verificar la ruta legada de edición y solicitudes tras B1. Para activar escrituras, resolver por separado TRUNCATE efectivo y ejercitar la protección del PATCH directo de saldo/unidad en productos incorporados. Hace falta piloto por identidad, producto y operación, pruebas con JWT de terceros, carreras críticas y verificación en Android. El APK compatible con V1/V2 ya pasó sus 29 pruebas focalizadas. C y RF-ADM06.3.1 quedan fuera de esta instalación.

El cliente actualizado prefiere V2 y usa V1 para los filtros básicos cuando PostgREST devuelve `PGRST202` identificando la firma V2 solicitada. Conserva paginación, fechas UTC, cursor bigint y el modelo compartido. Un `42883` puede proceder del interior de la función y se conserva como error. Las consultas de saldo, las tres escrituras básicas y el recibo conservan las firmas de B. Los filtros y recibos de ventas externas siguen sujetos a sus contratos comerciales.

Validación del cliente actualizado en `e3330f3` con los cambios locales de esta ventana. `flutter analyze --no-pub` sin observaciones. Pasaron las 29 pruebas focalizadas de inventario, historial y recuperación con `--no-test-assets`. La consulta final se comprobó en PGlite con dependencias ausentes y presentes. Falta ejecutarla manualmente en Supabase y verificar el APK con un dispositivo físico.

El equipo confirmó en PostgreSQL 17.12 que B1–B3 y C1–C5 quedaron instaladas en `agro_qa`, que pasaron cinco regresiones y que se verificaron los rechazos por permisos indirectos, rollback de B1 y C, bloqueos entre sesiones y cierre de los seis escritores públicos. N-02 quedó incompleta. La consulta automatizada sin contraseña alcanzó `localhost:5432` y recibió `fe_sendauth: no password supplied`. La inspección actual del catálogo requiere la sesión interactiva. Se conserva el entorno instalado.

**Independencia de B.** En un PGlite nuevo se instaló el fixture previo a B1 y se ejecutaron únicamente los lotes B1, B2 y B3 del generador. Se comprobó la ausencia de las tablas comerciales seleccionadas y de la firma de historial V2. Los SQL existentes `pruebas_inventario_etapa_02_2_2.sql`, `pruebas_inventario_etapa_02_3.sql` y `pruebas_inventario_etapa_02_4.sql` terminaron con resultado y ROLLBACK. Para ejercer los escritores se utilizaron grants limitados a las transacciones de prueba. Esta evidencia prueba la independencia funcional en el catálogo sintético. La confirmación nativa independiente requiere una línea base aislada anterior a C, con un fixture equivalente, y los tres lotes B. Reutilizar un respaldo previo a C si existe. Aprueban la instalación cerrada y una apertura, entrada, ajuste, pérdida, lectura V1 y recibo con C ausente. No desinstalar C de `agro_qa` para simular ese estado.

**Inspección local mínima.** Abrir `psql` de forma interactiva y ejecutar la consulta de solo lectura. La evidencia de la instalación anterior se conserva y los conteos actuales de datos residuales se registran aparte.

```powershell
& 'C:\Program Files\PostgreSQL\17\bin\psql.exe' -X -W -h localhost -p 5432 -U postgres -d agro_qa -v ON_ERROR_STOP=1
```

```sql
BEGIN READ ONLY;
SELECT current_database(), inet_server_addr(), inet_server_port(), current_setting('server_version');
SELECT application_name, state, wait_event_type, xact_start
FROM pg_stat_activity WHERE datname = current_database() AND pid <> pg_backend_pid();
SELECT (SELECT count(*) FROM private.agro_inventario_corte) AS corte,
       (SELECT count(*) FROM public.movimientos_inventario) AS libro,
       (SELECT count(*) FROM public.productos WHERE cantidad_disponible < 0
         OR cantidad_disponible = 'NaN'::numeric) AS saldos_invalidos;
SELECT p.oid::regprocedure AS firma,
       has_function_privilege('authenticated',p.oid,'EXECUTE') AS autenticado
FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
WHERE n.nspname='public' AND p.proname IN ('agro_registrar_entrada_inventario',
 'agro_ajustar_inventario_libre','agro_registrar_perdida_inventario',
 'agro_consultar_inventario','agro_listar_movimientos_inventario','agro_verificar_movimiento_inventario')
ORDER BY 1;
ROLLBACK;
```

### Comprobaciones indispensables

| Evidencia pendiente | Ejecución mínima |
| --- | --- |
| Concurrencia e idempotencia del libro | Reutilizar QA-03 y QA-07. En producto incorporado con saldo 5, A aplica pérdida 4 y retiene la transacción. B intenta ajuste −2 con otra clave. V observa el bloqueo, A confirma y B recibe `23514`. Conciliar saldo 1 con apertura y pérdida. En otro producto, reenviar la misma entrada y UUID desde A/B, verificar un asiento y recibo confirmado. Un reenvío con delta distinto debe fallar con `23505` y dejar intacto el libro. |
| Compatibilidad legada e aislamiento | Completar solo la carrera apertura/PATCH de N-02 y QA-05. Con PATCH primero, apertura toma el saldo confirmado. Con apertura primero, PATCH de cantidad/unidad incompatible falla con `23514` o `40001` si su instantánea es anterior. Probar edición de metadatos y cantidad legada en un producto sin apertura. Con dos productores y JWT reales en QA autorizado, comprobar que B no puede consultar saldo, historial ni recibos de A, escribir sobre su producto ni tocar directamente el libro. |
| Contrato del APK con B | Compilar el cliente actualizado con compatibilidad V1/V2 y comprobar la carga del historial con B2 en el teléfono. Los APK anteriores que solo llaman V2 muestran historial no disponible en un entorno con solo B. |

### Orden de activación y recuperación

1. En QA autorizado, confirmar respaldo restaurable y conciliación del historial de migraciones. Generar y revisar los lotes `b1`, `b2`, `b3` de `lotes_despliegue_qa_03.cjs`, en ese orden, con huellas y registro de cada confirmación. B1 conserva corte vacío y el cierre de sus tres escritores. Verificar lecturas y caché PostgREST desde otra sesión. C y RF-ADM06.3.1 quedan fuera de esta ventana.
2. Validar por separado el lote `truncate` en modo ROLLBACK y su alcance contra ACL actuales. Quitar solo TRUNCATE de `anon` y `authenticated` en las relaciones confirmadas, con RESTRICT. Comparar privilegios efectivos, incluidos PUBLIC, herencia y SET ROLE, y preservar mantenimiento y las demás ACL. Un grant indirecto residual detiene la corrección. No ejecutar una operación TRUNCATE.
3. Preparar la autorización de servidor como cambio separado para las tres firmas actuales. Derivar actor de `auth.uid()`, validar titularidad, producto, operación y vigencia en la misma transacción que el movimiento. Probar cuenta ajena, otro producto propio y revocación antes de habilitar EXECUTE para el flujo piloto. Abrir solo un producto sintético autorizado mediante mantenimiento y mantener corte vacío. Con el servidor todavía cerrado se puede verificar el flujo de lectura.
4. Con APK compatible con V1 y control de servidor aprobado, instalar en el teléfono el candidato QA con `--dart-define=AGRO_INVENTORY_ENABLED=true`, manteniendo `AGRO_EXTERNAL_SALES_ENABLED` y `AGRO_COMMERCIAL_NEGOTIATION_ENABLED` apagadas. Iniciar sesión con el productor autorizado, abrir el inventario de su producto, registrar entrada, ajuste y pérdida, verificar saldo e historial, y comprobar que un reintento tras interrupción recupera el mismo recibo. Usar la matriz Android existente para el detalle.
5. Antes de abrir escrituras, ensayar restauración del respaldo en una base local descartable y comparar datos, saldo/libro, restricciones, funciones, propietarios y ACL. Inventariar roles por separado. Si falla el piloto, revocar sus autorizaciones y los grants de entrada, ajuste y pérdida, desactivar la bandera en la siguiente compilación distribuida y preservar libro y recibos. Conciliar operaciones inciertas por UUID antes de reintentar. Una restauración compartida requiere revisión de los cambios posteriores al respaldo.

[Pruebas SQL de inventario](pruebas_inventario_qa.md) · [Matriz Android existente](pruebas_inventario_android.md)

### Inspección final B1–B3 para Supabase SQL Editor

Ejecutar este bloque completo con el rol que instalaría B. Comparar versiones, propietarios, huellas y permisos con QA.1, QA.2, H1 y H2. El registro debe distinguir una versión instalada de un objeto presente. Un historial inaccesible, una instalación parcial, una firma inesperada o una divergencia sin explicar bloquean la instalación.

```sql
BEGIN ISOLATION LEVEL REPEATABLE READ READ ONLY;
WITH objetos(nombre) AS (
  VALUES ('public.productos'), ('public.usuarios'), ('public.fases_comercializacion'),
    ('public.solicitudes_contacto'), ('public.historial_fases_producto'),
    ('public.movimientos_inventario'), ('public.movimientos_inventario_id_movimiento_seq'),
    ('private.agro_inventario_corte'), ('private.ventas_externas'),
    ('private.negociaciones_comerciales'), ('private.propuestas_comerciales'),
    ('private.eventos_negociacion'), ('supabase_migrations.schema_migrations')
), relaciones AS (
  SELECT o.nombre,c.oid,c.relowner,c.relrowsecurity,c.relacl
  FROM objetos o LEFT JOIN pg_class c ON c.oid=to_regclass(o.nombre)
), clientes AS (
  SELECT oid,rolname FROM pg_roles WHERE rolname IN
    ('anon','authenticated','service_role','agro_direct_sale_executor')
), rutinas AS (
  SELECT p.*,n.nspname FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
  WHERE p.prokind='f' AND n.nspname IN ('public','private','auth','agro_direct_sale_private')
    AND p.proname IN ('uid','has_role','jwt_user_id','agro_pasar_a_venta_directa',
      'agro_pasar_a_canales_alternativos','agro_pasar_a_aprovechamiento_organico',
      'agro_inventario_abrir','agro_inventario_mover','agro_inventario_integrar_fase',
      'agro_consultar_inventario','agro_registrar_entrada_inventario',
      'agro_ajustar_inventario_libre','agro_registrar_perdida_inventario',
      'agro_listar_movimientos_inventario','agro_verificar_movimiento_inventario',
      'agro_listar_movimientos_inventario_v2')
), lectura(tabla,columna) AS (
  VALUES ('supabase_migrations.schema_migrations','version'),
    ('public.productos','cantidad_disponible'), ('public.productos','id_fase_actual'),
    ('public.fases_comercializacion','id_fase'), ('public.fases_comercializacion','nombre_fase')
), permisos_lectura AS (
  SELECT l.tabla,l.columna,coalesce(has_column_privilege(r.oid,a.attnum,'SELECT'),false) AS permitido
  FROM lectura l JOIN relaciones r ON r.nombre=l.tabla
  LEFT JOIN pg_attribute a ON a.attrelid=r.oid AND a.attname=l.columna AND NOT a.attisdropped
), datos AS (
  SELECT CASE WHEN (SELECT permitido FROM permisos_lectura
    WHERE tabla='supabase_migrations.schema_migrations' AND columna='version') THEN
    query_to_xml($q$SELECT version::text AS version,
       CASE WHEN version::text IN ('20261204000000','20261204000001','20261204000002')
         THEN 'B1-B3' END AS lote
       FROM supabase_migrations.schema_migrations ORDER BY version::text$q$,true,false,'')::text
    END AS historial,
    CASE WHEN (SELECT bool_and(permitido) FROM permisos_lectura
      WHERE tabla IN ('public.productos','public.fases_comercializacion'))
    THEN query_to_xml($q$SELECT
      (SELECT count(*) FROM public.productos p WHERE p.cantidad_disponible IS NULL
        OR p.cantidad_disponible NOT BETWEEN 0 AND 99999999.99
        OR NOT EXISTS(SELECT FROM public.fases_comercializacion f
                      WHERE f.id_fase=p.id_fase_actual)) AS productos_incompatibles,
      (SELECT jsonb_object_agg(nombre,coincidencias) FROM (
        SELECT esperado.nombre,count(f.id_fase) AS coincidencias
        FROM (VALUES ('preventa'),('venta directa'),('canales alternativos'),
          ('aprovechamiento orgánico')) esperado(nombre)
        LEFT JOIN public.fases_comercializacion f ON lower(btrim(f.nombre_fase))=esperado.nombre
        GROUP BY esperado.nombre) fases) AS fases$q$,true,false,'')::text
    END AS productos_y_fases
)
SELECT jsonb_build_object(
  'sesion',jsonb_build_object('sesion',session_user,'efectivo',current_user,
    'version',current_setting('server_version'),
    'set_ejecutor',pg_has_role(current_user,to_regrole('agro_direct_sale_executor'),'SET'),
    'hereda_ejecutor',pg_has_role(current_user,to_regrole('agro_direct_sale_executor'),'USAGE'),
    'trigger_solicitudes',has_table_privilege(to_regclass('public.solicitudes_contacto'),'TRIGGER'),
    'referencias_usuario',(SELECT has_column_privilege(a.attrelid,a.attnum,'REFERENCES')
      FROM pg_attribute a WHERE a.attrelid=to_regclass('public.usuarios')
        AND a.attname='id_usuario' AND NOT a.attisdropped)),
  'versiones',datos.historial,
  'compatibilidad',datos.productos_y_fases,
  'esquemas',(SELECT jsonb_agg(jsonb_build_array(n.nspname,pg_get_userbyid(n.nspowner),
     has_schema_privilege(n.oid,'CREATE'))) FROM pg_namespace n
     WHERE n.nspname IN ('public','private','agro_direct_sale_private')),
  'relaciones',(SELECT jsonb_agg(jsonb_build_array(r.nombre,r.oid IS NOT NULL,
     pg_get_userbyid(r.relowner),r.relrowsecurity,r.relacl,
     (SELECT jsonb_object_agg(c.rolname,has_table_privilege(c.oid,r.oid,'TRUNCATE'))
      FROM clientes c WHERE r.nombre NOT LIKE '%_seq')) ORDER BY r.nombre) FROM relaciones r),
  'columnas',(SELECT jsonb_agg(jsonb_build_array(r.nombre,a.attname,format_type(a.atttypid,a.atttypmod),a.attnotnull,a.attacl)
     ORDER BY r.nombre,a.attnum) FROM relaciones r JOIN pg_attribute a ON a.attrelid=r.oid
     WHERE r.nombre IN ('public.productos','public.usuarios','public.fases_comercializacion','public.solicitudes_contacto')
       AND a.attnum>0 AND NOT a.attisdropped),
  'restricciones',(SELECT jsonb_agg(jsonb_build_array(r.nombre,k.conname,k.convalidated,md5(pg_get_constraintdef(k.oid)))
     ORDER BY r.nombre,k.conname) FROM relaciones r JOIN pg_constraint k ON k.conrelid=r.oid),
  'funciones',(SELECT jsonb_agg(jsonb_build_array(r.oid::regprocedure::text,
     pg_get_userbyid(r.proowner),r.prosecdef,r.proacl,md5(pg_get_functiondef(r.oid)),
     (SELECT jsonb_object_agg(c.rolname,has_function_privilege(c.oid,r.oid,'EXECUTE')) FROM clientes c))
     ORDER BY r.oid::regprocedure::text) FROM rutinas r),
  'triggers',(SELECT jsonb_agg(jsonb_build_array(r.nombre,t.tgname,t.tgenabled,md5(pg_get_triggerdef(t.oid)))
     ORDER BY r.nombre,t.tgname) FROM relaciones r JOIN pg_trigger t ON t.tgrelid=r.oid WHERE NOT t.tgisinternal),
  'politicas',(SELECT jsonb_agg(jsonb_build_array(r.nombre,p.polname,p.polcmd,p.polroles,
     md5(pg_get_expr(p.polqual,p.polrelid)),md5(pg_get_expr(p.polwithcheck,p.polrelid)))
     ORDER BY r.nombre,p.polname) FROM relaciones r JOIN pg_policy p ON p.polrelid=r.oid),
  'acl_predeterminadas',(SELECT jsonb_agg(jsonb_build_array(pg_get_userbyid(d.defaclrole),
     n.nspname,d.defaclobjtype,d.defaclacl) ORDER BY d.defaclrole,d.defaclnamespace,d.defaclobjtype)
     FROM pg_default_acl d LEFT JOIN pg_namespace n ON n.oid=d.defaclnamespace
     WHERE d.defaclnamespace=0 OR n.nspname IN ('public','private','agro_direct_sale_private')),
  'event_triggers',(SELECT jsonb_agg(jsonb_build_array(evtname,evtevent,evtenabled,evtfoid::regprocedure::text)
     ORDER BY evtname) FROM pg_event_trigger)
) AS inspeccion_final_b
FROM datos;
ROLLBACK;
```

### Secuencia y límites de la futura ventana

- Generar en orden con `node agents/lotes_despliegue_qa_03.cjs b1`, luego `b2` y `b3`. Las salidas de revisión traen ROLLBACK. Validar antes del COMMIT autorizado que el instalador real sea dueño de `productos`, pueda crear en los tres esquemas, tenga TRIGGER y REFERENCES y carezca de SET y USAGE del ejecutor. Para B2/B3 debe conservar la propiedad del libro con RLS. El cliente actualizado puede convivir con V2 en otro entorno y con el historial V1 de B2. Los APK que solo llaman V2 conservan esa limitación durante el despliegue de B.
- Acordar cómo se registrarán las tres versiones y comprobar cada registro tras su COMMIT. Conservar SQL, hash, salida y fotografía posterior. El manifiesto del generador no escribe el historial. Si falla B2/B3, mantener B1 cerrado y revisar el último COMMIT antes de reintentar. Mantener C y RF-ADM06.3.1 fuera de la ventana.
- Para el piloto posterior, conservar el contrato de las tres RPC y agregar la autorización en una transacción separada del cierre inicial. El permiso privado identifica titular de Auth, producto, operación y vigencia. El escritor bloquea el producto, valida titularidad, bloquea su autorización vigente y llama al movimiento privado en esa misma transacción. Revocar sin tocar el producto ni los recibos. Los roles ordinarios deben seguir sin EXECUTE sobre los puntos de entrada sin guardia. Antes de otorgar la capacidad piloto, probar rechazo con JWT real de otro productor, otro producto propio, una operación distinta y una autorización revocada. La apertura queda bajo mantenimiento en un único producto autorizado y el corte general permanece vacío.
- Revisar el lote separado `truncate` frente a las ACL actuales y ensayar recuperación con un respaldo restaurado en un entorno local descartable, según las puertas descritas arriba. Conservar la auditoría de dependencias y de permisos delegables de QA.1. Concurrencia de movimientos básicos, aislamiento JWT y Android físico quedan pendientes de evidencia específica.

## QA.3 · Resultados H1/H2 y decisión de avance

H1 y H2 fueron ejecutadas en el proyecto compartido por el equipo. Los siguientes resultados provienen del reporte recibido. La exportación en el repositorio corresponde a QA.1. H1 identificó las cinco versiones sin homónimo local.

| Versión | Nombre registrado | Procedencia por confirmar |
| --- | --- | --- |
| `20261204182954` | `notification_created_at` | Pedir SQL original y huella a quien mantiene notificaciones. Conservar la definición activa y sus dependencias del feed. |
| `20261205223622` | `catalogo_agricola_referencia` | Pedir SQL original al responsable del catálogo de referencia. Contrastar tablas, índices, triggers, políticas y búsqueda. |
| `20261206221926` | `admin_actualizar_mi_perfil` | Pedir SQL original a administración. Confrontar las dos firmas pública/privada y sus ACL antes de retomar A. |
| `20261206221936` | `admin_catalogo_agricola` | Pedir SQL original a administración y cotejar dependencias con el catálogo de referencia y categorías. |
| `20261206221939` | `admin_estadisticas` | Pedir SQL original a administración y conservar la firma de estadísticas, sus permisos y fuentes. |

Se buscaron los cinco prefijos y nombres en los árboles de las referencias Git locales, incluidas `origin/main`, `origin/feature/jhonatan-auth`, `origin/feature/map-chat`, `origin/feature/products-crud` y las ramas de respaldo, y las rutas exactas en el historial Git disponible. No se encontraron originales. Pedir al responsable el archivo o una referencia a un commit y la huella de H1 en el mismo formato con que se calculó. Conciliar la definición efectiva y los objetos antes de adoptar los artefactos. Los nombres registrados permiten coordinar su recuperación y preservación, con equivalencia de implementación pendiente.

H2 informó las cuatro fases con **una coincidencia cada una** y **cero saldos fuera del rango B1**. Instalador y sesión fueron `postgres`, con CREATE permitido en `public`, `private` y `agro_direct_sale_private`. `anon`, `authenticated`, `service_role` y `postgres` carecen de SET y USAGE sobre el rol `agro_direct_sale_executor`. Las tres transiciones conservan ese propietario. Las dos tablas de referencia existen con RLS y carecen de TRUNCATE efectivo para ambos roles cliente. Los seis event triggers incluyen `pgrst_ddl_watch` y `pgrst_drop_watch`. Conservarlos activos y confirmar eventos, notificaciones y caché en el ensayo de catálogo comparable. El conjunto de firmas inspeccionado sigue sin mostrar RPC nuevas de inventario y negociación.

**B1 puede prepararse sin asumir el rol ejecutor.** El dueño `postgres` de `productos` altera su CHECK, usa TRIGGER sobre `solicitudes_contacto` y REFERENCES sobre la clave de `usuarios`, crea las relaciones, triggers y su auxiliar `agro_direct_sale_private.agro_inventario_integrar_fase`. Como dueño de esa función, concede EXECUTE al ejecutor. Al invocarse una RPC de fase preexistente, su `SECURITY DEFINER` mantiene al ejecutor como rol efectivo del UPDATE y del trigger invocador. El auxiliar definidor utiliza los derechos de su propio dueño. El lote verifica esas precondiciones y no cambia dueños, membresías ni las RPC de fase. B2 y B3 requieren el mismo dueño del libro con RLS activa. [Privilegios para crear triggers](https://www.postgresql.org/docs/17/sql-createtrigger.html) · [Privilegios para conceder acceso](https://www.postgresql.org/docs/17/sql-grant.html)

**Decisión.** Procede el ensayo nativo con datos sintéticos. La instalación compartida sigue pendiente de validar permisos y event triggers bajo el instalador real, conciliar el mecanismo de registro, aprobar el alcance de TRUNCATE y comprobar respaldo y recuperación. A permanece separado.

### QA.3 en PostgreSQL nativo local

Se confirmó la rama `feature/products-crud` en `e3330f3`, con 22 archivos rastreados modificados antes del ensayo. La primera ejecución autenticada confirmó `agro_qa` en `::1:5432`, PostgreSQL 17.12 y UTF-8. Aprobó el destino y la inicialización sintética. N-01 falló al comenzar la espera de B1 con «Ha terminado la canalización». Los ocho grupos siguientes quedaron omitidos.

La ejecución original enviaba los 30.830 bytes de B1 con una escritura síncrona antes de consultar los bloqueos. Una prueba de procesos en Windows reprodujo el mensaje al cerrar un consumidor que había leído solo 3.900 bytes. La escritura asíncrona permitió observar al consumidor y recuperar su salida y código. La hipótesis para el ensayo original es que B se detuvo en el DDL y cerró al vencer `lock_timeout`. El mensaje original carece del SQLSTATE de B. El reintento debe comprobar el bloqueo mediante `pg_stat_activity`, `pg_locks` y `pg_blocking_pids`, y recuperar el resultado nativo de ambas sesiones.

Ejecutar `agents/ejecutar_qa_03_local.ps1 -ReanudarN01` con la contraseña interactiva. El ejecutor inspecciona roles, objetos y sesiones antes de escribir y se detiene si encuentra un estado posterior o distinto del fixture anterior a B1. Los grupos restantes empiezan solo después de completar N-01.

Ejecutar en PowerShell. `-W` solicita la contraseña en el propio cliente. El comando evalúa el destino y el catálogo en una transacción de solo lectura.

```powershell
$qa3Preflight = @'
BEGIN ISOLATION LEVEL REPEATABLE READ READ ONLY;
DO $guardia$
BEGIN
  IF current_database() <> 'agro_qa'
     OR session_user <> 'postgres'
     OR inet_server_addr() IS NULL
     OR inet_server_addr() NOT IN ('127.0.0.1'::inet, '::1'::inet)
     OR inet_server_port() IS DISTINCT FROM 5432
     OR current_setting('server_version_num')::integer / 10000 <> 17
     OR current_setting('server_encoding') <> 'UTF8'
     OR current_setting('client_encoding') <> 'UTF8' THEN
    RAISE EXCEPTION 'Destino, usuario, versión mayor o codificación incompatibles con QA.3';
  END IF;
  IF EXISTS (
    SELECT FROM pg_namespace
    WHERE nspname NOT IN ('public', 'pg_catalog', 'information_schema', 'pg_toast')
  ) OR EXISTS (
    SELECT FROM pg_depend
    WHERE refclassid = 'pg_namespace'::regclass AND refobjid = 'public'::regnamespace
  ) OR EXISTS (SELECT FROM pg_extension WHERE extname <> 'plpgsql')
    OR EXISTS (SELECT FROM pg_event_trigger)
    OR EXISTS (SELECT FROM pg_publication)
    OR EXISTS (SELECT FROM pg_subscription WHERE subdbid = (SELECT oid FROM pg_database WHERE datname = current_database()))
  THEN
    RAISE EXCEPTION 'agro_qa contiene objetos o integraciones previas';
  END IF;
END;
$guardia$;
SELECT current_database() AS base, inet_server_addr() AS servidor,
  inet_server_port() AS puerto, current_setting('server_version') AS version,
  current_setting('server_encoding') AS encoding_servidor,
  current_setting('client_encoding') AS encoding_cliente,
  (SELECT rolsuper FROM pg_roles WHERE rolname = session_user) AS superusuario;
SELECT rolname, rolcanlogin, rolsuper, rolbypassrls FROM pg_roles
WHERE rolname IN ('anon', 'authenticated', 'service_role', 'agro_direct_sale_executor', 'qa03_instalador')
ORDER BY rolname;
ROLLBACK;
'@
$env:PGCLIENTENCODING = 'UTF8'
& 'C:\Program Files\PostgreSQL\17\bin\psql.exe' -X -W -v ON_ERROR_STOP=1 -h localhost -p 5432 -U postgres -d agro_qa -c $qa3Preflight
```

La salida de roles permite detectar colisiones en el clúster antes de crear o modificar roles globales. Si la cuenta local `postgres` es superusuario, sirve para preparar el fixture, pero el lote B1 requiere un instalador sintético sin superusuario, con el mismo usuario de sesión y efectivo y sin SET ni USAGE del ejecutor. Reutilizar el patrón `SET SESSION AUTHORIZATION` del arnés desde la conexión de preparación y conservar las comprobaciones del generador. Las tres RPC de fase deben retener el propietario ejecutor. Las capturas QA.1 y H1/H2 orientan el fixture, pero varias expresiones y cuerpos solo tienen huellas. Cotejar las definiciones disponibles en migraciones y registrar las sustituciones locales, en especial Auth, avisos, event triggers y campos de contacto/chat que el arnés PGlite simplifica.

Los cinco modos del generador (`b1`, `b2`, `b3`, `c` y `truncate`) se pudieron emitir en ambas variantes y se comprobó la sintaxis de JavaScript. El conteo de la matriz corresponde al ensayo nativo. Quedan pendientes de verificación los cambios persistentes de B1, el ensayo de C, las carreras y la restauración. La versión de Supabase 17.11 proviene de QA.1. Los JWT de Supabase Auth, PostgREST, Realtime, los event triggers alojados y el registro de versiones requieren su propia verificación.

### Lotes reproducibles y trazabilidad

Se añadió un único ejecutable auxiliar, `agents/lotes_despliegue_qa_03.cjs`. Centraliza el armado y las comprobaciones para que el SQL de revisión y el ensayado en el arnés sean el mismo. Reutiliza los archivos de migración sin escribirlos y retira solo sus límites de transacción exteriores. El ejecutable emite SQL en la salida estándar, sin conectarse a una base. El modo predeterminado termina en ROLLBACK. `--emitir-commit` genera la variante para un ensayo local persistente o una revisión de un futuro despliegue autorizado. [Generador](lotes_despliegue_qa_03.cjs) · [Arnés reutilizado](ensayo_bloque_comercial_etapa_03_4.cjs)

| Lote | Orden y verificaciones finales dentro de la transacción |
| --- | --- |
| `b1` | Precondiciones del instalador → B1 → cierre de tres escritores → verificación de libro y corte vacíos, huellas de triggers de aplicación previos intactas, RLS, propietario y acceso por firma. Lectura propia autenticada, apertura reservada al propietario y auxiliar de fase reservado al ejecutor. |
| `b2`, `b3` | En ese orden tras B1, misma propiedad del libro y comprobación de sus firmas de lectura y consulta de recibo. |
| `c` | Comprueba B cerrada → C1 → C2 → C3 → C4 → C5 → cierre del escritor V2 y registro/corrección de ventas externas → comprobación de ACL efectivas, roles asumibles, dueños, RLS y sobrecargas. Las seis firmas legadas permanecen denegadas. Se conservan lectores V1/V2 y recibos propios de inventario, negociación y ventas externas. Los roles cliente no ven una frontera intermedia de commit. |
| `truncate` | Propuesta separada y reversible por defecto. Retira únicamente el permiso TRUNCATE sobre las 15 relaciones de QA.1 a `anon` y `authenticated`, con RESTRICT. Compara las ACL por tabla y aborta si cambia otro permiso o subsiste acceso por PUBLIC, herencia o SET ROLE. Conserva grants de mantenimiento y deja fuera las dos tablas de referencias. |

Cada salida contiene versión, archivo y SHA-256 de los bytes originales por lote, más el límite de transacción elegido. Para evidencia de instalación conservar el SQL exacto y su hash, el resultado de `psql -X -v ON_ERROR_STOP=1` hasta la confirmación, y una captura posterior desde otra sesión. El manifiesto no altera `supabase_migrations.schema_migrations`. Antes de un despliegue real debe acordarse y ensayarse cómo registrar las tres versiones de B y las cinco de C, sin desplegar archivos por separado dentro de C ni confundir una salida de manifiesto con el registro remoto.

**Propuesta de TRUNCATE para revisión.** El modo `truncate` entrega el SQL completo. En QA.1 se identificaron 29 FK entrantes hacia las 15 relaciones de la propuesta y cero triggers del evento TRUNCATE en su alcance, y no se encontró esa operación en los Dart, funciones Edge y workflows locales revisados. Antes de considerar la variante con COMMIT, cotejar la lista de tablas y propietarios con QA.1/H2, permisos delegables, event triggers de DDL y consumidores externos. Confirmar con los responsables si existe una operación legítima de mantenimiento por rol cliente. La propuesta preserva las FK, los grants de `service_role`, ejecutor y mantenimiento, y las ACL predeterminadas. Cualquier grant heredado restante requiere revisar su procedencia con el propietario. [Catálogo objetivo de QA.1](.agents/resultado_inspeccion_pre_despliegue_qa_01.csv) · [REVOKE y dependencias](https://www.postgresql.org/docs/17/sql-revoke.html)

**Evidencia de QA.3.** Pasaron el arnés comercial 03.4 ampliado y la regresión `test/inventory_base_pglite.cjs`. El ensayo B1–B3 usó un instalador sintético no superusuario sin SET ni USAGE del ejecutor. Una concesión de EXECUTE a un rol asumible impidió B1 y se comparó la foto posterior al rollback. El recorrido positivo conservó el trigger previo, la transición de fase con corte vacío y la lectura autenticada. C revirtió todo el bloque ante un grant incompatible en el cierre final y mantuvo el recibo anterior disponible en la variante confirmada con escritores cerrados. La propuesta TRUNCATE abortó ante un permiso indirecto por SET ROLE y después conservó SELECT y el TRUNCATE de mantenimiento. Todas estas ejecuciones fueron en PGlite, con datos y roles sintéticos y sin ejecutar una operación TRUNCATE. Falta el ensayo nativo de conexiones independientes, bloqueos, triggers alojados, mecanismo de registro y recuperación.

### Diseño del piloto de escritura posterior

La primera instalación queda con las escrituras cerradas. Una etapa autorizada puede implementar una tabla privada de autorizaciones por `actor_id`, `producto_id`, operación y vigencia, con FK a usuario y producto, unicidad del ámbito, caducidad y auditoría de alta y revocación. La administra mantenimiento con el rol autorizado. El servidor deriva la identidad con `auth.uid()`, obtiene el producto de la operación real, verifica coincidencia de producto, actor y permiso vigente y conserva las comprobaciones de titularidad, participantes, fase, unidad y stock. Las cuentas y productos sintéticos se aprovisionan como datos del piloto, sin compilar UUID ni correos en funciones. B1 solo admitiría apertura de un producto sintético por mantenimiento tras comprobar su autorización. El corte general permanece vacío.

El control debe vivir dentro de la misma transacción de cada escritor, tras resolver el producto y con el orden de bloqueos validado. Si hay negociación, se requiere que los participantes sean cuentas de prueba habilitadas y la persona que ejecuta tenga la operación concedida. El orden propuesto es producto y contexto comercial, luego autorización de piloto con bloqueo de lectura mientras se escribe. Revocar actualiza el registro de autorización sin tomar primero los bloqueos de inventario. La revocación rige para escrituras posteriores al commit de la revocación. Las lecturas de recibo siguen el contrato del actor original, aunque el permiso de escritura expire. Los auxiliares conservan ACL privadas y las firmas legadas siguen cerradas. Solo tras verificar ese control con JWT reales, desde otras cuentas y con otro producto, se podrá considerar EXECUTE para los endpoints públicos seleccionados. Las banderas Flutter no intervienen en la decisión del servidor.

## Evidencia de QA.1

Se analizó una celda JSON CSV íntegra de PostgreSQL **17.11**, con `repeatable read` y `transaction_read_only=on`, capturada el 7 de diciembre de 2026 a las 17:02:33 UTC. SHA-256 del archivo `ee42d0a584033ec0b39b752e3103b780ffae40b1dd3462ddce6806d9233e90cf`. Se usó la copia existente en la carpeta anidada. [Exportación QA.1](.agents/resultado_inspeccion_pre_despliegue_qa_01.csv) · [Auditoría del árbol](auditoria_organizacion_proyecto.md)

La exportación registra **25 versiones**, **20 de 27 relaciones objetivo**, **146 columnas**, **93 restricciones**, **67 índices**, **37 rutinas**, **47 políticas**, **151 triggers** (142 internos y nueve de aplicación), **208 entradas de privilegios**, **12 ACL predeterminadas**, **634 dependencias** y **tres entradas de publicación**. No se encontraron reglas de reescritura ni vistas dentro del alcance. Constan ausentes el libro, su secuencia, el corte, ventas externas, negociaciones, propuestas y eventos. En las firmas inspeccionadas tampoco aparecen las RPC nuevas de B/C ni `agro_cambiar_tipo_propio(text)`. QA.1 usa un alcance declarado y filtros de firmas. Las ausencias específicas y las dependencias dinámicas se contrastan con la lectura dirigida al pie.

- QA.1 confirma que `pedidos.id_metodo_pago` e `id_ubicacion_entrega` admiten nulos. `pedidos.monto_total`, `detalles_pedido.cantidad_solicitada`, `precio_unitario_congelado` y `subtotal` son `numeric(10,2)`. Entre las columnas consultadas de pedidos faltan el acuerdo, la versión aceptada y las fechas de confirmación. El detalle carece de unidad de medida.
- La captura archivada del 4 de diciembre registra `pedidos_id_metodo_pago_fkey` desde `pedidos.id_metodo_pago` a `metodos_pago.id_metodo` y ausencia de default de la columna. Registra además lectura por participante mediante `private.can_access_order` y ACL de tabla amplias que requieren comprobación actual. Las capturas complementarias y de administración orientan la revisión de triggers, firmas, permisos y Auth. [Captura de inventario y pedidos](inspeccion_inventario_pedidos_etapa_01_resultados.csv) · [Inspección complementaria](inspeccion_inventario_complementaria_resultados.csv) · [Captura de administración](inspeccion_admin_etapa_06_1_resultados.csv)
- Se reutilizan las 312 pruebas Flutter de 02.4, las 346 de 03.3.5, el ensayo comercial local de 03.4 y la cobertura local de RF-ADM06.3.1. Cada resultado conserva el alcance de su corte. [Inventario 02.4](implementacion_inventario_etapa_02_4.md) · [Cierre comercial 03.4](validacion_integral_modelo_hibrido_etapa_03_4.md) · [RF-ADM06.3.1](implementacion_admin_etapa_06_3_1.md)

## Conciliación de las 25 versiones y los 42 archivos

La unión por prefijo exacto da **20 coincidencias**, **cinco versiones remotas sin archivo homónimo** y **22 archivos locales sin registro exacto**. De los 22 locales, 13 son históricos y nueve pertenecen a A/B/C. La coincidencia de versión define una entrada del historial. La comparación de objetos, huellas y procedencia determina la equivalencia de implementación. Un objeto existente también pudo haberse instalado fuera de ese registro.

| Estado | Versiones o archivos | Decisión |
| --- | --- | --- |
| Registradas con marcador local (4) | `20261030210826`, `20261030211840`, `20261030213802`, `20261030220422`. | Preservar los marcadores. Sus archivos no contienen el DDL original. Para ensayar una base se necesita esquema equivalente documentado. |
| Registradas con archivo local de integración (14) | `20261107160013`, `20261107161259`, `20261108133128`, `20261108180000`, `20261108180259`, `20261108190919`, `20261117120000`, `20261118032308`, `20261118033120`, `20261118035024`, `20261118041109`, `20261118135349`, `20261121204148`, `20261122040126`. | Tratar como registradas. Hay efectos observables como RLS de chat e interés, solicitudes, perfiles, ubicaciones y Realtime. El alcance QA.1 excluye algunas tablas y no compara todos los cuerpos. En particular, el wrapper público `respond_to_contact_request(uuid,boolean)` y `private.notify_contact_request()` enlazan con los cuerpos locales mediante la captura complementaria. La copia local de `private.respond_to_contact_request(uuid,boolean)` tiene huella LF `8e8398ea034cc85c7860b4f226087ce8` frente a `90b9103ab8708bb79442e862ff575ca4` en la complementaria. QA.1 conserva la huella de definición de esa captura. Preservar la variante activa y verificar su procedencia donde se pruebe el flujo de contacto. |
| Registradas de administración (2) | `20261202000000_admin_gestionar_categorias.sql` y `20261202000001_admin_eliminar_categoria.sql`. | Existen las RPC de crear, editar, listar y eliminar, con dueño `postgres` y `SECURITY DEFINER`. Están el CHECK `agro_categoria_nombre_no_vacio` y el índice único válido `agro_categoria_nombre_normalizado_uidx`. Efectos principales comprobados con el catálogo, sin inferir igualdad de todas las sentencias. |
| Registradas sin homónimo local (5) | `20261204182954`, `20261205223622`, `20261206221926`, `20261206221936`, `20261206221939`. | Obtener nombre e identificación de artefacto de los propietarios. Las referencias Git locales disponibles no contienen esos nombres de archivo. No atribuir cada versión a una RPC por su fecha. |
| Efecto histórico presente sin prefijo exacto (9) | `20261106_product_direct_sale.sql`, `20261107_product_direct_sale_jwt_claims.sql`, `20261108_product_alternative_channels.sql`, `20261112_product_organic_utilization.sql`, `20261112_product_organic_visibility_permission.sql`, `20261124235959_product_description.sql`, `20261125000000_admin_listar_usuarios.sql`, `20261125000001_admin_listar_productos.sql`, `20261127000000_admin_listar_categorias.sql`. | Las tres fases y la guardia se observan en su estado efectivo. El permiso de visibilidad del ejecutor existe. Hay descripción y CHECK de 500 caracteres, y las tres firmas de listado existen. El listado de categorías ya tiene la evolución posterior de 04.2 registrada. La primera venta directa fue sustituida en la secuencia local. Mantener versiones históricas y conciliarlas por efecto y evidencia, sin reejecutar. |
| Histórico con variante o alcance por aclarar (4) | `20261105_product_unit.sql`, `20261106_product_permanent_delete.sql`, `20261112190000_product_initial_phase.sql`, `20261201000000_seguridad_tipos_usuario.sql`. | La unidad `text` está presente, pero faltan en la captura los CHECK `productos_unidad_medida_allowed` e `integer_quantity` del archivo. El trigger de borrado existente utiliza `private.proteger_eliminacion_producto()`; las RPC de borrado del archivo local no aparecen en las firmas exportadas, por verificar por firma exacta. Se observa el trigger de historial inicial y debe conservarse, sin acreditar el DDL íntegro de fase inicial. En seguridad de tipos, `anon` carece de acceso a catálogo y `authenticated` conserva SELECT, consistente con la instalación manual reportada, aunque la versión no figura en el historial. Preservar el diff local de paréntesis. |
| Pendientes A/B/C (9) | Las nueve versiones en la tabla de orden más abajo. | Las ausencias de relaciones centrales y RPC en el alcance concuerdan con el historial. Comprobar colisiones por nombre y firma antes de instalar. |

### Huellas, contratos y objetos del equipo

| Objeto | QA.1: firma, dueño y huella de definición | Conclusión |
| --- | --- | --- |
| Venta directa | `public.agro_pasar_a_venta_directa(text,numeric,numeric,text,bigint,boolean)` · `agro_direct_sale_executor` · `c7bdae8f8a760a1a834050dd81bdd2ad` | Coincide con la definición de la captura complementaria. La huella del cuerpo LF archivado coincide con el archivo local de claims JWT. |
| Canales alternativos | `public.agro_pasar_a_canales_alternativos(text,numeric,numeric,text,bigint,boolean)` · mismo ejecutor · `730c1dce28fec9d93284ee7e16c6fbc6` | Misma comprobación con el archivo local de canales. |
| Aprovechamiento orgánico y guardia | `public.agro_pasar_a_aprovechamiento_organico(text,bigint,boolean)` · mismo ejecutor · `67d28b257e62d1b7369c4718f1665f2b`. `public.agro_impedir_venta_organica()` · `postgres` · `08f210ba2fe8eaca2d3d265b357bdf18`. | Coinciden las huellas de definición históricas y los cuerpos LF con el archivo orgánico. Las RPC de fase son `SECURITY DEFINER` y la guardia es invocadora. Las definiciones se conservan. |
| Sesión y chat | `auth.uid()` · `supabase_auth_admin` · `ea3b41bf29e2ad573067939329aa088e`. `private.has_role(text)` · `postgres` · `b9056def62f8864e9c3b4f5ab8692586`. `private.can_access_chat(uuid)` · `postgres` · `6e487fead566203d61e50c51b74c5ca2`. | Las tres firmas requeridas por C1 existen. `has_role` y `can_access_chat` son definidoras y coinciden con la captura anterior de inventario. `jwt_user_id()` también mantiene su huella previa `5d514464959ca50a0800bb64fdeb5039`. |
| Administración reciente | `public.agro_admin_actualizar_mi_perfil(text,text,text)` invocadora y auxiliar homónima en `private` definidora, ambas `postgres` y ejecutables por `authenticated`. `public.agro_admin_estadisticas(date,date)` definidora de `postgres`. | Conservar el wrapper, el auxiliar y sus grants. A requiere revisar su interacción con el nuevo control de campos del perfil y `usuarios_update_self`, cuyo WITH CHECK tiene una huella con prefijo `6ac78056b2df` en QA.1. |
| Referencias agrícolas recientes | `agro_admin_guardar_referencia(jsonb,bigint,text)`, `agro_admin_listar_referencias(text,integer,text,boolean,integer)`, `agro_buscar_productos_referencia(text)`, `agro_normalizar_nombre_referencia(text)` y `agro_fijar_clave_referencia()`, todas en `public` y de `postgres`. Dependencias muestran `productos_referencia`, `alias_producto_referencia` y FK de referencias a categorías. | Conservar firmas, dueños, FK y rutas de búsqueda/administración. Las dos tablas aparecen como dependientes y quedan fuera de la lista explícita de relaciones objetivo. La ACL por objeto de QA.1 puede abreviar firmas largas. La sección de rutinas tiene firma completa y sirve para la comparación. Verificar los grants exactos por OID completo. |

**Privilegios.** En la captura, `anon` y `authenticated` tienen concesiones directas de `TRUNCATE` sobre 15 relaciones públicas inspeccionadas. Incluyen productos, usuarios, pedidos, detalles, chat, mensajes, solicitudes, historial de fases, fases y ubicaciones. RLS está activa en esas tablas y no gobierna `TRUNCATE`. La evidencia es de privilegios SQL, sin inferir una ruta concreta por PostgREST. `authenticated` carece de UPDATE de tabla sobre `productos` y `usuarios`, pero sí tiene UPDATE de columna en cantidad, unidad y tipo propio, sujeto a las políticas aplicables. `anon` tiene UPDATE de tabla sobre `usuarios`, mientras la política de UPDATE registrada aplica a `authenticated`. Los roles cliente carecen de UPDATE directo de fase. Las ACL predeterminadas de `postgres` y `supabase_admin` en `public` conceden permisos amplios de tabla/secuencia y EXECUTE a roles API. [RLS de PostgreSQL](https://www.postgresql.org/docs/17/ddl-rowsecurity.html) · [Matriz de riesgos](matriz_riesgos_despliegue_qa.md)

**Precondiciones de B1.** El CHECK positivo validado `productos_cantidad_disponible_positiva` existe con huella `b8b4a2dae63eccd4986863b1934d9b05`. Los UUID y tipos de producto/usuario, la columna de cantidad `numeric(10,2) NOT NULL`, `unidad_medida text` anulable, la FK de fase y el contexto de solicitud coinciden con los requisitos estructurales de la base. El ejecutor tiene USAGE en `agro_direct_sale_private`, SELECT acotado sobre fase, historial y usuarios, UPDATE de saldo/fase/visibilidad/precio de producto e INSERT de columnas de historial. Tiene `BYPASSRLS=false` y no aparecen rutas de clientes hacia él. El rol `postgres` figura como miembro sin SET ni herencia. El trigger invocador de cambio de fase espera que el UPDATE real se ejecute desde la RPC definidora del ejecutor. Confirmar que el instalador puede crear el auxiliar y concederle EXECUTE con los permisos que ya tiene.

**Interacción de triggers.** B1 preserva `agro_impedir_venta_organica`, `productos_proteger_eliminacion`, `productos_set_updated_at` y `productos_record_initial_phase`. En INSERT los dos AFTER nuevos se ordenan antes del registro inicial y, en UPDATE de fase, `agro_inventario_cambio_fase` va antes de `agro_inventario_proteger_saldo` para conciliar el libro. Para solicitudes se añade una validación BEFORE INSERT con `FOR SHARE` y se conserva el AFTER INSERT de notificación. La validación nueva exige publicación visible y saldo positivo incluso con corte vacío. Para altas, el trigger de saldo mantiene cantidad inicial positiva. Confirmar en PostgreSQL nativo el orden, los efectos del historial y las notificaciones simuladas, los PATCH del cliente legado y el borrado con la futura FK del libro. [Orden de triggers en PostgreSQL](https://www.postgresql.org/docs/17/sql-createtrigger.html) · [Base B1](../supabase/migrations/20261204000000_base_inventario.sql)

## Ejecución manual en Supabase SQL Editor

1. Abrir el proyecto compartido autorizado y una consulta nueva con la sesión habitual de inspección. Confirmar proyecto y rol antes de pegar el archivo. Mantener una ejecución por sesión y evitar ventanas de cambios de esquema del equipo.
2. Pegar y ejecutar **el archivo completo**, desde `BEGIN ISOLATION LEVEL REPEATABLE READ READ ONLY` hasta `ROLLBACK`. El script impone un límite local de espera de bloqueo de tres segundos. El bloque anónimo solo recopila versiones numéricas si puede leer el registro de infraestructura. El SELECT usa los catálogos y conserva el resultado del bloque en un ajuste local de transacción. [Consulta QA.1](inspeccion_pre_despliegue_qa_01.sql)
3. Verificar que la ejecución termine, incluido `ROLLBACK`. Exportar la única celda `inspeccion_pre_despliegue_qa_01` como JSON o desde el CSV del resultado, según lo que ofrezca el editor. Comprobar que el archivo se puede parsear, `entorno.solo_lectura = on`, `entorno.aislamiento = repeatable read` y que `metadatos` contiene todas las secciones, incluidas las que están vacías. Si la interfaz solo muestra el estado de la última sentencia y oculta la celda, usar un cliente autorizado que conserve todos los resultados de la misma ejecución. Conservar el `ROLLBACK` dentro del lote.
4. Si hay error, timeout o salida truncada, guardar SQLSTATE, etapa y marca de tiempo. Confirmar el cierre de la transacción antes de reintentar. En `historial_migraciones`, `ausente_o_estructura_no_prevista`, `sin_acceso` y `omitido` son cobertura pendiente. Conservar el JSON estructural y cotejar el historial por el canal autorizado del proyecto, sin crear, completar ni reparar registros durante QA.1.
5. Guardar el resultado en la ubicación autorizada por el equipo con fecha, entorno y versión del archivo. Compararlo con las capturas anteriores y con los nueve archivos locales por versión y huella. Una versión registrada requiere comparar los objetos actuales con el efecto esperado. La ausencia de una versión tampoco demuestra ausencia de DDL aplicado manualmente. [Registro de migraciones de Supabase](https://supabase.com/docs/guides/deployment/database-migrations)

La consulta devuelve metadatos de columnas, claves y CHECK con huellas, índices, propietarios, RLS, políticas, triggers, reglas, funciones con firmas y accesos, Realtime y dependencias, incluidas vistas dependientes. No selecciona filas de negocio ni ejecuta rutinas comerciales. Conserva nombres y firmas de objetos, indicadores y huellas. Las expresiones arbitrarias, cuerpos, argumentos de triggers, sentencias del registro y configuración sensible quedan fuera de la exportación. En privilegios, cruzar esquema con objeto y columna. Las ACL efectivas incluyen acceso heredado inmediato. `alcance_roles` y `membresias_directas` permiten comprobar separadamente roles asumibles y permisos delegables. Corroborar RLS y PostgREST después con JWT reales de QA. [Funciones de información de PostgreSQL](https://www.postgresql.org/docs/17/functions-info.html)

## Pago y precio de pedidos

**Medio de pago.** QA.1 confirma `integer` anulable, sin default, con FK validada a `metodos_pago.id_metodo`. No hay CHECK de pago ni señales de obligatoriedad en políticas, reglas o rutinas inspeccionadas. Las menciones corresponden a la FK, los triggers internos de integridad referencial y los índices del catálogo o de la FK. `id_ubicacion_entrega` también es anulable y tiene FK a ubicaciones. La inspección no acredita ruta futura de escritura, SQL dinámico o validaciones de otro cliente. Para 04.2 se conserva la decisión de guardar pedidos sin un método obligatorio y se valida el flujo específico cuando exista.

Si la FK y la columna anulable son la única condición aplicable, el futuro flujo crea el pedido con `id_metodo_pago = NULL`, preserva la FK, el catálogo y las referencias históricas. Si existe una exigencia adicional, acotar una adaptación autorizada al flujo nuevo y validar lectores sin método y con método histórico. Conservar la referencia cuando esté presente y evitar identificadores de relleno. La confirmación y la reserva dependen del acuerdo aceptado, actor autorizado, stock libre y datos de entrega exigidos por la modalidad. Las partes acuerdan el pago en el chat o por fuera. El pedido conserva cantidad, precio unitario e importe comercial pactado. Quedan fuera pasarelas, integraciones bancarias, tarjetas, comprobantes de pago, verificación automática, estados financieros y reembolsos monetarios. Los recibos de operación de inventario y negociación sirven para recuperación idempotente.

**Precio congelado.** Sigue en `numeric(10,2) NOT NULL`. QA.1 no devuelve una dependencia catalogada directa sobre esa columna. La revisión de tipos fila, cuerpos, casts, lectores y agregados administrativos se reserva para 04.2, con preservación de los ocho dígitos enteros al considerar `numeric(12,4)`. Ni el cambio de escala ni el diseño de pedidos condicionan B/C. [Seguimiento de dependencias de PostgreSQL](https://www.postgresql.org/docs/17/ddl-depend.html)

## Inventario local y orden propuesto

El inventario contiene una migración administrativa, cuatro de inventario contando ventas externas, y cuatro de negociación y compra directa contando el endurecimiento final.

| Orden | Migración | Dependencia y puerta de seguridad |
| --- | --- | --- |
| A · separado | `20261203000000_proteger_rol_perfil.sql` | **Requiere revisión propia.** Altera `usuarios_update_self`, revoca UPDATE directo de tipo y crea `agro_cambiar_tipo_propio(text)`. Conciliar la RPC nueva de edición administrativa que ya existe, las rutas de alta, edición y selección de rol y el cliente anterior. A queda fuera del orden B/C. |
| B1 | `20261204000000_base_inventario.sql` | **Estructura de partida compatible; requiere cierre de exposición y ensayo.** Reemplaza CHECK, crea libro y corte, e instala guardias. Deja EXECUTE a productores autenticados mediante las firmas públicas. Para piloto cerrado, ajustar el lote autorizado para que las escrituras queden cerradas en el servidor antes del COMMIT. |
| B2 | `20261204000001_historial_inventario.sql` | **Compatible condicionado a B1.** Lectura paginada propia. Ejecutar con el mismo dueño del libro y comprobar filtros, cursor, ACL directas y roles alcanzables. |
| B3 | `20261204000002_recibo_inventario.sql` | **Compatible condicionado a B1 y al mismo dueño.** Consulta de recibo. Verificar identidad, visibilidad del UUID propio y ausencia de efectos secundarios. Aplicar después de B2 en el orden acordado. |
| C1 | `20261205000000_negociacion_comercial.sql` | Las firmas de Auth, chat y rol requeridas están presentes. C1 crea propuestas y eventos, y abre firmas iniciales dentro del lote. |
| C2 | `20261205000001_ventas_externas.sql` | Requiere B1–B3. Amplía tipos de movimiento, crea registro/corrección/recibo y V2, y reemplaza el cuerpo de V1. Requiere ensayo de compatibilidad y cierre explícito de registro y corrección. |
| C3 | `20261205000002_compra_directa.sql` | Requiere C1. Añade origen, adapta escritor privado y crea la firma legada de compra directa. |
| C4 | `20261205000003_negociacion_condiciones.sql` | Requiere C1 y C3. Crea escritor V2 con control de contexto y EXECUTE para `authenticated`. |
| C5 | `20261206000000_endurecer_firmas_comerciales.sql` | Requiere C1, C3 y C4. Añade recibo y retira seis firmas legadas. Conserva EXECUTE cliente sobre V2. **C completo requiere una sola transacción y cierre final del escritor V2 y de las escrituras de C2 para piloto.** |

El archivo rastreado `20261201000000_seguridad_tipos_usuario.sql` es antecedente de A. QA.1 muestra el efecto esperado en roles cliente sobre `tipos_usuario`, aunque falta su versión exacta en el registro. El diff local únicamente incluye paréntesis alrededor de `CASE … END` en la comparación `IS DISTINCT FROM` de la comprobación de conservación de permisos internos. Las ramas del CASE y los GRANT/REVOKE no cambian. Conservar el diff y la evidencia de instalación manual. La ausencia del prefijo en el registro requiere conciliación de procedencia, no una nueva ejecución automática.

### Escritores cerrados durante el piloto

1. **Preparar el caso sin escrituras.** B1 deja el corte vacío y sus movimientos requieren que el producto ya tenga apertura. Esa condición evita una primera escritura, pero deja las RPC invocables y una futura apertura habilitaría a todo productor autorizado. Para el primer COMMIT del piloto, exigir un lote aprobado que mantenga sin EXECUTE cliente `agro_registrar_entrada_inventario`, `agro_ajustar_inventario_libre` y `agro_registrar_perdida_inventario`, con apertura de mantenimiento cerrada a clientes y corte vacío. Mantener las lecturas autenticadas acotadas por titular y verificar que el historial y los recibos no hagan mutaciones.
2. **Cerrar también C.** Dentro de la única transacción C1 → C2 → C3 → C4 → C5, aplicar después de los controles internos y antes del COMMIT un cierre aprobado de EXECUTE cliente para `agro_operar_negociacion_v2`, `agro_registrar_venta_externa` y `agro_corregir_venta_externa`. C5 retira las firmas legadas y valida ACL intermedias. El estado final cerrado debe comprobarse de nuevo. Cubrir PUBLIC, grants directos, predeterminados, heredados o alcanzables por SET ROLE. Conservar las firmas y escrituras preexistentes de otros módulos. Una bandera desactivada solo controla Flutter. En C, una negociación puede operar sobre un producto elegible sin libro abierto.
3. **Separar corrección de ACL preexistentes.** Acordar con propietarios un parche futuro acotado y ensayado para quitar `TRUNCATE` de roles cliente en las relaciones afectadas, sin revocaciones globales. Cerrar los caminos de escritura de cantidad y unidad en los productos incorporados mediante la guardia y pruebas de consumidores. El retiro general de UPDATE afecta productos no incorporados y APK anteriores. La protección de `id_tipo_usuario` corresponde a A y a la coordinación con los APK del equipo. Conservar las transiciones del ejecutor, el propio perfil, la creación y edición de producto, chat, notificaciones y administración.
4. **Piloto de escritura posterior.** Las cuentas normales comparten `authenticated`. Conceder EXECUTE a ese rol no aislaría cuentas. Para un piloto posterior con escrituras, exigir una autorización por identidad y producto del lado servidor para todas las rutas nuevas, o un rol de prueba independiente con acceso delimitado y probado. Sin esa autorización, las pruebas de escritura quedan en PostgreSQL nativo local. No incorporar productos reales ni activar el corte.

### Verificaciones adicionales de solo lectura

El siguiente paso es ejecutar manualmente las dos consultas de metadatos. Conservar el estado QA.1 y volver a inspeccionarlo solo si hay deriva o al preparar la ventana. Estas consultas no ejecutan funciones comerciales ni devuelven cuerpos, expresiones de rutinas, filas de negocio o sentencias del historial.

**H1 · Identidad de las cinco versiones remotas sin homónimo.** Si hay nombre o sentencias en el registro, guardar el nombre y huella, y pedir al propietario el artefacto autorizado correspondiente. La huella de la matriz JSON de sentencias sirve para cotejar ese mismo formato, no para comparar directamente con el SHA de un archivo. Una versión sin nombre o definición requiere evidencia de la persona que la aplicó.

```sql
BEGIN ISOLATION LEVEL REPEATABLE READ READ ONLY;
SET LOCAL search_path = pg_catalog, pg_temp;
SELECT m.version, to_jsonb(m)->>'name' AS nombre,
       md5(NULLIF(to_jsonb(m)->'statements', 'null'::jsonb)::text) AS md5_sentencias_json
FROM ONLY supabase_migrations.schema_migrations AS m
WHERE m.version IN ('20261204182954','20261205223622','20261206221926',
                    '20261206221936','20261206221939')
ORDER BY m.version;
ROLLBACK;
```

**H2 · Dependencias y capacidad del instalador.** Ejecutar con el rol previsto para la instalación. El JSON concentra colisiones por nombre y todas sus sobrecargas, huellas de cuerpo LF para comparar con SQL local, permisos por firma completa, propiedades de tablas de referencia no inventariadas y event triggers que podrían dispararse al cambiar el esquema. Revisar las definiciones con el propietario solo si las huellas o precondiciones difieren. El bloque también comprueba nombres de fase y un recuento de saldos fuera del nuevo rango, sin exportar filas de usuarios o productos.

```sql
BEGIN ISOLATION LEVEL REPEATABLE READ READ ONLY;
SET LOCAL search_path = pg_catalog, pg_temp;
WITH rutinas AS (
  SELECT p.oid, n.nspname AS esquema, p.proname, p.proowner, p.prosecdef,
         md5(pg_get_functiondef(p.oid)) AS md5_definicion,
         md5(replace(p.prosrc, E'\r\n', E'\n')) AS md5_cuerpo_lf
  FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
  WHERE p.prokind IN ('f','p')
    AND n.nspname IN ('public','private','agro_direct_sale_private','auth')
    AND (p.proname ~ '^agro_(inventario_|negociacion_|venta_externa_|pasar_a_|admin_)'
      OR p.proname IN (
        'agro_consultar_inventario', 'agro_registrar_entrada_inventario',
        'agro_ajustar_inventario_libre','agro_registrar_perdida_inventario',
        'agro_listar_movimientos_inventario','agro_listar_movimientos_inventario_v2',
        'agro_verificar_movimiento_inventario','agro_registrar_venta_externa',
        'agro_corregir_venta_externa','agro_consultar_venta_externa','agro_verificar_venta_externa',
        'agro_crear_negociacion','agro_crear_contraoferta','agro_aceptar_propuesta',
        'agro_rechazar_propuesta','agro_cancelar_negociacion','agro_consultar_negociacion',
        'agro_listar_negociaciones_chat','agro_solicitar_compra_directa',
        'agro_operar_negociacion_v2','agro_consultar_recibo_comercial','agro_cambiar_tipo_propio',
        'agro_buscar_productos_referencia','agro_fijar_clave_referencia',
        'agro_normalizar_nombre_referencia','record_initial_product_phase','can_access_chat',
        'has_role','jwt_user_id','agro_producto_delete_estado','agro_eliminar_producto_definitivo',
        'respond_to_contact_request','notify_contact_request','agro_impedir_venta_organica',
        'proteger_eliminacion_producto','set_updated_at','uid'))
), referencias AS (
  SELECT x.nombre, c.oid, c.relowner, c.relrowsecurity, c.relforcerowsecurity
  FROM (VALUES ('public.productos_referencia'), ('public.alias_producto_referencia'))
    AS x(nombre)
  LEFT JOIN pg_class c ON c.oid = to_regclass(x.nombre)
), fases AS (
  SELECT x.nombre, count(f.id_fase) AS coincidencias
  FROM (VALUES ('preventa'), ('venta directa'), ('canales alternativos'),
               ('aprovechamiento orgánico')) AS x(nombre)
  LEFT JOIN public.fases_comercializacion f ON lower(btrim(f.nombre_fase)) = x.nombre
  GROUP BY x.nombre
)
SELECT jsonb_build_object(
  'instalador', current_user, 'rol_de_sesion', session_user,
  'crea_public', has_schema_privilege(current_user, 'public', 'CREATE'),
  'crea_private', has_schema_privilege(current_user, 'private', 'CREATE'),
  'crea_esquema_ejecutor', has_schema_privilege(current_user, 'agro_direct_sale_private', 'CREATE'),
  'invocacion_ejecutor', (SELECT jsonb_agg(jsonb_build_object(
      'rol', r.rolname, 'set', pg_has_role(r.oid, e.oid, 'SET'),
      'hereda', pg_has_role(r.oid, e.oid, 'USAGE')) ORDER BY r.rolname)
    FROM pg_roles r CROSS JOIN pg_roles e
    WHERE e.rolname = 'agro_direct_sale_executor'
      AND r.rolname IN ('anon','authenticated','service_role',current_user)),
  'rutinas', COALESCE((SELECT jsonb_agg(jsonb_build_object(
      'firma', r.oid::regprocedure::text, 'propietario', pg_get_userbyid(r.proowner),
      'definer', r.prosecdef, 'md5_definicion', r.md5_definicion, 'md5_cuerpo_lf', r.md5_cuerpo_lf,
      'anon', has_function_privilege('anon', r.oid, 'EXECUTE'),
      'authenticated', has_function_privilege('authenticated', r.oid, 'EXECUTE'),
      'service_role', has_function_privilege('service_role', r.oid, 'EXECUTE'))
      ORDER BY r.oid::regprocedure::text) FROM rutinas r), '[]'::jsonb),
  'referencias', (SELECT jsonb_agg(jsonb_build_object('tabla', r.nombre,
      'existe', r.oid IS NOT NULL, 'propietario', pg_get_userbyid(r.relowner),
      'rls', r.relrowsecurity, 'rls_forzada', r.relforcerowsecurity,
      'anon_truncate', has_table_privilege('anon', r.oid, 'TRUNCATE'),
      'authenticated_truncate', has_table_privilege('authenticated', r.oid, 'TRUNCATE'),
      'politicas', (SELECT count(*) FROM pg_policy p WHERE p.polrelid = r.oid),
      'triggers', (SELECT count(*) FROM pg_trigger t WHERE t.tgrelid = r.oid AND NOT t.tgisinternal))
      ORDER BY r.nombre) FROM referencias r),
  'event_triggers', COALESCE((SELECT jsonb_agg(jsonb_build_object(
      'nombre', e.evtname, 'evento', e.evtevent, 'habilitado', e.evtenabled,
      'rutina', e.evtfoid::regprocedure::text, 'tags', e.evttags) ORDER BY e.evtname)
    FROM pg_event_trigger e), '[]'::jsonb),
  'fases', (SELECT jsonb_object_agg(nombre, coincidencias) FROM fases),
  'saldos_fuera_de_rango_b1', (SELECT count(*) FROM public.productos
    WHERE cantidad_disponible IS NULL OR cantidad_disponible NOT BETWEEN 0 AND 99999999.99)
) AS verificacion_previa_qa_02;
ROLLBACK;
```

Cada nombre de fase requerido debe producir una coincidencia y `saldos_fuera_de_rango_b1` debe devolver cero. El agregado incluye valores especiales como `NaN`, que el nombre del CHECK positivo por sí solo no descarta. Antes de una incorporación posterior, obtener un recuento agregado por fase de unidades nulas, unidades no canónicas y cantidades fraccionarias con unidad entera. En A, verificar por separado los roles de referencia y las políticas y rutinas de alta/perfil contra los artefactos de sus responsables. Las consultas adicionales sobre pago, escala monetaria o datos de pedidos quedan para la etapa que implemente esas operaciones.

## Puertas para una ventana futura

1. **Repositorio y entorno.** Conciliar el historial y el catálogo, el requisito de base de cada bloque y las huellas de los archivos. Revisar consumidores de los APK de cada integrante, tablas expuestas, activación de banderas, roles, propietarios, dependencias con efectos externos y cambios simultáneos. Si un APK usa el PATCH directo de `id_tipo_usuario` o lo incluye en un PATCH mixto, coordinar su sustitución o posponer A. Las ramas Git son referencias para auditoría. Confirmar qué APK está en uso con el equipo.
2. **Ensayo y respaldo.** Reutilizar el entorno compartido para inspección y reservar las escrituras para una decisión posterior. Ensayar en PostgreSQL nativo local con el DDL equivalente, roles y datos sintéticos, sin Docker. Confirmar respaldo autorizado, hora del punto de recuperación, esquema, definiciones, privilegios e historial. Acordar responsables, ventana, límites de espera y prueba de restauración. Los respaldos de base tienen alcance distinto del respaldo de objetos Storage. [Respaldos de Supabase](https://supabase.com/docs/guides/platform/backups)
3. **Instalación posterior y autorizada.** A tiene una decisión independiente. Para inventario, ejecutar B1 con el cierre de escritores en la misma transacción, luego B2 → B3, con captura y regresión de cliente al terminar cada paso. Después, C1 → C2 → C3 → C4 → C5 más el cierre final aprobado dentro de una única transacción y con un mecanismo ensayado que mantenga reconciliadas las cinco versiones. Los COMMIT individuales de los archivos no sirven para ese lote. Si el mecanismo no acredita atomicidad de la exposición y trazabilidad del historial, detener el bloque. Conservar las definiciones y hashes de los archivos originales y el identificador del lote aprobado.
4. **Comprobación posterior.** Tomar otra captura QA.1 desde una sesión nueva. Comprobar firma y caché PostgREST, JWT de cuentas sintéticas por rol, clientes Android de referencia y restricciones del libro. Probar concurrencia con conexiones independientes, recuperación por UUID, aislamiento, paginación, chat, cambios de fase y compatibilidad V1/V2. Mantener las activaciones separadas y posteriores a QA. Pedidos y reservas siguen en diseño.
5. **Parada y recuperación.** Detener ante deriva de esquema, fallo parcial, permisos indebidos, efecto externo no previsto, bloqueo sobre el umbral acordado, diferencia de saldos o regresión en otros módulos. Antes del commit, confirmar rollback y tomar foto de control desde otra sesión. Después del commit, congelar escritores afectados y priorizar una corrección transaccional hacia adelante que preserve seguridad e historial. Un ROLLBACK posterior no deshace commits previos, secuencias consumidas ni acciones externas ya efectuadas. Una restauración compartida requiere acuerdo de impacto sobre todos los módulos. [Matriz de riesgos](matriz_riesgos_despliegue_qa.md)

## Validación de la inspección

La consulta completa pasó en PGlite con PostgreSQL **17.5**, en una base efímera y con metadatos sintéticos. Se comprobó una celda JSON, el cierre de la transacción y tres casos de historial (ausente, disponible y sin permiso). El esquema sintético confirmó la detección de FK, CHECK, política y trigger de pago en una columna anulable, dependencia de precio con vistas transitivas, índice parcial, ACL heredada sin SET ROLE y metadatos de una publicación. La salida no incluyó cuerpo de la rutina ni sentencias del historial.

En QA.2 se contrastaron catálogos, huellas, archivos y permisos exportados. H1 y H2 se ejecutaron en PGlite con datos sintéticos, incluido un saldo `NaN`, una firma larga y una tabla de referencia ausente. Se verificó el cierre de las transacciones y que la salida carece de sentencias o cuerpos. Los escenarios de concurrencia están preparados para PostgreSQL nativo 17 en Windows, con conexiones independientes y roles equivalentes. No se encontró `psql` ni `postgres` en PATH. La instalación permanece sin ensayar. Supabase sigue siendo necesario para comprobar JWT, gateway PostgREST, entrega Realtime e historial del mecanismo final. La incidencia de Firebase Messaging conserva su seguimiento de Android separado. [Matriz de riesgos y ensayos](matriz_riesgos_despliegue_qa.md)
