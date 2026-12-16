# FASE-01.3.2 · Conciliación de la automatización asistida

16 de diciembre de 2026 · Preparación técnica en Agro. Ningún cambio comercial autorizado por esta etapa.

## Punto de partida y calidad de la evidencia

La decisión propuesta es evaluar en Supabase y reservar la transición al titular autenticado. Se puede preparar un simulador local. Para programar evaluaciones reales falta cotejar el servidor y aprobar las reglas de vida útil.

- **Git local.** En Agro, feature/products-crud está un commit por delante de la referencia local origin/feature/products-crud. HEAD c90a73b48f993c3b8e20a81f707ab8f3a3d79a8b y MERGE_HEAD 6af2677f5d70b3b2ade5ed92a45f1f7f52bd25a9 coinciden con el [análisis del 14 de diciembre](analisis_automatizacion_fases_etapa_01_3.md). Merge abierto, git ls-files -u vacío. Al inicio había 114 M y 115 A en índice sin cambios posteriores, 18 renombrados, 25 MM, 2 AM, 20 modificaciones solo locales y 34 entradas sin seguimiento frente a 13 anteriores. Los dos antecedentes de FASE están sin seguimiento. Sin una instantánea íntegra anterior no se puede atribuir cada edición a una fecha.
- **Alcance.** Se aplicaron las instrucciones AGENTS.md de la conversación. No se encontró otro en la raíz de Agro ni el PDF de formalización en el repositorio o la raíz del espacio. El árbol integrado incluye cambios sin confirmar. Los SQL de supabase/historico_no_ejecutar describen contratos históricos y hay marcadores entre las migraciones. El árbol por sí solo no reconstruye producción.
- **Evidencia del equipo.** [Despliegue HAB-06.2](hab062_despliegue.md) registra siete productos incorporados y regresión Android 14/14. El [registro del 16](hab062_activacion_inventario.md) actualiza el estado del [informe del 15](hab01_habilitacion_general.md) y documenta movimientos de Mora. Según ese registro, inventario activo, ventas externas y confirmación de pedidos apagadas. Prevalece sobre la descripción previa del piloto en [contratos](contratos_integracion_inventario.md). No se repitió la activación ni se verificó remotamente. Los conteos locales y el historial compartido tienen alcances distintos.

## Cambios comprobados desde las 46 migraciones anteriores

Ahora hay 49 SQL en supabase/migrations. Las tres incorporaciones afectan directamente al diseño.

| Versión y archivo | Consecuencia |
| --- | --- |
| 20261214000000_inventario_automatico | Comprueba la firma de Venta directa y la huella del integrador, incorpora saldos elegibles, habilita el corte y refuerza agro_inventario_proteger_saldo. La apertura corresponde al circuito de fase. Cron nunca abre libros ni pide activar productos. |
| 20261214000001_autorizacion_comercial_general | private.agro_operaciones_comerciales separa inventario, ventas_externas y confirmar_pedidos. Revisa escrituras, consultas y confirmación. El corte de incorporación es independiente. Ninguno de estos controles autoriza automatizar fases. |
| 20261215000000_hab031_resumen_publicaciones | agro_resumir_mis_publicaciones consulta de 1 a 50 identificadores con auth.uid() y rol producer. Sirve a la vista del titular. Un trabajo sin JWT necesita una lectura privada acotada. La proyección opcional de oferta_organica_activa mediante JSON y su lectura en publication_summary.dart no prueban columna, oferta pública ni permisos. |

## Matriz de decisión y restricciones

El evaluador solo propone. La última columna describe efectos permitidos exclusivamente tras confirmar. ProductService en lib/features/products/data/services/product_service.dart ya envía fase esperada y comprueba el resultado. Reutilizar el formulario de product_phase_section.dart y las RPC tras cotejar sus firmas.

| Origen y destino | Condición para avisar | Confirmación y efectos que se deben validar |
| --- | --- | --- |
| Preventa → Venta directa | fecha_estimada_cosecha presente y vencida o igual al día local. La estimación no acredita cosecha ni existencias. | El titular confirma cosecha, fecha real, p_disponible, cantidad física positiva, precio y unidad. agro_pasar_a_venta_directa conserva visibilidad y debe generar una sola apertura. Revalidar acuerdos de Preventa antes de cualquier pedido. |
| Venta directa → Canales alternativos | Fecha real válida, regla vigente, umbral alternativo alcanzado y saldo libre positivo conciliado. | agro_pasar_a_canales_alternativos con p_confirmado, precio, misma unidad y todo el libre. Conservar visibilidad. Flutter admite hasta el disponible, pero una fracción puede chocar con el integrador del libro. Impedirla en el recorrido asistido. |
| Canales alternativos → Aprovechamiento orgánico | Umbral de revisión orgánica alcanzado, saldo libre positivo y revisión visual humana pendiente. La edad no demuestra deterioro. | El titular evalúa el lote y confirma la salida mediante agro_pasar_a_aprovechamiento_organico con p_confirmado. Verificar un único destino_organico, saldo comercial cero y estado_publicacion=false. Conservar cantidad orgánica, detalle y alternativas_aprovechamiento. |

No saltar fases aunque hayan vencido ambos umbrales. Sin fecha o regla, con saldo inconsistente o unidad inválida, registrar motivo y omitir la propuesta. Respetar kg, lb y unidad entera. Un alta directa necesita también fecha real para iniciar el cálculo. Nunca deducirla de la publicación, del historial ni de la fecha estimada.

La oferta orgánica nace privada. Solo el titular puede activar o retirar oferta_organica_activa, independiente de estado_publicacion. Si se habilita, verificar listado y contacto de compradores y otros productores autenticados hasta RPC, RLS y chat. Mostrar nombre, foto, cantidad, unidad y zona aproximada si existe. Excluir precio, dirección exacta y coordenadas. El motor no activa ofertas ni inicia conversaciones.

## Protección comercial

- Consultar el último movimiento y su saldo_posterior, unidad, apertura y continuidad. Distinguir libre, reservado y físico comercial (libre más reservado cuando concilian). No restar dos veces la reserva ni interpretar la cantidad orgánica como libre.
- PED-01 en 20261209000001_pedidos_reservas usa ped01_comprometido y ped01_proteger_producto para impedir cambio de fase, dueño, unidad o borrado con reservas abiertas (23514). ped01_guardar_capacidad protege movimientos. Conservar ambas guardas. Una bandera apagada no elimina obligaciones.
- Según la [matriz PED](matriz_estados_pedidos_reservas.md) y 20261209000002_resolucion_reservas, bloquear con reserva, pedido confirmado, en preparación, en entrega, incidencia o cancelación solicitada hasta resolución y conciliación completas. Revisar detalles y pedidos históricos ambiguos. Ante divergencia entre activos y comprometido, bloquear incluso con libre positivo.
- Para NEG-01 y COMP-01 revisar negociación, propuesta vigente, versión aceptada y conversión. Propuesta pendiente o acuerdo sin resolver impiden la confirmación asistida hasta cierre o revalidación explícita compatible. No cancelar, liberar, convertir ni renegociar desde Cron. Esta es una guarda propuesta adicional a PED. Un chat por sí solo no representa una reserva.

## Diseño propuesto para PostgreSQL

### Datos y calendario

Reutilizar productos.id_producto, id_productor, id_fase_actual, fecha_estimada_cosecha (products_repository.dart), cantidad_disponible, unidad_medida, precio_unitario, estado_publicacion, fases_comercializacion e historial_fases_producto. Comprobar tipos y nulabilidad remotos. No se identificó en las migraciones activas un contrato completo de fecha real y vida útil.

1. Incorporar fecha_real_cosecha de tipo date por lote, inicialmente nula, con actor y fecha de confirmación auditados. Rechazar fechas futuras. Registrar correcciones con motivo y nueva versión. La firma actual de Venta directa no recibe esa fecha. Una futura RPC transaccional debe guardarla junto con la transición y revertir ambas si falla cualquier validación.
2. Definir reglas privadas versionadas por referencia agrícola estable, con excepción explícita por producto, vigencia sin solapamiento, días de vida útil positivos y día de inicio de alternativos entre cero y la vida útil. Revisar la clave real del catálogo antes de añadir FK. Priorizar excepción sobre referencia. Evitar coincidencias por nombre libre. Revisión orgánica desde fecha real más vida útil. Son umbrales propuestos sujetos a aprobación agronómica, sin valores predeterminados inventados.
3. Persistir propuesta privada con UUID, producto, titular, origen, destino, ciclo de fase, versión de datos y regla, fecha objetivo, motivo, estado, evaluación, vencimiento y resolución. Estados pendiente, aplazada, descartada, aplicada, caducada y bloqueada. Identificar ciclo con entrada inequívoca de historial o versión monotónica nueva. Registrar eventos inmutables por ejecución, actor, operación, motivo y estado anterior y posterior. Evitar duplicar el historial comercial.

### Ejecución sin Flutter

[Supabase Cron](https://supabase.com/docs/guides/cron) permite invocar funciones de base de datos mediante pg_cron. Proponer una ejecución horaria y calcular el día de negocio explícitamente en America/Guayaquil, zona por confirmar. Usar comparación menor o igual para recuperar días omitidos. El teléfono cerrado no impide evaluar. La recepción push depende del canal y dispositivo.

- Separar funciones privadas de lectura del contexto, cálculo determinista con fecha inyectable, comprobación de impedimentos y persistencia por lote. Compartir reglas entre simulación y confirmación. Leer interruptor global apagado por defecto y permisos por transición antes de cada lote. Si faltan o se desactivan, detener propuestas, envíos y confirmaciones asistidas, manteniendo el flujo manual. Desprogramar el trabajo como segunda medida operativa.
- Procesar lotes acotados por fecha e identificador con cursor y recuperación de omitidos. Evitar dos coordinadores mediante bloqueo asesor transaccional. Revalidar producto al persistir. Aplicar unicidad por producto, ciclo, destino y versión de insumos, más índice parcial de una pendiente o aplazada por ciclo. Resolver colisiones sin repetir avisos. Una nueva ejecución no revive descartes. Aplazar conserva la propuesta hasta la fecha elegida. Invalidar al cambiar dueño, fase, fecha, regla o condiciones relevantes.
- Insertar propuesta y evento de salida en la misma transacción. Clave única por propuesta, receptor, tipo y número de recordatorio autorizado. Reintentar entrega con la misma clave y límite por dispositivo. No asumir entrega exactamente una vez de FCM. Volver a comprobar titular y vigencia antes de enviar. Registrar recuentos y errores sin tokens.
- En confirmación exigir auth.uid(), rol productor efectivo y titularidad actual, nunca modo visual. Bloquear primero producto como PED, después propuesta y dependencias en orden compatible con las RPC reales. Volver a consultar reservas, pedidos, negociaciones, saldo, regla y fase bajo la misma transacción. Verificar que escritores concurrentes serialicen sobre el mismo producto antes de habilitar. Si hay cambios, invalidar y solicitar nueva revisión. Si todo coincide, invocar la RPC existente en contexto del titular y cerrar propuesta con recibo único por UUID y argumentos. Repetición idéntica devuelve recibo, argumentos distintos se rechazan. Un error revierte el conjunto. Conciliar cambios manuales sin repetir movimientos.
- Permisos mínimos para el programador, sin capacidad de ejecutar transiciones, alterar productos o mover inventario. Separar propietario del evaluador y del confirmador. Esquema privado, RLS, sin DML directo de clientes, revocar ejecución pública y conceder solo entradas necesarias. Si se requiere SECURITY DEFINER, fijar search_path vacío, calificar objetos y validar identidad. Exponer al titular solo sus propuestas mediante RPC acotada. Probar denegación a anónimo, otro productor y administrador sin rol habilitado.

### Avisos y análisis visual

20261210001320_avisos_comerciales_y_navegacion enlaza eventos_negociacion con alertas_notificaciones y referencias purchase o negotiation. No fabricar negociaciones. Diseñar una referencia de propuesta y comprobar restricciones, chat06_autorizar_push, chat06_resolver_aviso, registro de dispositivos, reintentos de 20261210001317 y navegación Flutter al detalle autorizado. Mantener bandeja persistente aunque falle FCM. Un aviso antiguo debe abrir un estado actualizado sin ejecutar acciones.

Gemini API quedaría en un servicio de servidor separado, bajo consentimiento, con imagen mínima sin geolocalización, acceso temporal y secreto fuera de Flutter. Guardar versión del modelo, fecha, indicios de maduración o deterioro e incertidumbre con retención limitada. Ante error o desacuerdo prevalece revisión humana. Ningún resultado modifica fechas, stock, precio, visibilidad ni habilita una transición.

## Verificación y siguiente etapa

La [consulta consolidada](inspeccion_automatizacion_fases_etapa_01_3.sql) amplía objetivos HAB, guardas PED, FCM, huella SHA-256 normalizada como HAB-02.1, dependencias de pg_depend e indicios textuales. Una mención puede ser comentario o sobrecarga y una dependencia dinámica puede faltar. Solo catálogos, REPEATABLE READ READ ONLY, un resultado CSV con seccion, objeto, elemento y detalle, y ROLLBACK. No exporta tokens, cuerpos ni filas comerciales.

**Prueba local del 16 de diciembre.** Node y PGlite en memoria, sin Docker ni extensiones instaladas para esta tarea. Ejecución completa con catálogo vacío de Agro (62 filas) y con productos y dos funciones sintéticas (84 filas, tres registros entre dependencias e indicios). Un solo resultado con filas en cada caso. Al finalizar, transaction_read_only volvió a off. Esto valida sintaxis y ejecución local, sin acreditar permisos reales, semántica comercial ni entrega móvil.

**FASE-01.3.3 recomendada.** Con autorización separada, exportar el CSV desde Supabase y comparar firmas, propietarios, ACL, RLS, políticas, triggers habilitados, huella del integrador y escritor único de historial con HAB y PED. Confirmar disponibilidad e instalación de pg_cron, rol ejecutor, zona y trabajos existentes en el panel. La consulta no lee comandos de trabajos ni valores de controles. Verificar aparte esos valores, calidad de fechas, reglas, saldos y obligaciones con evidencia autorizada. No interpretar ausencia de permisos o datos como prueba superada.

Antes de programar, acordar umbrales y probar localmente un evaluador sin escrituras comerciales con reloj fijo. Cubrir víspera, día exacto, atraso, fecha ausente, ingreso directo, reserva concurrente, incidencia, acuerdo pendiente, doble ejecución, descarte, cambio manual y apagado. Exigir cero transiciones y movimientos por evaluación y un solo aviso por evento. Dejar para QA autorizada las pruebas con JWT/RLS reales y teléfono cerrado, sin conexión y al reabrir el aviso. No activar Cron en esta etapa.
