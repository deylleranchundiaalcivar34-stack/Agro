# Integracion en una sola app Agro+

## Base y preservacion

Se verificaron ambas carpetas con git status --short --branch y git log:
Agro usa feature/products-crud y Agro-comprador usa feature/comprador. Ambas
parten de a4614fa. El trabajo de comprador estaba sin commit: seis archivos
modificados de productos, dos tests modificados, el widget, migracion y pruebas
nuevas. Los cambios generados de plataformas no contenian funcionalidad a portar.

No se encontro AGENTS.md ni PDF de formalizacion en las carpetas consultadas.
Se aplicaron las instrucciones de la conversacion y se revisaron los informes de
agents/ en la referencia y la guia UI/UX local del destino.

Antes de copiar se comprobo que los archivos correspondientes de Agro no tenian
cambios locales. Los hashes SHA-256 de los 14 archivos de referencia y del destino
antes de integrar estan en integration_source_snapshot.json. No se copiaron
archivos generados, historiales de agents/ ni configuraciones de entorno.

Se preservaron test/source_text_policy_test.dart (UTF-8), los cambios locales de
plataformas, documentos, propuestas y SQL existentes en Agro. Agro-comprador se
uso exclusivamente como referencia. No hubo cambio de rama, commit, push ni
ejecucion de SQL remoto.

## Flutter integrado

- Modelo AgriculturalProduct con oferta_organica_activa independiente de ventas.
- Repositorio con lectura compatible de columnas opcionales, validacion de
  respuestas y diagnosticos sanitizados; se conserva id_producto para el chat.
- ViewModel compartido para catalogo, gestion privada y ofertas, sin convertir
  errores de consulta en listas vacias.
- ProductsCatalogView comparte Productos y Aprovechamiento organico entre buyer
  y producer. Mis publicaciones solo gestiona productos propios de producer.
  La seleccion de pestañas conserva busqueda/filtros de ventas y el refresco del
  modulo vuelve a cargar las ofertas cuando esa pestaña esta seleccionada.
- ProductDetailView y OrganicOfferButton ofrecen/retiran solo despues de que
  agro_ofrecer_organico devuelva la confirmacion esperada. El detalle conserva
  su scroll y actualiza el estado sin depender de una segunda lectura exitosa.
- OrganicOffers muestra nombre, foto, cantidad, unidad y zona publica si existe.
  La proyeccion elimina precio, direccion exacta y coordenadas incluso si una
  respuesta inesperada los incluyera. El ID solo se usa para contactar.
- ContactProducerButton y ChatRepository se reutilizan sin duplicar el modulo de
  chat. El INSERT usa id_producto e identidad de sesion; despues obtiene el ID
  persistido del chat y navega a su ruta existente. Los errores no inventan chats.
- Las cuentas sin sesion o sin rol de mercado no consultan ofertas ni ven contacto.
  Una oferta sin cantidad disponible no muestra el boton de contacto.

## Migraciones incluidas, no ejecutadas

1. supabase/migrations/20261116_organic_offers.sql: copia de la base de referencia,
   con bandera inicialmente false, trigger de consistencia, RPC de escritura del
   propietario y proyeccion publica original. No se debe repetir a ciegas si ya
   esta desplegada: usa ADD COLUMN y CREATE FUNCTION sin IF NOT EXISTS.
2. supabase/migrations/20261117_organic_offers_marketplace_chat.sql: extension
   posterior a la base. Permite buyer/producer, excluye ofertas propias de la
   consulta y mantiene estado_publicacion=false. Su identificador ordena esta
   extension despues de la base; no programa ninguna ejecucion automatica.

La extension comprueba firmas base y RLS antes de aplicar cambios. No redefine
can_view_product ni las politicas de intereses/CRUD/ventas. Conserva esa funcion
en la rama comercial del permiso para iniciar chats y agrega helpers de acceso
organico SECURITY DEFINER, search_path vacio, propietario postgres y EXECUTE
limitado a authenticated.

Una oferta activa ajena habilita acceso al producto relacionado con el chat y
permite iniciar conversacion con cantidad positiva. La identidad de iniciador y
remitente sigue siendo auth.uid(); no se permite autocontacto ni suplantacion.
Retirar la oferta la elimina de la proyeccion y bloquea chats nuevos. Los chats
previos y mensajes siguen privados entre sus dos participantes. Una politica
adicional de productos conserva los datos relacionados necesarios para que el
chat no pierda nombre/propietario al retirar la oferta; no vuelve a listar el lote.

Las politicas previas de participantes para ventas se conservan. Las politicas
adicionales de chats/mensajes se limitan a participantes de productos organicos.
No se alteran estado_publicacion ni las ofertas ya guardadas al instalar la extension.

## Verificacion remota pendiente

agents/inspect_integrated_organic_offers.sql contiene solo SELECT de metadatos
para contrastar firmas, definiciones, permisos, politicas, RLS y bandera. No se
ejecuto. Debe revisarse todo el conjunto de politicas del servidor, porque las
politicas permisivas adicionales se combinan por OR. No se asume que el estado
local de las migraciones coincida con lo desplegado.

Si falta la base, comprobar sus dependencias y desplegarla antes de la extension.
Si ya existe, contrastar su firma/definicion y aplicar solo la extension pertinente
tras autorizar el despliegue. PGRST202 puede indicar ausencia, firma o cache; 42501
puede ser rol o permiso. No se atribuye ninguna causa remota sin codigo/mensaje
y metadatos. El diagnostico Flutter usa ProductsRead con operacion, codigo y
mensaje sanitizado sin ID, parametros, detalles ni credenciales.

No fue posible probar SQL en PostgreSQL local: no hay psql disponible y Docker
no tiene motor activo. Las pruebas Flutter usan transporte simulado y no prueban
la ejecucion de RLS. No se inicio un motor ni se descargaron imagenes.

## Matriz manual en Supabase y telefono

Usar una compilacion de Agro/feature/products-crud con configuracion habitual
gestionada por el usuario; esta tarea no lee .env ni instala una APK.

1. Productora propietaria: Uvas Patateñas, 5 libras, fase organica, estado fuera
   de ventas y oferta privada. No aparece en ofertas ajenas ni en ventas.
2. Ofrecer para aprovechamiento: esperar confirmacion; el detalle muestra Retirar
   oferta y Oferta activa. Cantidad, unidad y estado_publicacion no cambian.
3. Compradora autenticada: refrescar ofertas, ver el lote y Contactar al productor.
   Verificar nombre, foto, 5 libras y zona publica; sin precio, direccion ni coordenadas.
4. Otro productor autenticado: mismo recorrido de consulta/contacto. Sus propias
   ofertas se gestionan en Mis publicaciones y no se listan como ofertas ajenas.
5. Consultar por chat: ambos iniciadores abren su conversacion persistida con la
   propietaria; no una conversacion entre ellos. Enviar/recibir un mensaje por actor.
6. Propietaria: Retirar oferta. Compradora y otro productor refrescan y dejan de
   verla. No pueden iniciar chats nuevos para esa oferta. Los chats previos siguen
   visibles solo a sus participantes; una tercera cuenta no puede leerlos ni enviar.
7. Comprobar rechazos de anonimo, administrador sin rol de mercado, activacion de
   producto ajeno, autocontacto y remitente falsificado. Confirmar ventas e intereses
   existentes y CRUD propio, sin ampliar la gestion a otros productores.
8. Repetir carga fallida y Reintentar: error distinto de vacio; recuperar sin duplicar
   publicaciones ni conversaciones. Revisar los codigos reales si algun paso falla.

## Resultado local final

```text
flutter analyze
No issues found! (ran in 20.5s) - salida 0

flutter test
02:13 +293: All tests passed! - salida 0

git diff --check
Sin errores de espacios - salida 0
```

Salida de la suite completa: agents/integration_full_tests.log. La primera tanda
focalizada paso 47 pruebas y fallo una expectativa de una tarjeta fuera del area
construida; se corrigio el desplazamiento del test y la suite completa paso despues.
Los 14 archivos de referencia conservan los hashes originales tras integrar.

## Archivos funcionales incorporados o modificados

```text
lib/features/products/data/models/agricultural_product.dart
lib/features/products/data/repositories/products_repository.dart
lib/features/products/presentation/viewmodels/products_viewmodel.dart
lib/features/products/presentation/views/product_detail_view.dart
lib/features/products/presentation/views/products_catalog_view.dart
lib/features/products/presentation/widgets/product_delete_button.dart
lib/features/products/presentation/widgets/organic_offers.dart
test/my_publications_test.dart
test/product_catalogue_test.dart
test/organic_offer_detail_test.dart
test/organic_offers_repository_test.dart
test/organic_offers_test.dart
test/product_read_compatibility_test.dart
test/organic_marketplace_chat_test.dart
supabase/migrations/20261116_organic_offers.sql
supabase/migrations/20261117_organic_offers_marketplace_chat.sql
```

Tambien se agregaron este informe, agents/inspect_integrated_organic_offers.sql y
agents/integration_source_snapshot.json. Los logs se conservan como evidencia local.
No se modificaron las implementaciones de chat: se reutilizaron sus componentes
y se prepararon los ajustes de autorizacion en la migracion de integracion.
