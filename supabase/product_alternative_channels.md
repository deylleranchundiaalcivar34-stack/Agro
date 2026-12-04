# Venta directa → Canales alternativos

Implementación local. La migración no se ha ejecutado en Supabase.

## Nombre de fase pendiente de confirmar

Ejecutar primero [inspect_product_alternative_channels.sql](inspect_product_alternative_channels.sql),
que solo contiene SELECT. Muestra todas las fases e IDs, incluido el nombre entre
comillas para identificar espacios o variantes. No se conoce el resultado remoto.

Flutter espera `Venta directa` y `Canales alternativos`, sin distinguir mayúsculas.
No se asume ningún ID. Si el catálogo remoto usa otro nombre, acordar ese nombre
y ajustar ambas implementaciones antes de instalar; no renombrar datos a ciegas.
El preflight exige una única fase de cada nombre y comprueba que no haya espacios
externos incompatibles con la consulta Flutter ni duplicados al recortar espacios.

## Flujo Flutter

La sección de fase conserva el diálogo anterior y ofrece el segundo avance solo
al productor propietario de una Venta directa. Mantiene la primera transición.
El diálogo conserva cabecera verde con texto blanco, scroll vertical y bloqueo
durante confirmación/envío. La unidad es de solo lectura.

La cantidad destinada debe ser positiva, respetar las reglas de unidad actuales
y no superar la disponible. La validación se hace en el formulario, tras releer
el producto en el servicio y finalmente en la RPC bajo bloqueo. El precio admite
valores finitos mayores o iguales a cero. Se pide confirmación antes de enviar.

La cantidad elegida se guarda como cantidad_disponible de la publicación en
Canales alternativos. No se crea una segunda publicación para la diferencia ni
un movimiento de inventario independiente. No hay conversión de unidad.
Fotos, visibilidad, categoría e identidad del producto se conservan.

El servicio comparte validación y diagnóstico con la primera transición, pero
invoca una RPC dedicada. El ViewModel bloquea envíos duplicados y solo cambia
detalle/listas después de validar la respuesta y confirmación del historial.
PGRST202/42883 muestran un mensaje específico de RPC aún no instalada. No hay
fallback a UPDATE de fase ni INSERT de historial desde Flutter.

## SQL incremental para revisión

[20261108_product_alternative_channels.sql](migrations/20261108_product_alternative_channels.sql)
crea `public.agro_pasar_a_canales_alternativos` con estos parámetros:

| Parámetro | Tipo |
|---|---|
| p_id_producto | text, convertible a UUID |
| p_cantidad | numeric |
| p_precio | numeric |
| p_unidad | text |
| p_fase_esperada | bigint |
| p_confirmado | boolean DEFAULT false |

Devuelve jsonb con el producto actualizado, fase_anterior tomada de la fila
bloqueada e historial_registrado=true. La identidad procede únicamente del helper
instalado `agro_direct_sale_private.jwt_user_id()`, sin UUID de usuario enviado por
Flutter ni dependencia de permisos del esquema auth.

La función es SECURITY DEFINER con dueño agro_direct_sale_executor, search_path
vacío y row_security=on. Reutiliza permisos y políticas existentes; no altera
políticas, tablas, helpers ni la RPC agro_pasar_a_venta_directa.
EXECUTE se concede solo a authenticated como cliente y se retiran ACL de otros
roles, incluso las que pudieran proceder de defaults. El dueño conserva sus
derechos de propiedad. No se amplían permisos de tablas al cliente.

El preflight comprueba que el bloqueo de UPDATE directo de fase e INSERT directo
en historial siga efectivo, incluidas membresías transitivas. Si encuentra una
vía abierta, aborta para revisarla; no modifica silenciosamente roles compartidos.
También comprueba identidad instalada, dueño limitado y fases únicas.

Se usa la preparación temporal de SET/CREATE del parche JWT revisado, incluida
la comprobación de SET de session_user, autoridad administrativa por otorgante,
instantánea de ADMIN/INHERIT/SET y restauración exacta antes de COMMIT. Una falta
de autoridad aborta antes de crear la nueva RPC. No se amplía permanentemente
la membresía de postgres ni se concede acceso a auth.

## Transacción y concurrencia

La RPC obtiene identidad y bloquea el producto con FOR UPDATE. Comprueba rol
producer, propiedad, fase actual Venta directa y fase esperada. Resuelve IDs
por nombre. Exige confirmación, cantidad finita positiva con hasta dos decimales,
máximo 99999999.99 y no superior al disponible bloqueado; unidades indivisibles
exigen enteros. La unidad debe coincidir literalmente con la registrada, usando
el contrato actual kg/lb/unidad. El precio debe ser finito y no negativo.

Solo actualiza fase, cantidad y precio. Inserta exactamente una fila con
id_producto e id_fase_nueva; UUID y fecha usan los defaults. Cuenta historial
antes/después, verifica la nueva fila por UUID y relee los datos que debe conservar.
Cualquier error revierte UPDATE e INSERT. El trigger inicial de creación no se
toca; no se instala otro logger. Se rechazan triggers diferibles para evitar
confirmar una auditoría que pudiera duplicarse después de retornar.

Dos llamadas al mismo producto se serializan: tras confirmar la primera, la
segunda encuentra la fase nueva y se rechaza sin otro historial. Si supera cinco
segundos de espera puede fallar por lock_timeout. Si la primera revierte, la otra
puede completar. Los cambios concurrentes de cantidad también quedan sujetos al
bloqueo de fila; el límite usa la cantidad real leída bajo ese bloqueo.

## Verificación local y pruebas pendientes de base de datos

Las pruebas Flutter usan HTTP simulado y un viewport móvil. Comprueban límites,
unidad, precio, permisos visuales, confirmación, bloqueo de duplicados, respuesta
con historial, listas, fotos/visibilidad y regresión de la primera transición.
No certifican ejecución SQL, RLS ni concurrencia real.

Resultado local: `flutter analyze --no-pub` sin problemas; 73 pruebas aprobadas
al ejecutar `flutter test --no-pub` con product_phase_transition_test.dart,
product_alternative_channels_test.dart, product_edit_service_test.dart,
product_edit_view_test.dart y product_quantity_test.dart.

En staging, después de revisar nombres y permisos:

1. Crear una preventa y verificar que su historial inicial siga funcionando;
   ejecutar Preventa → Venta directa y editar normalmente.
2. Ejecutar la nueva RPC como productor propietario; comprobar los datos y un
   solo UUID nuevo de historial. Probar cantidades parcial y total, kg/lb/unidad,
   precio cero, fotos existentes y producto oculto.
3. Rechazar cantidad mayor a la disponible, cero/negativa, unidad distinta,
   precio inválido, otro productor, comprador, anónimo y fase distinta. Ninguno
   debe dejar cambios ni historial. Inducir fallo de historial en fixture aislada
   y confirmar rollback completo.
4. Comprobar que UPDATE directo de id_fase_actual e INSERT directo de historial
   fallen como authenticated. Confirmar ACL del helper y ejecución de ambas RPC.
5. En dos conexiones independientes, mantener abierta la transacción A tras la
   RPC y lanzar B contra el mismo producto. Confirmar A antes del timeout: B debe
   rechazar la fase y quedar una fila nueva. Repetir con timeout y rollback de A.
6. Verificar en el Xiaomi con teclado y texto ampliado que todos los campos y
   botones del diálogo sean accesibles; comprobar cancelar, confirmar y reabrir.

No se aplicó la migración ni se realizaron transiciones remotas durante este trabajo.
