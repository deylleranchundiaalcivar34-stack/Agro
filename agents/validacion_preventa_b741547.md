# Validación local de Preventa — b741547

## Alcance y resultado

Revisión de `supabase/migrations/20261222000001_preventa_disponibilidad_asistida.sql`
y sus contratos SQL existentes. Validación **estática aprobada**; ejecución en
PostgreSQL **pendiente**. No se encontraron fallos demostrados que requieran
corregir la migración. Esto no acredita su funcionamiento en una base real.

## Estado inicial verificado

- Rama `main`, HEAD `b741547`, padre `7a8f3cc`; referencia local `origin/main`
  en `7a8f3cc` (sin consultar ni sincronizar GitHub).
- La migración y el arnés de Preventa coinciden con el commit revisado.
- Cambios ajenos conservados: `macos/Flutter/GeneratedPluginRegistrant.swift`,
  `android/build/`, `capturas_revision_android13/` y `docs/superpowers/`.
- No se localizaron `psql`, `postgres`, `pg_isready` ni Docker en PATH.
  Tampoco existe `C:/Program Files/PostgreSQL`, ubicación del lanzador existente
  `agents/ejecutar_validacion_pg17_local.ps1`. No se instalaron herramientas.
  La consulta de servicios no pudo acceder al administrador de servicios;
  por tanto, no se afirma que no exista otra instalación fuera de esas rutas.

## Comprobaciones realizadas

- `node --check agents/pruebas_preventa_local.cjs`: aprobado.
- `node agents/pruebas_preventa_local.cjs --static`: aprobado. Conserva el
  contrato y cuerpo anterior de posposición fuera de la rama nueva de Preventa;
  verifica RLS, configuración privada, zona de Guayaquil y ausencia de cambios
  directos a pedidos, inventario o cron.
- Revisión y aserciones estáticas adicionales: fecha obligatoria, finita y entre
  hoy y el límite configurable de 15 días; las fechas históricas sin cambios no
  se revalidan. Venta directa queda fuera de esa validación de Preventa.
- Reprogramación: fecha posterior a hoy y dentro del límite; actualización de
  la fecha del producto y de la propuesta en la misma transacción, comprobación
  del propietario y bloqueo del producto antes de la propuesta.
- Permisos: RPC de plazo para productores autenticados, configuración privada
  sin acceso de PUBLIC/anon/authenticated y RPC de posposición con ACL previa
  conservada por CREATE OR REPLACE.
- Duplicados e idempotencia heredados de FASE-02.3: índice único de propuesta
  activa por producto, aviso único por propuesta, recibo por actor/clave con
  bloqueo transaccional y rechazo de argumentos distintos para una misma clave.
- Confirmación: la aceptación reevalúa condiciones, exige confirmación explícita,
  datos comerciales y fecha real de cosecha cuando no existe cosecha confirmada;
  luego invoca la transición oficial. El motor FASE-07.3 contempla el vencimiento
  de la fecha estimada de Preventa como condición de propuesta asistida.
- Migración envuelta en BEGIN/COMMIT. La idempotencia revisada corresponde a las
  operaciones de negocio; el DDL usa CREATE y no está diseñado para reaplicarse
  manualmente sobre una versión ya registrada.

## Pendiente en PostgreSQL local desechable

Ejecutar el arnés existente de Preventa mediante el lanzador local, cuando estén
disponibles los binarios. Comprobar fechas límite y no finitas, permisos efectivos
de productor ajeno/comprador/anon, reprogramación y rollback, ausencia de propuestas
y avisos duplicados, repetición de claves y confirmación con una sola apertura de
inventario. Incluir rechazos sin confirmación o sin fecha real de cosecha, cubiertos
también en `agents/pruebas_fase023_local.cjs`.

El arnés de Preventa prepara FASE-02.1/02.2/02.3; queda pendiente además ejecutar
con la cadena vigente, incluyendo FASE-07.3 y notificaciones FASE-02.5, para acreditar
compatibilidad de integración y concurrencia real. No confundir las aserciones
estáticas con pruebas SQL aprobadas.

Sin acceso a Supabase de producción, push, compilación/APK, activación de PED-01
ni cambios en los plazos de Venta directa de 120/60 días.
