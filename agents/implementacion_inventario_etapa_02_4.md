# Agro+ · Etapa 02.4 · Interfaz y recuperación de operaciones de inventario

Implementación local en `Agro`, rama `feature/products-crud`, HEAD `e3330f3`. Se conservaron los cambios preexistentes y RF-ADM06.3.1. Referencias de trabajo de las etapas [02.2.3](implementacion_inventario_etapa_02_2_3.md), [02.2.4](implementacion_inventario_etapa_02_2_4.md) y [02.3](implementacion_inventario_etapa_02_3.md).

## Interfaz

**Mis publicaciones → Detalle → Inventario → Historial** reutiliza la pantalla de inventario. El detalle aporta la fase y la RPC de inventario aporta el saldo y la unidad. La pantalla distingue disponibilidad, agotamiento, incorporación pendiente, cantidad orgánica, consultas fallidas y operación pendiente. Los estados se expresan en texto. Se puede actualizar el saldo sin reintentar una mutación.

La confirmación existente explica cómo afecta la entrada, el ajuste o la pérdida al saldo. El formulario desplazable valida el signo y los decimales según la unidad y exige motivo. La vista conserva el diálogo único y el modelo bloquea envíos simultáneos. La tarjeta de recuperación muestra tipo, importe, fecha y motivo sin controles de edición. El historial conserva sus filtros y su paginación.

## Diario y ciclo de vida

Se declaró como dependencia directa `path_provider`, que ya estaba resuelta en el proyecto. Se descartó SharedPreferences para este registro porque su persistencia no está pensada para datos críticos. El diario nativo usa el directorio de soporte de la aplicación y guarda un archivo por cuenta y producto. Persiste únicamente los identificadores necesarios, tipo, cantidad o delta, motivo, UUID y fecha. La presencia del archivo representa el estado pendiente. El registro se escribe en un archivo temporal con vaciado al sistema de archivos y se publica mediante renombrado. El bloqueo local serializa lecturas, altas y limpieza en ese ámbito.

| Situación | Comportamiento |
| --- | --- |
| Primera confirmación | Guarda el intento antes de invocar la RPC. Si falla el guardado o termina la sesión antes del envío, no inicia la mutación. |
| Resultado incierto o reapertura | Conserva el registro y muestra sus argumentos originales. Al abrir Inventario se lee el diario y se consulta el saldo. La verificación del recibo y el reintento son acciones explícitas. |
| Verificar operación | Consulta el recibo. Si falta o hay conflicto, conserva el registro. Si coincide, limpia el diario e intenta actualizar el saldo. |
| Reintentar movimiento | Primero consulta el recibo. Si está ausente, envía el mismo UUID y los mismos argumentos. Un recibo coincidente resuelve la recuperación sin volver a invocar el escritor. |
| Confirmación y fallo posterior | El movimiento sigue confirmado aunque falle la consulta de saldo. Si falla la limpieza, conserva el registro y permite completarla. Tras otro reinicio se resolverá por el recibo del servidor. |
| Rechazo definitivo del primer envío | Libera el registro local si el servidor confirma el rechazo y la limpieza concluye. Un rechazo durante un reintento incierto conserva el pendiente. |

El repositorio crea el diario para la cuenta y el producto activos. El archivo se valida contra ese ámbito al leer. El modelo comprueba la sesión después de las esperas relevantes; cerrar sesión invalida los modelos activos. Cambiar de cuenta o producto no lista registros de otro ámbito. Un fallo de lectura del diario bloquea las escrituras nuevas y tampoco borra su contenido.

Se conservan las RPC de escritura y su idempotencia. La migración inédita `20261204000002_recibo_inventario.sql` añade `agro_verificar_movimiento_inventario(uuid,uuid,text,numeric,text)`. Recibe producto, UUID, tipo del libro, magnitud y motivo originales. Devuelve un único campo `estado` con valor `ausente`, `confirmado` o `conflicto`. Comprueba sesión, rol productor y titularidad, coteja también el actor que originó el asiento y no devuelve datos del operador. Usa el propietario del libro y `search_path` vacío. La única concesión cliente de esta RPC es EXECUTE a authenticated y la migración comprueba permisos efectivos. Un recibo ausente representa esa lectura; si el primer envío sigue en tránsito, la clave única del escritor protege el reintento.

## Protección local y límites

El archivo queda bajo el aislamiento que ofrece el sistema operativo para el directorio de soporte. El motivo es información comercial y el JSON queda en claro dentro de ese ámbito. El manifiesto Android excluye la carpeta de las copias en nube y de la transferencia entre dispositivos mediante las reglas de cada versión. No se guardan credenciales ni se registran argumentos sensibles en logs. Queda pendiente comprobar las políticas de respaldo y protección del resto de plataformas. Un equipo comprometido, el borrado de datos de la app o un fallo físico del almacenamiento exceden la garantía ensayada de cierre y reapertura normal. El adaptador web conserva las consultas y bloquea las mutaciones al no contar con este diario nativo.

## Archivos

- Modelos y diario local en `product_inventory.dart`, `inventory_pending_slot.dart`, `inventory_pending_native.dart` e `inventory_pending_platform.dart`.
- RPC de inventario y control de sesión en `product_inventory_service.dart`, `products_repository.dart`, `product_inventory_viewmodel.dart` y `products_viewmodel.dart`.
- Interfaz en `product_inventory_view.dart` y `product_detail_view.dart`.
- Dependencia existente en `pubspec.yaml` y `pubspec.lock`. Exclusión de copias en `AndroidManifest.xml`, `agro_backup_rules.xml` y `agro_data_extraction_rules.xml`.
- Pruebas de recuperación en `product_inventory_recovery_test.dart`. Se ajustaron las pruebas de inventario e historial para inyectar un diario de prueba y se añadió soporte en `inventory_test_support.dart`.
- Migración de recibo, `pruebas_inventario_etapa_02_4.sql` y ajuste de `inventory_base_pglite.cjs`. El guion `pruebas_inventario_etapa_02_3.sql` ahora valida campos y tipos JSON, longitud, cursor presente o nulo, arreglos vacíos y límites con comparaciones que detectan valores ausentes.

## Resultados locales

- PGlite aprobó libro, fases, historial reforzado y recibos. Se probó la ausencia de recibo, el conflicto, la confirmación, el rechazo a terceros y anónimos, el rechazo de ACL heredadas y la reversión. Una verificación y el reintento con el UUID original conservaron el número de asientos y el saldo.
- PGlite de RF-ADM06.3.1 aprobó 21 comprobaciones.
- `flutter analyze --no-pub` terminó sin incidencias. Pasaron las 21 pruebas enfocadas de inventario e historial y las 312 pruebas de la suite completa con `flutter test --no-pub --no-test-assets --reporter expanded`.
- Se comprobó la estructura XML y el enlace de ambas reglas de respaldo en el manifiesto Android. La exclusión efectiva durante copia y restauración queda pendiente de una prueba en dispositivo.

Las pruebas de Flutter sin activos cubren el contrato simulado y los widgets. La reapertura se ensaya con un directorio real y nuevas instancias de diario y modelo en el equipo local. Las pruebas no empaquetan activos ni verifican un APK, un proceso Android terminado por el sistema o una sesión real de Supabase.

## Checklist para la etapa 02.5

- [ ] Revisar en QA aislada la migración inédita, el propietario efectivo, JWT reales, RLS y las ACL de las RPC y del libro.
- [ ] Interrumpir la conexión antes y después del commit, terminar el proceso Android, reabrir Inventario y comprobar que Verificar y Reintentar conservan UUID, argumentos y un único asiento. Repetir con dos conexiones a PostgreSQL.
- [ ] Validar cambio de cuenta, cierre de sesión, aislamiento por producto, fallos de escritura y limpieza, y restauración de copias de Android. Revisar respaldos y protección del diario en las demás plataformas antes de habilitar escrituras.
- [ ] Recorrer en Android el detalle, inventario, teclado, texto ampliado, historial, estados orgánico y agotado, y la regresión de RF-ADM06.3.1. Validar convivencia con el cliente anterior.
- [ ] Mantener el inventario y las aperturas desactivados mientras se completa QA. La migración sigue inédita.
