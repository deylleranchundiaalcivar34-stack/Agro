# Integración real de Reportes y análisis del productor

Proyecto verificado: **Agro**, referencia `tatxjpawpldvlfsxozxd`, coincidente con la configuración pública de Flutter. Integración autorizada después de `c808fff`. No se generó APK, instaló, hizo push ni activó PED-01.

## Cambios aplicados

| Archivo / función | Registro real | Alcance |
|---|---|---|
| `20261223000000_reportes_productor.sql` | `20261222203930` · `reportes_productor` | Una RPC de lectura agregada, sin cambios en tablas, RLS, productos, reservas o reglas comerciales. |
| `supabase/functions/agro-assistant/` | **v10**, `ACTIVE`, `verify_jwt=true` | Añade `producer_analytics`; conserva las operaciones anteriores y sus archivos. |

Había 77 migraciones; solo se añadió Reportes. Inventario/HAB-03.1, NEG-01, contratos de pedidos/reservas de lectura, recorridos/visitas, cuotas y las etapas de Preventa/plazos/alertas ya estaban instalados. No se ejecutaron migraciones históricas ni la migración pendiente de aceptación/reserva atómica PED-01.

El número de la migración remota difiere del archivo local porque lo asignó la herramienta de despliegue. No renombrar ni reaplicar a ciegas el archivo local en un futuro despliegue masivo: conciliar primero ese registro.

## Compatibilidad y protección de datos

- Se contrastaron tablas, columnas, tipos y helpers con el esquema real, y se ejecutó la consulta agregada antes de instalar la RPC. La lectura directa de movimientos como `authenticated` fue rechazada, como corresponde; no se concedió acceso a esa tabla.
- El rol se verifica contra el perfil persistido mediante `private.has_role`, no con metadatos editables. El titular sale de `auth.uid()` y la RPC no acepta un ID de productor.
- RPC propiedad de `postgres`, `search_path` vacío. `EXECUTE` concedido a `authenticated`; revocado para público, `anon` y `service_role`. Comprador/administrador autenticados también son rechazados por la comprobación interna.
- Las tablas del chequeo de seguridad conservan RLS. No se relajaron políticas ni se cambiaron permisos de tablas.
- Las huellas de todos los productos y sus plazos permanecieron iguales antes/después. Se conservaron los conteos: 36 movimientos, 7 pedidos, 7 reservas, 15 recorridos y 4 solicitudes de visita. Los triggers PED-01 existentes no cambiaron y su migración de activación continúa ausente.
- La revisión de asesores mantiene las categorías previas. La advertencia `authenticated_security_definer_function_executable` pasa de 77 a 78 por esta RPC intencional de lectura privilegiada; no desaparece. Se revisaron sus guardas de rol/titular y aislamiento real. Los otros avisos —49 tablas internas con RLS sin políticas y protección de contraseñas filtradas— no cambiaron ni se abordaron fuera del alcance.

## Verificaciones SQL reales

Se usaron transacciones de lectura revertidas y contextos `authenticated` controlados para los cuatro productores existentes, sin insertar ni modificar datos comerciales:

- Períodos de 7, 30 y 90 días: identidad del titular, productos exclusivamente propios y comparación de publicaciones/solicitudes/pedidos entregados/recorridos finalizados con consultas independientes.
- Montos USD sin duplicar pedidos por sus líneas, solicitudes de visita y saldos comparados con el resumen canónico HAB-03.1 para los cuatro productores.
- Umbrales 20/50%: clasificación monotónica y saldos preservados. Nulos no convertidos en stock agotado; físico igual a disponible más reservado cuando ambos están verificados.
- Rechazo de comprador, administrador y anónimo; rechazo de cinco casos de filtros inválidos: fecha nula, inversión, futuro, más de 366 días y umbral fuera de rango.
- Rango personalizado de 19 días, período sin actividad de enero de 2000 y resultado independiente de la zona horaria de conexión, comparando con Asia/Kathmandu.

Esto valida registros actuales y los escenarios descritos. No se fabricaron ventas, agotamientos ni visitas realizadas para producir indicadores que no existen en los datos.

## HTTPS y Gemini reales

Se autenticaron las cuentas de prueba autorizadas de productor, comprador y administrador; contraseñas y tokens no se guardaron en el repositorio ni en las evidencias. No se cerró la sesión del teléfono.

- Productor: RPC HTTP **200**, identidad y productos propios contrastados por REST. Un argumento adicional de productor ajeno no permite seleccionar otra cuenta.
- Comprador y administrador: RPC HTTP **403** y análisis HTTP **403**, incluso enviando el rol productor desde Flutter.
- Sin sesión: RPC y Edge Function HTTP **401**.
- `producer_analytics`: HTTP **200**, con **dos recomendaciones reales de Gemini**. Las cifras falsas enviadas desde el cliente no se utilizaron.
- Se revisó la lista blanca usando el snapshot real y se verificó el payload con los tests de transporte: únicamente período, umbral, 16 conteos y opciones justificadas. No incluye IDs, nombres de productos, compradores, mensajes, coordenadas ni pedidos individuales. Esto se acredita por el código desplegado y pruebas del transporte; no se afirma haber capturado tráfico interno de Google.
- Se mantienen la cuota existente por usuario compartida con reconocimiento y el presupuesto global, `store:false`, JWT y selección de hasta tres claves permitidas. No se agotaron deliberadamente cuotas de producción para probar límites.
- Antes del despliegue los siete archivos de v9 coincidían con el código base; después los ocho archivos de v10 coincidieron con los locales. Solo se añadió la operación y su módulo. Las otras cuatro Edge Functions conservaron versión y huella.

En la consulta de 30 días, el productor de prueba tenía 2 publicaciones visibles, 3 solicitudes comerciales, 2 solicitudes de visita aceptadas, un inventario sin verificar y ningún pedido de venta en la cohorte. El saldo de Mora coincidió con el resumen canónico; Preventa mantuvo sus cantidades comerciales como nulas. Son resultados observados, no cifras de demostración inventadas.

## Pruebas y exportación

- **31 pruebas Flutter aprobadas:** las 30 focalizadas existentes más una exportación usando el snapshot real autorizado. Se generaron CSV y Excel válidos, con período/umbral, sin IDs ni coordenadas. No se comprobó todavía el diálogo nativo de guardado Android.
- **31 pruebas Node aprobadas:** nueva operación, privacidad, cuotas, fallos y regresiones de las operaciones anteriores del asistente. Las pruebas del proveedor simuladas se distinguen de la petición Gemini real anterior.
- No hizo falta corregir código Flutter, SQL o TypeScript. Solo se actualizó documentación para reflejar el estado real.

Evidencias auxiliares ignoradas por Git en `.dart_tool/`: respaldo v9, preflight, validaciones SQL de lectura, snapshot y recomendaciones reales, exportaciones y registros `reports_deploy_*`. No contienen contraseñas ni tokens. No se publican datos de cuentas como parte de este commit.

## Pendiente en Android y límites

La APK instalada anteriormente no incorpora la interfaz añadida en `c808fff`. Hará falta una futura compilación/instalación autorizada para revisar menú, filtros, gráficos, navegación, recomendaciones y guardado nativo con este backend. No se compiló ni instaló durante esta tarea.

Se conservan los límites documentados: los saldos son actuales; los pedidos usan cohortes y estados actuales; solicitudes y aceptaciones no son ventas/visitas realizadas. Sin datos de ganancias, pagos, demanda futura o actividad regional suficiente, no se ofrecen esas métricas. Las vinculaciones por recorrido son incorporaciones explícitas, no inferencias por ubicación.
