# ETAPA 4 — Avisos anticipados y orientación voluntaria

Preparación local sobre `743b3c3`. No se desplegó SQL ni Edge Functions, no se
activaron funcionalidades y se conservaron los cambios ajenos.

## Avisos

- `20261222000003_alertas_revision_comercial.sql` requiere ETAPA 2 y FASE-02.5.
  Lee el reloj y las versiones fijadas existentes: no modifica 15/7, 120/60,
  fechas, cosechas, fases, inventario, precios, pedidos ni sus bloqueos.
- Integra avisos internos en el barrido existente de propuestas, conservando
  firma, OID, resultado y paginación. Copia el cuerpo instalado de Mirian antes
  de agregar la llamada a avisos; no reimplementa sus decisiones. No crea otro
  cron ni altera la frecuencia o activación del programador.
- Emite únicamente con 3 o 1 días civiles restantes en Guayaquil. El periodo
  debe ser MAYOR que la anticipación: una ventana de 3 días solo recibe el aviso
  de 1 día; una de 1 día no genera avisos al alta. No recupera avisos de días que
  ya pasaron. Requiere publicación visible, titular productor e historial válido.
- Preventa usa su disponibilidad estimada; las fases comerciales, su ingreso
  efectivo y duración fijada. Orgánico no tiene un vencimiento inventado.
- Deduplica por producto, historial de fase, fecha de revisión y anticipación,
  mediante clave primaria y transacción. Una reprogramación explícita puede
  generar avisos para la nueva fecha; los anteriores quedan como historial
  fechado. Eliminar una alerta no vuelve a emitir la misma clave.
- Usa `alertas_notificaciones` y la bandeja/lectura existentes. El aviso contiene
  producto, fase, fecha prevista, anticipación y acción; abre el detalle que
  consulta el contexto actual del titular. La referencia UUID se valida al navegar.
- Son avisos IN-APP. No amplía la cola FCM vinculada a propuestas ni activa nuevos
  envíos push. No exige fabricar una propuesta de transición antes de vencer.

## Gemini y permisos

- Amplía `agro-assistant` con `commercial_guidance`. Verifica JWT y rol persistido,
  y consulta `agro_contexto_revision_comercial` con el JWT del usuario. Esta RPC
  exige productor titular; no basta con que un producto sea público.
- Comparte exclusivamente nombre, categoría, fase y calendario comercial, sin
  precio, cantidades, reservas, contactos, ubicación ni conversación. Ignora los
  datos de producto aportados por el cliente y usa el presupuesto Gemini existente
  `agro_reservar_llamada_gemini`, reservado en servidor con la clave de servicio.
  No añade ni sustituye las cuotas actuales.
- Gemini selecciona de 1 a 3 orientaciones de un catálogo breve por fase.
  El servidor rechaza claves desconocidas, duplicados y texto libre; solo devuelve
  textos revisados. No presenta su salida como diagnóstico, deterioro, caducidad,
  aptitud alimentaria, propiedades del lote o compradores interesados. Compostaje
  se propone como posibilidad que debe evaluarse, no como aptitud certificada.
- El panel del titular es compacto y desplegable: fase, días restantes, fecha y
  siguiente acción. Solo el botón voluntario consulta Gemini; abrir el producto o
  ejecutar cron NO consume Gemini. Bloquea doble pulsación, muestra cuota/error y
  descarta respuestas anteriores al cambiar de cuenta o de producto/fase.
- Sin la nueva RPC, el panel se oculta conservando el flujo anterior. La revisión
  pendiente no se interpreta como caducidad. No agrega campos de conservación.

## Validación y pendientes

- Node: 26 pruebas aprobadas de orientación, autenticación, autorización, cuota,
  contexto mínimo, rechazo de respuestas inventadas y regresiones del asistente
  de catálogo y respuestas rápidas de chat. Proveedor y Supabase simulados.
- Flutter: 70 pruebas aprobadas del panel/contratos y regresiones de propuestas,
  notificaciones, detalle, clasificación, orgánico y plazos comerciales.
- Análisis Dart focalizado sin errores ni advertencias; 10 avisos informativos
  de estilo y deprecaciones Material del SDK existente.
- `node agents/pruebas_alertas_anticipadas_local.cjs --static`: aprobado.
  El mismo arnés acepta `RUTA_PSQL PUERTO ROL` para un clúster local desechable y
  prepara las migraciones combinadas y las comprobaciones de 3/1, ventanas cortas,
  ocultos, reprogramación, permisos, duplicados y conservación del OID del motor.
- PostgreSQL y Deno no están disponibles: no se ejecutó la migración ni Deno check.
  Pendiente probar en PostgreSQL aislado la cadena completa, ACL, concurrencia,
  continuidad del barrido y rollback ante errores. También pendientes Gemini real,
  cuota del servidor y navegación con una alerta real entre dos cuentas.
- Antes de cualquier despliegue, verificar el respaldo del motor instalado y
  aplicar primero SQL; luego Edge Function y cliente. Esta preparación no implica
  autorización de despliegue. Sin APK, instalación de dependencias ni push a GitHub.
