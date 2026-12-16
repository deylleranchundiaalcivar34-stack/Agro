# Agro+ · Etapa 02.3 · Historial de movimientos de inventario

Implementación local en `Agro`, rama `feature/products-crud`, HEAD `e3330f3`. El rango `7dd87d3..e3330f3` contiene un único commit, `feat(admin): mejorar categorias y agregar modo productor`. Incluye los cambios de administración, navegación y modo productor que ya estaban presentes al iniciar. Se conserva el árbol de trabajo previo, incluida RF-ADM06.3.1. Se usaron los informes de inventario, en particular el de la [etapa 02.2.4](implementacion_inventario_etapa_02_2_4.md). No apareció el PDF de formalización en el espacio de trabajo.

## Contrato y permisos

La migración inédita `20261204000001_historial_inventario.sql` añade una sola RPC sobre `public.movimientos_inventario` y depende de la base inédita `20261204000000_base_inventario.sql`.

| Argumento | Contrato |
| --- | --- |
| `p_producto uuid` | Producto del productor autenticado. |
| `p_tipos text[]` | Opcional. Subconjunto de los siete tipos del libro. La interfaz agrupa ambos ajustes. |
| `p_desde timestamptz`, `p_hasta timestamptz` | Opcionales. Inicio incluido, fin excluido. El calendario selecciona días locales y Flutter envía sus límites en UTC. |
| `p_antes_de bigint` | Cursor exclusivo. El primer pedido omite el cursor. |
| `p_limite integer` | 25 por defecto, máximo 100. |

La RPC devuelve `movimientos` y `cursor`. Cada asiento incluye identificador, tipo, unidad, cantidad, ambos saldos, fecha y motivo. El identificador y el cursor salen como texto decimal para preservar la precisión de bigint en Flutter web. El orden es el asiento más reciente según el identificador descendente. La consulta usa el índice existente por producto e identificador y lee un registro adicional para decidir si hay otra página. Los asientos nuevos con identificador mayor aparecen al actualizar el historial. El cursor evita que desplacen o dupliquen las páginas ya consultadas.

La función valida sesión con `auth.uid()`, rol productor con `private.has_role` y titularidad en `productos`. Usa SECURITY DEFINER, `search_path` vacío y el mismo propietario del libro. El único grant RPC para los roles cliente es EXECUTE a authenticated. La instalación aborta ante permisos efectivos incompatibles sobre la función o libro y ante capacidad de asumir al propietario o de que un rol excluido asuma authenticated. No se amplían permisos de tabla, secuencia, edición, eliminación o del modo productor del administrador. El motivo es el texto auditado del asiento y el contrato excluye la identidad del operador y su clave de operación.

## Flutter

**Mis publicaciones → Detalle → Inventario → Historial** conserva la bandera desactivada por defecto y comprueba sesión, rol y titularidad visual. El título y la fase proceden del detalle abierto. El saldo vigente y el estado orgánico provienen de `agro_consultar_inventario` al cargar o actualizar el historial. Las páginas y los filtros nunca se usan para deducir el saldo ni se presentan totales parciales como acumulados.

El listado muestra fecha y hora local, cantidad firmada, tipo y saldo posterior. Cada tarjeta se expande para consultar el motivo y ambos saldos. El ajuste negativo conserva su etiqueta propia y el destino orgánico se distingue de la pérdida. El producto legado se identifica mediante la consulta de inventario y carece de asientos fabricados. Un error al cargar otra página conserva los asientos ya visibles. Cambiar filtros reinicia el cursor y descarta respuestas atrasadas.

## Archivos

- `supabase/migrations/20261204000001_historial_inventario.sql` define la consulta y su control de ACL.
- `product_inventory_history.dart`, `product_inventory_service.dart` y `products_repository.dart` contienen el contrato de lectura.
- `product_inventory_history_viewmodel.dart` y `products_viewmodel.dart` coordinan saldo, paginación y sesión.
- `product_inventory_history_view.dart`, `product_inventory_view.dart` y `product_detail_view.dart` integran la pantalla y navegación.
- `agents/pruebas_inventario_etapa_02_3.sql`, `test/inventory_base_pglite.cjs` y `test/product_inventory_history_test.dart` verifican el flujo y sus permisos.

## Validación y QA

- PGlite ejecutó el historial sobre el esquema sintético y las RPC comerciales con los cuerpos históricos comprobados en 02.2.4. Incluye concesión heredada que debe abortar la instalación, permisos efectivos, campos devueltos, orden, filtros, cursor, escritura directa denegada, productos legados, saldo cero, destino orgánico y consulta posterior al ROLLBACK.
- `flutter analyze --no-pub` terminó sin incidencias. `flutter test --no-pub --no-test-assets --reporter expanded` aprobó 305 pruebas, incluidas las seis nuevas de historial.
- PGlite aprobó las matrices de libro, fases e historial, incluido el rechazo de EXECUTE heredado y la comprobación posterior al ROLLBACK. La regresión de RF-ADM06.3.1 aprobó sus 21 comprobaciones en PGlite.
- Las pruebas Flutter sin activos cubren modelos, estados e interacción de widgets con respuestas simuladas. No validan imágenes empaquetadas, arranque de una instalación Android, instalación de migraciones o llamadas a PostgREST real.
- En QA queda verificar propietarios, ACL y políticas efectivas con PostgreSQL y JWT reales, conversión del cursor bigint desde PostgREST, paginación concurrente, fechas en zona horaria del dispositivo y navegación Android con productor, comprador y administrador. La ejecución local no instaló migraciones ni activó inventario, aperturas o reservas.

