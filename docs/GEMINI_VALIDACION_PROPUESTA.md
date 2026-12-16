# Validación agrícola — propuesta pendiente de aprobación

No se ha aplicado la migración ni desplegado la función modificada.

## Cambios preparados

- La función devuelve `validationVersion: 2` y `validationStatus: accepted | rejected | uncertain`. Exige foto clara, un solo tipo de producto y confianza ≥ 0,8. Personas, animales, documentos, capturas, vehículos y objetos ajenos se rechazan. La clasificación visual es probabilística, no una garantía de exactitud.
- Nombre y categoría proceden de una coincidencia **exacta** en referencias aprobadas o sus sinónimos. Ninguna coincidencia implica rechazo; más de una implica ambigüedad. Se evita que una búsqueda difusa confirme un producto diferente. No se genera descripción: el productor la redacta libremente.
- Conserva `gemini-3.5-flash-lite` → `gemini-3.8-flash`. Una llamada por modelo, secuencial. Tercer respaldo opcional: `GEMINI_TERTIARY_MODEL=gemini-3.1-flash-lite`, solo en el servidor. Sin configurar esta variable hay como máximo dos intentos. Un 429 detiene la cadena; únicamente indisponibilidad, modelo ausente o timeout permite avanzar.
- Conserva 5 análisis/minuto/usuario. La migración añade una reserva atómica global, exclusiva de `service_role`, por cada llamada al proveedor: **30/minuto y 500/día UTC**, incluso en fallos y respaldos. Son topes internos propuestos, no las cuotas reales de Google ni un límite monetario. No altera datos ni cuotas existentes.
- Reutilización local de hasta tres resultados validados de la misma imagen (bytes idénticos), por cuenta y durante diez minutos. La consulta del catálogo vuelve a realizarse antes de confirmar. No persiste fotos en preferencias.
- Caché local por cuenta de hasta 25 consultas de referencias/categorías ya recibidas, siete días. Es el subconjunto disponible, no una copia completa del catálogo. Puede servir un formulario offline; no es autorización para publicar ni sustituye la validación del servidor. Al cerrar el formulario no se promete recuperar un borrador tras reiniciar la aplicación.
- La app diferencia rechazada, pendiente, offline y reconocida. Ningún registro manual permite publicar con una foto no validada. Se puede quitar la foto y continuar con registro manual. Publicar requiere conexión.

## Compatibilidad y activación

La v7 no tiene el nuevo contrato: sus resultados se muestran como **provisionales**, no habilitan publicar con esa foto. Para habilitar la validación completa: aprobar y aplicar `20261216190000_validar_fotos_y_presupuesto_gemini.sql`, conciliar su versión, desplegar `recognize-product/index.ts` junto con `validation.ts`, conservar `verify_jwt=true` y comprobar un caso aceptado/rechazado desde la sesión del teléfono. No eliminar la migración de cuota anterior.

Se utilizan los secretos de entorno existentes; no se consultaron sus valores. La nueva reserva global requiere `SUPABASE_SERVICE_ROLE_KEY` solo en la Edge Function. Ninguna clave de Gemini o configuración de modelos se incorpora al cliente. El tercer modelo queda apagado hasta comprobar acceso y cuota efectiva en AI Studio sin revelar credenciales.

## Documentación oficial consultada — 16/12/2026

Tarifas estándar de pago por millón de tokens, entrada de texto/imagen y salida:

| Modelo | Entrada USD | Salida USD |
|---|---:|---:|
| 3.5 Flash-Lite | 0,30 | 2,50 |
| 3.8 Flash | 0,75 | 3,75 |
| 3.1 Flash-Lite | 0,25 | 1,50 |

3.8 Flash sube a 1,50/7,50 desde 01/01/2027. El costo por imagen depende de los tokens y de los intentos; no es una tarifa fija por fotografía. Las cuotas RPM/TPM/RPD se aplican por proyecto y modelo, con límites efectivos según nivel y cuenta. Un 429 se respeta sin cambiar de modelo.

- [Precios](https://aistudio.google.com/docs/pricing)
- [Modelos disponibles](https://aistudio.google.com/docs/models)
- [3.1 Flash-Lite: imágenes, Interactions y JSON estructurado](https://aistudio.google.com/docs/models/gemini-3.1-flash-lite)
- [Cuotas y consulta de límites efectivos](https://aistudio.google.com/docs/rate-limits)

## Verificación

APK de depuración compilado. Doce pruebas Flutter aprobadas; análisis sin errores,
con avisos de estilo/deprecación. Android rechazó la instalación con
`INSTALL_FAILED_USER_RESTRICTED`; la prueba física queda pendiente por indicación
del usuario. No se alteraron Wi-Fi ni datos móviles. Los casos de la nueva
función se probaron con HTTP simulado, no contra Gemini real ni producción.

`node supabase/functions/recognize-product/validation_test.mjs` ejecuta la función con HTTP simulado: producto válido, objeto ajeno, borrosidad, varios productos, baja confianza, respuesta inválida, catálogo desconocido, caída del primario y bloqueo de cuotas. Las pruebas no llaman a Gemini ni modifican Supabase. La migración requiere aprobación y validación SQL antes de aplicarse; no se ejecutó en producción.
