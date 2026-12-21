# ORG-03 · Ofertas de aprovechamiento orgánico

Implementación local del 18 de diciembre de 2026 sobre `feature/products-crud`, HEAD `d6019a41919ffee36e8db7706a193f69ba5991c0`. SQL de ensayo en `agents/organico03_ofertas_local.sql`, fuera de migraciones. Pruebas en `agents/pruebas_organico03_local.cjs`. Solo se añadieron estos archivos y este informe.

## Punto de partida

Se revisaron `agents/organico01_analisis.md` y `agents/organico01_inspeccion.sql`. Según el resultado de ORG-02 proporcionado por el responsable, existen la transición orgánica y los controles comerciales habilitados, falta la columna de oferta y hay un lote de 5 lb oculto sin libro, pedidos abiertos, reservas, anomalías ni propuestas sin cerrar. Nadie confirmó su existencia física actual. Se simuló el caso con datos ficticios. No se consultó ni modificó Supabase.

## Estado privado y origen de la cantidad

`private.org03_lotes` separa la autorización de oferta de los permisos INSERT y UPDATE que ya tienen los clientes sobre productos. No se añade una columna pública que un cliente anterior pudiera modificar. Sin fila el estado es privado con revisión cero. El trigger de producto impide publicación comercial orgánica e invalida el consentimiento ante cambios de fase, titular, unidad o cantidad. Las dos vías de transición pasan por la misma tabla. Ofrecer y retirar solo escriben estado y recibo privados. El retiro conserva producto y conciliación.

- **Con libro.** Se exige apertura, continuidad de saldos y unidad, un único destino orgánico al final, cantidad igual al saldo anterior y a la registrada, saldo comercial final cero. La cantidad se obtiene una sola vez del movimiento. Un libro defectuoso no admite la vía de conciliación histórica.
- **Sin libro al instalar.** Bajo bloqueo se identifica el conjunto previo elegible y se conserva cantidad registrada, unidad y titular. No se acredita stock ni se inserta un movimiento. Solo su propietario puede confirmar explícitamente una cantidad física entre cero y el máximo registrado, con dos decimales como máximo y unidades enteras cuando corresponda. La primera confirmación es definitiva en esta etapa. Un exceso requiere investigación separada. Cero significa agotado. Confirmar deja la oferta privada. Un alta posterior sin libro queda bloqueada con sin_origen.
- **Compromisos.** Se revisan pedidos canónicos y legados, cada reserva, su movimiento inicial, saldo comprometido y vínculo con detalle y pedido. La consulta pública vuelve a verificar disponibilidad. Si aparece un bloqueo la oferta deja de verse, aunque el consentimiento siga activo. Al desaparecer el bloqueo puede volver a verse si el titular no la retiró. Se permite retirar con compromisos. No se alteran reservas ni se restan nuevamente del saldo orgánico.
- **Entregas futuras.** El origen deberá vincularse al id_movimiento de destino o al recibo de conciliación identificado por actor y clave. Añadir un registro privado inmutable de entregas y correcciones vinculadas al asiento original. Bajo el mismo bloqueo de producto, calcular en org03_saldo la base menos entregas más correcciones válidas, sin superar la base ni bajar de cero. Retirar al agotar y no reactivar al corregir. No se implementaron entregas. Hasta entonces retirar al entregar y no volver a ofrecer cantidades parciales sin conciliación.

## RPC y seguridad

Todas las RPC públicas usan SECURITY DEFINER, ruta de búsqueda vacía, referencias calificadas y EXECUTE reservado a authenticated entre los roles de aplicación. Las tablas privadas tienen RLS sin políticas de acceso de cliente y privilegios revocados. Los auxiliares privados no admiten ejecución directa de clientes. El actor siempre procede de auth.uid(). El rol proviene de private.has_role y la propiedad se comprueba además por id_productor. Cambiar el modo visual del administrador no concede permisos. Si el servidor lo reconoce como productor, sigue limitado a sus propios productos. El administrador puro del entorno de pruebas fue rechazado.

| RPC pública | Parámetros en orden | Resultado |
|---|---|---|
| agro_consultar_mi_disponibilidad_organica | p_producto uuid | Estado actual del lote orgánico propio |
| agro_conciliar_organico_historico | p_producto uuid, p_clave uuid, p_revision bigint, p_cantidad numeric | Recibo de la confirmación inicial |
| agro_ofrecer_organico | p_producto uuid, p_clave uuid, p_revision bigint | Recibo de activación con disponibilidad positiva |
| agro_retirar_oferta_organica | p_producto uuid, p_clave uuid, p_revision bigint | Recibo de retiro, sin borrar el producto |
| agro_listar_ofertas_organicas | p_despues uuid opcional, p_limite integer por defecto 20, entre 1 y 50 | Filas ordenadas por UUID, cursor exclusivo con el último id_producto |

La consulta y los recibos propios son JSON con id_producto, unidad, registrada, disponible, origen, id_movimiento, motivo, revision, activa y visible. Registrada es la cantidad del producto, no una confirmación física. Disponible nula significa que no se pudo acreditar. Los motivos incluyen requiere_conciliacion, sin_origen, datos_invalidos, compromisos, libro_inconsistente y agotado. Activa representa consentimiento y visible incluye la elegibilidad actual.

Guardar UUID, producto, revisión y argumentos antes de enviar. Cada nueva intención aceptada incrementa la revisión. Un bloqueo transaccional por actor y clave protege el recibo y FOR UPDATE serializa el producto. El mismo UUID y argumentos devuelven la respuesta original incluso después de un retiro posterior. Consultar de nuevo para conocer el estado actual. Una clave distinta con revisión vencida exige recarga y decisión explícita. No reintentar automáticamente con otra clave. SQLSTATE 42501 indica acceso denegado, 22023 argumentos o clave incompatibles, 23514 regla de negocio y 40001 conflicto de revisión.

**Catálogo.** Solo compradores o productores autenticados y ofertas ajenas. Únicos campos devueltos: id_producto, nombre, fotografia, cantidad, unidad y zona. La foto debe pertenecer al producto y coincidir con una URL HTTPS de imagen Cloudinary versionada sin parámetros. Elegir la primera admisible por id_fotografia. Si falta, devolver nulo. El filtro no demuestra la titularidad de la cuenta Cloudinary ni inspecciona metadatos de la imagen. Antes de producción verificar la cuenta y rutas autorizadas, las políticas de carga y la eliminación de metadatos. La zona usa exclusivamente cantón y provincia de la ubicación pública. No consultar el detalle comercial desde la tarjeta.

**Integración pendiente.** El resumen HAB-03.1 lee una columna opcional en `supabase/migrations/20261215000000_hab031_resumen_publicaciones.sql:64-68`. Seguirá sin conocer este estado hasta adaptar su proyección privada o consultar la nueva RPC. No usar su cantidad de respaldo para activar. Para chat pasar solo id_producto y una clave de solicitud. Resolver destinatario y validar nuevamente rol, oferta vigente, disponibilidad y titular distinto bajo bloqueo en servidor. El contrato comercial actual exige publicación verdadera en `20261208000002_chat_conversaciones_unificadas.sql:355-360`. No se cambió esa condición ni se habilitó chat orgánico, negociación o reservas. FASE-07.1 conserva su diseño de periodos. El destino orgánico sigue siendo terminal.

## Por qué aparecen cero recomendaciones

ORG-01 cuenta todas las filas visibles de public.alternativas_aprovechamiento, sin filtro de categoría. Flutter consulta específicas y después una general en `lib/features/products/data/repositories/products_repository.dart:178-196`. Con cero filas visibles no puede recuperar ninguna. En el árbol revisado la inserción localizada está en `supabase/seed_compostaje_frutas.sql:1-27`, un ejemplo marcado para revisión y no ejecutado, fuera de las migraciones. Las migraciones administrativas cuentan referencias o protegen el borrado de categorías. No se encontró una carga automática. El resultado no permite distinguir por sí solo falta de carga, eliminación previa o visibilidad limitada del ejecutor. Confirmar con el responsable la procedencia de datos y permisos antes de proponer contenido. No se sembraron recomendaciones.

## Pruebas ejecutadas

PostgreSQL 17 desechable en 127.0.0.1, detenido al finalizar. El arnés compartido crea su propia base por ejecución y roles de prueba. Usar exclusivamente un clúster local desechable con wal_level=logical y un instalador con permisos de creación. Ejemplo desde Agro con el servidor de ensayo ya iniciado:

```powershell
node agents/pruebas_organico03_local.cjs "C:\Program Files\PostgreSQL\17\bin\psql.exe" 57483 org03
```

Se reutilizaron pruebas_chat03_local, pruebas_hab021_local y prepararFases de pruebas_fase021_local. Estas dependencias reconstruyen el esquema con DDL histórico local para los marcadores y cuerpos de transición de ensayo. Se quitó exclusivamente del esquema ficticio la columna opcional de HAB ausente en ORG-02. Fotografía y zona se simularon con tablas mínimas. Los controles del entorno de prueba quedaron en su estado inicial, sin reproducir el encendido de producción.

| Grupo | Resultado local |
|---|---|
| 1. Privacidad inicial, anon, sesión vacía, terceros, administrador, permisos directos, otra fase y publicación comercial | Aprobado. El auxiliar también rechazó un lote con reserva generada por PED y otro con pedido legado. |
| 2. Histórico de 5 lb, confirmación de 3,25 lb, exceso, precisión, reintento, segunda conciliación y otro lote con cero | Aprobado. Confirmar no ofrece ni escribe movimientos. |
| 3. RPC manual y aceptación asistida FASE-02.3 | Aprobado. Ambos lotes privados con 5 unidades de destino y cero comercial. |
| 4. Dos conexiones con igual clave, comprador, otro productor, exclusión propia, seis campos exactos, foto filtrada y retiro | Aprobado. Un recibo, sin reactivación por reintento antiguo. |
| 5. Ofrecer y retirar simultáneamente con la misma revisión y distintas claves, pedido sobrevenido y retiro | Aprobado. Se observó bloqueo real, conflicto de revisión, ocultamiento y retiro permitido. |

Se compararon filas completas de productos, movimientos, historial de fases, reservas, pedidos, detalles, ventas externas, propuestas y controles antes y después de las operaciones de oferta. Sin diferencias. Se corrigió durante el ensayo una restricción de cantidad opcional que impedía insertar el estado de lotes nuevos. La ejecución final pasó los cinco grupos. No se ensayaron JWT reales, teléfono, tareas programadas, notificaciones ni transporte push.

## Propuesta de migración formal posterior

1. Con autorización, contrastar ORG-02 con firmas y propietarios de funciones, roles efectivos, RLS, grants por defecto, triggers, claves, unidades y formatos reales de foto. Confirmar que las escrituras de compromisos comparten el bloqueo del producto. Verificar el conjunto histórico antes del corte y revisar planes de consulta con volumen representativo.
2. Tras revisión, preparar una migración nueva transaccional con precondiciones y bloqueo breve, propietario de privilegios mínimos, comprobación de ACL y pruebas de compatibilidad. El archivo local es de instalación única. No ejecutarlo directamente en producción. No tocar el lote remoto ni confirmar cantidades por cuenta del titular.
3. Validar con JWT de productor, administrador en modo productor, comprador, tercero y anónimo. Repetir con controles activos, transiciones reales, resumen HAB, lecturas directas de fotos, reservas, avisos y dispositivos. Coordinar después la interfaz y el contacto sin cambiar Cron, push o periodos.
4. Si surge una regresión, suspender exposición y nuevas activaciones en la frontera RPC, conservar consulta propia y retiro cuando sea seguro, preservar estado y recibos, y corregir hacia adelante. No revertir inventario, historial ni operaciones comerciales por un problema de visibilidad.
