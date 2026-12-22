# Despliegue de Preventa, plazos y alertas comerciales

Despliegue autorizado después de las pruebas de recorridos. Proyecto verificado: Agro. No se compiló ni reinstaló la APK, no se activó PED-01 y no se hizo push.

## Qué se aplicó y en qué orden

| Archivo local | Versión registrada en Supabase | Resultado |
|---|---|---|
| `20261222000001_preventa_disponibilidad_asistida.sql` | `20261222005029` | Fecha de Preventa obligatoria para altas nuevas, máximo inicial de 15 días y reprogramación asistida. |
| `20261222000002_plazos_comerciales_por_publicacion.sql` | `20261222005041` | Fijación del plazo de cada publicación y nuevas reglas de 15 días de Venta directa más 7 de Alternativos. |
| `20261222000003_alertas_revision_comercial.sql` | `20261222005104` | Avisos internos tres y un día antes, sin duplicados, y contexto autorizado para Gemini. |

Después se desplegó `agro-assistant` **v9**, manteniendo verificación JWT. Solo cambió el manejador para incorporar `commercial_guidance` y su archivo de recomendaciones; los otros archivos de la v8 coincidían con los locales. El respaldo previo está en `.dart_tool/agro_assistant_v8_backup.json`, ignorado por Git y sin valores de secretos.

Los números remotos fueron asignados al aplicar las migraciones. Antes de usar en el futuro un despliegue masivo con CLI, conciliar su historial con estos archivos: no intentar reaplicarlos solo porque sus versiones numéricas difieren. No se renombraron migraciones anteriores ni se editó manualmente el historial de Supabase.

## Protección de publicaciones existentes

- Se capturaron antes del despliegue los datos y relojes de los **15 productos** y la regla histórica existente.
- La migración fijó primero los plazos previos de las 15 publicaciones y después creó las nuevas reglas para las seis categorías.
- La comparación final confirmó los mismos 15 productos, sin cambios en sus datos, fases o relojes. La regla histórica de 120 días y 60 adicionales se conserva.
- Las publicaciones que antes no tenían regla conservan esa ausencia; no se les inventa un vencimiento retroactivo.
- Una regla ya asignada no se puede sobrescribir: debe crearse otra versión para nuevas publicaciones.
- Los datos de reprogramación y confirmación se cambiaron únicamente en productos de prueba dentro de transacciones revertidas. No quedaron publicaciones de prueba.

## Automatización y alertas

El reloj FASE-07.3 y el cron ya estaban habilitados. Se conservaron sus controles y la expresión `0 5,11,17,23 * * *`; no se creó otro cron ni se ejecutó un lote persistente para forzar avisos.

Los avisos anticipados se integran en el sincronizador de propuestas existente. Se generan cuando quedan tres o un día y el plazo permite esa anticipación; no se generan al ingresar a la fase. Se deduplican por producto, historial, fecha de revisión y anticipación. Una reprogramación puede crear avisos para la nueva revisión.

Son avisos de **revisión comercial**, no de caducidad ni deterioro. Las propuestas siguen siendo asistidas: el productor confirma la transición y, para salir de Preventa, confirma la cosecha. Los bloqueos existentes por inventario, pedidos, reservas y negociaciones permanecen en el motor.

Al finalizar no había avisos anticipados persistidos. Es coherente con no haber forzado la evaluación de productos reales y con que las pruebas se revirtieron. Falta observar la siguiente ejecución normal del cron y, cuando corresponda la fecha, la aparición del aviso en Android. Esta migración instala avisos internos; no demuestra por sí sola la entrega FCM.

## Pruebas realizadas

**Automatizadas:** 25 pruebas Flutter focalizadas aprobadas y 15 pruebas de servidor aprobadas. Se reutilizaron pruebas de Preventa, previsualización de plazos, propuestas, orientación comercial y asistente.

**SQL real, con rollback:**

- Rechazo de Preventa sin fecha y con fecha superior a 15 días; Venta directa admite fecha nula.
- Previsualización y asignación 15/7 en publicaciones nuevas y reloj de Venta directa de 15 días.
- Avisos de tres y un día, sin duplicados al repetir la evaluación; nuevo aviso tras reprogramar.
- Protección de una versión de regla ya asignada.
- Contexto comercial solo para el productor autorizado y sin datos comerciales innecesarios; comprador y anon bloqueados.
- Propuesta generada al cumplirse la fecha, sin cambiar automáticamente la fase ni duplicarse al sincronizar.
- Reprogramación idempotente, confirmación explícita obligatoria y transición de Preventa a Venta directa con cosecha confirmada.
- Repetir la confirmación conserva el resultado y no duplica el historial.

En la prueba de transición se separaron los tiempos del alta y de la confirmación de los productos ficticios, como ocurre entre operaciones reales. Crear ambos eventos en la misma transacción con el mismo timestamp produce una ambigüedad de historial; no se debilitó la validación del motor para eludirla.

**Gemini real:** petición autenticada a `commercial_guidance` sobre una publicación existente del productor. Respondió HTTP 200 para Preventa con orientaciones permitidas sobre preparar cosecha, confirmar disponibilidad real y coordinar condiciones. La fecha de revisión se obtuvo del producto; no se modificó su información. Las demás fases tienen cobertura de implementación y pruebas focalizadas; no se afirmó una prueba física nueva en las cuatro fases.

La revisión de seguridad terminó sin nuevas categorías de avisos. El contador de funciones SECURITY DEFINER accesibles a autenticados pasó de 74 a 77 por las tres RPC intencionales de lectura; sus controles de rol y permisos se comprobaron. La advertencia previa de protección de contraseñas filtradas no se modificó.

## Lo que queda por validar

1. Observar una ejecución real posterior del cron y los avisos en su fecha correspondiente.
2. Revisar en Android el formulario con el plazo efectivo, el panel de revisión y las recomendaciones por fase; no se repitió esa revisión física durante este despliegue.
3. Probar por separado la entrega FCM; bandeja interna y notificación push son mecanismos distintos.
4. Conciliar versiones de migraciones antes de un futuro despliegue masivo. La migración local de reserva atómica PED-01 sigue fuera del despliegue y el trigger de activación permanece ausente.

Evidencias auxiliares en `.dart_tool/`: `commercial_backend_snapshot_before.json`, `commercial_dates_alerts_rollback.sql`, `commercial_proposals_rollback.sql`, `commercial_deploy_node_tests.log` y `commercial_deploy_flutter_tests.log`. Son archivos locales ignorados por Git; no contienen contraseñas ni tokens.
