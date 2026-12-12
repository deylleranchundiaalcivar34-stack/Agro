# Recorridos multiparada: propuesta de activación

Implementado localmente: 2–12 paradas ordenadas, una llamada explícita a
calculate-route, geometría completa sin truncar el destino, tramos y totales,
polilínea OSM verde, horarios y guardado atómico. No usa Directions de Mapbox,
seguimiento GPS ni cambios de visibilidad pública.

Se comprobó en lectura el esquema de producción: existen geometria jsonb,
salida_at, distancia_metros, duracion_segundos y llegada_estimada_at; solo están
las RPC rec01. No se modificó producción.

Pendiente de aprobación:
1. Aplicar 20261212144941_guardar_calculo_recorridos_privados.sql. Añade únicamente
   rec02_guardar_plan, SECURITY INVOKER, restringida a productores autenticados.
   Reutiliza rec01 y las RLS existentes; guarda padre, paradas y cálculo en la
   misma transacción. Geometría GeoJSON con tramos y puntos originales en sus
   miembros adicionales, sin columnas nuevas. El historial la marca pendiente.
2. Desplegar calculate-route actualizado: acepta waypoints además del contrato
   origen/destino anterior; mantiene Auth, cuotas por usuario y ORS_API_KEY servidor.
3. Probar una ruta real y reapertura en Android. Hasta desplegar la función, la
   versión remota rechazará waypoints; hasta aplicar la RPC, no podrá confirmarse
   el guardado de salida/cálculo. Los borradores sencillos siguen usando rec01.

Reversión: revocar rec02 mediante supabase/reversion/deshabilitar_calculo_recorridos.sql
y volver a desplegar la versión previa de calculate-route disponible en Git.
No se elimina ningún dato, tabla ni política. No reaplicar rec01.

Semántica: salida es el instante de abandonar A; no incluye permanencia previa
en origen. Se suman las visitas desde B, incluida la visita final. Cada llegada
se muestra antes de su estancia; el fin estimado incluye la última visita. No
se utiliza tráfico en vivo. Cambiar fecha/hora recalcula horarios sin consultar
ORS; editar cualquier parada invalida el cálculo y requiere otro clic.

Pruebas: Flutter para orden, concurrencia, invalidación, horarios, recuperación y
contrato anterior; Edge Function con Auth/cuotas/errores y límites multiparada;
PostgreSQL local para guardado, datos previos, RLS, atomicidad y reintentos.
Referencia del contrato ORS: https://giscience.github.io/openrouteservice/v9.10.0/api-reference/endpoints/directions/requests-and-return-types
