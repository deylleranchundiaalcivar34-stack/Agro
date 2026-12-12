# Activación del cálculo multiparada

Activado en Agro el 12/12/2026:
- Migración remota 20261212150327_guardar_calculo_recorridos_privados,
  conciliada con el archivo local (antes 20261212144941). No se reaplicó rec01.
- calculate-route versión 10 ACTIVE, verify_jwt=true. Mantiene verificación
  de usuario con Auth, cuotas por usuario y ORS_API_KEY exclusivamente servidor.

Verificaciones realizadas:
- rec02 SECURITY INVOKER, search_path vacío, anon sin EXECUTE, authenticated
  con acceso sujeto al rol productor y RLS del propietario.
- Prueba de guardado, tramos, horario, reintento, atomicidad y aislamiento
  con otro usuario en una transacción revertida. No quedaron registros QA.
- Conteos antes/después: 4 puntos frecuentes, 7 recorridos y 20 paradas.
  RLS y políticas de las tres tablas conservadas. Migración DDL sin cambios
  a datos anteriores. Historial: 48 versiones remotas, ninguna pendiente.
- Peticiones HTTP reales de ambos contratos sin sesión: 401, como corresponde.

Pendiente: las dos consultas reales a ORS con sesión autenticada (multiparada
con tres puntos y contrato anterior de origen/destino). No existe un token de
usuario disponible en el entorno local; no se extrajeron sesiones del dispositivo
ni se crearon cuentas o sesiones para suplirlo. Puede facilitarse temporalmente
ORS_TEST_ACCESS_TOKEN en el .env ignorado por Git; nunca pegarlo en el chat.
Hasta realizar estas consultas no se afirma validado el resultado real de ORS.
Las pruebas simuladas de ambos contratos y las pruebas SQL/Flutter ya pasaron.

Reversión: revocar rec02 con supabase/reversion/deshabilitar_calculo_recorridos.sql
y desplegar la versión anterior de calculate-route conservada en origin/main.
No eliminar tablas, datos ni políticas.

Semántica: salida significa abandonar A. La duración total incluye conducción
más visitas desde B, incluida la visita final; las llegadas se muestran antes
de la estancia. No utiliza tráfico en vivo. Cambiar la hora recalcula horarios
sin consultar ORS; editar paradas invalida el cálculo y requiere otro clic.

No se ejecutó emulador ni compilación Android. Revisión visual desde dispositivo
pendiente del usuario. No se realizó push.

## Correcciones posteriores a la prueba física

Preparadas localmente, pendientes de autorización para desplegar calculate-route:
- v10 devuelve dos HTTP 502 en los registros consultados. No registraba cuerpo
  de ORS ni coordenadas: no es posible atribuir esas peticiones a una parada
  específica o afirmar su distancia a la carretera con los registros históricos.
- Se verificó el orden de coordenadas: Flutter latitude/longitude, ORS
  [longitude,latitude]. No se detectó inversión.
- Incompatibilidad confirmada de contrato: instructions:false puede omitir
  segments, pero v10 los exigía para multiparada. Ahora solicita instrucciones
  para recibir tramos reales y devuelve únicamente sus métricas al cliente.
- Se distinguen errores ORS 2010 (punto no conectable), 2009 (sin conexión),
  configuración, cuota y respuesta incompleta. Se registra solo estado/código
  y cantidad de puntos, sin coordenadas ni claves. Si ORS devuelve way_points,
  se calcula la distancia original–acceso vial; el usuario puede corregir el punto.
- El arrastre dispone de Material propio y proxy Material; la prueba de gesto
  comprueba letras, orden, invalidación y guardado posterior.
- UI: paradas primero, campos compactos, error desplazable, GPS puntual con
  consentimiento, centrado y retorno a ubicación, favoritos por cercanía.
  No incorpora seguimiento GPS ni datos simulados como resultados reales.

La revisión automática rechazó el despliegue por falta de autorización explícita
para reemplazar la función activa. Producción conserva calculate-route v10.
Referencia de la omisión de segmentos: https://github.com/GIScience/openrouteservice/issues/2223
