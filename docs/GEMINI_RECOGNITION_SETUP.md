# Despliegue pendiente: reconocimiento de productos

**Actualización autorizada y desplegada en v8:** el código añade validación estricta
y presupuesto global. El registro de despliegue está en
[GEMINI_VALIDACION_PROPUESTA.md](GEMINI_VALIDACION_PROPUESTA.md), incluida su nueva
migración y el archivo `validation.ts`. La v8 está activa; las instrucciones de
abajo documentan su despliegue anterior.

La app envía una foto JPEG de hasta 4 MiB a `recognize-product` tras iniciar sesión.
La función reserva una solicitud por usuario, consulta Gemini 3.5 Flash-Lite y,
ante sobrecarga o timeout, prueba Gemini 3.8 Flash. El productor confirma una
sugerencia o corrige los campos manualmente antes de publicar.

## Orden para aprobar y desplegar

1. Revisar y aplicar la migración
   `supabase/migrations/20261216170405_limitar_reconocimiento_producto.sql`.
   Crea la reserva atómica de cinco análisis por minuto y usuario. La función
   devolverá 503 hasta que esta migración esté aplicada.
2. Un propietario debe verificar en **Supabase Secrets** que existe
   `GEMINI_API_KEY`; no copiar su valor al repositorio, `.env` ni a la app.
3. Revisar y desplegar únicamente la función `recognize-product`, con
   `verify_jwt = true` según `supabase/config.toml`.
4. Probar con una cuenta de productor: foto válida, foto sin producto, sesión
   vencida, seis solicitudes en un minuto y selección manual de una referencia.

El despliegue, la migración y la verificación del secreto requieren aprobación
del propietario. Esta integración no modifica producción.
