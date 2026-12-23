# Perfil público y recorridos para compradores

## Auditoría e integración existente

- Mapa → productor → perfil público y Catálogo → detalle → perfil ya existían.
  Se conserva la composición raíz y el fade de 240 ms de `7a823af`. Desde el mapa
  se usa ahora `pushOnce` para impedir aperturas repetidas del perfil.
- El perfil conserva nombre/avatar públicos, zona aproximada, publicaciones
  revalidadas por ID y retorno con estado/scroll. Continúa ocultando reputación.
  La zona puede consultarse en un mapa plegable con `MapPointPicker` de solo
  lectura, sin añadir otra pantalla ni pedir ubicación del comprador.
- `SharedJourneysView` ya ofrecía mapa, puntos autorizados y detalle seleccionado.
  Se reutiliza como Detalle del recorrido, filtrado por productor y estados
  programada/en_curso. No se agregan recorridos al mapa general del comprador.
- `VisitRequestForm`, `VisitRequestsView` y las RPC `rec06_*` ya gestionaban
  creación, respuesta, alternativa de horario, cancelación e incorporación.
  Se reutilizan íntegramente. El comprador conserva Inicio → Mis visitas y el
  acceso Mis solicitudes de visita del recorrido; el productor conserva su flujo
  en Mis recorridos → Solicitudes de visita.

## Cambios y privacidad

- La consulta pública no muestra GPS en vivo ni lo utiliza para encuadrar el mapa.
  Se conserva la lógica previa de compartición explícita, sin activarla en estas
  entradas. Se muestran únicamente puntos y etiquetas devueltos por `rec05_listar`.
- El detalle presenta los puntos en su orden autorizado, fecha/hora en Ecuador,
  estado y origen del horario: planificado, estimado actualizado o llegada
  registrada. Las respuestas antiguas sin origen lo indican sin inferirlo.
- Al solicitar se revalida el recorrido; una revocación o cambio de disponibilidad
  impide abrir el formulario. El indicador del servidor prevalece sobre el estado
  activo. `rec06_crear` sigue siendo quien autoriza y valida la escritura.
- Las pantallas completas usan el navegador raíz y `AgroPageRoute`; se conservan
  el detalle y el perfil al regresar. No se duplican módulos de mapas o visitas.

## Bloqueo de backend y migración exclusivamente local

El SQL existente devolvía un nombre calculado desde `usuarios` en `productor`,
pero Flutter necesita el UUID para asociar de forma segura un recorrido con su
perfil. La migración `20261222000004_identidad_y_horarios_recorridos_compartidos.sql`
corrige esa identidad, conserva los nombres mediante la consulta autorizada a
`perfiles_contacto_publicos` ya existente en el repositorio, clasifica los horarios
ya compartidos y refleja si el solicitante puede pedir una visita (estado y autoría).
No cambia tablas, datos, políticas RLS, grants, selección pública ni reglas de visitas.

La migración está preparada, NO desplegada. Si el servidor conserva el contrato
antiguo, la interfaz informa que requiere habilitación; no intenta identificar
productores por sus nombres. No se consultó ni modificó Supabase remoto.

El contrato actual NO autoriza exportar geometría del trayecto completo ni las
horas globales de inicio/finalización. El detalle lo señala expresamente; muestra
el mapa de paradas publicadas y sus fechas, sin unirlas como si fueran un trayecto
real ni confundir la primera/última parada compartida con el inicio/fin del viaje.
Para publicar esos datos se requiere definir consentimiento y una proyección de
backend autorizada en una etapa posterior. No se leen planes, clientes, paradas
internas ni direcciones privadas para completar la vista.

## Validación local

- 96 pruebas aprobadas en 11 suites Flutter: navegación, perfil/productos,
  recorridos, revocación, disponibilidad, solicitudes, roles, mapas, movimiento
  reducido, teclado y estados. Incluye 10 nuevas regresiones y mantiene las de
  composición de navegadores de `7a823af`.
- Dos suites SQL aprobadas usando PGlite ya instalado (PostgreSQL embebido en
  memoria). Comprueban identidad, origen/ocultación de horarios, solicitudes
  propias, idempotencia de migración conservando autorizaciones, selección sin
  secretos, RLS, sesión GPS/caducidad/revocación existentes, estados de visitas,
  duplicados, notificaciones y reversión sin borrar datos.
- `flutter analyze --no-pub`: sin errores ni advertencias. `git diff --check` correcto.
- Sin APK, instalación, despliegue, PED-01 ni push. Cambios ajenos conservados.

Pendiente: comprobar físicamente en Android cámara, scroll, ambos botones Atrás,
paneles compactos y transiciones; después del despliegue autorizado, comprobar con
cuentas reales de comprador/productor la publicación, revocación y solicitud.
