# Integración de productos, inventario y pedidos

Merge local de `origin/feature/products-crud` (`d6019a4`) sobre `main` (`016f207`).
Se integra el historial compartido sin repetir commits mediante cherry-pick.

- Inventario, historial, ventas externas, pedidos canónicos y resúmenes de publicaciones.
- Modo productor de administración y comprobaciones de sesión en consultas comerciales.
- Se conservan Gemini v8, Publicar/autocompletado, caché local, navegación sin duplicados, restricciones de chat y acceso GPS mediante JourneyLocationSource.
- Recuperación de compras legadas preservada; las nuevas operaciones siguen el flujo canónico.
- Se incorpora flutter_localizations del SDK. Se elimina flutter_dotenv y el asset .env: configurar únicamente SUPABASE_URL y SUPABASE_ANON_KEY públicos mediante dart-define en los próximos builds.

## Migraciones

Consulta de solo lectura al historial de Agro: las versiones 20261208000005,
20261209000001–20261209000004, 20261214000000, 20261214000001 y 20261215000000
ya están registradas. Se conservan los cuatro marcadores históricos de main
en los conflictos add/add; no se vuelve a ejecutar SQL antiguo. Los archivos
de activación de inventario incorporados documentan versiones ya aplicadas,
no son nuevas autorizaciones para activar o cambiar producción. No se aplicaron
migraciones ni se modificó Supabase. No hay una nueva versión pendiente detectada.

## Verificación

Análisis estático completo: cero errores y cero advertencias; 205 avisos informativos
de estilo/deprecación. Pruebas focalizadas: 121 aprobadas, 2 omitidas por su configuración.
Incluyen inventario/recuperación/historial, pedidos/chat, notificaciones, modo productor,
reconocimiento y autocompletado. Sin compilación Android, emulador ni push.

Edición espera explícitamente las categorías, evitando depender de la carga paralela
del catálogo público. Su prueba usa categorías simuladas para aislar la caché persistente.

El cambio local previo de pubspec.lock (listen/test_api) queda sin commit,
preservado sobre el lockfile integrado. android/build/ y docs/superpowers/ intactos.
