# ETAPA 2 — Plazos comerciales de Venta directa y Canales alternativos

Implementación local sobre `f74fbcd`. Sin despliegue ni cambios de configuración
en Supabase, GitHub o PED-01.

## Comportamiento preparado

- La migración `20261222000002_plazos_comerciales_por_publicacion.sql` requiere
  FASE-07.3 instalado y activo. Bloquea temporalmente altas, clasificaciones y
  reglas durante el corte transaccional; aborta completamente si algo falla.
- Antes de agregar reglas, asigna a cada publicación existente su versión vigente
  por publicación/tipo/categoría. Conserva los IDs y valores originales, incluidos
  los históricos 120/60. Si no había regla, conserva la ausencia de regla.
- Agrega versiones de categoría con 15 días de directa y 7 de alternativos
  (almacenados como 15/22), vigentes desde el día de aplicación en Guayaquil.
  No reemplaza una versión de categoría que ya exista para ese mismo día.
  Las configuraciones específicas de tipo continúan prevaleciendo.
- Cada alta fija ambos plazos en la misma transacción del INSERT. La referencia
  inicial opcional se valida contra el catálogo y permite seleccionar el plazo
  del tipo antes de la clasificación posterior, sin abrir una ventana con otra
  política. Clientes anteriores siguen publicando con la regla de categoría.
- Los plazos se asignan al alta, también para Preventa: sus contadores empiezan
  únicamente al ingresar a cada fase comercial. Reclasificar, editar categoría,
  corregir cosecha o crear otra versión no acorta un lote ya publicado.
- Una regla asignada no se puede reemplazar ni retirar. El administrador debe
  crear otra versión con una vigencia diferente; las versiones futuras solo
  pueden asignarse a altas realizadas cuando su fecha ya sea aplicable.
  Una excepción administrativa creada después del alta tampoco reasigna el
  plazo fijado de ese producto. No se añadió una operación de reasignación.
- Los evaluadores conservan sus validaciones y bloqueos. Solo cambia la selección
  de regla: el reloj FASE-07.3 y el evaluador legado leen la versión fijada.
  El legado conserva su semántica anterior de conteo si se desactiva FASE-07.3;
  no es el modo previsto para esta etapa. No se cambian cron, notificaciones,
  propuestas, aceptación, inventario, pedidos, reservas ni negociaciones.

## Flutter

- Administración sugiere 15/7 al crear reglas de categoría, tipo o publicación;
  editar una versión conserva sus valores. El error de versión asignada explica
  que debe crearse otra vigencia. El texto distingue servidores sin ETAPA 2.
- `CommercialPeriodHint` consulta el plazo autorizado por categoría/referencia y
  muestra un texto compacto con la revisión estimada. En Preventa usa la cosecha
  estimada como referencia orientativa y aclara cuándo inicia realmente el conteo.
  Alternativos muestra su duración; su fecha se conocerá al ingresar a esa fase.
- La revisión se presenta como comercial y asistida, sin equivalencia a caducidad.
  Una selección anterior no puede sobrescribir la actual. Sin conexión o sin RPC
  se informa que falta consultar; no se presenta 15/7 como un plazo ya efectivo.
- El repositorio comprueba la nueva RPC antes de enviar la referencia inicial,
  para conservar compatibilidad con el esquema anterior al despliegue. El servidor
  decide la regla efectiva al guardar; una vista previa no reserva una versión.
- Se mantienen los campos, clasificación y flujo de reconocimiento de Gemini.

## Validación local

- 52 pruebas Flutter aprobadas en siete archivos: `commercial_period_preview`,
  `admin_commercial_rules`, `preorder_publication`, `product_initial_phase`,
  `product_create_autocomplete`, `fase074_agricultural_types` y
  `product_photo_publication` (todos con sufijo `_test.dart`). Sin resolver ni
  instalar dependencias; no se generó APK ni se ejecutó una compilación de la app.
- Análisis Dart focalizado sin errores ni advertencias; avisos informativos de
  estilo y deprecaciones Material del SDK actual.
- `node agents/pruebas_plazos_comerciales_local.cjs --static`: aprobado.
  Compara los cuerpos del reloj y evaluador legado con FASE-07.3, permitiendo
  únicamente el cambio de selección de reglas; verifica el orden del corte,
  protección de versiones, 15/7, RLS y ausencia de cambios en cron/transiciones.
- PostgreSQL/PGlite no disponibles localmente: la migración NO se ejecutó.
  El arnés SQL queda preparado para fechas límite, 120/60 históricos, permisos,
  versiones futuras, prioridad tipo/categoría, inmutabilidad, propuestas únicas,
  confirmación y repetición idempotente. Su resultado sigue pendiente.

## Antes de cualquier despliegue

Ejecutar la migración y el arnés en PostgreSQL desechable con la cadena vigente,
incluida Preventa. Verificar ACL reales, coexistencia con la migración de Preventa,
concurrencia de altas/configuración/clasificación y bloqueos comerciales.
Revisar el número de publicaciones que se fijarán sin regla, las configuraciones
del día que no recibirán el valor sugerido y los tiempos de bloqueo del corte.
No considerar esta preparación local como validación SQL ni autorización de despliegue.
