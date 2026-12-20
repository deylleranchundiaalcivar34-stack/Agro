# AGRO+ · Etapa 02.2.3 · Inventario en Flutter

## Alcance y estado inicial

Rama `feature/products-crud`, HEAD `7dd87d349a19c6c143c8b36a5a5f1ee5b77a386c`. El árbol ya contenía cambios de productos, rutas, administración y RF-ADM06.3.1; se conservaron. Se contrastaron el [diseño](diseno_inventario_etapa_02_1.md), la [implementación 02.2.2](implementacion_inventario_etapa_02_2_2.md), su [migración](../supabase/migrations/20261204000000_base_inventario.sql) y la [matriz SQL](pruebas_inventario_etapa_02_2_2.sql).

## Revisión de la base SQL

- La captura de metadatos identifica a `postgres` como propietario de `productos`, con RLS habilitada y sin FORCE. Las funciones nuevas y el libro pertenecen al rol que ejecuta la migración. PGlite comprobó que las seis funciones SECURITY DEFINER tenían el mismo dueño que el libro y `search_path` vacío. En QA se debe comprobar que el rol de instalación sea el previsto, que pueda consultar/modificar las tablas que usa el contrato y que los roles cliente no puedan asumir al propietario. La captura no demuestra permisos de objetos aún sin instalar.
- Se detectó que revocar grants de roles nominales no elimina permisos heredados. La migración inédita ahora verifica ACL efectivas de tabla, columnas, secuencia y ejecución, y aborta en caso de permisos incompatibles. PGlite simuló USAGE heredado sobre la secuencia y comprobó que la instalación aborta y el libro no queda creado tras rollback. Se conservan los permisos existentes de productos, las funciones históricas y `private.has_role`.
- Apertura y movimientos bloquean la fila de producto. La apertura materializa una versión de la fila aun si conserva el saldo, para que una transacción con instantánea anterior no escriba por encima del corte. Para productos incorporados, la guardia contrasta saldo/unidad con el último movimiento y bloquea cambios de fase o titular. Los productos sin apertura conservan los escritores heredados. No se habilitó la apertura. Aún se debe reproducir la carrera con sesiones independientes en PostgreSQL, incluidas escrituras heredadas iniciadas antes del corte.
- El FK `ON DELETE RESTRICT` bloquea el borrado definitivo aun con **solo un movimiento de apertura**. La prueba local cubre ese caso. Flutter mantiene la confirmación existente para el borrado definitivo; PostgreSQL conserva la última decisión. Ocultar una publicación sigue siendo una operación separada. Las fases incorporadas muestran una explicación hasta adaptar las RPC comerciales.
- El guion local obtuvo una confirmación y verificó, en una consulta posterior al ROLLBACK, ausencia de productos, movimientos y función de prueba. Ese resultado corresponde al esquema sintético y sus identidades simuladas.

## Integración y contratos

Desde **Mis publicaciones → Detalle → Inventario**, el productor titular puede consultar saldo y unidad. Buyer, admin y admin en modo productor conservan sus recorridos previos. La bandera `AGRO_INVENTORY_ENABLED` es false por defecto. Al activar una compilación de QA, la base de datos sigue autorizando las acciones. La interfaz no incluye apertura, historial completo, reservas ni pedidos.

| RPC | Parámetros |
| --- | --- |
| `agro_consultar_inventario` | `p_producto` |
| `agro_registrar_entrada_inventario` | `p_producto`, `p_cantidad`, `p_motivo`, `p_clave` |
| `agro_ajustar_inventario_libre` | `p_producto`, `p_delta`, `p_motivo`, `p_clave` |
| `agro_registrar_perdida_inventario` | `p_producto`, `p_cantidad`, `p_motivo`, `p_clave` |

El formulario usa precisión y unidad de productos. Entrada y pérdida reciben magnitudes positivas, ajuste recibe delta con signo. El motivo y la confirmación son obligatorios. El ViewModel bloquea envíos simultáneos y conserva UUID y argumentos ante timeout o respuesta no verificable. Un reintento usa la misma operación. El estado pendiente permanece en memoria al volver al producto durante la sesión; no sobrevive al cierre de la aplicación. Tras éxito se hace otra lectura de saldo; nunca se usa el saldo histórico de la respuesta para actualizar el vigente. Si la lectura posterior falla, se informa el fallo y se permite consultar de nuevo sin repetir la escritura.

La lectura distingue legado confirmado, incorporado, agotado, error de consulta y RPC ausente. Si falla la lectura con bandera activa, se pueden editar metadatos omitiendo cantidad/unidad, pero se bloquea el editor reducido y el avance de fase hasta verificar estado. Solo una lectura explícita de legado habilita el ajuste anterior. La edición general de productos incorporados omite cantidad/unidad y admite saldo cero. El catálogo marca **Agotado**, conserva acceso al detalle y sigue limitando el inicio de contacto a productos con saldo. Las conversaciones existentes conservan sus vías de acceso. Las altas conservan cantidad positiva.

## Archivos

| Área | Archivos |
| --- | --- |
| Contrato | `product_inventory.dart`, `product_inventory_service.dart`, `products_repository.dart`, `product_service.dart`. |
| Estado y vistas | `product_inventory_viewmodel.dart`, `products_viewmodel.dart`, `product_inventory_view.dart`, `product_detail_view.dart`, `product_edit_view.dart`, `product_card.dart`, `product_phase_section.dart`. |
| SQL local | `20261204000000_base_inventario.sql`, `pruebas_inventario_etapa_02_2_2.sql`, `inventory_base_pglite.cjs`. |
| Flutter | `product_inventory_test.dart`, `product_edit_view_test.dart`, `product_edit_service_test.dart`. |

## Resultados locales

- `flutter analyze --no-pub` terminó sin incidencias.
- `flutter test --no-pub --reporter expanded` completó **298 pruebas**. La cobertura nueva incluye firmas RPC, lectura, agotamiento, motivo, errores, misma clave en reintentos, refresco, bloqueo de duplicados, flag y roles, metadatos con saldo cero, y edición legada condicionada a una lectura correcta.
- `node test/inventory_base_pglite.cjs <ruta local de PGlite>` superó las comprobaciones de propietario y ACL sintéticas, fallo de instalación por herencia, matriz de movimientos y comprobación posterior a ROLLBACK.

## Pendientes antes de activar

Validar la migración en Supabase QA independiente, propietarios y grants reales, JWT y RLS, PostgREST, concurrencia de apertura con movimientos y PATCH legado, triggers y transiciones comerciales. Adaptar las RPC de fase antes de incorporar productos dependientes, conciliar saldos y probar compilaciones anterior y nueva en Android. Mantener la bandera desactivada hasta cerrar estas comprobaciones. La instalación, apertura y despliegue quedan fuera de esta entrega.
