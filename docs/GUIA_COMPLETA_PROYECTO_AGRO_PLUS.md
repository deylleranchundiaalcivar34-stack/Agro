# Agro+: guía detallada del proyecto y sus conexiones

Documento de referencia técnica y funcional elaborado a partir del código local, `pubspec.yaml`, `pubspec.lock`, pruebas y scripts disponibles el **6 de noviembre de 2026**, en la rama `feature/products-crud`.

**Raíz de la aplicación:** `C:\Users\saqui\Desktop\Proyecto_agro+\Agro`.

Todas las rutas de las tablas parten de esa carpeta. Los enlaces de este documento permiten abrir los archivos del repositorio. No se incluyen contraseñas, tokens, valores de `.env` ni credenciales de servicios.

> Alcance: este documento describe la implementación encontrada. No representa una auditoría del servidor Supabase ni confirma que los scripts SQL locales estén desplegados. Las políticas RLS, funciones, triggers y permisos actuales de la base remota deben verificarse por separado. La generación de esta guía no modifica datos ni código de la aplicación.

## Índice

1. [Qué es Agro+ y qué funciona actualmente](#1-qué-es-agro-y-qué-funciona-actualmente)
2. [Mapa general de carpetas](#2-mapa-general-de-carpetas)
3. [Arquitectura y comunicación entre capas](#3-arquitectura-y-comunicación-entre-capas)
4. [Arranque y configuración compartida](#4-arranque-y-configuración-compartida)
5. [Navegación](#5-navegación)
6. [Autenticación, perfiles y roles](#6-autenticación-perfiles-y-roles)
7. [Inicio y resumen del catálogo](#7-inicio-y-resumen-del-catálogo)
8. [Productos: archivos y responsabilidades](#8-productos-archivos-y-responsabilidades)
9. [Flujos completos de productos](#9-flujos-completos-de-productos)
10. [Base de datos y relaciones](#10-base-de-datos-y-relaciones)
11. [Fotografías y Cloudinary](#11-fotografías-y-cloudinary)
12. [Unidades, cantidades y fechas](#12-unidades-cantidades-y-fechas)
13. [Ocultación y eliminación definitiva](#13-ocultación-y-eliminación-definitiva)
14. [Otros módulos y estado real](#14-otros-módulos-y-estado-real)
15. [Dependencias declaradas y resueltas](#15-dependencias-declaradas-y-resueltas)
16. [Plataformas y archivos nativos](#16-plataformas-y-archivos-nativos)
17. [Pruebas y diagnóstico](#17-pruebas-y-diagnóstico)
18. [Documentos y SQL existentes](#18-documentos-y-sql-existentes)
19. [Cómo orientarse al desarrollar](#19-cómo-orientarse-al-desarrollar)
20. [Límites y observaciones verificables](#20-límites-y-observaciones-verificables)
21. [Glosario](#21-glosario)

## 1. Qué es Agro+ y qué funciona actualmente

Agro+ busca conectar productores agrícolas y compradores para publicar cosechas, consultar disponibilidad y expresar interés antes de la venta. El README plantea preventa, venta directa y aprovechamiento de excedentes. Es necesario distinguir ese objetivo de negocio de las pantallas y operaciones ya implementadas.

| Área | Implementación encontrada | Qué significa para el usuario |
|---|---|---|
| Arranque | Carga de configuración, inicialización de Supabase, recuperación de sesión y pantalla de espera | La aplicación prepara sus servicios antes de mostrar la navegación principal. |
| Autenticación | Registro, ingreso con correo/contraseña y cierre de sesión | Utiliza Supabase Auth. La confirmación de correo depende de la configuración del servidor. |
| Perfil y rol | Lectura del perfil desde `usuarios` y relación `tipos_usuario` | La aplicación distingue productor, comprador y administrador; no concede administración desde el selector de roles. |
| Inicio | Conteos de productos visibles, productos recientes y categorías | Las métricas se consultan en Supabase; no son números de demostración. |
| Catálogo | Consulta, buscador, filtros por categoría, tarjetas y detalle | Muestra publicaciones visibles y sus fotografías asociadas. |
| Publicación | Formulario de preventa con cantidad, unidad, precio, categoría, fecha y fotografía opcional | Guarda el producto y, si corresponde, la relación de su fotografía. |
| Gestión del productor | Mis publicaciones, edición, cambio de cantidad, ocultación y restauración | Conserva el identificador y los datos del producto. |
| Interés de compra | Registro de interés en una preventa | No equivale a un pedido ni descuenta existencias. |
| Eliminación definitiva | Componente de confirmación aislado y SQL propuesto | No existe todavía un flujo completo conectado al catálogo para ejecutar la eliminación segura propuesta. |
| Mapa | Pantalla con mensaje de implementación pendiente | No consulta ubicaciones ni dibuja un mapa funcional actualmente. |
| Chat | Pantallas de lista y sala con mensajes de implementación pendiente | No hay mensajería Realtime implementada en esas vistas. |
| Perfil visual | Información de cuenta, acceso al catálogo y cierre de sesión; otras opciones tienen callbacks vacíos | No todos los elementos visibles representan funcionalidades terminadas. |

Los números de las fases descritos conceptualmente en el README no deben usarse como claves de la base. El usuario confirmó que en Supabase `id_fase = 1` corresponde a `Preventa`; el repositorio de creación busca la fase por nombre.

## 2. Mapa general de carpetas

```text
Proyecto_agro+/
└── Agro/                         ← aplicación Flutter activa
    ├── lib/                      ← código Dart de producción
    │   ├── main.dart             ← inicialización y proveedores globales
    │   ├── app.dart              ← MaterialApp y configuración del router
    │   ├── core/                 ← servicios y presentación compartidos
    │   └── features/             ← funcionalidades separadas por módulo
    │       ├── auth/
    │       ├── home/
    │       ├── main/
    │       ├── products/
    │       ├── map/
    │       ├── chat/
    │       ├── profile/
    │       └── splash/
    ├── assets/images/            ← recursos visuales incluidos en la aplicación
    ├── test/                     ← pruebas automatizadas
    ├── docs/                     ← explicaciones y propuestas
    │   └── proposals/            ← SQL pendiente de revisión/aplicación
    ├── supabase/                 ← inspección y propuesta de migración local
    │   └── migrations/
    ├── android/                  ← proyecto anfitrión Android
    ├── ios/                      ← proyecto anfitrión iOS
    ├── web/                      ← entrada y metadatos de la aplicación web
    ├── windows/                  ← proyecto anfitrión Windows
    ├── macos/                    ← proyecto anfitrión macOS
    ├── linux/                    ← proyecto anfitrión Linux
    ├── agents/                   ← carpeta auxiliar local; sin archivos listados en la revisión
    ├── .dart_tool/               ← metadatos generados por herramientas Dart/Flutter
    ├── build/                    ← resultados generados de compilación
    ├── .env                      ← configuración de conexión; valores omitidos
    ├── pubspec.yaml              ← dependencias, versión, assets e iconos
    ├── pubspec.lock              ← versiones concretas resueltas
    ├── analysis_options.yaml     ← reglas del analizador
    └── README.md                 ← presentación general y objetivos del proyecto
```

Las carpetas de respaldo situadas junto a `Agro`, si se utilizan, no forman parte del árbol activo de ejecución. Para ejecutar comandos del proyecto se debe entrar en `Agro`, donde está `pubspec.yaml`.

| Ubicación | Función | Relación con el resto |
|---|---|---|
| [lib](../lib/) | Implementación de la aplicación | Se compila para las distintas plataformas. |
| [assets/images/logotipo_oficial.png](../assets/images/logotipo_oficial.png) | Identidad visual | Se declara como asset y como origen de iconos del lanzador. |
| [test](../test/) | Pruebas de reglas, servicios y widgets | Importa código de `lib` y sustituye servicios externos en los casos correspondientes. |
| [docs](./) | Documentación | No se ejecuta como parte de Flutter. |
| [supabase](../supabase/) | Scripts locales relacionados con el esquema | No sincroniza ni altera automáticamente el servidor por existir en esta carpeta. |
| `.dart_tool/` | Resolución y configuración de herramientas | Se regenera; no contiene la lógica de negocio que se debe editar. |
| `build/` | Artefactos de compilación | Cambiar un archivo aquí no cambia de forma mantenible la aplicación fuente. |
| `.git/` | Historial y estado de Git | Es independiente de Supabase y de las publicaciones del usuario. |
| `.flutter-plugins-dependencies` | Información generada sobre plugins | Conecta herramientas de Flutter con implementaciones nativas de paquetes. |
| `.metadata` | Metadatos del proyecto Flutter | Ayuda a las herramientas a reconocer la estructura y sus plataformas. |
| [.gitignore](../.gitignore) | Exclusiones de Git | No es un mecanismo de autorización ni protege archivos que se empaqueten como assets. |

## 3. Arquitectura y comunicación entre capas

La organización sigue **MVVM con separación por funcionalidades**. Hay vistas, ViewModels y una capa de datos con modelos, repositorios y servicios. No se encontró una capa `domain/` con casos de uso e interfaces para todos los módulos; por ello conviene describir la separación concreta del código antes que afirmar que toda la aplicación aplica Clean Architecture completa.

```mermaid
flowchart TD
    U[Usuario] --> V[Vistas y widgets Flutter]
    V --> VM[ViewModels: estado y acciones]
    VM --> R[Repositorios: lectura y coordinación]
    R --> PS[ProductService: edición y visibilidad]
    R --> SS[SupabaseService]
    PS --> SS
    R --> CS[ProductStorageService]
    PS --> CS
    SS --> A[Supabase Auth]
    SS --> DB[API de datos de Supabase / PostgreSQL]
    CS --> C[Cloudinary: archivos de imagen]
    DB --> M[Modelos Dart]
    M --> VM
    VM -->|notifyListeners| V
```

| Capa | Responsabilidad | Ejemplo | Qué no debe confundirse |
|---|---|---|---|
| Vista | Dibujar controles y recoger decisiones | `ProductCreateView` recoge cantidad y unidad | Un botón visible no sustituye una política RLS. |
| Widget reutilizable | Resolver una parte visual o interacción específica | `ProductImagePicker` muestra la foto seleccionada | Seleccionar un archivo no significa que esté subido. |
| ViewModel | Mantener estado, ejecutar acciones y notificar cambios | `ProductsViewModel` controla carga y envío | Una lista en memoria no es la fuente persistente de verdad. |
| Repositorio | Formular consultas y coordinar el flujo de datos | `ProductsRepository` consulta categorías y productos | No todas sus operaciones forman una transacción única. |
| Servicio de negocio/datos | Encapsular operaciones especializadas | `ProductService` verifica propietario al editar | Las comprobaciones de cliente deben acompañarse de controles en servidor. |
| Servicio externo | Hablar con un proveedor | `ProductStorageService` envía multipart a Cloudinary | No guarda por sí solo la fila de fotografía en PostgreSQL. |
| Modelo | Convertir datos a objetos y exponer propiedades útiles | `AgriculturalProduct.fromMap` interpreta relaciones | Dos modelos pueden representar el mismo producto para usos distintos. |

### Provider y ChangeNotifier

`provider` permite que un widget encuentre un objeto compartido sin pasarlo manualmente por todos los constructores. `context.read<T>()` obtiene la instancia para ejecutar una acción; `context.watch<T>()` y los consumidores reconstruyen la parte de interfaz que depende de su estado.

Los ViewModels heredan de `ChangeNotifier`. Al cambiar una lista, un indicador de carga o un error llaman a `notifyListeners()`. La pantalla reacciona a ese estado. Esto no es una suscripción Realtime a PostgreSQL: las listas se vuelven a consultar explícitamente después de las operaciones previstas.

## 4. Arranque y configuración compartida

### Archivos centrales

| Archivo | Contenido y propósito | Se conecta con |
|---|---|---|
| [lib/main.dart](../lib/main.dart) | `main`, bootstrap, carga de `.env`, `Supabase.initialize`, preparación de sesión, pantalla de arranque y proveedores globales | `SupabaseService`, `AuthViewModel`, `ProfileRepository`, `ProductsViewModel`, `ProductsRepository`, `AgroApp`, `SplashView`. Se documenta, sin modificarlo. |
| [lib/app.dart](../lib/app.dart) | `AgroApp`, un `StatefulWidget` que crea una instancia de `AppRouter` y devuelve `MaterialApp.router` | Lee `AuthViewModel`, aplica `AppTheme.lightTheme` y decide la ruta inicial según autenticación. |
| [lib/core/network/supabase_service.dart](../lib/core/network/supabase_service.dart) | Acceso a `Supabase.instance.client`, usuario actual y cambios de autenticación | Repositorios y ViewModels que necesitan Supabase. Permite sustituir la dependencia al probar. |
| [lib/core/network/supabase_client.dart](../lib/core/network/supabase_client.dart) | Exportación de compatibilidad del servicio | No crea una segunda conexión ni contiene otra configuración de credenciales. |
| [lib/core/router/app_router.dart](../lib/core/router/app_router.dart) | Rutas, redirecciones de autenticación y ramas principales | Pantallas de todos los módulos. |
| [lib/core/constants/app_routes.dart](../lib/core/constants/app_routes.dart) | Constantes de rutas | Evita repetir cadenas de navegación por las vistas. |
| [lib/core/constants/app_colors.dart](../lib/core/constants/app_colors.dart) | Paleta compartida | Tema, textos, botones, fondos y tarjetas. |
| [lib/core/constants/app_strings.dart](../lib/core/constants/app_strings.dart) | Textos centralizados utilizados por distintas pantallas | Autenticación, splash y otras partes visuales. No todos los textos de la aplicación están centralizados aquí. |
| [lib/core/theme/app_theme.dart](../lib/core/theme/app_theme.dart) | Configuración de tema y tipografía | `AgroApp` aplica el tema a los widgets Material. Utiliza `google_fonts`. |
| [lib/core/widgets/curved_header_clipper.dart](../lib/core/widgets/curved_header_clipper.dart) | Recorte visual de encabezado | Es presentación reutilizable; no consulta servicios. |
| [lib/core/app_constants.dart](../lib/core/app_constants.dart) | Archivo actualmente vacío | No contiene configuración activa; las constantes reales están en `core/constants/`. |

### Secuencia del arranque

1. Flutter prepara su binding y la apariencia de las barras del sistema.
2. Se muestra el bootstrap y se carga el asset `.env`.
3. Se leen **los nombres de configuración** `SUPABASE_URL` y `SUPABASE_ANON_KEY`, sin reproducir sus valores en esta guía.
4. `Supabase.initialize` prepara el cliente compartido.
5. Se construyen `SupabaseService`, `ProfileRepository` y `AuthViewModel`.
6. `AuthViewModel.initialLoad` recupera el perfil si hay sesión existente.
7. El bootstrap mantiene una presentación inicial de marca, con una duración mínima prevista de aproximadamente 3,2 segundos incluyendo la inicialización.
8. Se publican los proveedores de autenticación y productos y se construye `AgroApp`.
9. El router muestra inicio o login según el estado autenticado.

Si la inicialización falla, el bootstrap presenta un mensaje comprensible y permite reintentar. No muestra al usuario el contenido interno de la excepción.

**Configuración no equivale a secreto seguro:** `.env` está declarado en los assets de Flutter. Los valores empaquetados en una aplicación cliente pueden ser inspeccionados. La protección de los datos debe depender de autenticación, RLS y permisos de servidor. Una clave privilegiada de servicio no debe incorporarse al cliente; esta guía no reproduce ni inspecciona sus valores.

## 5. Navegación

El enrutamiento se configura en `AppRouter`. El router escucha al `AuthViewModel` para reevaluar las redirecciones cuando cambia la sesión.

| Ruta | Pantalla | Uso |
|---|---|---|
| `/splash` | `SplashView` | Presentación inicial. El bootstrap también usa esta vista con navegación automática deshabilitada. |
| `/auth/login` | `LoginView` | Ingreso con correo y contraseña. Admite el modo de acceso administrativo por parámetro. |
| `/auth/register` | `RegisterView` | Registro de cuenta. |
| `/auth/profile-selection` | `ProfileSelectionView` | Selección y guardado de tipo de cuenta permitido. |
| `/home` | `HomeView` | Inicio y métricas del catálogo. |
| `/products` | `ProductsCatalogView` | Catálogo y sección del productor. |
| `/products/create` | `ProductCreateView` | Publicar preventa. |
| `/products/:id` | `ProductDetailView` | Consultar el producto identificado por su ID. |
| `/products/:id/edit` | `ProductEditView` | Editar la publicación propia. |
| `/products/:id/edit?quantity=1` | `ProductEditView` en modo cantidad | Acceso acotado al cambio de cantidad. |
| `/map` | `MapView` | Entrada al módulo de mapa pendiente. |
| `/chat` | `ChatListView` | Entrada a la lista de conversaciones pendiente. |
| `/chat/:roomId` | `ChatRoomView` | Sala identificada por parámetro, todavía sin lógica Realtime. |
| `/profile` | `ProfileView` | Cuenta y opciones del perfil. |

Las ramas de inicio, catálogo, mapa, chat y perfil se construyen mediante `StatefulShellRoute.indexedStack`. La clase [MainNavigationView](../lib/features/main/presentation/views/main_navigation_view.dart) contiene la barra flotante y llama a `navigationShell.goBranch(...)`. El estado de navegación de cada rama puede conservarse al cambiar de pestaña.

El archivo [main_navigation_viewmodel.dart](../lib/features/main/presentation/viewmodels/main_navigation_viewmodel.dart) define un índice notificable, pero la barra actual obtiene su índice del `StatefulNavigationShell`. No se debe interpretar la existencia de ese ViewModel como prueba de que dirige la navegación activa.

El guard de rutas exige autenticación para las pantallas privadas. La autorización de una operación concreta —por ejemplo editar un producto ajeno— se comprueba además en las capas de productos y debe imponerse en Supabase.

## 6. Autenticación, perfiles y roles

### Inventario del módulo

| Archivo dentro de `lib/features/auth/` | Para qué sirve | Conexión principal |
|---|---|---|
| [data/models/user_profile.dart](../lib/features/auth/data/models/user_profile.dart) | `UserProfile`: ID, nombres, apellidos, correo y rol; calcula nombre completo e inicial | Interpreta `usuarios` y la relación `tipos_usuario`. |
| [data/repositories/profile_repository.dart](../lib/features/auth/data/repositories/profile_repository.dart) | Lee el perfil de la sesión y actualiza un rol permitido | Usa `SupabaseService`; filtra por `id_usuario` igual al usuario autenticado. |
| [presentation/viewmodels/auth_viewmodel.dart](../lib/features/auth/presentation/viewmodels/auth_viewmodel.dart) | Maneja ingreso, registro, salida, sesión, perfil, roles, carga y errores | Supabase Auth, `ProfileRepository`, router y vistas que observan el estado. |
| [presentation/viewmodels/profile_selection_viewmodel.dart](../lib/features/auth/presentation/viewmodels/profile_selection_viewmodel.dart) | Estado temporal de selección y confirmación de rol | Delega la persistencia en `AuthViewModel.updateUserRole`. |
| [presentation/views/login_view.dart](../lib/features/auth/presentation/views/login_view.dart) | Formulario de ingreso y tratamiento visual del modo administrativo | Ejecuta `signIn` y consulta el rol resultante. |
| [presentation/views/register_view.dart](../lib/features/auth/presentation/views/register_view.dart) | Captura identidad, correo, contraseña y datos de registro | Ejecuta `AuthViewModel.signUp`. |
| [presentation/views/profile_selection_view.dart](../lib/features/auth/presentation/views/profile_selection_view.dart) | Tarjetas para escoger perfil y continuar | Crea/consume el ViewModel de selección y utiliza el de autenticación. |

### Sesión y perfil no son la misma entidad

Supabase Auth devuelve un usuario y una sesión. El perfil de negocio está en `public.usuarios`, enlazado conceptualmente con ese usuario mediante su UUID. El cliente consulta:

```text
usuarios
  id_usuario
  nombres
  apellidos
  correo_electronico
  tipos_usuario(nombre_tipo)
```

La aplicación obtiene el rol de la relación `tipos_usuario`, no de un texto de metadatos enviado libremente desde un formulario. `UserRole` utiliza los valores `producer`, `buyer` y `admin`; sus etiquetas visibles están en español.

En el registro sí se envían metadatos como nombre y rol solicitado a Supabase Auth. Eso no prueba que el rol autorizado se haya creado correctamente en PostgreSQL. La creación automática del perfil, si existe mediante trigger o función del servidor, no se encuentra implementada en este repositorio Flutter y debe comprobarse en Supabase. Si `getCurrentProfile()` no encuentra fila, la aplicación informa que no se encontró el perfil.

### Ingreso

```mermaid
sequenceDiagram
    participant Vista as LoginView
    participant VM as AuthViewModel
    participant Auth as Supabase Auth
    participant Repo as ProfileRepository
    participant DB as PostgreSQL
    Vista->>VM: signIn(correo, contraseña)
    VM->>Auth: signInWithPassword
    Auth-->>VM: usuario y sesión
    VM->>Repo: getCurrentProfile()
    Repo->>DB: usuarios + tipos_usuario, filtrado por usuario
    DB-->>Repo: perfil permitido por RLS
    Repo-->>VM: UserProfile
    VM-->>Vista: estado autenticado / error
    Note over VM,Vista: El router observa el cambio de autenticación
```

El ViewModel escucha `onAuthStateChange` para limpiar o hidratar el estado al cambiar la sesión. Cancela la suscripción en `dispose`. Traduce errores habituales de autenticación a mensajes comprensibles.

### Cambio de tipo de cuenta

`ProfileRepository.updateCurrentRole` busca `id_tipo_usuario` por `nombre_tipo` y actualiza la fila propia de `usuarios`. Rechaza `admin` en el cliente. Esto requiere políticas reales que permitan únicamente los cambios autorizados; impedir un valor en Flutter no basta para proteger una API directa.

## 7. Inicio y resumen del catálogo

| Archivo dentro de `lib/features/home/` | Responsabilidad | Conexión |
|---|---|---|
| [data/repositories/home_summary_repository.dart](../lib/features/home/data/repositories/home_summary_repository.dart) | Define `HomeSummary` y obtiene tres conteos | `productos` visibles, `productos` visibles creados en los últimos siete días y `categorias_agricolas`. |
| [presentation/viewmodels/home_viewmodel.dart](../lib/features/home/presentation/viewmodels/home_viewmodel.dart) | Estado de métricas, carga, error, saludo y refresco | Usa el repositorio o un cargador inyectado en pruebas. Agrupa refrescos concurrentes. |
| [presentation/views/home_view.dart](../lib/features/home/presentation/views/home_view.dart) | Presentación de inicio, métricas y accesos | Consume el ViewModel y navega a las funcionalidades. |

Las tres consultas de conteo se esperan mediante `Future.wait`. El conteo de recientes usa `created_at` y una fecha UTC calculada siete días antes. En caso de fallo se muestran guiones y un mensaje para reintentar, en lugar de datos ficticios.

El nombre de saludo del `HomeViewModel` puede proceder de `userMetadata.full_name`; se usa para presentación, no para conceder permisos. El nombre de perfil que expone `AuthViewModel` procede del perfil de negocio. Son dos fuentes distintas y conviene tenerlo presente al investigar diferencias de visualización.

**Observación de la revisión:** el import de `SupabaseService` en `home_summary_repository.dart` utiliza cinco niveles `../`; desde su carpeta eso apunta a `Agro/core/...`, mientras el servicio real está en `Agro/lib/core/...`. Es una inconsistencia de ruta encontrada al leer el código. No se corrigió en esta tarea documental; debe verificarse con el análisis global y corregirse dentro del alcance autorizado para ese módulo. Analizar solamente `lib/features/products` no certifica el módulo de inicio.

## 8. Productos: archivos y responsabilidades

El módulo se encuentra en `lib/features/products`. Es el bloque con más lógica de negocio implementada: catálogo, publicaciones, fotografía, unidades, edición y visibilidad.

### 8.1 Modelos

| Archivo en `data/models/` | Contiene | Para qué se usa y con qué se conecta |
|---|---|---|
| [agricultural_category.dart](../lib/features/products/data/models/agricultural_category.dart) | `AgriculturalCategory` | Convierte filas de `categorias_agricolas` en opciones del filtro y formularios. |
| [agricultural_product.dart](../lib/features/products/data/models/agricultural_product.dart) | `AgriculturalProduct` | Modelo de lectura del catálogo/detalle. Interpreta categoría, fase y fotografías embebidas; ofrece textos de cantidad, precio y cosecha. Sus copias conservan el resto de la información al modificar cantidad o visibilidad. |
| [product_model.dart](../lib/features/products/data/models/product_model.dart) | `ProductModel` | Modelo utilizado por servicios de escritura/edición. Expone `fromJson`, `toJson` y `copyWith`; serializa columnas y permite limpiar explícitamente la fecha. |
| [product_quantity.dart](../lib/features/products/data/models/product_quantity.dart) | Reglas de cantidad y formato | Centraliza análisis de texto, rango, decimales y coherencia con unidades. Lo utilizan validadores y operaciones de datos. |
| [product_unit.dart](../lib/features/products/data/models/product_unit.dart) | `ProductUnit` | Separa código de base de datos, etiqueta de selector y símbolo visible. No asigna unidad por defecto a registros antiguos. |

`AgriculturalProduct` y `ProductModel` representan la misma entidad persistida para usos diferentes. El primero facilita la visualización enriquecida por joins; el segundo facilita la edición y la serialización de columnas. No representan dos tablas de productos. Si se incorpora una columna nueva, deben revisarse ambos modelos y las consultas que los alimentan.

### 8.2 Repositorio y servicios

| Archivo | Responsabilidad detallada | Dependencias y efectos |
|---|---|---|
| [data/repositories/products_repository.dart](../lib/features/products/data/repositories/products_repository.dart) | Catálogo publicado, categorías, detalle, publicaciones propias, creación de preventa e intereses. Coordina imagen → producto → fotografía. Delega edición y visibilidad. Define `ProductPublicationException`. | `SupabaseService`, modelos, `ProfileRepository`, `ProductService`, `ProductStorageService`. Lee y escribe en Supabase según cada método. |
| [data/services/product_service.dart](../lib/features/products/data/services/product_service.dart) | Lectura para edición, creación mediante DTO, actualización, cantidad y visibilidad. Verifica sesión, perfil productor, propietario e identidad de la respuesta. Conserva fase y fotos al editar. | Supabase y servicio de fotografía. Los métodos heredados `deleteProduct`/`deactivateProduct` representan ocultación, no borrado físico. |
| [data/services/product_storage_service.dart](../lib/features/products/data/services/product_storage_service.dart) | Selección de archivo, validación de bytes y subida HTTP a Cloudinary. Define `ProductUploadException` con diagnóstico técnico separado. | `image_picker` y `http`. Devuelve una URL; no inserta por sí mismo filas en `productos` ni `fotografias_producto`. |

Hay dos entradas de creación a tener en cuenta: el flujo actual de publicación del formulario pasa por `ProductsViewModel` y `ProductsRepository.createPreorderProduct`; `ProductService` también dispone de operaciones sobre `ProductModel`. Al revisar un fallo se debe seguir la llamada concreta, sin asumir que todos los métodos con nombres parecidos se ejecutan en la misma pantalla.

### 8.3 Estado y proveedores

| Archivo | Propósito | Conexiones |
|---|---|---|
| [presentation/viewmodels/products_viewmodel.dart](../lib/features/products/presentation/viewmodels/products_viewmodel.dart) | `ProductsViewModel`: listas, categorías, búsqueda, filtros, estado de catálogo, publicaciones propias, errores, avisos y operaciones de escritura | Consume `ProductsRepository`; notifica a las vistas. Distingue fallos de carga de fallos de envío. |
| [presentation/providers/product_provider.dart](../lib/features/products/presentation/providers/product_provider.dart) | Archivo comentado sin implementación | El proveedor activo se configura con `ProductsViewModel`; no existe aquí un segundo estado funcional. |

El ViewModel mantiene la lista pública y la lista propia por separado. La lista propia está vinculada al usuario para evitar mostrar datos de la sesión anterior. Agrupa cargas simultáneas y bloquea envíos repetidos mientras se procesa una escritura.

### 8.4 Pantallas

| Archivo en `presentation/views/` | Qué muestra o permite | Flujo que utiliza |
|---|---|---|
| [products_catalog_view.dart](../lib/features/products/presentation/views/products_catalog_view.dart) | Preventa agrícola, buscador, categorías, GridView, estados de carga/error, catálogo y Mis publicaciones para productor; botón Publicar preventa | Observa `ProductsViewModel` y autenticación; construye `ProductCard`; navega al detalle o creación. |
| [product_create_view.dart](../lib/features/products/presentation/views/product_create_view.dart) | Formulario de nueva preventa: nombre, categoría, cantidad, unidad, precio, fecha y fotografía | Usa widgets de cantidad e imagen; valida y llama al ViewModel. |
| [product_detail_view.dart](../lib/features/products/presentation/views/product_detail_view.dart) | Datos completos; acciones de propietario o registro de interés del comprador | Consulta por ID, recarga tras edición y usa la acción de ocultar/restaurar correspondiente. |
| [product_edit_view.dart](../lib/features/products/presentation/views/product_edit_view.dart) | Edición del producto propio y modo de cambio de cantidad; foto, campos y visibilidad | Carga producto/categorías, comprueba propietario y guarda mediante ViewModel. La fecha puede limpiarse. |
| [presale_create_view.dart](../lib/features/products/presentation/views/presale_create_view.dart) | Adaptador de compatibilidad de la pantalla de creación | Reutiliza `ProductCreateView`; no constituye otro flujo de base de datos independiente. |
| [product_list_view.dart](../lib/features/products/presentation/views/product_list_view.dart) | Archivo comentado sin implementación | La pantalla activa de listado es `ProductsCatalogView`. |

En edición, el formulario utiliza una estructura desplazable que mantiene sus campos en el árbol de widgets. Los controles de guardar/cancelar se disponen considerando la navegación inferior. Esto evita perder validadores o valores por construir y destruir perezosamente los campos al desplazarse.

### 8.5 Widgets

| Archivo en `presentation/widgets/` | Función | Detalle importante |
|---|---|---|
| [product_card.dart](../lib/features/products/presentation/widgets/product_card.dart) | Tarjeta reutilizable y presentación de imagen | Foto con `BoxFit.cover`, etiqueta, nombre, cantidad/unidad, categoría, precio y cosecha cuando exista. Incluye cálculo de altura según contenido y texto. |
| [product_image_picker.dart](../lib/features/products/presentation/widgets/product_image_picker.dart) | Selección y vista previa local/remota | En publicación mantiene la imagen completa con `BoxFit.contain`. Valida bytes y decodificación antes de aceptar. En edición admite una cabecera compacta. |
| [product_quantity_fields.dart](../lib/features/products/presentation/widgets/product_quantity_fields.dart) | Campos relacionados de cantidad y unidad | Reutiliza reglas de `ProductQuantity` y opciones de `ProductUnit`. |
| [product_delete_button.dart](../lib/features/products/presentation/widgets/product_delete_button.dart) | Confirmación y ejecución de Ocultar producto / Volver a mostrar | El nombre histórico del archivo no implica `DELETE`. Verifica propietario y vuelve a comprobar sesión tras el diálogo. |
| [product_status_badge.dart](../lib/features/products/presentation/widgets/product_status_badge.dart) | Archivo comentado sin implementación | La etiqueta actual de las tarjetas se construye en `ProductCard`. |
| [product_permanent_delete_button.dart](../lib/features/products/presentation/widgets/product_permanent_delete_button.dart) | Confirmación aislada de borrado definitivo | Exige escribir el nombre y delega en un callback. No hace llamadas a Supabase ni está integrado como eliminación definitiva en el flujo actual. |

### 8.6 Diseño responsive de tarjetas

La pantalla calcula columnas y altura según el ancho disponible y la escala de texto. La fotografía del catálogo utiliza aproximadamente **170 px en móvil y 200 px en pantallas amplias**, con un umbral de ancho de 600 px para esa elección.

Los detalles se agrupan de forma continua, sin `Spacer` para empujar el precio al borde inferior. La altura total considera imagen y contenido: aumentar la fotografía requiere ajustar también el espacio de los detalles. La altura no debe interpretarse como un número fijo universal para cualquier escala tipográfica.

Cuando no hay fotografía, se conserva la zona de imagen con un icono. `BoxFit.cover` llena el recuadro recortando lo necesario; no estira la imagen. En el formulario `BoxFit.contain` prioriza mostrarla completa, aunque aparezcan márgenes dentro de la vista previa.

## 9. Flujos completos de productos

### 9.1 Cargar el catálogo

```mermaid
sequenceDiagram
    participant Vista as ProductsCatalogView
    participant VM as ProductsViewModel
    participant Repo as ProductsRepository
    participant DB as Supabase
    Vista->>VM: loadCatalogue()
    par Productos visibles
        VM->>Repo: getPublishedProducts()
        Repo->>DB: productos + categoría + fase + fotografías
        DB-->>Repo: filas visibles
        Repo-->>VM: List<AgriculturalProduct>
    and Categorías
        VM->>Repo: getCategories()
        Repo->>DB: categorias_agricolas ordenadas
        DB-->>Repo: categorías
        Repo-->>VM: List<AgriculturalCategory>
    end
    VM-->>Vista: carga terminada / error comprensible
```

Son **dos consultas distintas**. El error general del catálogo no permite deducir cuál falló. El ViewModel registra en desarrollo la excepción y su stack trace con contexto por operación.

La consulta de productos incluye `unidad_medida` y estos campos/relaciones:

```text
id_producto, id_productor, id_categoria, id_fase_actual,
nombre_producto, cantidad_disponible, precio_unitario,
fecha_estimada_cosecha, estado_publicacion,
categoria:categorias_agricolas(nombre_categoria),
fase:fases_comercializacion(nombre_fase),
fotografias_producto(id_fotografia, url_fotografia)
```

Se filtra `estado_publicacion = true` y se ordena por `created_at` descendente. `created_at` importa aunque no se incluya en la lista de campos seleccionados: se usa para ordenar.

Los alias `categoria` y `fase` son nombres del resultado JSON, no tablas adicionales. Supabase necesita relaciones reconocibles entre las tablas para construir esos resultados embebidos.

El mecanismo de compatibilidad `_withOptionalUnit` reintenta sin unidad **solo** ante el error concreto de columna inexistente `productos.unidad_medida` con código `42703`, incluyendo una normalización del error envuelto por el SDK. No oculta errores de otras columnas, relaciones o permisos. Un valor `NULL` es distinto de una columna inexistente y no necesita ese reintento.

### 9.2 Publicar una preventa

1. El productor abre el formulario.
2. Selecciona categoría y unidad, introduce cantidad/precio y, opcionalmente, fecha e imagen.
3. La selección de imagen crea una vista previa local; todavía no se ha subido.
4. El formulario valida y el ViewModel activa el estado de envío para impedir dobles pulsaciones.
5. El repositorio vuelve a validar los datos y resuelve la fase `Preventa`.
6. Si existe imagen, `ProductStorageService` la sube a Cloudinary y devuelve una URL HTTPS.
7. Se inserta una fila en `productos` y se obtiene su ID original.
8. Si hay URL, se inserta una fila en `fotografias_producto` con ese ID.
9. El ViewModel actualiza las listas y presenta éxito o un aviso de resultado parcial.

```mermaid
sequenceDiagram
    participant Form as ProductCreateView
    participant VM as ProductsViewModel
    participant Repo as ProductsRepository
    participant Img as ProductStorageService
    participant Cloud as Cloudinary
    participant DB as Supabase
    Form->>VM: publicar datos validados
    VM->>Repo: createPreorderProduct(...)
    Repo->>DB: resolver fase Preventa
    opt Se seleccionó fotografía
        Repo->>Img: subirImagen(XFile)
        Img->>Cloud: POST multipart
        Cloud-->>Img: secure_url
        Img-->>Repo: URL HTTPS
    end
    Repo->>DB: INSERT productos + obtener id_producto
    DB-->>Repo: ID del producto creado
    opt Hay URL de fotografía
        Repo->>DB: INSERT fotografias_producto con ID original
    end
    Repo-->>VM: resultado / excepción con contexto
    VM-->>Form: éxito, aviso parcial o error
```

### 9.3 Por qué puede haber resultados parciales

Cloudinary y PostgreSQL son servicios diferentes. Además, la inserción del producto y la de su fotografía son llamadas separadas. No existe una transacción distribuida que revierta automáticamente todos los pasos.

| Situación | Estado posible | Tratamiento previsto |
|---|---|---|
| Falla la validación local | No se ha enviado la publicación | Corregir el campo o archivo. |
| Falla Cloudinary antes de insertar | No se crea el producto por ese flujo | Mostrar error de fotografía y permitir revisar el archivo/configuración. |
| Imagen subida, pero inserción del producto falla | Puede quedar un archivo sin asociación en Cloudinary | No hay limpieza automática remota de ese archivo. |
| La respuesta del INSERT del producto es incierta | El servidor podría haber creado el registro | `requiresReview` evita reintentar ciegamente y duplicar. Revisar publicaciones antes de repetir. |
| Se conoce el ID creado, pero falla la fila de fotografía | El producto existe; la foto podría no estar asociada | Se conserva el ID y se presenta un aviso de guardado parcial. No debe publicarse otro producto para reparar la fotografía. |
| Guardado correcto, refresco falla | El registro puede estar guardado aunque la lista no se actualice | Mostrar aviso y recargar; no confundir con fallo de creación. |

La protección contra dobles envíos del cliente reduce duplicados por pulsaciones repetidas y respuestas ambiguas. No es una garantía global de idempotencia entre navegadores o solicitudes externas: no se encontró una clave de idempotencia persistida para ese fin.

### 9.4 Consultar detalle y editar

El detalle recibe el ID de la ruta, consulta el producto y convierte la respuesta a `AgriculturalProduct`. Un registro oculto solo se devuelve al propietario en la comprobación del repositorio; la base debe aplicar además sus políticas.

Al editar, `ProductService` recupera el producto original, comprueba sesión y perfil productor, compara `id_productor`, conserva el ID y la fase, y filtra la actualización por producto y propietario. Comprueba la identidad devuelta por el servidor antes de confirmar éxito.

Si se reemplaza una foto, primero se sube el archivo nuevo. Después se actualizan los datos y se modifica la primera relación de fotografía ordenada por identificador, o se inserta una si no existía. Las demás fotografías se conservan. El archivo anterior de Cloudinary no se destruye automáticamente.

### 9.5 Mis publicaciones

`getMyProducts()` exige sesión y perfil productor, y filtra por `id_productor = usuario actual`. **No** filtra `estado_publicacion`, por lo que incluye visibles y ocultos. Las etiquetas son `Visible` y `Oculto`.

Al cambiar la visibilidad se actualiza el estado local confirmado y se recargan las listas previstas. La sección privada se vincula al propietario de la sesión para no reutilizar publicaciones de otro usuario tras un cambio de cuenta.

### 9.6 Registrar interés

El comprador registra interés mediante `intereses_preventa`, asociando producto, comprador y cantidad proyectada. La operación utiliza `upsert` con las columnas de producto y comprador como criterio de conflicto. Esto presupone una restricción o índice único compatible en la base; este documento no confirma su definición remota.

El interés no genera por sí mismo una fila en `detalles_pedido`, un pago, una negociación ni una disminución de `cantidad_disponible`.

## 10. Base de datos y relaciones

### 10.1 Qué conecta realmente con PostgreSQL

El cliente Flutter utiliza `supabase_flutter`. El acceso a tablas se expresa con llamadas como `.from('productos').select(...)`. El SDK habla con la API de datos de Supabase; Flutter no abre una conexión SQL administrativa directa a PostgreSQL.

El usuario autenticado aporta su sesión. Los permisos efectivos dependen de las políticas RLS, roles y privilegios del servidor. Los filtros del cliente limitan la intención de la petición, pero pueden ser omitidos por otro cliente y no reemplazan esas políticas.

### 10.2 Tablas utilizadas o relevantes

| Tabla o entidad | Para qué interviene | Archivos consumidores | Alcance confirmado |
|---|---|---|---|
| Supabase Auth / `auth.users` | Identidad y sesión | `AuthViewModel`, `SupabaseService` | El cliente usa la API de Auth; no consulta `auth.users` como tabla del catálogo. |
| `usuarios` | Perfil y propietario de publicaciones | `ProfileRepository`, comprobaciones de productos | Se filtra por `id_usuario` de la sesión para obtener el perfil. |
| `tipos_usuario` | Nombres y claves de roles | `ProfileRepository`, `UserProfile` | Se usa en relación embebida y en búsqueda de ID para cambiar rol. |
| `productos` | Publicación agrícola | Repositorio/servicio de productos y resumen de inicio | Entidad principal del catálogo. |
| `categorias_agricolas` | Clasificación y filtros | Modelos, repositorio de productos y resumen | Se lee para opciones y como relación del producto. |
| `fases_comercializacion` | Fase comercial actual | Creación, lectura de catálogo y detalle | Se busca Preventa y se interpreta su nombre. |
| `fotografias_producto` | Asociación entre producto y URL | Repositorio, servicio y modelos | La imagen binaria no se almacena en esta fila. |
| `intereses_preventa` | Interés de compradores | Registro de interés y propuesta de protección de borrado | Participa en reglas de conservación. |
| `historial_fases_producto` | Historial de fases | Propuesta de eliminación segura | No se encontró un flujo general implementado de transiciones de fase en Flutter. |
| `chats_negociacion` | Relación comercial asociada al producto | Propuesta de eliminación segura | Su existencia no implica que el módulo de chat actual esté implementado. |
| `detalles_pedido` | Referencias a producto en pedidos | Propuesta de eliminación segura | No se encontró un módulo completo de pedidos en este árbol `lib/features`. |

Los nombres técnicos se escriben exactamente como en las consultas: `categorias_agricolas` y `fotografias_producto`, sin acentos. Una traducción visual del navegador o del panel de Supabase no debe copiarse como nombre SQL.

### 10.3 Columnas principales de productos

| Columna | Uso en Flutter | Consideraciones |
|---|---|---|
| `id_producto` | Identidad para detalle, edición, fotografía y acciones | Debe conservarse al editar. No debe reconstruirse desde el nombre del producto. |
| `id_productor` | Propietario | Se compara con el usuario autenticado y debe protegerse mediante RLS. |
| `id_categoria` | Selección de categoría | Relación con `categorias_agricolas.id_categoria`. |
| `id_fase_actual` | Fase comercial | Relación con `fases_comercializacion.id_fase`. |
| `nombre_producto` | Nombre mostrado y editado | También se utiliza como confirmación en el componente de borrado definitivo. |
| `cantidad_disponible` | Existencias publicadas | Validación de cantidad positiva y precisión en cliente. |
| `unidad_medida` | Código de unidad | El usuario confirmó columna `text` nullable para registros anteriores. |
| `precio_unitario` | Precio por unidad | Se valida como valor positivo y finito. |
| `fecha_estimada_cosecha` | Fecha opcional | No debe confundirse con fecha de creación. |
| `estado_publicacion` | Visibilidad | `true` visible, `false` oculto; no representa borrado. |
| `created_at` | Orden del catálogo y métricas de recientes | El nombre debe existir exactamente en Supabase; no sustituir por una columna de fecha imaginada. |

Esta tabla describe el contrato utilizado por el cliente. No pretende listar todas las columnas, defaults, índices, tipos exactos y restricciones del esquema remoto: no se dispone de un volcado completo actualizado.

### 10.4 Relaciones conocidas

```mermaid
erDiagram
    TIPOS_USUARIO ||--o{ USUARIOS : clasifica
    USUARIOS ||--o{ PRODUCTOS : publica
    CATEGORIAS_AGRICOLAS ||--o{ PRODUCTOS : clasifica
    FASES_COMERCIALIZACION ||--o{ PRODUCTOS : fase_actual
    PRODUCTOS ||--o{ FOTOGRAFIAS_PRODUCTO : tiene
    PRODUCTOS ||--o{ HISTORIAL_FASES_PRODUCTO : registra
    PRODUCTOS ||--o{ INTERESES_PREVENTA : recibe
    PRODUCTOS ||--o{ CHATS_NEGOCIACION : relaciona
    PRODUCTOS ||--o{ DETALLES_PEDIDO : referencia
```

Es un mapa lógico de las relaciones utilizadas o informadas; no certifica obligatoriedad, nulabilidad ni todos los extremos del esquema real.

Claves de `productos` informadas por el usuario:

| Restricción | Origen | Destino |
|---|---|---|
| `productos_id_categoria_fkey` | `productos.id_categoria` | `categorias_agricolas.id_categoria` |
| `productos_id_fase_actual_fkey` | `productos.id_fase_actual` | `fases_comercializacion.id_fase` |
| `productos_id_productor_fkey` | `productos.id_productor` | `usuarios.id_usuario` |

Relaciones dependientes y comportamiento al eliminar, según la información suministrada por el usuario:

| Tabla dependiente | Referencia al producto | `ON DELETE` informado | Riesgo de un DELETE directo |
|---|---|---|---|
| `chats_negociacion` | `id_producto` | `CASCADE` | Podría borrar actividad de negociación. |
| `fotografias_producto` | `id_producto` | `CASCADE` | Borra asociaciones de URL, no archivos de Cloudinary. |
| `historial_fases_producto` | `id_producto` | `CASCADE` | Podría borrar trazabilidad comercial. |
| `intereses_preventa` | `id_producto` | `CASCADE` | Podría borrar interés de compradores. |
| `detalles_pedido` | `id_producto` | `NO ACTION` | Normalmente impedirá borrar mientras existan referencias, según restricciones efectivas de la transacción. |

### 10.5 Permisos que debe sostener el servidor

| Operación | Regla esperada | Qué puede comprobarse en el cliente |
|---|---|---|
| Leer catálogo | Permitir los productos visibles a los usuarios previstos | Se filtra estado visible; no se audita desde aquí la política real. |
| Leer publicaciones propias | Permitir al propietario ver también ocultos | Se filtra `id_productor` y se verifica perfil productor. |
| Crear producto | El productor solo puede insertar publicaciones propias | Se toman datos de la sesión y se validan campos. |
| Actualizar producto | Solo propietario autorizado; conservar propietario válido tras actualizar | Se filtra ID y propietario y se comprueba respuesta. |
| Leer relaciones | Permitir las categorías, fases y fotos necesarias según el producto | Un join puede devolver datos ausentes o fallar por esquema/permisos; requiere diagnóstico. |
| Asociar foto | Solo a producto autorizado | La creación/edición asocia por ID conocido. |
| Registrar interés | Comprador autenticado y relación coherente con el producto | El flujo envía comprador de la sesión. |
| Borrado definitivo | Propietario y ausencia de actividad protegida, con consentimiento | Sigue pendiente el flujo completo y la aprobación de protección SQL. |

No se han inspeccionado las definiciones vigentes de RLS. Por tanto, no se afirma que estas políticas existan o sean correctas. Tampoco corresponde desactivar RLS para resolver un mensaje genérico del catálogo.

## 11. Fotografías y Cloudinary

### Separación de responsabilidades

| Elemento | Dónde vive | Quién lo gestiona |
|---|---|---|
| Archivo escogido antes de guardar | Memoria/archivo local representado por `XFile` | `ProductImagePicker`, `image_picker`. |
| Archivo publicado | Cloudinary | `ProductStorageService` realiza la subida. |
| URL HTTPS | Respuesta de Cloudinary y luego fila de Supabase | Repositorio/servicio de productos. |
| Relación foto-producto | `fotografias_producto` | Supabase y sus políticas. |
| Vista de imagen | Widget del catálogo, detalle o formulario | `CachedNetworkImage`/widgets de imagen, con placeholder y manejo de error. |

El nombre `ProductStorageService` es genérico, pero su implementación actual sube a **Cloudinary**. No se encontró en este flujo una subida al bucket de Supabase Storage.

### Subida

El endpoint sigue la estructura `https://api.cloudinary.com/v1_1/{cloudName}/image/upload`. El servicio conserva los valores de destino y preset ya confirmados en el proyecto; esta guía no necesita reproducirlos para explicar la arquitectura.

Se envía un `POST multipart` con los campos `upload_preset` y `file`. No se incluye un secreto de firma en el cliente. La configuración real del preset del proveedor debe aceptar el modo de subida utilizado.

### Validaciones y errores

| Comprobación | Implementación |
|---|---|
| Archivo vacío | Se rechaza antes de enviar. |
| Tamaño | Máximo `5 * 1024 * 1024` bytes; el mensaje visible indica 5 MB. |
| Formato | Reconocimiento de firmas JPEG, PNG y WebP; no basta con cambiar la extensión. |
| Archivo decodificable | El selector intenta decodificar la imagen para validar la vista previa. |
| Ajustes solicitados al selector | Calidad 80 y ancho máximo 1600; el resultado puede variar según plataforma/formato. |
| Tiempo de espera | 60 segundos para obtener respuesta y otros 60 para leer el cuerpo; no es un único límite global de 60 segundos. |
| Error HTTP | Se conserva estado y, cuando exista, `error.message` de Cloudinary en la excepción. |
| Respuesta mal formada | Se rechaza JSON inválido o respuesta sin URL válida. |
| URL de éxito | Debe ser `secure_url` con esquema HTTPS y host no vacío. |
| Cliente HTTP | Puede inyectarse en pruebas; se cierra automáticamente solo el creado por el servicio. |

Los errores distinguen preset/unsigned, tamaño, formato, exceso de solicitudes y fallo general. El diagnóstico técnico permite investigar el rechazo real sin mostrar el cuerpo completo al usuario.

El funcionamiento real del preset, cuotas, conectividad y disponibilidad de Cloudinary no se puede certificar únicamente leyendo el código. Las pruebas HTTP simuladas verifican cómo responde la aplicación a escenarios controlados.

## 12. Unidades, cantidades y fechas

### Unidades persistidas y visibles

| Opción Dart | Código guardado | Texto del selector | Texto junto a cantidad |
|---|---|---|---|
| `ProductUnit.kg` | `kg` | Kilogramos (kg) | `12 kg` |
| `ProductUnit.lb` | `lb` | Libras (libras) | `5 libras` |
| `ProductUnit.unidad` | `unidad` | Unidades (unidades) | `20 unidades` |

`fromValue` admite también los alias `libras` y `unidades`. `NULL` o un valor desconocido producen una unidad ausente. La lectura no inventa kilogramos para productos antiguos: puede mostrarse la cantidad con la indicación de unidad sin registrar. Al crear o editar se exige seleccionar una opción válida.

### Reglas de cantidad

`ProductQuantity` concentra las validaciones para evitar que cada pantalla interprete el texto de manera diferente:

- Cantidad estrictamente mayor que cero.
- Máximo compatible con el contrato `numeric(10,2)`: `99 999 999,99`.
- Hasta dos decimales para cantidades que los admiten.
- Aceptación de coma o punto como separador decimal según el analizador del módulo.
- Rechazo de notación exponencial, valores no finitos y formatos no admitidos.
- Para `unidades`, cantidad entera.
- Presentación sin decimales finales innecesarios.

Estos controles son del cliente. La existencia de una propuesta SQL con CHECKs no demuestra que las mismas restricciones ya estén aplicadas en PostgreSQL.

### Fechas

`fecha_estimada_cosecha` es opcional. El modelo de escritura la serializa como fecha `yyyy-MM-dd`; el de lectura ofrece una etiqueta `dd/MM/yyyy` para presentación. `copyWith` incorpora una señal explícita para limpiar la fecha porque un parámetro nullable, por sí solo, puede ser ambiguo entre conservar y borrar.

`created_at` se utiliza para orden y métricas temporales. No debe reemplazarse por `fecha_estimada_cosecha`: una indica creación de publicación y la otra el momento estimado de cosecha.

## 13. Ocultación y eliminación definitiva

### Ocultación activa

| Acción visible | Operación de datos | Consecuencia |
|---|---|---|
| Ocultar producto | `UPDATE productos SET estado_publicacion = false`, filtrado por producto y propietario | Deja el catálogo público; permanece en Mis publicaciones. |
| Volver a mostrar | La misma actualización con `true` | Vuelve al catálogo si la lectura y RLS lo permiten. |
| Editar | Actualiza campos del producto propio | Conserva su ID y el resto de datos no modificados. |

La confirmación de ocultación explica: «¿Deseas ocultar este producto? Dejará de aparecer en el catálogo, pero conservarás su información».

Los nombres históricos `deleteProduct` y `ProductDeleteButton` deben interpretarse siguiendo su implementación actual: no borran la fila. Ocultar no debería activar cascadas de claves foráneas porque se modifica un booleano, no se elimina el registro.

### Eliminación definitiva: propuesta pendiente

El archivo [product_permanent_delete.sql](proposals/product_permanent_delete.sql) propone una protección en PostgreSQL. No ha sido aplicado por esta tarea ni su presencia confirma despliegue.

La propuesta pretende permitir borrado solo cuando no existan pedidos, chats ni intereses y exista únicamente el historial inicial de preventa autorizado para descarte. Bloquea actividad comercial y transiciones posteriores. Incluye función/RPC, triggers, comprobaciones de propietario, políticas propuestas y controles de concurrencia.

El mensaje de bloqueo previsto es: «Este producto tiene actividad comercial registrada. Puedes ocultarlo para que deje de aparecer en el catálogo».

El componente `ProductPermanentDeleteButton` ya ofrece confirmación escribiendo el nombre y evita operar si cambia el producto o el propietario durante el diálogo. Sin embargo:

1. No realiza por sí mismo ninguna llamada de borrado.
2. Su callback debe devolver éxito solo tras confirmación del servidor.
3. Todavía debe completarse el consentimiento de descarte del historial inicial en el flujo definitivo.
4. Falta conectar de forma autorizada repositorio/ViewModel/RPC y verificación del ID eliminado.
5. Debe revisarse y probarse el SQL en un entorno controlado antes de aplicarlo.

Los bloqueos de tablas propuestos para cerrar carreras con actividad concurrente pueden retrasar otras operaciones. Los privilegios y políticas nuevas pueden interactuar con políticas existentes. Estos efectos necesitan revisión sobre el esquema real; el borrado definitivo no debe activarse con la suposición de que el diagnóstico histórico de siete productos seguirá siendo válido.

Aunque una eliminación válida quite filas de `fotografias_producto` por cascada, **los archivos de Cloudinary permanecen**. No hay en el cliente una operación de destrucción de esos recursos. Tampoco debe añadirse un secreto de administración de Cloudinary a Flutter para conseguirlo.

## 14. Otros módulos y estado real

| Archivo | Responsabilidad actual | Conexión / estado |
|---|---|---|
| [lib/features/main/presentation/views/main_navigation_view.dart](../lib/features/main/presentation/views/main_navigation_view.dart) | Contenedor de las cinco ramas y barra inferior flotante | Consume `StatefulNavigationShell`; cambia de rama mediante GoRouter. |
| [lib/features/main/presentation/viewmodels/main_navigation_viewmodel.dart](../lib/features/main/presentation/viewmodels/main_navigation_viewmodel.dart) | Define índice y notificación | No dirige el índice de la barra actual, que viene del shell. |
| [lib/features/map/presentation/views/map_view.dart](../lib/features/map/presentation/views/map_view.dart) | Placeholder del mapa de productores | Tiene TODO de `flutter_map`, `geolocator` y consultas PostGIS. No hay consulta geográfica implementada allí. |
| [lib/features/chat/presentation/views/chat_list_view.dart](../lib/features/chat/presentation/views/chat_list_view.dart) | Placeholder de lista de conversaciones | Tiene TODO de lista mediante Supabase Realtime. |
| [lib/features/chat/presentation/views/chat_room_view.dart](../lib/features/chat/presentation/views/chat_room_view.dart) | Placeholder de sala; recibe `roomId` | No envía ni recibe mensajes actualmente. |
| [lib/features/profile/presentation/views/profile_view.dart](../lib/features/profile/presentation/views/profile_view.dart) | Perfil y opciones de cuenta | Consume `AuthViewModel`, navega al catálogo y permite cerrar sesión. Varias opciones tienen callbacks vacíos. |
| [lib/features/splash/splash_view.dart](../lib/features/splash/splash_view.dart) | Marca y animación inicial | Usa `flutter_animate`; permite desactivar su navegación automática cuando el bootstrap dirige el arranque. |

No se encontró una carpeta `features/notifications` en el inventario actual, aunque el README la menciona como parte de la estructura prevista. Tampoco se encontró un backend propio tipo Express/Django ni una API de servidor en este árbol: el cliente accede a Supabase y Cloudinary mediante sus servicios.

## 15. Dependencias declaradas y resueltas

Fuente: [pubspec.yaml](../pubspec.yaml) y [pubspec.lock](../pubspec.lock).

El `pubspec.yaml` declara restricciones compatibles. El archivo lock fija las versiones resueltas para el proyecto. Por ejemplo, `^6.1.2` no implica que se utilice exactamente `6.1.2`: el lock contiene `6.1.5+1` para `provider`.

Las versiones siguientes proceden del lock local, no de una consulta a versiones más recientes en Internet. La presencia en lock no garantiza que una instalación limpia ya haya descargado todos los paquetes; `flutter pub get` materializa esa resolución en el entorno.

### 15.1 Dependencias directas de ejecución

| Paquete | Restricción | Versión resuelta | Para qué está declarado y uso encontrado |
|---|---|---|---|
| `flutter` | SDK Flutter | Dependencia del SDK; el `0.0.0` del lock no es la versión de Flutter | Framework de interfaz, widgets, rendering y APIs de plataforma. Base de toda la aplicación. |
| `cupertino_icons` | `^1.0.8` | `1.0.9` | Biblioteca de iconos de estilo Cupertino. No se encontraron imports explícitos en `lib` en esta revisión. |
| `supabase_flutter` | `^2.18.3` | `2.18.3` | Inicialización, Auth y cliente de base de datos. Se usa en bootstrap, autenticación, servicio compartido y productos. |
| `flutter_dotenv` | `^5.2.1` | `5.2.1` | Carga configuración desde el asset `.env` en `main.dart`. No cifra ni vuelve secretos esos valores. |
| `go_router` | `^14.8.1` | `14.8.1` | Rutas declarativas, parámetros, redirecciones y navegación por ramas. |
| `provider` | `^6.1.2` | `6.1.5+1` | Inyección de dependencias y observación de `ChangeNotifier` en las vistas. |
| `cached_network_image` | `^3.4.1` | `3.4.1` | Presentación de fotografías remotas, placeholders y errores; se usa en tarjetas y vistas/selector de productos. La implementación de caché depende de plataforma. |
| `shimmer` | `^3.0.0` | `3.0.0` | Efecto visual de carga en catálogo, imágenes y edición. No carga datos por sí mismo. |
| `image_picker` | `^1.1.2` | `1.2.4` | Selección de fotografías y tipo `XFile`. Se usa en selector, servicio, repositorio, vistas y ViewModel de productos. |
| `uuid` | `^4.5.1` | `4.6.0` | Permite generar UUID. No se encontraron imports en `lib`; no debe suponerse que genera el ID actual de productos. |
| `flutter_animate` | `^4.5.0` | `4.5.2` | Animaciones de splash, autenticación, inicio y formularios. |
| `google_fonts` | `^6.2.1` | `6.3.3` | Tipografía del tema y distintas pantallas. |
| `geolocator` | `^13.0.2` | `13.0.4` | Ubicación del dispositivo prevista para mapa. Declarado, pero sin import activo en `lib`; mapa pendiente. |
| `flutter_map` | `^7.0.2` | `7.0.2` | Motor de mapas previsto. Declarado, pero sin import activo en `lib`; no hay mapa funcional todavía. |
| `latlong2` | `^0.9.1` | `0.9.1` | Coordenadas y cálculos geográficos, asociado al ecosistema del mapa. Sin import directo en `lib` encontrado. |
| `http` | `^1.6.0` | `1.6.0` | Cliente HTTP usado explícitamente por `ProductStorageService` para enviar multipart a Cloudinary. |

Las razones de los paquetes sin uso activo se deducen de su finalidad y los TODO del proyecto. No se afirma que ya aporten una funcionalidad visible. Tampoco se eliminaron dependencias durante esta tarea.

### 15.2 Dependencias de desarrollo

| Paquete | Restricción | Resuelta | Uso |
|---|---|---|---|
| `flutter_test` | SDK Flutter | SDK | `test`, `testWidgets`, expectativas, montaje de widgets y utilidades de pruebas. |
| `flutter_lints` | `^6.0.0` | `6.0.0` | Reglas estáticas incluidas por `analysis_options.yaml`. |
| `flutter_launcher_icons` | `^0.14.3` | `0.14.4` | Generación de iconos nativos a partir del logotipo. Es herramienta de construcción, no una pantalla ni un servicio de negocio. |

### 15.3 Dependencias transitivas importantes

No se añaden todas manualmente al `pubspec`: las requieren los paquetes directos. El lock registra también sus versiones.

| Grupo / ejemplos del lock | Versión de ejemplos | Papel en el proyecto |
|---|---|---|
| `supabase` | `2.16.5` | Cliente compuesto utilizado por la integración Flutter. |
| `gotrue` | `2.27.3` | Cliente relacionado con Supabase Auth. |
| `postgrest` | `2.9.1` | Consultas HTTP de tablas y relaciones. |
| `realtime_client` | `2.13.2` | Capacidad de Realtime del SDK; no demuestra un chat implementado. |
| `storage_client` | `2.8.1` | Capacidad de Supabase Storage del SDK; no implica que las fotos actuales usen ese almacenamiento. |
| `functions_client` | `2.7.1` | Capacidad de invocar funciones del SDK; no se encontró un backend de funciones desplegado en este árbol. |
| `image_picker_android`, `image_picker_ios`, `image_picker_for_web` | Según lock | Implementaciones por plataforma del selector. |
| `cross_file` | `0.3.5+5` | Abstracción de archivo usada por el ecosistema del selector. |
| `flutter_cache_manager`, `octo_image` | `3.4.6`, `2.1.3` | Infraestructura de presentación/caché de imágenes. |
| `shared_preferences` | `2.5.6` | Persistencia local disponible a través de dependencias; no es PostgreSQL ni almacén de productos de negocio. |
| `test_api`, `matcher`, `fake_async` | Según lock | Infraestructura de expectativas y ejecución de pruebas. |
| `geolocator_*`, `file_selector_*`, `path_provider_*` | Según lock | Adaptadores nativos/web que utilizan distintos plugins. |

No hay un paquete específico de Cloudinary declarado: la subida actual se implementa con `http`. Tampoco debe inferirse uso directo de SQLite para productos a partir de que aparezca `sqflite` como dependencia transitiva de otros paquetes.

### 15.4 SDK, recursos e iconos

El proyecto declara Dart `^3.13.5`. El lock expresa Dart `>=3.13.5 <4.0.0` y Flutter `>=3.47.0` como restricciones de resolución. Esos textos no equivalen a haber ejecutado `flutter --version` para comprobar el SDK instalado en este equipo.

La versión de la aplicación es `1.0.0+1`: versión comercial y número de compilación. `publish_to: none` evita publicarla como paquete Dart por el flujo habitual de publicación; no controla despliegues web ni tiendas móviles.

Los assets declarados son `.env` y `assets/images/`. `uses-material-design: true` habilita los recursos Material correspondientes. La configuración de `flutter_launcher_icons` toma `assets/images/logotipo_oficial.png`, prepara iconos Android/iOS y define los recursos adaptativos Android. La presencia de iconos generados no certifica que una compilación móvil completa haya sido validada.

## 16. Plataformas y archivos nativos

Las carpetas de plataforma hospedan el motor Flutter y configuran permisos, recursos y compilación. La lógica de catálogo sigue en Dart; no existe una copia separada del repositorio de productos en cada plataforma.

### Android

| Archivo/carpeta | Función |
|---|---|
| [android/settings.gradle.kts](../android/settings.gradle.kts) | Configuración de plugins y proyectos Gradle. |
| [android/build.gradle.kts](../android/build.gradle.kts) | Configuración de construcción del proyecto Android. |
| [android/app/build.gradle.kts](../android/app/build.gradle.kts) | Configuración del módulo de aplicación: identificadores, SDK y construcción. |
| [android/gradle.properties](../android/gradle.properties) | Opciones del entorno Gradle. |
| [android/gradle/wrapper/gradle-wrapper.properties](../android/gradle/wrapper/gradle-wrapper.properties) | Versión/distribución del wrapper de Gradle. |
| [android/app/src/main/AndroidManifest.xml](../android/app/src/main/AndroidManifest.xml) | Aplicación, actividad principal, icono, tema y metadatos de Flutter. |
| [android/app/src/debug/AndroidManifest.xml](../android/app/src/debug/AndroidManifest.xml) | Permiso `INTERNET` para configuración debug. |
| [android/app/src/profile/AndroidManifest.xml](../android/app/src/profile/AndroidManifest.xml) | Permiso `INTERNET` para configuración profile. |
| [MainActivity.kt](../android/app/src/main/kotlin/com/agro/app/proyecto_agro/MainActivity.kt) | Entrada nativa de Android al motor Flutter. |
| `android/app/src/main/res/values*/` | Temas, colores y variantes de recursos. |
| `android/app/src/main/res/drawable*/` | Fondo de lanzamiento y recursos adaptativos del icono. |
| `android/app/src/main/res/mipmap*/` | Iconos a diferentes densidades. |

En el manifiesto principal revisado no aparece `INTERNET`, mientras sí está en debug/profile. Es un punto concreto a comprobar antes de certificar acceso a Supabase/Cloudinary en Android release; que Chrome o Android debug funcionen no valida automáticamente esa variante. Esta documentación no modifica el manifiesto.

### iOS

| Archivo/carpeta | Función |
|---|---|
| [ios/Runner/Info.plist](../ios/Runner/Info.plist) | Metadatos, orientaciones y descripciones de acceso a cámara/fototeca. |
| [ios/Runner/AppDelegate.swift](../ios/Runner/AppDelegate.swift) | Ciclo de vida e integración nativa de Flutter. |
| [ios/Runner/SceneDelegate.swift](../ios/Runner/SceneDelegate.swift) | Integración con escenas de iOS. |
| `ios/Runner/Base.lproj/` | Storyboards de lanzamiento y contenedor. |
| `ios/Runner/Assets.xcassets/` | Iconos e imágenes nativas. |
| [ios/Runner.xcodeproj/project.pbxproj](../ios/Runner.xcodeproj/project.pbxproj) | Configuración del proyecto Xcode. |
| `ios/Runner.xcworkspace/` | Espacio de trabajo de Xcode. |
| `ios/Flutter/*.xcconfig` | Configuración de construcción Flutter para debug/release. |
| [ios/RunnerTests/RunnerTests.swift](../ios/RunnerTests/RunnerTests.swift) | Pruebas del anfitrión iOS; no sustituyen los tests Dart de productos. |

`Info.plist` incluye las descripciones `NSCameraUsageDescription` y `NSPhotoLibraryUsageDescription`. Declararlas es parte de la integración nativa; su presencia no equivale a haber probado la selección de imagen en un dispositivo iOS.

### Web / Chrome

| Archivo | Función |
|---|---|
| [web/index.html](../web/index.html) | Página anfitriona que arranca la aplicación compilada. |
| [web/manifest.json](../web/manifest.json) | Nombre, iconos y metadatos de instalación web. |
| [web/favicon.png](../web/favicon.png) | Icono de la pestaña del navegador. |
| `web/icons/` | Iconos de distintos tamaños y variantes maskable. |

El código de formulario y catálogo es el mismo que se compila para móvil, pero la selección de archivos y las solicitudes de red se ejecutan en el navegador. Por ello se usan bytes y multipart compatibles con web en lugar de asumir rutas de archivos nativos.

### Windows, Linux y macOS

| Plataforma | Archivos/carpeta relevantes | Para qué sirven |
|---|---|---|
| Windows | [windows/CMakeLists.txt](../windows/CMakeLists.txt), `windows/runner/main.cpp`, `flutter_window.*`, `win32_window.*` | Compilar y crear la ventana nativa que contiene Flutter. |
| Windows | `windows/runner/Runner.rc`, `resources/app_icon.ico`, `runner.exe.manifest` | Recursos, icono y metadatos del ejecutable. |
| Linux | [linux/CMakeLists.txt](../linux/CMakeLists.txt), `linux/runner/main.cc`, `my_application.*` | Compilación y anfitrión de escritorio Linux. |
| macOS | `macos/Runner/AppDelegate.swift`, `MainFlutterWindow.swift`, `Info.plist` | Ventana y ciclo de vida de la aplicación macOS. |
| macOS | `macos/Runner/DebugProfile.entitlements`, `Release.entitlements` | Capacidades y permisos de las variantes nativas. |
| macOS | `macos/Runner/Configs/`, `Runner.xcodeproj/`, `Runner.xcworkspace/` | Configuración de construcción y proyecto Xcode. |
| Todas | `flutter/generated_plugin_registrant.*`, `generated_plugins.cmake` o equivalente | Registro generado de plugins; normalmente se regenera, no se edita como lógica del negocio. |

La existencia del esqueleto de una plataforma no garantiza que todos sus permisos, plugins y funciones hayan sido validados. La ejecución confirmada por el usuario es en Chrome.

## 17. Pruebas y diagnóstico

### Archivos de pruebas

| Archivo | Área que verifica | Qué no demuestra por sí solo |
|---|---|---|
| [test/product_catalogue_test.dart](../test/product_catalogue_test.dart) | Consulta/conversión del catálogo, relaciones y tratamiento de errores | Estado actual de tablas y RLS del servidor real. |
| [test/product_quantity_test.dart](../test/product_quantity_test.dart) | Validación, formato, cantidades/unidades y conservación de información al actualizar | Restricciones SQL realmente desplegadas. |
| [test/product_photo_publication_test.dart](../test/product_photo_publication_test.dart) | Validación/subida simulada de foto y escenarios de publicación/errores parciales | Que un preset remoto acepte hoy una imagen real. |
| [test/product_edit_service_test.dart](../test/product_edit_service_test.dart) | Edición mediante servicio, propietario, campos y fotografías | Comportamiento de políticas RLS no incluidas en los mocks. |
| [test/product_edit_view_test.dart](../test/product_edit_view_test.dart) | Formulario y acciones de edición a nivel widget | Integración real con cada navegador/dispositivo. |
| [test/product_delete_test.dart](../test/product_delete_test.dart) | Ocultación/restauración y controles asociados | Borrado físico seguro; el nombre histórico puede inducir a error. |
| [test/product_permanent_delete_button_test.dart](../test/product_permanent_delete_button_test.dart) | Confirmación y protección del componente aislado | Ejecución o despliegue de la propuesta SQL. |
| [test/home_viewmodel_test.dart](../test/home_viewmodel_test.dart) | Estado y refresco del resumen de inicio | Acceso de producción a las tablas de Supabase. |
| [test/widget_test.dart](../test/widget_test.dart) | Actualmente solo una expectativa `true` | No monta ni verifica realmente toda la aplicación a pesar del nombre de smoke test. |

### Comandos útiles

Desde la carpeta `Agro`:

```powershell
# Resolver/descargar las dependencias según el proyecto.
flutter pub get

# Analizar el módulo de productos.
flutter analyze lib/features/products

# Analizar el proyecto completo; puede detectar fallos fuera de productos.
flutter analyze

# Ejecutar una prueba concreta sin usar registros reales como datos de prueba.
flutter test test/product_quantity_test.dart

# Ejecutar la suite local.
flutter test

# Ejecutar en el navegador para revisión manual.
flutter run -d chrome
```

Son instrucciones de uso, no resultados de ejecuciones realizadas al redactar esta guía. Los comandos de análisis y pruebas deben ejecutarse para certificar una revisión concreta. Esta tarea documental no volvió a compilar ni ejecutar toda la aplicación.

`analysis_options.yaml` incluye `flutter_lints` y excluye directorios generados o nativos del análisis Dart. Analizar únicamente productos no asegura que un import del módulo home o una configuración Android estén correctos.

### Investigar «No se pudo cargar el catálogo»

1. Abrir la consola de desarrollo durante una ejecución debug.
2. Identificar si el registro corresponde a `getPublishedProducts()` o `getCategories()`.
3. Leer excepción y stack trace, sin copiar tokens o encabezados de autorización al compartirlos.
4. Si falla productos, comprobar cada columna seleccionada, `created_at` usado para ordenar y las tres relaciones.
5. Si falla categorías, comprobar tabla, `nombre_categoria`, consulta y permisos específicos.
6. Diferenciar error de esquema, error de conversión de datos, permisos y conectividad. Un mensaje general no identifica la causa.
7. No atribuir el fallo a `unidad_medida` solo porque sea la última columna añadida.

Para Cloudinary, el estado HTTP y `cloudinaryMessage` permiten separar rechazo de preset, formato, tamaño y otros errores. La vista debe seguir mostrando un mensaje útil, sin exponer toda la respuesta interna.

### Pruebas manuales recomendadas en Chrome

| Escenario | Resultado esperado | Precaución |
|---|---|---|
| Iniciar/cerrar sesión y recargar | Perfil correcto y redirecciones coherentes | No compartir credenciales ni capturas con tokens. |
| Abrir catálogo y cambiar filtros | Productos visibles, búsqueda y categorías operativas | Es una revisión de lectura. |
| Abrir detalle con y sin fotografía | Datos completos y placeholder estable | No requiere crear registros. |
| Revisar ancho móvil/escritorio y escala de texto | Fotos grandes, sin desbordamientos ni huecos excesivos | Usar herramientas responsive de Chrome. |
| Leer producto histórico sin unidad | No falla ni inventa unidad | Solo lectura de un registro existente. |
| Seleccionar imagen válida, inválida y demasiado grande | Vista previa o rechazo comprensible antes del envío | Se puede cancelar el formulario sin publicar. |
| Publicar, editar, ocultar y restaurar un producto de prueba | Datos y listas coherentes tras respuesta del servidor | Requiere autorización expresa antes de escribir en la base real. |
| Cortar red durante envío | Mensaje y tratamiento de resultado incierto; no duplicación por reintento automático | Realizar en entorno de pruebas autorizado. |
| Probar acceso con otra cuenta | No puede editar/ocultar producto ajeno | Además de UI, verificar RLS en entorno autorizado. |
| Probar eliminación definitiva | Solo tras aprobar y desplegar la protección, con casos de actividad concurrente | No utilizar los productos reales actuales para validar un DELETE. |

## 18. Documentos y SQL existentes

| Archivo | Propósito | Cómo interpretarlo |
|---|---|---|
| [README.md](../README.md) | Objetivos, equipo y presentación general | Contiene capacidades previstas; no es un inventario exacto de implementación actual. |
| [docs/product_units_verification.md](product_units_verification.md) | Verificación histórica de unidades | Puede mencionar pasos o migraciones pendientes de una etapa anterior. Contrastar con código y servidor. |
| [docs/product_quantity_verification.md](product_quantity_verification.md) | Casos de validación de cantidades | Referencia de escenarios, no garantía de ejecución actual. |
| [docs/product_deletion_verification.md](product_deletion_verification.md) | Historial de revisión de eliminación/ocultación | Puede conservar terminología anterior; la interfaz actual usa ocultación lógica. |
| [supabase/inspect_product_units.sql](../supabase/inspect_product_units.sql) | Inspección de estructura relacionada con unidades | Leer su contenido antes de ejecutarlo; no es una migración automática. |
| [supabase/migrations/20261105_product_unit.sql](../supabase/migrations/20261105_product_unit.sql) | Propuesta de ajuste de columna/restricciones | El nombre y la carpeta no demuestran que se haya aplicado. El usuario confirmó la columna nullable, no todos los CHECKs del archivo. |
| [docs/proposals/product_permanent_delete.sql](proposals/product_permanent_delete.sql) | Propuesta de protección y RPC de borrado definitivo | Pendiente de revisión/autorización y prueba real en PostgreSQL. No ejecutado al generar esta guía. |
| [docs/GUIA_COMPLETA_PROYECTO_AGRO_PLUS.md](GUIA_COMPLETA_PROYECTO_AGRO_PLUS.md) | Este mapa de arquitectura, carpetas y flujos | Fotografía del código local en la fecha indicada; debe actualizarse con cambios posteriores. |

No hay evidencia en el inventario de una exportación completa del esquema, todas las políticas RLS o todas las migraciones históricas de Supabase. Los scripts existentes no permiten reconstruir por sí solos todo el backend desde cero con certeza.

## 19. Cómo orientarse al desarrollar

### Qué archivos revisar según el cambio

| Necesidad | Recorrido recomendado |
|---|---|
| Añadir un dato del producto | Esquema autorizado → modelos → select/serialización → repositorio/servicio → ViewModel → formulario → tarjeta/detalle → pruebas. |
| Cambiar solo una tarjeta | `products_catalog_view.dart` para layout del grid y `product_card.dart` para contenido/imagen. |
| Cambiar vista previa de fotografía | `product_image_picker.dart`; conservar la separación entre seleccionar y subir. |
| Investigar subida de imagen | `product_storage_service.dart` → tratamiento de excepción en repositorio y ViewModel. |
| Investigar producto guardado sin foto | Respuesta del INSERT de producto → ID devuelto → INSERT/UPDATE de `fotografias_producto` → aviso parcial. |
| Cambiar reglas de cantidad | `product_quantity.dart`, `product_unit.dart` y `product_quantity_fields.dart`; revisar también validación de escritura. |
| Cambiar ocultación/restauración | `product_delete_button.dart` → ViewModel → `setVisibility` en repositorio/servicio → políticas de `productos`. |
| Cambiar rutas | `app_routes.dart`, `app_router.dart` y lugares que navegan a ellas. No es necesario tocar arranque para un cambio ordinario de tarjeta. |
| Investigar rol incorrecto | `usuarios`/`tipos_usuario` → `ProfileRepository` → `UserProfile` → `AuthViewModel`. |
| Investigar métricas | `HomeSummaryRepository` → `HomeViewModel` → `HomeView`; comprobar `created_at`. |
| Implementar mapa/chat | Partir de sus placeholders; sus dependencias y tablas mencionadas no sustituyen la implementación pendiente. |

### Ejemplo: añadir una columna sin romper lectura

Una nueva propiedad requiere acordar su nombre y nulabilidad en PostgreSQL. Después se añade al modelo de lectura y, si se edita, al modelo de escritura. El repositorio debe seleccionarla y serializarla correctamente. El ViewModel debe transmitirla y la interfaz decidir cómo representar `NULL`.

No basta con añadir un campo al formulario: si no llega al repositorio y a la columna correcta, no se conserva. Tampoco basta con crear la columna: si no se selecciona o el modelo la interpreta mal, no se verá.

### Ejemplo: entender una acción desde el botón

Para «Ocultar producto», seguir este recorrido:

```text
ProductDeleteButton
  → confirma intención y propietario
  → ProductsViewModel.setVisibility(..., false)
  → ProductsRepository.setVisibility(...)
  → ProductService.setVisibility(...)
  → Supabase UPDATE filtrado por ID y propietario
  → comprobación de fila/estado devuelto
  → actualización de estado y refresco de listas
  → mensaje y reconstrucción de la interfaz
```

Este seguimiento evita confundir el nombre antiguo del método con un borrado real.

## 20. Límites y observaciones verificables

| Observación | Evidencia local | Consecuencia |
|---|---|---|
| Home tiene una ruta relativa de import inconsistente | `home_summary_repository.dart` apunta fuera de `lib` al subir cinco niveles | Requiere análisis/corrección del módulo en un alcance autorizado; no se alteró al documentar. |
| Mapa y chat son placeholders | Sus vistas contienen TODO y mensajes de construcción | No presentarlos como funciones operativas. |
| Hay archivos vacíos/de compatibilidad | `core/app_constants.dart`, provider/list/status de productos y export de Supabase | No son capas adicionales con comportamiento oculto. |
| No hay transacción global de publicación | Cloudinary, INSERT producto e INSERT foto son pasos independientes | Pueden existir resultados parciales y archivos huérfanos. |
| El bloqueo de duplicados es de cliente | `isSubmitting` y estado de revisión del resultado incierto | No sustituye idempotencia persistida entre distintos clientes. |
| RLS real no está exportada ni auditada aquí | No se dispone de definiciones vigentes completas | No se certifican permisos de producción a partir de filtros Flutter. |
| SQL de borrado es propuesta | Está en `docs/proposals/` y falta integración completa | No debe ejecutarse ni habilitarse sin revisión y autorización. |
| `.env` se empaqueta | Está en `flutter.assets` del pubspec | No almacenar secretos privilegiados en ese archivo cliente. |
| Android principal no declara INTERNET en la revisión | Está en debug/profile, no en main | La conectividad release necesita revisión antes de darla por validada. |
| Algunas dependencias no tienen uso directo | No hay imports de mapa, geolocalización, UUID o Cupertino en `lib` | Declarado/resuelto no significa implementado. |
| El smoke test base es un placeholder | Solo comprueba `expect(true, isTrue)` | No constituye prueba integral del arranque. |
| El esquema remoto no está completamente versionado aquí | Solo hay scripts parciales locales | No se garantiza reconstrucción completa del servidor desde este repositorio. |

Estas observaciones sirven para interpretar el estado del proyecto; no se realizaron correcciones funcionales, despliegues, cambios de políticas ni operaciones con registros reales al crear este artefacto.

## 21. Glosario

| Término | Significado en Agro+ |
|---|---|
| Widget | Componente de interfaz Flutter. |
| View | Pantalla que organiza widgets y recoge acciones. |
| ViewModel | Estado y acciones que consume una vista. |
| Repositorio | Capa que obtiene/persiste datos y coordina consultas. |
| Servicio | Componente especializado, como acceso compartido a Supabase o subida de archivos. |
| Modelo / DTO | Objeto que representa e interpreta los datos que circulan entre capas. |
| Provider | Mecanismo usado para compartir instancias y escuchar cambios. |
| `notifyListeners` | Aviso de un `ChangeNotifier` a los widgets observadores. |
| Auth | Servicio de identidad y sesión de Supabase. |
| RLS | Políticas de PostgreSQL que limitan filas accesibles según usuario/operación. |
| FK | Clave foránea que relaciona registros entre tablas. |
| CASCADE | Acción que puede eliminar registros hijos al borrar su padre. |
| RPC | Llamada remota a una función de PostgreSQL expuesta mediante Supabase. |
| Multipart | Formato HTTP usado para enviar el archivo y campos de subida. |
| `secure_url` | Campo HTTPS de imagen devuelto por Cloudinary. |
| Placeholder | Elemento provisional: puede ser una imagen de espera o una pantalla todavía sin funcionalidad. |
| Migración | Cambio versionado de esquema; un archivo local no demuestra ejecución remota. |
| Ocultación lógica | Cambio de visibilidad que conserva el registro. |
| Borrado definitivo | Eliminación física, con efectos sobre relaciones y conservación de datos. |
| Prueba con mocks | Verificación con respuestas controladas que sustituye servicios reales. |
| Responsive | Distribución que se adapta al ancho disponible y al contenido. |

