# ETAPA 3 — Visibilidad y presentación por fase

Preparación local sobre `b59cec1`. Se conservan Preventa, plazos comerciales,
inventario, PED-01, contraofertas, cron y propuestas asistidas.

## Cambios

- `ProductPhase` utiliza exclusivamente las cuatro fases existentes.
- El catálogo incorpora chips de Preventa, Venta directa y Canales alternativos,
  combinables con nombre y categoría. En Mis publicaciones también se puede
  filtrar Aprovechamiento orgánico, conservando el filtro de visibilidad.
- `getCataloguePage` aplica la fase mediante la relación `fases_comercializacion`
  con `!inner` y filtro de nombre ANTES de paginar. Conserva publicación activa,
  exclusión del productor propio, IDs del asistente y orden. La fase forma parte
  de la clave de caché y de cada página; respuestas de filtros anteriores no
  sustituyen los resultados actuales. Cambiar de cuenta reinicia el filtro.
- Los filtros privados siguen operando solo sobre la lista del titular. Se
  conserva el filtro al abrir y volver del detalle. El encabezado público pasa
  a “Publicaciones agrícolas” para no anunciar todas las fases como disponibles.
- Preventa muestra fecha estimada o “por confirmar” y deja claro que sigue sin
  disponibilidad inmediata. Una fecha alcanzada no cambia su presentación de
  Preventa ni afirma que exista cosecha confirmada.
- Venta directa conserva precio por unidad y cantidad pública; se indica que
  debe consultarse la disponibilidad. El detalle conserva la verificación y las
  operaciones existentes sin consultar inventario privado de otro productor.
- Canales alternativos usa un indicador neutro y “Otros usos por evaluar”;
  el detalle aclara que la aptitud de uso está por confirmar. No se clasifica
  automáticamente para alimentación animal ni como producto deteriorado.
- Las ofertas orgánicas incluyen aprovechamiento responsable y no se anuncian
  para consumo. Conservan fotografía, cantidad y zona aproximada autorizadas.
- Las tarjetas reutilizan su medición de altura para los nuevos textos y sus
  etiquetas semánticas distinguen cantidad anunciada/publicada/aprovechamiento.
  Las fotografías, favoritos, buscador y rutas existentes se conservan.

## Permisos e intereses

No se requiere migración SQL ni cambio de RLS para estos cambios de presentación
y filtros: se estrechan consultas ya autorizadas, sin introducir nuevas fuentes
de datos o rutas de lectura con privilegios elevados. No se otorgan permisos.
Las denegaciones 401/403 no se reintentan retirando la fase o ampliando el catálogo.

Los lotes orgánicos continúan fuera del catálogo comercial público, con
`estado_publicacion = false` protegido en el SQL existente. Su visibilidad usa
`agro_listar_ofertas_organicas`, sus controles de comprador/productor y el control
orgánico existente. Solo aparecen ofertas habilitadas y acreditadas por ese
contrato; no se publican automáticamente todos los lotes orgánicos. No se cambian
banderas de funcionalidad. El administrador conserva su modo de vista previa.

No se encontró en los perfiles consumidos por la aplicación una clasificación de
intereses agrícolas o comerciales utilizable para priorizar usuarios. El interés
de Preventa corresponde a un lote concreto, no a una autorización sectorial.
Se mantienen los roles, permisos y orden existentes, con filtros por fase.

## Validación

- **93 pruebas aprobadas** en nueve archivos: `product_phase_visibility`,
  `catalogue_paging`, `product_catalogue`, `product_quantity`, `my_publications`,
  `organico05_grupo_b`, `admin_producer_mode`, `admin_producer_preview` y
  `fase074_agricultural_types`, todos con sufijo `_test.dart`.
- Cobertura nueva: filtro en servidor antes de paginar, filtros combinados,
  denegaciones sin ampliar acceso, caché y respuestas antiguas por fase, textos
  de las cuatro fases, indicador alternativo y regreso del detalle.
- Regresiones: roles y cambio de cuenta, orgánico habilitado/deshabilitado,
  publicaciones privadas/ocultas, cantidades/unidades/fotos, catálogo y detalle
  en pantallas pequeñas y texto ampliado. Los arneses de componentes usan
  categorías en memoria para aislar la caché nativa de estas pruebas de visibilidad.
  La prueba de tarjeta reproduce el desplazamiento del catálogo para permitir
  tarjetas más altas que la pantalla con texto ampliado.
- Análisis Dart focalizado sin errores ni advertencias; 12 avisos informativos
  de estilo y deprecaciones Material. Sin compilación de la aplicación ni APK, instalación,
  despliegue Supabase o push.

Las pruebas de permisos utilizan sesiones y respuestas HTTP/RPC simuladas. No se
ejecutó SQL ni se verificó el RLS actualmente desplegado. Antes de publicar una
versión, queda pendiente validar con cuentas reales autorizadas/ajenas el catálogo,
Preventa futura, productos ocultos, vista previa administrativa y ofertas orgánicas.
