# AGRO+ · FASE-07.4 — Guía de validación en Android

## 1. Requisitos previos antes de validar en teléfono real

1. Confirmar que el backend **FASE-07.3** (`agro_listar_tipos_agricolas`, `agro_admin_agrupar_referencia`, `agro_clasificar_publicacion`, `agro_admin_configurar_periodos_tipo`, `agro_admin_listar_periodos_tipo` y `agro_consultar_periodo_publicacion`) esté desplegado en el entorno Supabase objetivo.
2. Mantener en producción `AGRO_AGRICULTURAL_TYPES_ENABLED=false` hasta completar estas pruebas funcionales.
3. Para compilar un cliente de ensayo local Android sin activar el flag en producción ni modificar `config/funcionalidades_comerciales.json` permanentemente, añadir explícitamente `--dart-define=AGRO_AGRICULTURAL_TYPES_ENABLED=true` junto con la configuración pública aprobada de pruebas:

```powershell
Set-Location 'C:\Users\saqui\Desktop\Proyecto_agro+\Agro'
flutter build apk --debug `
  --dart-define-from-file=config/funcionalidades_comerciales.json `
  --dart-define=AGRO_ASSISTED_PHASES_ENABLED=true `
  --dart-define=AGRO_AGRICULTURAL_TYPES_ENABLED=true `
  --dart-define=AGRO_INVENTORY_ENABLED=true `
  --dart-define=AGRO_EXTERNAL_SALES_ENABLED=true
```

*(Si el equipo utiliza el JSON público de compilación Android con URL/anon key pública como en FASE-06.1, añadir también `--dart-define-from-file=<archivo_publico_json>` sin exponer `.env`.)*

---

## 2. Escenario A · Modo Administrador (Catálogo, Tipos agrícolas y Reglas)

1. **Aislamiento por rol:** iniciar sesión como Administrador y activar **Modo Productor**. Verificar que las pestañas y rutas administrativas de **Tipos agrícolas** y **Reglas** permanecen ocultas o bloqueadas. Volver al modo Administrador.
2. **Exploración y búsqueda en Tipos agrícolas:**
   - Abrir **Catálogo → Tipos agrícolas**.
   - Seleccionar una categoría de ensayo y buscar por nombre, variedad y alias aprobado.
   - Comprobar distinción visual entre **Tipo canónico**, **Variedad**, **Sin agrupar** y **Desactivada**.
   - Confirmar que no se agrupan automáticamente referencias existentes sin acción explícita del administrador.
3. **Agrupación y estado de referencia:**
   - Agrupar una referencia de ensayo como tipo canónico o bajo un tipo canónico existente y validar la persistencia al recargar.
   - Desactivar y reactivar una referencia agrupada verificando que las publicaciones previas conservan su registro.
4. **Reglas comerciales por tipo y prioridad:**
   - Abrir **Reglas → Por tipo agrícola** (o desde la tarjeta del tipo canónico) → **Nueva versión de periodos**.
   - Comprobar que `vigente_desde` se preselecciona con la fecha actual de Ecuador, que el calendario de fechas aparece en español (`es_EC`), que admite fechas futuras y que permite ingresar periodos en pantalla pequeña con el teclado abierto sin desbordamientos.
   - En **Excepciones por producto** o **Detalle administrativo del producto**, comprobar el orden mostrado: **`Publicación específica > Tipo agrícola > Categoría > Sin regla`**.

---

## 3. Escenario B · Modo Productor (Publicación, Clasificación e Indicadores)

1. **Publicación nueva (`ProductCreateView`):**
   - Seleccionar categoría → comprobar que **Tipo agrícola** filtra solo referencias activas de esa categoría y busca por alias.
   - Cambiar de categoría → confirmar que una selección incompatible previa se limpia automáticamente.
   - Verificar que el nombre libre de la publicación y `ProductImagePicker` / autocompletado textual siguen funcionando sin reemplazos automáticos no confirmados.
   - Publicar un lote de prueba clasificado y confirmar creación + clasificación en **Mis publicaciones**.
2. **Clasificación de productos existentes (`Mis publicaciones` y `ProductEditView`):**
   - Desde el menú de tres puntos de una tarjeta propia en **Mis publicaciones** → **Clasificar tipo agrícola** (o desde **Editar publicación**), asignar o cambiar el tipo agrícola y revisar el aviso de actualización sin reinicio de contadores.
3. **Indicadores comerciales y cosecha real (`ProductDetailView`):**
   - En **Preventa**: comprobar que se muestra la fecha estimada y el botón **Confirmar cosecha real** sin contador comercial de venta directa.
   - En **Venta directa** y **Canales alternativos**: validar `Ingreso a fase actual`, `Duración configurada`, `Días transcurridos`, `Días restantes`, barra de progreso, `Fecha estimada de revisión`, `Siguiente fase` y restricciones activas (`reserva_abierta`, `sin_cosecha_confirmada`, etc.).
   - Probar **Confirmar cosecha real** / **Corregir cosecha real** comprobando el registro independiente en calendario español sin cambio automático de fase.
   - En un lote en **Aprovechamiento orgánico**: confirmar que indica explícitamente que no hay contador comercial de venta.

---

## 4. Escenario C · Compatibilidad sin despliegue remoto y módulos paralelos

1. Probar una compilación con `AGRO_AGRICULTURAL_TYPES_ENABLED=false` (valor por defecto): verificar que el comportamiento previo de `Catálogo`, `Reglas comerciales`, creación, edición, inventario, ventas externas, chat, notificaciones y propuestas pospuestas permanece idéntico sin llamadas RPC nuevas.
2. En compilación con el flag activo contra un entorno donde FASE-07.3 todavía no esté desplegado (`PGRST202`), verificar degradación controlada sin bloqueos al publicar o consultar cosecha real.
