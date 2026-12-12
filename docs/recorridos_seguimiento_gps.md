# Seguimiento GPS privado en ejecución

- Geolocator solo con ejecución activa, pantalla visible y app en primer plano.
  Respeta Seguridad → Ubicación y permisos existentes. Solicitud de permiso solo
  mediante acción explícita; no se añaden permisos Android ni de segundo plano.
- Un solo stream de posiciones y otro de disponibilidad del servicio. Se cancelan
  al ocultar/cerrar la pantalla, pausar, finalizar/cancelar o revocar Ubicación.
  Se descartan lecturas y respuestas de recálculo de una sesión ya detenida.
- Precisión máxima aceptada: 60 m; fixes antiguos: 35 s. Filtrado local por tiempo
  (1,5 s mínimo/8 s estacionario), movimiento (5 m o precisión) y coordenadas.
  Señal antigua o imprecisa pausa estimaciones y distingue la última posición.
- Proximidad: hasta 50 m y precisión de hasta 25 m; no registra visitas.
  Desvío: distancia transversal superior a max(75 m, 2 × precisión), precisión
  hasta 35 m y al menos dos lecturas durante 6 s. Es una advertencia aproximada.
- Prepara acumulados geométricos fuera del hilo UI; proyecta sobre el trazado
  y pondera distancias/tiempos de sus tramos. Antes del origen usa distancia
  geográfica y velocidad media planificada: aproximación, sin tráfico en vivo.
- Marcador y cámara animados en capas independientes, con movimiento reducido.
  Mover el mapa desactiva el seguimiento de cámara; «Mi ubicación» lo recupera.
- ORS solo con «Recalcular hasta próxima», reutilizando la Edge Function segura.
  El acceso recalculado es temporal, hasta la próxima parada. No altera el plan,
  las distancias históricas ni las confirmaciones manuales. Sin red, GPS y tramos
  guardados siguen disponibles; las teselas nuevas y ORS requieren conexión.
- Sin cambios en Supabase, escritura de posiciones, historial GPS, nuevas
  dependencias, navegación giro a giro ni compartición con compradores.

Pruebas automatizadas con GPS/ORS simulados; queda pendiente verificar señal real,
animación en dispositivo y consumo de batería. No se afirman mejoras medidas de FPS.
