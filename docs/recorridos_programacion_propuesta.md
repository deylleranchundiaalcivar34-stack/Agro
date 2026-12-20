# Propuesta: programación privada de recorridos

Aplicada con autorización expresa en Agro el 12 de diciembre de 2026:
20261212171109_programar_recorridos_semanales_privados.sql.
Versión original registrada y conciliada; no se aplicaron otras migraciones.

- Reutiliza recorridos y recorrido_paradas. Añade recorrido_programaciones
  y recorrido_ejecuciones; no altera datos ni columnas existentes.
- Única o semanal, días ISO 1–7, fecha inicial/final opcional y hora continental.
  La próxima salida se calcula en PostgreSQL con America/Guayaquil, independiente
  de la zona de la conexión o teléfono. La UI usa UTC-5 exclusivamente continental.
- Para programar se requiere una ruta calculada y guardada: sus tiempos permiten
  comprobar conflictos y derivar llegadas. No se consulta ORS al programar.
- Cada programación conserva una versión del plan. Al crear, editar, reactivar
  o consultar programaciones se materializa la próxima salida, idempotentemente,
  con snapshot de geometría, paradas, visitas y llegadas. Las anteriores no cambian.
  No se generan automáticamente todas las semanas pasadas sin abrir el módulo;
  tampoco se afirma que una salida pasada se haya completado físicamente.
- Editar incrementa versión y cancela solo futuras ejecuciones de la versión
  anterior, sin borrarlas. Suspender/cancelar conserva historial. Reactivar abre
  el formulario y vuelve a validar horarios, duplicados y posibles cruces.
- Se bloquean duplicados de una misma ruta y salida, incluso entre reglas
  semanales solapadas. Los cruces de duración pueden confirmarse expresamente.
  El cálculo de posibles cruces usa un intervalo acotado alrededor del comienzo
  compartido de las reglas; no representa seguimiento ni disponibilidad real.
- RLS de lectura por dueño y rol productor. authenticated no dispone de INSERT,
  UPDATE ni DELETE directo sobre las tablas nuevas. La escritura se canaliza
  mediante wrappers públicos SECURITY INVOKER y helpers privados SECURITY DEFINER
  con Auth, rol, dueño, search_path vacío y bloqueo transaccional por productor.
  Esto permite mantener snapshots inmutables sin exponer credenciales al cliente.
- RPC: rec03_listar_programaciones, rec03_guardar_programacion y
  rec03_estado_programacion. Las RPC anteriores y puntos frecuentes no cambian.
- La consulta devuelve las 200 ejecuciones más recientes; el resto se conserva
  en la base. Paginación histórica ampliada puede añadirse después.

Reversión operativa: supabase/reversion/deshabilitar_programaciones_recorridos.sql
revoca las nuevas RPC y helpers de escritura, conservando tablas y datos.
Ante fallo de aplicación inicial, la transacción revierte toda la migración.

Pruebas locales: PostgreSQL con recorridos existentes, snapshots, UTC-5, cambio
semanal, reintentos, conflictos y medianoche, días inválidos, versiones, estados,
RLS comprador/productor/anon y reversión sin pérdida. Flutter: zona horaria,
carga compartida, días, conflicto confirmado y planificador anterior.

Verificación real: test/journey_schedule_production_rollback.sql ejercita las RPC
con roles existentes y revierte íntegramente su transacción. Aprobados guardado,
reintentos, próximos días/horas UTC-5, conflictos, permanencias, versiones,
suspensión/reactivación/cancelación y aislamiento de productor/comprador/anon.
No quedan programaciones ni ejecuciones de prueba. Las huellas y cantidades de
8 recorridos, 20 paradas (incluidos cálculos) y 4 puntos frecuentes permanecen iguales.
La prueba valida persistencia SQL dentro de la transacción, no reapertura visual
del módulo ni conservación de un registro de prueba después de COMMIT.
No se ejecutó Android ni se hizo push. No incluye GPS en vivo, compradores o clima.
