# Reportes y análisis del productor

Implementado localmente en `c808fff`. **Backend integrado y verificado posteriormente:** RPC aplicada y `agro-assistant` v10 activo con JWT. Véase [DESPLIEGUE_REPORTES_PRODUCTOR.md](DESPLIEGUE_REPORTES_PRODUCTOR.md) para resultados reales, versión remota y pendientes de Android. No se compiló, instaló ni hizo push durante esa integración. El panel administrativo se mantiene independiente.

## Auditoría de fuentes y definición de indicadores

| Fuente existente | Uso verificable | Límite que conserva el panel |
|---|---|---|
| `productos`, `fases_comercializacion` | Publicaciones creadas en el período; visibles y distribución por fase actuales. | Visible no equivale a stock vendible. Una fase actual no reconstruye toda su historia. No se cuentan productos borrados como si sus datos siguieran disponibles. |
| `agro_resumir_mis_publicaciones` (HAB-03.1), `movimientos_inventario` | Saldo disponible y reservas conciliados; físico = disponible + reservado. Conteo de movimientos registrados. | Un nulo queda «Sin verificar». No se suman kg, libras y unidades. Un movimiento puede ser ajuste, reserva o corrección, no necesariamente venta. |
| Movimiento `apertura` de cada producto, en su unidad | Umbral relativo: disponible positivo ≤ porcentaje del saldo de apertura. Agotado: disponible verificado igual a cero. | Inicialmente 20%; selector 10/20/30/50%. El servidor admite 5–50%. Es un criterio de revisión ajustable para esta consulta, no una reserva ni una configuración que modifique el producto. Sin apertura positiva no hay clasificación de stock bajo. Reabastecimientos posteriores no redefinen la referencia inicial. |
| `solicitudes_contacto` unidas a productos propios | Solicitudes creadas en el período, días de recepción y productos más solicitados. Tres o más solicitudes más saldo bajo/agotado forman una alerta descriptiva. | Son consultas, no compradores únicos ni ventas. La alerta no compara el número de solicitudes con kg ni predice demanda. |
| `private.negociaciones_comerciales` | Acuerdos creados en el período que están aceptados actualmente. | No se presenta la creación como fecha real de aceptación. No se suman acuerdos y pedidos como operaciones distintas vendidas. |
| `pedidos`, `detalles_pedido` propios | Estados confirmados, entregados y cancelados de la cohorte; vínculos a productos para actividad. | Cohorte por `confirmado_en`, o `fecha_pedido`/`created_at` históricos cuando existen. Sin fecha se excluye y se informa. «Entregado» es el estado actual de esa cohorte: no prueba entrega dentro del período. No incluye pedidos de compra del productor. |
| `monto_total` y `moneda` del pedido | Valor de pedidos comprometidos con USD explícito, excluyendo cancelados. Cada pedido se suma una sola vez, sin multiplicarlo por sus líneas. | No son ingresos cobrados ni ganancias. Se excluyen importes/monedas ausentes y se informa su número. No se presume moneda histórica ni se agregan ventas externas para evitar dobles conteos. |
| `recorrido_ejecuciones` | Finalizaciones reales por `fin_real_at` y estado `finalizada`. | Un plan guardado, una salida programada o una visita aceptada no se cuentan como recorridos realizados. |
| `solicitudes_visita`, `recorrido_paradas`, `recorridos` | Solicitudes recibidas en el período; aceptadas actualmente; incorporación actual por plantilla y etiquetas públicas. Horas reales de recepción. | No existe atribución verificable del origen de todas las solicitudes al recorrido público que se consultó. Solo se usa `id_solicitud_visita` explícito al incorporar; sin vínculo se informa aparte. No se atribuye por coordenadas. No se confunden aceptadas con realizadas. Etiquetas públicas iguales se agrupan. |
| Google Analytics del administrador | Se reutilizan únicamente componentes visuales, filtros y codificación de archivos. | La Data API existente es global y no prueba actividad comercial por productor. No se integra en este panel ni se envían identificadores para inventar una segmentación. |
| Open-Meteo y mapas existentes | Acceso desde el panel a Mis recorridos para consultar el clima verificado por parada. | No se infiere clima por una zona no consultada ni se reutiliza GPS privado. Sin agregados regionales autorizados se muestra «Información insuficiente». No se predicen ventas o conservación. |

Los períodos usan días de Ecuador continental (UTC−05:00), inicio inclusivo y fin exclusivo al día siguiente: 7/30/90 días y personalizado hasta 366 días. Las fechas históricas de pedidos requieren una zona explícita en su representación; si falta, se excluyen y se informa «sin fecha o zona verificable», en lugar de interpretarlas según la zona de la conexión. Los saldos y visibilidad son una fotografía a la hora de consulta, aunque se elija un período histórico. Se presentan juntos, con su alcance explícito, sin fabricar un inventario histórico. Preventa y Orgánico sin saldo comercial conciliado permanecen sin disponibilidad vendible verificada, no como stock agotado.

## Implementación

- Ruta raíz `/profile/reportes`, con fade global de 240 ms, movimiento reducido y un único `ProfileSubpage`. El acceso lateral aparece solo para el productor real; administrador en modo productor tampoco obtiene acceso a indicadores privados desde ese modo.
- MVVM en `lib/features/producer_reports/`: contrato de lectura, servicio con verificación de cuenta antes/después de respuestas y ViewModel que descarta respuestas antiguas al cambiar filtros. No se persisten indicadores en el dispositivo.
- Las listas existentes son paginadas o acotadas. Se agrega una RPC de lectura para obtener totales propios en una misma consulta; no se usa el tamaño de una página como total del negocio.
- Una pantalla con secciones Resumen, Inventario y Recorridos. Gráficos de barras seleccionables reutilizados de administración. Saldos paginados visualmente de cinco en cinco, dentro de una muestra de hasta 50 productos.
- Rankings de solicitudes: hasta 50 publicaciones con más solicitudes; movimientos: hasta 10 productos de todos los propios; recorridos/paradas: hasta 10 grupos. Los totales se calculan sobre todos los registros propios y no se extrapolan a partir de la muestra.
- Exportación Excel/CSV mediante el codificador y canal Android existentes. Incluye indicadores, muestra de saldos, fechas, umbral y alcance. No suma columnas de unidades distintas; conserva la protección contra fórmulas CSV. No exporta compradores, mensajes, coordenadas ni las recomendaciones de IA.
- Estados de carga estáticos reutilizados, vacío real, contrato SQL pendiente, fallo de conexión, sesión no autorizada y cuota de IA. Sin paquetes nuevos, animaciones perpetuas ni reconstrucción de mapas.

## Gemini: orientación voluntaria y acotada

La ampliación local de `agro-assistant` añade `producer_analytics`. Flutter envía únicamente operación, rol y filtros; **no impone cifras ni productor**. El servidor verifica JWT y rol, consulta de nuevo `agro_reportes_productor` con el JWT del usuario, comprueba titular y período y selecciona una lista blanca de conteos.

Gemini solo recibe esos agregados y opciones elegibles. No recibe nombres de productos, IDs, compradores, mensajes, ubicaciones, detalles de pedidos ni el JSON completo del reporte. El modelo elige hasta tres claves; el servidor traduce únicamente claves válidas a textos propios con las cifras que las justifican. No se publica texto libre del modelo. Respuestas sin evidencia, duplicadas o inventadas se rechazan; sin actividad no se llama a Gemini.

Se reutilizan las cuotas existentes: el límite por usuario de reconocimiento (5 solicitudes/minuto, compartido para esta operación) y el presupuesto global Gemini. Consumir cuota no modifica datos comerciales. Se utiliza `store: false` y no se incorporan claves al cliente.

Las recomendaciones identifican período, umbral, indicadores y límites. Las cifras se vuelven a consultar al analizar y pueden diferir de una pantalla cargada antes. No ejecutan publicaciones, transiciones, precios, reservas, pedidos o cambios de recorrido.

## SQL y seguridad

Migración: `supabase/migrations/20261223000000_reportes_productor.sql`.

Instala solo una RPC de lectura `STABLE SECURITY DEFINER`, con `search_path` vacío y rol productor comprobado mediante el helper existente. Toma el titular exclusivamente de `auth.uid()`; no acepta un UUID para consultar a otro productor. Las consultas filtran la propiedad de productos, pedidos, negociaciones, ejecuciones, solicitudes y paradas. Revoca ejecución pública, anónima y de servicio y concede únicamente a `authenticated`, conservando el control de rol dentro de la función.

No concede acceso directo a tablas, no relaja RLS y no modifica registros ni activa operaciones existentes. Devuelve indicadores y datos propios de publicaciones, sin coordenadas, trazas, contactos o clientes. Leer helpers de reservas no activa PED-01.

Requiere la línea base conciliada existente de AGRO+ (inventario/HAB-03.1, pedidos/NEG-01 y recorridos/visitas). Algunas migraciones históricas son marcadores y no reconstruyen una base vacía. No debe ejecutarse un despliegue masivo para instalar esta única ampliación.

Plan original de integración (ya ejecutado para SQL y Edge Function; resultados en la guía de despliegue):

1. Validar la migración en una base local/de pruebas con esa línea base: productor A/B, comprador, administrador y anónimo; propios/ajenos; saldos sin apertura y sin conciliar; reservas; cohortes, límites de fecha y monedas históricas; no duplicación por líneas de pedido; paradas internas; datos vacíos y volumen.
2. Aplicar únicamente esta migración después de sus dependencias verificadas. Desplegar la ampliación de `agro-assistant`; no hace falta cambiar secretos.
3. Probar lectura/exportación en Android y orientación real de Gemini con cuotas y cambio de cuenta. Hasta entonces la APK instalada no contiene este módulo y el backend actual no tiene su contrato nuevo.

## Validación local de c808fff (corte anterior al despliegue)

Este apartado conserva el resultado de la implementación local. La validación SQL real, HTTPS y Gemini posterior está documentada por separado; los pendientes de servidor mencionados aquí ya fueron atendidos.

Resultado final: **30 pruebas Flutter y 31 pruebas Node aprobadas**. `flutter analyze`: cero errores y cero advertencias; 317 avisos informativos (incluidos los preexistentes y las deprecaciones del SDK). Los dos grupos no equivalen a una ejecución completa de todas las suites del proyecto.

- Pruebas Dart de período Ecuador, saldos/nulos, datos inválidos, exportación CSV/XLSX, filtros, titular, cambio de cuenta en vuelo, contrato ausente y respuestas obsoletas.
- Widgets: menú por rol, ruta protegida, vacío/error, 320 px sin desbordamiento, un solo encabezado, cambio de cuenta y regreso conservando filtro.
- Regresiones existentes: estadísticas/exportación administrativas y composición de navegación.
- Pruebas Node con transporte simulado: JWT, rol, consulta autorizada, rechazo de métricas de Flutter, cuotas, ausencia de backend, datos insuficientes, privacidad de contexto y claves válidas de Gemini. También se verifican estáticamente los límites de la migración.
- No se encontró `psql`, `pg_isready` ni instalación PostgreSQL local disponible. **No se ejecutó SQL real ni se verificó RLS sobre registros reales en esta tarea**. Los mocks y comprobaciones estáticas no sustituyen esas pruebas.
- No se midió rendimiento físico, no se comprobó este módulo en Android ni se ejecutó una petición real de su nueva operación Gemini. No se compiló, instaló, desplegó ni hizo push.

## Fuera de alcance por falta de datos

Ganancia neta, pagos/cobros, demanda futura, precios de mercado, tendencias regionales, paradas rentables y mejores horarios económicos. También hace falta más historial/eventos para la fecha real de aceptación/entrega de todas las operaciones, visitas efectivamente realizadas y origen del recorrido público consultado antes de una solicitud. No se agregaron esos eventos ni se reinterpretaron registros existentes.

## Reorganización visual del dashboard

Esta etapa cambia únicamente la presentación y sus pruebas. Conserva los modelos, servicio, cálculos, RPC, JWT, cuotas de Gemini, exportadores y contratos comerciales existentes. No comprueba ni cambia el estado remoto del despliegue.

### Auditoría y nueva jerarquía

| Antes | Ahora |
| --- | --- |
| Filtros de período y stock siempre visibles antes de los datos | Un control compacto abre los filtros 7/30/90 días y rango personalizado existentes. El umbral aparece solo en Inventario. |
| Seis cifras en Resumen y explicaciones extensas | Cuatro cifras principales por pestaña, con icono, cifra y alcance temporal. Publicaciones del período, acuerdos y cancelados siguen en detalles. |
| Alertas mezcladas con explicaciones | «Qué revisar» agrupa evidencia real y acciones hacia inventario, productos o recorridos. No presenta solicitudes recibidas como pendientes. |
| Todas las series usaban barras del mismo estilo | Comparación horizontal para rankings, evolución azul por fecha y distribución por fases con colores y conteos. Uno o dos resultados se muestran como cifras, sin gráfica innecesaria. |
| Párrafos técnicos interrumpían cada sección | Definiciones, exclusiones, saldos, muestra y limitaciones quedan en desplegables. Se mantienen visibles las diferencias esenciales entre solicitudes, pedidos, entregas y saldos sin verificar. |
| Exportación extensa repetida al pie | Acción en el encabezado con panel para seleccionar Excel o CSV. Mantiene los mismos archivos, período, umbral y alcance. |
| Gemini devolvía una lista de párrafos | Tarjetas con título, cifras y sugerencia originales del servidor, lectura ampliada y destino existente cuando el texto corresponde a una opción conocida. |

### Lectura por pestaña

- Resumen: publicaciones visibles actuales, solicitudes del período y estados actuales de pedidos confirmados y entregados del período. Valor comprometido separado de cobros o ganancias; evolución diaria y productos más solicitados.
- Inventario: agotados, bajos, sin verificar e interés con poco stock. Distribución actual por fase y detalle paginado de productos/saldos, movimientos, falta de base y ausencia de actividad. No suma unidades ni cambia saldos.
- Recorridos: finalizaciones reales, solicitudes de visita, aceptadas actuales y solicitudes sin vínculo. Incorporación por recorrido como comparación principal; paradas públicas y horas reales de recepción en detalles. No atribuye visitas por cercanía ni trata aceptadas como realizadas.

Los gráficos temporales usan las fechas reales del reporte en calendario de Ecuador. No añaden días, interpolan huecos ni muestran porcentajes de crecimiento. Ofrecen cifras accesibles por fecha y usan una tabla cuando no hay historial suficiente o fechas válidas. La gráfica de fases no mezcla estados de inventario que podrían solaparse.

Gemini conserva su solicitud voluntaria y vuelve a consultar el contexto en el servidor. Las tarjetas no sustituyen cifras de la respuesta con cifras del panel, que puede ser anterior. Sus acciones abren módulos relacionados, sin deducir IDs de productos o recorridos desde texto. Una opción no reconocida mantiene el texto y omite el destino. La respuesta completa, los límites y la privacidad siguen accesibles; cambiar filtros invalida la orientación anterior.

Los desplegables tienen claves de almacenamiento independientes del desplazamiento. Se conserva el estado al regresar y se evita la colisión entre el scroll y el estado de expansión. Se reutilizan ProfileSubpage, AgroPanel, AgroExpansionTile, el selector de período, los selectores de formato, el skeleton y la navegación existentes. Sin dependencias nuevas.

### Validación de esta etapa

- 92 pruebas Flutter aprobadas en 11 archivos: métricas/servicio de Reportes, dashboard, gráficos, exportación, administración, modos por rol, navegación e Inicio.
- 14 pruebas Node aprobadas de analítica del productor: JWT, titular, cuotas, datos agregados autorizados, respuesta sin actividad y fallos del proveedor. Sin peticiones reales a Gemini ni cambios de backend.
- Casos de 320 px con texto al 180 %, 390 px y escritorio; movimiento reducido, filtros y rango personalizado, saldos nulos, estados vacíos/error, cambio de cuenta, archivos Excel/CSV y regreso desde productos/recorridos.
- Los gráficos verifican que no se unen días ausentes ni se inventa una tendencia con uno o dos registros o conteos vacíos.
- `flutter analyze --no-pub`: sin errores ni advertencias. Permanecen avisos informativos del proyecto/SDK, incluida la deprecación general de Material.
- Revisión de composición mediante renders de widgets con datos simulados, estilos actuales y fuente local sustituta. No constituye revisión física ni validación de APIs reales en Android.

Pendiente: revisión física de proporciones con la tipografía real, controles con TalkBack, selector de fechas, scroll/regreso, paneles y guardado de archivos en Android. No se compiló APK, instaló, desplegó ni hizo push. Los cambios ajenos se conservan fuera del commit.
