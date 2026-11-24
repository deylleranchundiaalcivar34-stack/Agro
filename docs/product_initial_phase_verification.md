# Alta de productos por fase inicial

Cambios locales en feature/products-crud. No se ejecuto SQL ni se consulto Supabase.
Se uso .agents/skills/ui-ux-pro-max/SKILL.md para conservar el formulario Material 3.

- Publicar producto reutiliza el formulario: Preventa predeterminada o Venta directa.
- Se conservan las validaciones de nombre, categoria, cantidad, unidad y precio,
  y el flujo de subida/asociacion de fotos. La fecha opcional de Preventa no cambia.
- Venta directa envia fecha_estimada_cosecha = NULL aunque se haya seleccionado
  antes una fecha en Preventa. No se calcula ninguna fecha artificial.
- ProductInitialPhase limita las opciones en Dart; el repositorio resuelve el ID
  mediante fases_comercializacion.nombre_fase, sin IDs numericos fijos.
- Se conserva el nombre createPreorderProduct como API compatible con llamadas
  anteriores y sus pruebas; ahora recibe initialPhase de forma opcional.

## Supabase: propuesta pendiente de revision

Migracion: 20261112190000_product_initial_phase.sql.
Los archivos security_foundation y phase0_preorders son marcadores historicos:
no contienen las definiciones originales de tablas, CHECK, RLS o triggers.
No es posible confirmar el estado real del servidor desde estos archivos.

La propuesta agrega una politica INSERT restrictiva y un trigger de validacion
para exigir autenticacion, rol producer, propiedad y las dos fases permitidas.
No modifica las RPC de transicion ni permite INSERT directo al historial.
Exige un trigger AFTER INSERT SECURITY DEFINER que use NEW.id_fase_actual;
si no puede identificarlo, aborta para revision. La comprobacion textual no
sustituye revisar la funcion y sus permisos en el esquema real.

Ajuste minimo si la fecha es obligatoria: DROP NOT NULL sobre
productos.fecha_estimada_cosecha. Tambien se retira un posible DEFAULT.
Antes de aplicar, revisar CHECKs y otros triggers del servidor: si alguno obliga
una fecha, debe admitir NULL para Venta directa sin relajar Preventa.
No se elimina ninguna restriccion desconocida automaticamente.

## Verificacion

product_initial_phase_test.dart simula Supabase y comprueba ambas fases con IDs
no consecutivos, propiedad, fecha NULL de Venta directa, refresco de Mis
publicaciones y transicion del producto recien creado a Canales alternativos.
La suite existente cubre fotos, validaciones, permisos del cliente y diseno movil.
Las pruebas no demuestran RLS ni ejecucion de triggers de PostgreSQL.
Queda pendiente aplicar y verificar la propuesta en un entorno autorizado,
incluidos rechazos de anonimos, compradores, propietario ajeno y otras fases,
y comprobar el historial inicial en ambas opciones.

Para ejecutar Flutter sin leer .env se retira temporalmente su entrada de assets
en pubspec.yaml y se restaura el archivo al terminar. Se usa --no-pub.

Resultado final: flutter analyze --no-pub sin incidencias (exit 0).
Suite de Productos y Mis publicaciones: 173 pruebas aprobadas (exit 0).
git diff --check sin errores. pubspec.yaml restaurado sin diferencias.
