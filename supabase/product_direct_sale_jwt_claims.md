# Parche incremental: identidad JWT sin acceso al esquema auth

Estado: SQL preparado para revisión; no ejecutado. Según el diagnóstico del
proyecto, la RPC ya está instalada y falla con 42501 por falta de acceso a auth.
No volver a ejecutar la migración inicial 20261106_product_direct_sale.sql.

El SQL completo está en
[20261107_product_direct_sale_jwt_claims.sql](migrations/20261107_product_direct_sale_jwt_claims.sql).

## Identidad y permisos

El helper agro_direct_sale_private.jwt_user_id() es STABLE, SECURITY INVOKER y
fija search_path vacío. Lee exclusivamente
current_setting('request.jwt.claims', true), extrae sub y lo convierte a UUID.
Devuelve NULL si faltan claims, están vacíos, no son un objeto JSON, sub no es una
cadena, está vacío o no es un UUID. También captura JSON inválido de tipo 22P02.
La RPC rechaza NULL con 42501 antes de leer o escribir productos.

PostgREST establece los claims de transacción después de autenticar el JWT. El
helper no valida firmas y no debe usarse como sustituto de la autenticación del
gateway. No exponer por API una función que permita establecer arbitrariamente
request.jwt.claims. Un administrador con conexión SQL puede simular claims;
eso no es una prueba de autenticación por API.

No se añade un UUID de usuario al payload Flutter. La firma y el JSON de respuesta
de agro_pasar_a_venta_directa permanecen iguales, al igual que su dueño dedicado,
SECURITY DEFINER, RLS y validación explícita del productor propietario tras
bloquear el producto. Fase, cantidad, precio e historial siguen siendo atómicos.
No cambia la validación de unidades ni los permisos de edición de clientes.

Solo el dueño dedicado recibe USAGE del esquema privado y EXECUTE del helper.
El propietario postgres conserva los derechos inherentes de administración,
pero el helper INVOKER no ejecuta con los privilegios de postgres. Se retiran
ACL ajenas procedentes de defaults; anon y authenticated no pueden usar el helper
directamente. El esquema privado debe permanecer fuera de los esquemas expuestos
por PostgREST. El parche no cambia la configuración de esquemas expuestos.

La RPC conserva EXECUTE para authenticated como rol cliente y para su dueño.
No se concede ni se revoca ningún privilegio sobre el esquema auth.

## Capacidad necesaria para instalar

Ejecutar como postgres, con permiso de crear el esquema privado y ser dueño de
las tablas cuyas políticas se alteran. CREATE OR REPLACE exige actuar como dueño
de la función y disponer de CREATE en su esquema.

Esta revisión requiere PostgreSQL 16+. El script comprueba SET de session_user,
no solo MEMBER ni los permisos de current_user. También comprueba que la sesión
pueda volver al rol postgres. MEMBER=true con SET=false ya no salta el preflight.

Antes de cualquier cambio de RPC o políticas, guarda todas las concesiones
directas del rol dedicado a session_user, con su otorgante y opciones ADMIN,
INHERIT y SET. Si falta SET, busca un otorgante con ADMIN OPTION cuyos privilegios
estén disponibles al administrador actual, o el superusuario bootstrap si este
ejecuta como superusuario. CREATEROLE por sí solo no basta.

Con GRANTED BY explícito, modifica solo SET de una concesión del otorgante
elegido. Si no existe esa concesión, añade una separada con ADMIN=false,
INHERIT=false y SET=true; no sobrescribe la concesión original de otro otorgante,
incluida la automática del superusuario bootstrap. Si no puede hacerlo, aborta
antes de alterar la RPC o políticas y enumera en HINT los administradores del rol
con ADMIN OPTION y los superusuarios visibles que pueden intervenir.

Revalida SET antes de SET LOCAL ROLE, reemplaza la RPC como su dueño y vuelve a
postgres. Retira únicamente CREATE temporal si lo añadió; restaura el SET original
de la concesión modificada o revoca solo la concesión nueva por su otorgante con
RESTRICT, sin CASCADE. Antes de COMMIT compara todas las concesiones directas y
las tres opciones contra la instantánea original, y también el SET efectivo de
session_user. Cualquier diferencia revierte toda la migración. No deja una
membresía ampliada después de una instalación correcta. CREATE preexistente se
conserva; revisar ese permiso por separado si sobra.

Consultas previas de solo lectura:

```sql
SELECT current_user, session_user, current_setting('server_version_num');
SELECT pg_get_userbyid(proowner) AS propietario, prosecdef, proconfig
FROM pg_proc
WHERE oid = 'public.agro_pasar_a_venta_directa(text,numeric,numeric,text,bigint,boolean)'::regprocedure;
SELECT pg_has_role('postgres', 'agro_direct_sale_executor', 'MEMBER') AS miembro,
       has_schema_privilege('agro_direct_sale_executor', 'public', 'CREATE') AS puede_crear;
SELECT pg_has_role(session_user, 'agro_direct_sale_executor', 'MEMBER') AS miembro_sesion,
       pg_has_role(session_user, 'agro_direct_sale_executor', 'SET') AS puede_asumir;
SELECT miembro.rolname AS miembro, padre.rolname AS rol, m.admin_option,
       m.inherit_option, m.set_option, otorgante.rolname AS otorgante
FROM pg_auth_members m
JOIN pg_roles miembro ON miembro.oid = m.member
JOIN pg_roles padre ON padre.oid = m.roleid
JOIN pg_roles otorgante ON otorgante.oid = m.grantor
WHERE padre.rolname = 'agro_direct_sale_executor';
```

## Políticas y comprobaciones de cierre

Se alteran las siete políticas agro_rpc_* de productos, usuarios, tipos_usuario,
fases_comercializacion e historial_fases_producto. Las dos políticas USING true
se conservan; las otras sustituyen la identidad por el helper privado.

Antes de COMMIT, el script inspecciona todas las políticas aplicables al dueño
en esas cinco tablas, incluidas PUBLIC y roles heredados. Comprueba expresiones,
dependencias de funciones registradas en pg_depend y cuerpos de esas funciones
para detectar auth.uid(). También comprueba la definición final de la RPC y
que el helper/esquema no sean accesibles por anon ni authenticated.

Si una política compartida aún usa auth, aborta toda la instalación indicando
su nombre. No cambia automáticamente políticas de otros roles. Esa política
debe revisarse antes de instalar; corregir solo las siete conocidas no bastaría.
La comprobación no demuestra ausencia de SQL dinámico o llamadas PL/pgSQL
indirectas que PostgreSQL no registra como dependencias: inspeccionar helpers
adicionales y triggers si aparecen en las definiciones reales. set_updated_at y
el trigger inicial no se modifican.

## Prueba real por API, preparada y no ejecutada

Archivo: [tests/product_direct_sale_api.mjs](tests/product_direct_sale_api.mjs).
Requiere Node con fetch integrado, un JWT vigente de un productor y una preventa
propia de staging que pueda convertirse. No usar una publicación real ni una
service-role key para representar al productor. Ejecutar después de aprobar y
aplicar el parche en staging, no antes como prueba de su corrección.

El script valida la sesión con /auth/v1/user, lee el perfil producer y el producto
por REST, resuelve los IDs de fases y toma una instantánea del historial y las
fotos. Envía exactamente una llamada POST a /rest/v1/rpc/agro_pasar_a_venta_directa
con los seis parámetros existentes; no envía el UUID del usuario. Después
comprueba respuesta, datos guardados y exactamente un UUID nuevo en historial.
No repite automáticamente la escritura si se pierde la respuesta.

Preparar variables en una sesión PowerShell, sin guardar el JWT en un archivo:

```powershell
$env:SUPABASE_URL = 'https://PROYECTO_STAGING.supabase.co'
$env:SUPABASE_ANON_KEY = 'CLAVE_PUBLICA_DEL_PROYECTO_STAGING'
$env:AGRO_TEST_PRODUCT_ID = 'UUID_PREVENTA_PROPIA_DE_PRUEBA'
$env:AGRO_TEST_QUANTITY = '5'
$env:AGRO_TEST_PRICE = '3'
$agroJwt = Read-Host 'JWT vigente del productor de staging' -AsSecureString
$env:AGRO_PRODUCER_ACCESS_TOKEN = [System.Net.NetworkCredential]::new('', $agroJwt).Password
try {
  node supabase/tests/product_direct_sale_api.mjs --execute-transition
} finally {
  Remove-Item Env:AGRO_PRODUCER_ACCESS_TOKEN -ErrorAction SilentlyContinue
}
```

Sin --execute-transition el script solo imprime ayuda y no hace solicitudes.
Con esa opción la prueba modifica una preventa y registra su historial. Si falla
después del POST, revisar ambos antes de reintentar; no hay rollback HTTP.

## Pruebas todavía pendientes

- Aplicación del SQL en staging, ACL del helper, dueño y políticas efectivas.
- MEMBER=true/SET=false con ADMIN OPTION disponible: habilitación temporal y
  restauración exacta de las opciones y otorgantes originales, incluido el caso
  de una concesión automática bootstrap y otra temporal del administrador.
- SET=false sin otorgante autorizado: error previo a cualquier cambio de RPC o
  políticas, con administrador requerido en HINT. SET=true: no modificar membresías.
- Concesión existente del mismo otorgante: cambiar/restaurar solo SET; conservar
  ADMIN e INHERIT. Comparar la consulta de membresías antes y después por otorgante.
- Claims ausentes, vacíos, JSON no objeto, sub vacío/inválido: helper NULL y
  rechazo de sesión sin cambios. Simularlos solo en una prueba SQL controlada;
  un JWT inválido por API debe ser rechazado por el gateway antes de la RPC.
- Ejecución real del script con productor autenticado y captura del PASS sin JWT.
- Rechazo de otro productor, comprador y anónimo; bloqueo de accesos directos.
- Dos sesiones concurrentes, una sola transición/historial; rollback ante fallo
  de historial; creación de preventas y edición normal conservadas.

Referencias: [claims de transacción de PostgREST](https://docs.postgrest.org/en/v13/references/transactions.html),
[reemplazo y propiedad de funciones PostgreSQL](https://www.postgresql.org/docs/16/sql-createfunction.html).
