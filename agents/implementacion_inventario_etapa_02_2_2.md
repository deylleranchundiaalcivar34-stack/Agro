# AGRO+ · Etapa 02.2.2 · Base transaccional local de inventario

## Estado y evidencia

Rama `feature/products-crud`, HEAD `7dd87d349a19c6c143c8b36a5a5f1ee5b77a386c`. El árbol inicial tenía cambios de etapas anteriores, incluidos Flutter, rutas y RF-ADM06.3.1. Se conservaron. Se consultaron los informes de [análisis](analisis_inventario_pedidos_etapa_01.md), [diseño](diseno_inventario_etapa_02_1.md) y [conciliación](conciliacion_inventario_etapa_02_2_1.md), junto con las dos exportaciones de metadatos.

La [captura general](inspeccion_inventario_pedidos_etapa_01_resultados.csv) confirma `numeric(10,2) NOT NULL` y el CHECK `productos_cantidad_disponible_positiva`, además de los UPDATE por columna de cantidad/unidad para authenticated y de cantidad, fase, precio y visibilidad para el ejecutor comercial. La [captura complementaria](inspeccion_inventario_complementaria_resultados.csv) contiene 11 coincidencias de 14 objetivos. Confirma las tres RPC de fase, la guardia orgánica, la protección privada de eliminación, el registro de fase inicial, `private.can_access_order`, los dos triggers auxiliares de avisos y las dos rutinas de respuesta de contacto.

| Rutina | Huella de cuerpo local LF y remota |
| --- | --- |
| `agro_pasar_a_venta_directa` | `f554b6b689e496bd77ac0cb9c37af38b` |
| `agro_pasar_a_canales_alternativos` | `b3d043b13da69f925bd8c3d66287f333` |
| `agro_pasar_a_aprovechamiento_organico` | `3f02b04c1c6010d898f4a5c5376f71a1` |
| `agro_impedir_venta_organica` | `3659f74f280ad2557de2037cfa219ee4` |

Se calculó MD5 sobre el cuerpo delimitado de la última definición local, normalizando CRLF a LF y conservando el resto. Las tres RPC tienen dueño `agro_direct_sale_executor`, SECURITY DEFINER, search_path vacío explícito, EXECUTE para authenticated y ausencia de EXECUTE para anon y PUBLIC en la captura. Las huellas del cuerpo no sustituyen esa comprobación de ACL y configuración.

La captura no encontró `public.agro_producto_delete_estado`, `public.agro_eliminar_producto_definitivo` ni `public.agro_proteger_producto_antes_delete`, presentes en una migración histórica local. Sí muestra habilitado `productos_proteger_eliminacion`, vinculado a `private.proteger_eliminacion_producto`, con EXECUTE para PUBLIC. Es una diferencia de esquema y ACL a revisar en una etapa independiente. La migración nueva conserva esa ruta existente y protege el libro adicionalmente mediante una FK restrictiva.

## Archivos y contrato

- [20261204000000_base_inventario.sql](../supabase/migrations/20261204000000_base_inventario.sql). Crea el libro, agrega sus funciones y guardia de consistencia, y sustituye el CHECK de saldo positivo por rango no negativo y finito. El alta mantiene cantidad inicial positiva.
- [pruebas_inventario_etapa_02_2_2.sql](pruebas_inventario_etapa_02_2_2.sql). Matriz SQL con datos sintéticos, transacción reversible y fallo inducido después de actualizar saldo.
- [inventory_base_pglite.cjs](../test/inventory_base_pglite.cjs). Reproduce el esquema mínimo, permisos existentes y roles simulados para aplicar la migración y verificar la matriz y el estado posterior al ROLLBACK.

El libro registra apertura, entrada, ajuste positivo/negativo, pérdida y tipo de regularización de cosecha. Cada fila identifica producto, unidad, magnitud, saldo previo/posterior, actor, fecha, motivo y clave UUID por producto. La regularización se reserva para integrar el ingreso real de cosecha en una entrega posterior; esta etapa no ofrece una RPC pública específica. Las futuras reservas, liberaciones y entregas requerirán tipos y referencia a evento/línea con sus propias invariantes. Ningún asiento nuevo se crea automáticamente al instalar.

| RPC | Permiso y semántica |
| --- | --- |
| `agro_consultar_inventario(p_producto)` | EXECUTE para authenticated. Productor real y titular. Devuelve saldo, unidad, visibilidad, indicador de incorporación e ID del último movimiento; admite consultar productos propios aún sin apertura. |
| `agro_registrar_entrada_inventario(p_producto,p_cantidad,p_motivo,p_clave)` | Añade cantidad positiva al inventario libre incorporado. |
| `agro_ajustar_inventario_libre(p_producto,p_delta,p_motivo,p_clave)` | Delta no nulo y distinto de cero, con motivo. El signo define el tipo. |
| `agro_registrar_perdida_inventario(p_producto,p_cantidad,p_motivo,p_clave)` | Retira magnitud positiva únicamente de libre. |

Las mutaciones requieren EXECUTE para authenticated, identidad válida, rol real producer y propiedad comprobada al bloquear la fila. Admin visual no autoriza la operación. El libro tiene RLS habilitado y sin políticas de cliente, y se revocan accesos directos a libro/secuencia y auxiliares a los roles listados. La apertura de mantenimiento se limita al propietario de la función, registra la cuenta responsable del corte y no infiere su identidad desde parámetros de cliente. El rol de despliegue y los grants efectivos, incluidos herencia y defaults, deben contrastarse en QA.

El escritor valida magnitud finita, precisión antes de asignar a `numeric(10,2)`, entero para `unidad`, motivo y saldo resultante. Con el producto bloqueado, registra el movimiento y modifica la proyección. Una excepción revierte ambos. Un reintento idéntico devuelve el movimiento original aunque hayan ocurrido movimientos posteriores; para recuperar saldo actual se consulta la RPC de lectura. Una clave repetida con otros argumentos se rechaza. El agotamiento conserva fase, visibilidad, fotografías, pedido e historial.

## Compatibilidad y activación

Los escritores actuales son los INSERT de `ProductsRepository.createPreorderProduct` y `ProductService.createProduct`, los PATCH de `ProductService.updateProduct` (edición general) y `updateQuantity` (cantidad/unidad), y las RPC de venta directa, alternativos y orgánico. Venta directa y alternativos escriben saldo/fase; orgánico cambia fase/visibilidad y su contrato de respuesta conserva cantidad. El PATCH de visibilidad y DELETE son operaciones distintas. Los permisos legados se conservan.

La apertura privada es el punto de incorporación. Solo acepta stock físico verificado de venta directa o canales alternativos con unidad válida. No realizar aperturas hasta completar compatibilidad y conciliación. Ningún cliente puede abrir su producto por sí mismo. Los productos sin apertura conservan las escrituras antiguas de cantidad positiva y las fases actuales. Una vez incorporado, la guardia comprueba el saldo y la unidad contra el último movimiento e impide cambios de fase/propiedad por rutas antiguas. La apertura crea una versión de la fila del producto, aun conservando el saldo, para que una transacción con instantánea anterior no pueda escribir por encima del corte sin conflicto. Esa actualización puede activar triggers existentes; verificar sus efectos en QA antes de abrir un producto.

Orden de habilitación:

1. Auditar QA real, propietario de las funciones, RLS, herencia y rutinas de protección. Clasificar preventa y unidades nulas. Conciliar pedidos históricos y stock físico sin fabricar ventas, pérdidas o entregas.
2. Actualizar modelos Dart para distinguir saldo cero de magnitud de movimiento, y separar validación de alta, edición, lectura y delta. Agregar las cuatro llamadas al servicio/repositorio, resultados al ViewModel y reintentos con la misma clave. La edición de metadatos debe omitir cantidad y unidad. Una nueva unidad requiere otra publicación o una futura conversión auditada; esta etapa no la permite para inventario incorporado.
3. Adaptar las transiciones mediante una migración futura basada en las definiciones verificadas. Registrar la cosecha física y preservar el historial de fases. En canales alternativos operar sobre libre. Para orgánico, transferir solo libre positivo, conservar recomendaciones y excluir de ventas con visibilidad falsa; su oferta pública sigue independiente. No cambiar automáticamente de fase por agotamiento.
4. Ensayar cliente anterior y nuevo. Separar despliegue de código, corte de escritores y apertura. Antes de incorporar lotes, cerrar o adaptar todas las rutas legadas incompatibles y conciliar la proyección con el saldo de corte. La apertura debe tomar el saldo real bajo bloqueo y una clave de corte idempotente. Mantener en revisión filas sin unidad o con compromisos previos sin conciliar.
5. Activar reservas únicamente en una etapa posterior, con validación de concurrencia, pedidos y autorización de participantes. Los pedidos confirmados futuros, las consultas aceptadas y los intereses de preventa conservan recorridos distintos.

Si una RPC falla, PostgreSQL revierte movimiento y proyección. Ante una incidencia tras confirmar, pausar nuevas mutaciones y reconciliar por producto. Corregir mediante un movimiento justificado o una migración revisada hacia adelante; preservar historial. Evitar restaurar permisos de escritura antigua sobre productos ya incorporados.

## Pruebas ejecutadas y pendientes

PGlite ejecutó la migración nueva y la matriz SQL sobre un catálogo sintético con RLS de propiedad y grants previos. Pasaron apertura y reintento, exclusión de preventa y producto sin apertura, entrada, ambos ajustes, pérdida, saldo exactamente cero, negativo, cantidades fuera de escala, límite, NaN/infinito, fracciones de unidad, motivo vacío, acceso ajeno y rol no comercial, protección de ACL, conflicto de idempotencia, reversión inducida, conciliación, edición legada, alta positiva, bloqueo de cambios de unidad/fase en incorporados y protección contra eliminación. Después del ROLLBACK se comprobó en otra consulta que no quedaron productos, movimientos ni función de prueba. Pueden quedar huecos de identidad de secuencia durante pruebas transaccionales, lo cual no afecta el orden por producto ni implica movimientos persistidos.

Para repetir la prueba, usar `node test/inventory_base_pglite.cjs` si el módulo está instalado o pasar su ruta local como argumento. Quedan pendientes PostgreSQL real, JWT de Supabase, PostgREST, ACL efectivas heredadas, concurrencia entre conexiones, triggers reales y Android. Flutter y su análisis no se ejecutaron porque esta entrega no cambia código Dart. La migración no se instaló en Supabase.
