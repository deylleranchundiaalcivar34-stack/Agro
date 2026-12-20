# Ejecución manual privada de recorridos

Aplicada en Agro con autorización expresa el 12 de diciembre de 2026:
`20261212175710_ejecutar_recorridos_privados.sql`. Versión original registrada.

- Reutiliza `recorrido_ejecuciones`; no añade tablas ni modifica planes existentes.
  Permite `id_programacion` nulo para salidas espontáneas y amplía el CHECK de
  estados a programada/en_curso/finalizada/cancelada. Añade fechas reales,
  revisión, progreso de paradas, comandos idempotentes y motivo de cancelación.
- El plan y geometría originales siguen inmutables. Llegadas, salidas,
  permanencia real y omisiones se guardan aparte. La suspensión o edición de una
  programación no altera una ejecución iniciada. Solo inicia salidas vigentes.
- Índice único parcial: una ejecución en curso por productor. Bloqueo por dueño,
  revisión optimista y UUID estable para reintentos. Horas reales del servidor;
  ninguna acción puede avanzar sobre otra parada ni finalizar con pendientes.
- Conserva RLS y lectura exclusiva del productor; sin escritura directa para
  authenticated/anon. Wrappers públicos invoker y helpers privados definer,
  search_path vacío, Auth, rol real y dueño verificados en cada entrada.
- RPC nuevas: rec04_consultar_ejecucion, rec04_iniciar_ejecucion,
  rec04_operar_ejecucion. Consulta activa independiente del límite del historial.
- Interfaz: iniciar desde Guardados/Programados, recuperar el activo al abrir
  Mis recorridos, mapa completo OSM, progreso, próxima parada, visitas manuales,
  motivo opcional de omisión y confirmación de cierre/cancelación. Actualiza al
  regresar del segundo plano. Controladores y temporizador se liberan al salir.
- No hay escritura offline: ante respuesta incierta conserva la misma solicitud,
  bloquea nuevas acciones y permite reintentar/consultar. Tras reiniciar la app
  recupera el estado confirmado por el servidor. No registra llegadas ficticias
  con la hora del dispositivo ni reenvía automáticamente otra acción.
- ETA recalculada localmente con tiempos reales y tramos guardados, sin ORS.
  Omitir una visita elimina su estancia, conservando el trazado y distancias
  planificadas. Sin GPS no se afirma haber medido distancia realmente recorrida.
  El historial distingue plan, estimaciones actualizadas y tiempos reales.
- Reversión operativa: `supabase/reversion/deshabilitar_ejecucion_recorridos.sql`
  revoca las nuevas escrituras; conserva lectura, datos e historial. Restaurar
  esos mismos GRANT habilita de nuevo las operaciones. La migración inicial es
  transaccional y se revierte íntegramente si falla.

Pruebas: PostgreSQL local de estados, aislamiento, snapshots, idempotencia,
revisiones, inicio único, recuperación y reversión; Flutter de ETA, fallos de red,
recuperación, acceso desde Mis recorridos y confirmaciones del panel sin teselas.

Verificación en producción: `test/journey_execution_production_rollback.sql`.
Roles reales, inicio único por RPC y por índice, transiciones inválidas rechazadas,
visitas/omisión, tiempos, revisiones, reintentos, cierre/cancelación, aislamiento,
recuperación del activo/historial y compatibilidad con programaciones. Todas las
escrituras QA se revirtieron en una única transacción; no quedaron datos ficticios.
Las huellas de 8 recorridos, 20 paradas/cálculos y 4 puntos frecuentes no cambiaron.
Programaciones y ejecuciones: 0 antes y después. RLS y permisos conservados;
sin escritura directa de authenticated ni acceso anon. Historial conciliado.
Se validó persistencia SQL transaccional, no reapertura visual ni una escritura QA
confirmada mediante COMMIT. Sin emulador, compilación Android ni push.
