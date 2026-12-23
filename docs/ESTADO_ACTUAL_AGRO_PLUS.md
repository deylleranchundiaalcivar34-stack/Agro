# AGRO+: qué está hecho y qué falta

> **Revisión visual posterior y preparación de entrega:** se consultaron en Android las interfaces de comprador, productor y administrador. Se capturaron el reconocimiento real de Plátano, la orientación comercial para Venta directa, el clima por parada y las métricas administrativas. El fondo cartográfico del recorrido público quedó gris, aunque su parada autorizada sí apareció; se deja pendiente sin modificar permisos ni recorridos. Véase [REVISION_VISUAL_FINAL.md](REVISION_VISUAL_FINAL.md). El resto del informe conserva su corte histórico.

> **Actualización comercial posterior:** Preventa, plazos 15/7 y alertas ya se desplegaron en orden; `agro-assistant` v9 ya incluye orientación por fase. Se conservaron los 15 productos y sus relojes; PED-01 sigue desactivado. Véase [DESPLIEGUE_AUTOMATIZACION_COMERCIAL.md](DESPLIEGUE_AUTOMATIZACION_COMERCIAL.md). Las menciones de esas funciones como pendientes más abajo corresponden al corte inicial del informe.

> **Actualización posterior:** el error de cálculo de Prueba · Visitas ya fue corregido y probado en Android. `calculate-route` v14 conserva las tres paradas y la solicitud aceptada; el trayecto quedó guardado. Véase [CORRECCION_CALCULO_VISITAS.md](CORRECCION_CALCULO_VISITAS.md). Las menciones de este error como pendiente más abajo corresponden al corte inicial del informe.

**Corte:** 21 de diciembre de 2026, hora de Ecuador. Código hasta `bfa5a1e`; APK instalada con los cambios Flutter de `8bb44b9` y corrección SQL posterior aplicada.

Esta revisión reúne código, historial de Supabase y pruebas recientes en el Xiaomi. No es una nueva prueba completa de todos los módulos. Para elaborarla no se compiló, instaló, desplegó ni hizo push.

## 1. Resumen para entenderlo rápido

AGRO+ ya conecta publicación agrícola, catálogo, comunicación comercial, perfiles y recorridos. Gemini ayuda a reconocer productos y responder consultas; no toma decisiones comerciales por el usuario.

**El flujo de visitas ya se probó con dos cuentas:** comprador solicita → productor acepta → comprador ve la aceptación → productor incorpora la visita a una copia privada de su recorrido.

**Todavía no está todo cerrado:** falta resolver el cálculo vial de esa nueva copia y desplegar las mejoras nuevas de Preventa, plazos comerciales, alertas y orientación de Gemini por fase.

Una pantalla implementada no demuestra que su servidor esté actualizado. Una función desplegada tampoco demuestra que su proveedor externo responda correctamente en ese momento.

## 2. Gemini: qué hace realmente

La conexión sigue este camino: **app → función de Supabase → API de Gemini → validación de respuesta → app**. La clave de Gemini se obtiene en el servidor; no debe incorporarse a la APK ni a este documento.

| Uso | Qué se implementó | Estado comprobado |
|---|---|---|
| Reconocer una foto | Sugiere producto y categoría, contrastados con el catálogo agrícola. El productor revisa y decide aplicar la sugerencia. | `recognize-product` desplegada, versión 10; se revisó su código remoto. No se envió una nueva foto en esta revisión. |
| Asistente AGRO+ | Responde preguntas con información consultada según la cuenta: catálogo y, cuando hay permiso, visitas, planes y otros datos comerciales. Incluye interfaz de texto y voz. | `agro-assistant` desplegada, versión 8. No se hizo una nueva conversación de prueba aquí. |
| Respuestas rápidas del chat | Propone hasta tres preguntas breves para aclarar o coordinar. El usuario decide utilizarlas. | La operación `chat_quick_replies` existe en el código desplegado. |
| Orientación por fase comercial | Recomendaciones breves para Preventa, Venta directa, Alternativos y Orgánico, usando datos autorizados del producto. | Preparada localmente en la etapa 4. La función desplegada todavía no contiene `commercial_guidance`; también falta su SQL. |

### Controles que ya existen

- Inicio de sesión y comprobación del rol en el servidor; no basta con lo que diga Flutter.
- Fotos JPEG de hasta 4 MiB, validación de imagen y rechazo de resultados ambiguos o fuera del catálogo. La validación exige un producto claro y confianza mínima de 0,8.
- Reserva de solicitudes por usuario y presupuesto global. La migración establece cinco análisis por minuto por usuario y un presupuesto global de 30 llamadas por minuto y 500 por día; no se agotaron cuotas para probarlas en esta revisión.
- Reconocimiento configurado con `gemini-3.5-flash-lite` y respaldo `gemini-3.8-flash`; asistente con `gemini-3.5-flash-lite`. Son los nombres encontrados en el código remoto, no una garantía de disponibilidad del proveedor.
- Una respuesta de cuota agotada no se elude cambiando de modelo. Los errores permiten reintentar o continuar manualmente.
- Las respuestas rápidas se filtran: preguntas neutrales, sin importes, enlaces ni aceptación, reserva o confirmación automática.
- La orientación nueva por fase selecciona recomendaciones permitidas; no publica libremente cualquier texto generado por el modelo.

**Límite importante sobre descripciones:** el reconocimiento actualmente desplegado devuelve `description: ""`. No debe presentarse como una generación automática de descripción ya verificada. El campo de descripción puede seguir completándose o revisándose manualmente.

**Gemini no es un modelo predictivo entrenado para AGRO+.** No certifica vida útil, deterioro, caducidad, seguridad alimentaria, existencias ni compradores interesados. No acepta contraofertas, cambia fases o envía solicitudes por su cuenta.

Referencias: `supabase/functions/recognize-product/`, `supabase/functions/agro-assistant/`, `lib/features/assistant/` y `product_recognition_viewmodel.dart`.

## 3. Contraofertas, chat y pedidos

| Parte | Mejora implementada | Precaución para explicar o demostrar |
|---|---|---|
| Chat | Conversaciones unificadas, mensajes y tarjetas comerciales; contratos de actualización y notificaciones existentes. | No se volvió a probar todo el chat físicamente durante esta revisión. |
| COMP-01 | Propuestas con cantidad/precio, aceptación, rechazo, cancelación y contraoferta sobre la versión vigente. | El servidor rechaza responder una propuesta que ya cambió. |
| NEG-01 | Consulta y operaciones de negociación por solicitud; recuperación del intento pendiente. | Conserva una clave de operación para evitar duplicar propuestas al reintentar. |
| Gemini en chat | Ayuda a redactar preguntas breves según el contexto autorizado. | Una sugerencia de texto no equivale a aceptar el acuerdo. |
| Pedidos y reservas | Módulos y migraciones existentes para pedidos, reservas y sus estados. | No equivalen a que PED-01 esté activado en esta APK. |

Las migraciones `negociacion_canonica`, `comp01_contraofertas_versionadas` y `ped01_compatibilidad_contraofertas_comp01` figuran aplicadas. **Eso no activa por sí solo la reserva automática PED-01.**

En la configuración usada para compilar están activos chat unificado, COMP-01 y NEG-01. Están desactivados los interruptores opcionales de PED-01, inventario, ventas externas, negociación comercial anterior y edición administrativa del perfil. Esto describe esos interruptores; no significa que todos los módulos relacionados hayan desaparecido o que sus pantallas no puedan existir.

Referencias: `config/funcionalidades_comerciales.json`, `lib/features/chat/`, `unified_negotiations_repository.dart` y migraciones COMP-01/PED-01.

## 4. Las cuatro etapas de automatización agrícola

Se conserva el motor asistido existente de Mirian: reglas comerciales, evaluación programada y propuestas que requieren confirmación del productor. El planteamiento de evaluación es cada seis horas; esta revisión no comprobó la ejecución reciente del programador.

| Etapa | Qué quedó preparado | Situación actual |
|---|---|---|
| 1. Preventa (`b741547`) | Fecha obligatoria, anticipación inicial configurable de 15 días, reprogramación, propuesta al llegar la fecha y confirmación de cosecha. Venta directa no exige esa fecha. | Flutter preparado; la migración nueva no figura aplicada. No declarar el flujo completo validado en producción. |
| 2. Plazos (`b59cec1`) | Nuevas publicaciones con 15 días en Venta directa y 7 adicionales en Alternativos; configuración por administrador, categoría o tipo agrícola; conservación de publicaciones y reglas históricas 120/60. | Flutter y SQL locales. La migración nueva no figura aplicada; 15/7 no debe anunciarse como regla ya activa del servidor. |
| 3. Visibilidad (`c94c698`) | Indicadores y filtros por fase, categoría y permisos; Preventa diferenciada de disponibilidad inmediata. Alternativos y Orgánico no certifican aptitud alimentaria. | Implementada en Flutter sobre permisos existentes. No se repitió toda la matriz de roles en Android aquí. |
| 4. Alertas y orientación (`e5172aa`) | Avisos tres y un día antes, cuando corresponda, sin duplicados; recomendaciones voluntarias con Gemini. | SQL y ampliación de `agro-assistant` pendientes. |

El conteo comercial parte del ingreso efectivo a cada fase. En el SQL nuevo puede verse el valor acumulado 22: representa **15 + 7 días**, no 22 días adicionales en Alternativos. Una fecha de revisión comercial no es una fecha de caducidad.

No se cambian inventario, pedidos, reservas o negociaciones pendientes por una recomendación de Gemini. Se mantienen las comprobaciones del motor antes de confirmar transiciones.

## 5. Recorridos, perfil público y visitas

### Lo que ya existía y se reutilizó

Mapas, puntos frecuentes, borradores, cálculo multiparada, planes guardados, programación de salidas, ejecución de recorridos, controles GPS y solicitudes de visita. No se creó otro sistema de rutas.

### Lo que se mejoró

- Perfil público con información autorizada, zona aproximada, productos que abren su detalle y recorridos compartidos.
- Reputación oculta visualmente mientras no haya valoraciones verificadas.
- Se distingue entre no tener recorridos públicos, falta de permiso y contrato de servidor no disponible.
- Detalle del recorrido con las paradas seleccionadas por el productor y el tipo de horario: planificado, estimado o llegada registrada. No se inventan fechas ni trayectos.
- Formulario de visita con mensaje editable, revisión y confirmación; no envía un mensaje de chat adicional automáticamente.
- Después de aceptar, el productor puede incorporar la visita a un borrador o crear una copia privada de un recorrido calculado. Se abre el mapa para revisarla.
- La copia conserva la ruta original y las salidas ya generadas. Aceptar una visita no publica su ubicación ni autoriza GPS en vivo.
- El comprador puede recibir el estado «Incorporada» sin obtener acceso a paradas privadas o a otras solicitudes.

### Prueba real en el Xiaomi

1. El comprador abrió el perfil desde el producto Mora y consultó **Prueba AGRO_QA**, con una parada compartida y sin GPS privado.
2. Envió una única solicitud identificada como prueba, con mensaje adjunto y 15 minutos de duración.
3. El productor la recibió, leyó el mensaje y la aceptó. El comprador vio **Aceptada** en Mis visitas.
4. El productor incorporó esa misma solicitud a **Prueba · Visitas**: quedó un borrador con tres paradas y una visita vinculada. El original **Prueba** conserva dos paradas y su geometría.
5. El estado de incorporación del comprador se verificó mediante SQL con su contexto de permisos; esa última comprobación no se repitió cambiando nuevamente de cuenta en Android.

**Pendiente real:** el servicio devolvió un error al calcular el trayecto vial de la copia. Las tres paradas están guardadas y se ven en el mapa, pero la copia no tiene una geometría vial confirmada, no está programada ni publicada. La causa concreta de ese error todavía no está diagnosticada.

También hubo fallos transitorios de autenticación/conexión y un guardado que se confirmó al reintentar. No se deben confundir con una pérdida de los datos guardados.

## 6. Diseño, navegación y otros módulos

| Área | Estado resumido |
|---|---|
| Navegación | Corrección de composición y transiciones en `7a823af`; fade de 240 ms y respeto de movimiento reducido. Se probó perfil → producto → regresar. |
| Perfil estable | Se separaron las claves de estado del mapa desplegable y del scroll. Se corrigió el error `double/bool` que producía pantalla gris y se conserva contenido al actualizar. |
| Desplegables | Se quitaron franjas y se acomoda automáticamente el contenido de Mensaje y Permanencia. Probado físicamente sin deslizar manualmente para abrir sus controles. |
| Publicación y catálogo | Formulario compacto, borradores, fotos, clasificación agrícola, búsqueda, categorías y filtros por fase. No se rehízo el módulo. |
| Administración | Código y migraciones para categorías, catálogo agrícola y estadísticas. No se revisaron todas sus pantallas con una cuenta administradora en esta sesión. |
| Inventario y ventas externas | Implementación y migraciones previas presentes; revisar los interruptores de la APK y la autorización real antes de demostrar cada operación. |
| Favoritos, notificaciones y clima | Módulos existentes. Clima y cálculo vial dependen de proveedores externos; una función instalada no garantiza respuesta del proveedor. |

No se midieron FPS ni se comprobó físicamente cada pantalla, rol o combinación de teclado. Las correcciones observadas no equivalen a una certificación visual de toda la aplicación.

## 7. Supabase: aplicado y pendiente

La consulta actual encontró **74 migraciones registradas en el servidor** y **78 archivos locales**. Se compararon nombres; esto no certifica que cada definición SQL sea idéntica entre ambos sitios ni descarta cambios manuales anteriores.

### Aplicadas para las mejoras recientes de recorridos

| Archivo local | Registro en Supabase | Para qué sirve |
|---|---|---|
| `20261222000004_identidad_y_horarios_recorridos_compartidos.sql` | `20261221232250` | Identifica al productor por UUID y distingue los horarios compartidos. |
| `20261222000005_mensaje_opcional_solicitud_visita.sql` | `20261221232257` | Adjunta el mensaje a la solicitud estructurada, con validación y control de reintentos. |
| `20261222000953_estado_incorporacion_visita_para_participantes.sql` | `20261222000953` | Informa la incorporación a comprador y productor sin abrir acceso a paradas privadas. |

Los dos primeros números difieren porque el despliegue registró su propia versión. No se deben volver a aplicar a ciegas por esa diferencia.

### Archivos locales sin registro del mismo nombre en el servidor

| Migración | Qué falta o qué decisión corresponde |
|---|---|
| `20261222000001_preventa_disponibilidad_asistida.sql` | Revisar y desplegar la mejora nueva de Preventa. |
| `20261222000002_plazos_comerciales_por_publicacion.sql` | Revisar y desplegar plazos 15/7 por publicación, respetando históricos. |
| `20261222000003_alertas_revision_comercial.sql` | Después de sus dependencias, habilitar avisos y contexto para recomendaciones. También actualizar la función Gemini. |
| `20261219185053_aceptacion_reserva_ped01_atomica.sql` | **No activar por esta revisión.** Requiere una decisión y validación separadas de PED-01. |

### Funciones del servidor consultadas

| Función | Versión | Observación |
|---|---:|---|
| `recognize-product` | 10 | Activa; código de reconocimiento revisado. |
| `agro-assistant` | 8 | Activa; incluye respuestas rápidas, todavía sin orientación por fase. |
| `calculate-route` | 13 | Activa; el cálculo de la nueva copia falló en la prueba real. |
| `send-push` | 18 | Activa; no se volvió a probar la entrega de todas las notificaciones. |
| `admin-app-analytics` | 4 | Activa; no se auditó su funcionamiento completo. |

Las cinco declaran verificación JWT. No se copiaron claves ni se cambiaron secretos para esta documentación.

## 8. Pruebas y siguiente trabajo

**Evidencia reciente:** 26 pruebas focalizadas de visitas, incorporación, roles y mensajes aprobadas; análisis previo sin errores ni advertencias, con avisos informativos. Las 14 pruebas de desplegables corresponden a una ejecución anterior. Son grupos que pueden solaparse: no deben sumarse como si fueran una suite completa nueva. Las 291 pruebas mencionadas en la validación de etapas 1–3 son un antecedente, no una ejecución repetida ahora.

También se probaron en Supabase, con transacciones revertidas, el estado para comprador/productor, el rechazo de terceros y la conservación de privacidad de paradas. La solicitud real de prueba permanece aceptada e incorporada en su copia privada.

**Orden recomendado para continuar:**

1. Diagnosticar `calculate-route` y comprobar el trayecto de Prueba · Visitas. Después revisar horario, programación y autorización de publicación.
2. Preparar el despliegue controlado de Preventa → plazos → alertas y de la orientación de Gemini. No incluir PED-01 por arrastre.
3. Repetir en Android los flujos dependientes del backend actualizado: publicación, propuestas, avisos y Gemini; revisar además chat/contraofertas con ambas cuentas y administración con el rol correspondiente.

## 9. Dónde buscar y cómo leer los términos

- **App:** `lib/features/products/`, `chat/`, `assistant/`, `producer_routes/`, `profile/` y `admin/`.
- **Servidor:** `supabase/functions/` y `supabase/migrations/`.
- **Configuración de esta APK:** `config/funcionalidades_comerciales.json`.
- **Evidencias locales de las pruebas:** `.dart_tool/android_release_validation/` y registros de análisis/pruebas en `.dart_tool/`. Son archivos auxiliares ignorados por Git; este informe no depende de que se publiquen.

**Migración:** cambio que instala una regla o función en la base de datos. **Edge Function:** código que se ejecuta en Supabase y puede consultar Gemini o el proveedor de rutas. **RLS:** reglas que determinan qué datos puede leer cada usuario. **Idempotencia:** repetir el mismo intento sin crear otra operación. **Borrador privado:** recorrido guardado para editar; no equivale a una salida publicada.

La guía antigua `GUIA_COMPLETA_PROYECTO_AGRO_PLUS.md` describe un corte de noviembre y presenta chat/mapas como pendientes. Para el estado reciente debe leerse este informe; no se sobrescribió aquella documentación histórica.
