# Unidades de medida: despliegue pendiente

La búsqueda local no encontró columnas ni relaciones de unidades. Sin una conexión
a la base real, esto no confirma que el esquema remoto carezca de ese campo.
**No se ejecutó SQL ni se modificó Supabase.**

## Revisión y aprobación antes de desplegar

1. Revisar `supabase/inspect_product_units.sql`, que solo consulta columnas y
   restricciones. Comprobar también relaciones de unidades que ya existan.
2. Si existe una unidad equivalente, reutilizarla y adaptar el mapeo; no crear
   una columna duplicada.
3. Si no existe, revisar y aprobar
   `supabase/migrations/20261105_product_unit.sql` antes de ejecutarla.
4. Aplicar la migración aprobada y comprobar la caché de esquema de PostgREST
   antes de desplegar Flutter. Esta versión consulta `unidad_medida` y necesita
   que exista esa columna.

La propuesta añade `unidad_medida text NULL`, sin default ni backfill. Un CHECK
permite kg, lb, unidad o NULL; otro exige cantidad entera cuando es unidad.
Se mantienen numeric(10,2), cantidad > 0, registros, fotografías y RLS.
Los productos antiguos quedan sin unidad hasta que el propietario elija una.
No se impone NOT NULL mientras haya registros históricos sin clasificar.

## Implementación

- Widget compartido: cantidad numérica y selector obligatorio con kg, lb, unidad.
  Una selección única, sin valor predeterminado. En fila desde 520 px de ancho
  disponible; en columna para anchos menores.
- Rechaza letras, incluido pegar `5kg`, sin convertirlo silenciosamente a `5`.
  Kg/lb admiten dos decimales; unidades, valores enteros positivos. Se conservan
  los límites de numeric(10,2), sin cero ni conversiones.
- Unidad persistida en creación, edición completa y actualización de cantidad.
  Los formularios precargan la unidad consultada; los registros históricos deben
  recibir una selección explícita al guardar.
- Catálogo y detalle muestran cantidad con kg, lb o unidades. Los registros sin
  clasificar indican «unidad sin registrar». Precio unitario con /kg, /lb o
  /unidad únicamente cuando la unidad es conocida.
- `PresaleCreateView` reutiliza el formulario real `ProductCreateView`, que ya
  crea en fase Preventa. `product_provider.dart` sigue vacío: el estado lo gestiona
  el `ProductsViewModel` existente.

No se modificaron main.dart, autenticación, Cloudinary, dependencias ni RLS.
La eliminación lógica conserva su comportamiento y no se alteran las fases.

## Verificaciones manuales pendientes

- Revisar el esquema remoto y aprobar la migración correspondiente antes de aplicarla.
- Crear y reabrir un producto con cada unidad y confirmar persistencia real.
- Editar un producto antiguo sin unidad: exigir selección sin asignar una automáticamente.
- Probar kg/lb con decimales y unidades con enteros; rechazar cero, negativos,
  letras, exceso de decimales y cantidades fuera de rango.
- Comprobar los formularios en Chrome/Android con pantallas anchas, estrechas y
  texto ampliado, y verificar fotos y precios después de guardar.
- Verificar permisos RLS con productor propietario, otro productor y comprador.
- Repetir creación de preventa, edición con imágenes y retirada lógica.

Las pruebas automáticas utilizan respuestas simuladas y no verifican el esquema
ni las políticas del servidor real.
