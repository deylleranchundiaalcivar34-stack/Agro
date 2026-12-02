# Implementación administrativa: etapa 01

La cuenta administrativa se reconoce desde el perfil existente. Antes de esta etapa, el enrutador enviaba todos los roles a las ramas del mercado y la barra trataba al administrador como alternativa del comprador.

Se incorporan cuatro vistas iniciales sin consultas ni datos simulados, una barra propia y el menú de cuenta compartido. El enrutador separa las rutas administrativas de las del mercado y restringe creación, edición, publicaciones propias y zona pública al productor. El registro público rechaza el rol admin también en el ViewModel. Las rutas de cuenta comunes siguen disponibles. Estas restricciones de interfaz no sustituyen autorización en servidor.

## Revisión local de RLS y siguientes etapas

Las migraciones locales contienen políticas limitadas a propietario o participante para productos, favoritos, chat, contactos y perfiles privados, y políticas específicas para ejecutores de RPC. No se encontró en las migraciones revisadas un conjunto completo de políticas administrativas para listar y gestionar usuarios, productos y categorías. Antes de implementar operaciones, inspeccionar las políticas, grants, funciones, esquema y migraciones realmente desplegados; definir permisos mínimos por operación, proteger cambios de rol y datos privados, y comprobar accesos cruzados con cuentas reales. No se ejecutó SQL ni se verificó el estado remoto. La navegación cliente no constituye una barrera de seguridad para la API.

## Validación pendiente

Comprobar en teléfono acceso, menú, cierre de sesión, navegación directa y aislamiento con los tres roles. Verificar por separado permisos y RLS en Supabase antes de conectar datos administrativos. Las carpetas de datos y ViewModels quedan reservadas hasta que existan operaciones reales.

## Resultados locales

`flutter analyze --no-pub`: sin incidencias. `flutter test --no-pub test/admin_navigation_test.dart test/main_navigation_view_test.dart`: 18 pruebas aprobadas. Las pruebas usan autenticación simulada y no validan RLS ni dispositivos reales. La primera ejecución de la prueba nueva falló por proveedores ausentes en el montaje de la pantalla de inicio; se aisló la prueba de la regla de redirección y se repitió con éxito.
