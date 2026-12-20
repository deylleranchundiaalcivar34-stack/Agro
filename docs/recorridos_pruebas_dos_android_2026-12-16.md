# Pruebas simultáneas de Recorridos — 16/12/2026

## Caducidad física y reconexión (22:20–22:28)
- APK actual reutilizada, sin código, compilaciones ni cambios administrativos Supabase. Solo operaciones QA desde la app.
- Nueva ejecución de Ruta 1 iniciada para este caso; únicamente parada B autorizada como QA_CADUCIDAD y ubicación autorizada explícitamente. Comprador mostró tractor azul y actualización 22:23:45.
- Productor sin Wi-Fi, datos móviles ya desactivados (0). Se esperó más de 40 segundos sin tocar ni refrescar comprador. Tractor desaparecido y texto Ubicación no vigente; parada comercial permanece. Evidencias expiry_before.png y expiry_after.png.
- Comprador también desconectado brevemente (datos móviles 0), luego Wi-Fi restaurado; productor permanecía sin red. Tras esperar 25 segundos siguió sin tractor y con ubicación caducada: expiry_reconnected_stale.png. Ningún refresco manual.
- Restaurado Wi-Fi del productor: después de 25 segundos comprador volvió a mostrar tractor con actualización NUEVA 22:26:57: expiry_recovered_fresh.png. No reapareció el timestamp viejo como ubicación vigente.
- No se reprodujo error; no se cambió la vigencia. El código programa expiración local y consulta periódica: esta observación física no aísla cuál provocó el primer repintado ni mide el instante exacto de vencimiento.
- Limpieza: Wi-Fi habilitado de nuevo en ambos; autorización comercial retirada desde Dejar de compartir y cancelación de la ejecución QA confirmada. Sin pruebas ajenas, subagentes ni push.

## Cierre del pendiente FCM (segunda sesión, 22:17)
- Reutilizada la APK instalada; sin compilaciones, cambios de código ni cambios administrativos en Supabase.
- Ambos Android conectados. Notificaciones inicialmente deshabilitadas por la limpieza anterior; habilitadas desde Ajustes nativos y aplicación abierta en ambos para reanudar registro. Se dejan habilitadas para uso/pruebas de FCM.
- Comprador enviado a Inicio Android (AGRO+ en segundo plano, sin force-stop). Productor canceló desde la app la solicitud autorizada QA_VISITA_20261216. El diálogo advierte retirada del plan guardado; historial de ejecuciones conservado.
- Recepción productor→comprador CONFIRMADA: dumpsys notification muestra NotificationRecord de com.agro.app.proyecto_agro, tag visit_request:f287d5d1-623b-4f23-b3a9-cd02d98f31f2, canal fcm_fallback_notification_channel, importance=3. Bandeja Android muestra Solicitud de visita comercial, ahora. Captura fcm_comprador_segundo_plano.png en el directorio de evidencias local.
- Comprador→productor ya tenía recepción Android confirmada en la primera sesión; no se generó otra solicitud redundante para repetir ese sentido. El pendiente específico de recepción inversa queda cerrado para cancelación de visita con app en segundo plano.
- No se reprodujo fallo FCM con permisos habilitados. No atribuir el resultado anterior a una causa adicional sin evidencia; permiso deshabilitado sí impide mostrar notificaciones. No se comprobaron force-stop, Doze prolongado ni todos los tipos de respuesta.
- Context Budget: medición nativa disponible mediante /status; sin estimaciones ni auditoría de instalación. Sin subagentes ni push; cambios locales ajenos conservados.

## Estado final (prevalece sobre los pendientes de la bitácora)
- Misma APK final instalada y verificada por SHA256 en ambos Android; dos compilaciones totales, la segunda motivada por el fallo de contraste observado físicamente. Sin push ni ramas nuevas; cambios locales ajenos conservados.
- Corregidos contraste de chips, próxima visita cuando todas terminaron, refresco de listas cortas/vacías y mensaje vacío incorrecto durante errores. Dos ajustes SQL aprobados expresamente corrigen incorporación y guardado de visitas por precisión de coordenadas.
- QA_RECORRIDO_20261216: creado con punto frecuente y parada de mapa, calculado con ORS, guardado, visita aceptada incorporada y vuelto a guardar; ejecución terminada manualmente con 3/3 paradas e historial Finalizado. No hubo desplazamiento físico ni GPS simulado.
- Programación semanal lunes/viernes verificada y después SUSPENDIDA: tarjeta Suspendido y Sin próxima salida. El historial conserva la salida QA futura cancelada; no se borraron registros para ocultar pruebas.
- Solicitudes: creación, aceptación, propuesta de horario alternativo y rechazo por el comprador comprobados. Sincronización sin refresco manual observada; no se midió ni aisló la contribución de Realtime frente al sondeo periódico.
- Compartición: solo punto comercial autorizado visible; ubicación GPS activada y visible, posteriormente revocada. Al cierre se revocó también la autorización comercial: comprador muestra Recorrido no disponible o acceso revocado y retira el mapa (buyer_revoked_all.png).
- FCM comprador→productor confirmado como notificación Android. Productor→comprador aceptado por proveedor; se vio un aviso dentro de la app al cierre, pero falta confirmar notificación Android en segundo plano para ese sentido y evento concreto.
- Wi-Fi restaurado; POST_NOTIFICATIONS restaurado al valor inicial false en AMBOS, confirmado con dumpsys package. Para nuevas pruebas de notificaciones será necesario habilitarlo temporalmente de nuevo.
- Validación final: 93 pruebas Flutter aprobadas; cuatro suites SQL locales PGlite aprobadas; seguridad ORS y reintentos push con transporte simulado aprobados. Análisis focalizado sin errores/advertencias, con cuatro infos Material deprecado del SDK local; no equivale a análisis global limpio.
- Clima conserva configuración release deshabilitada: se comprobó el aviso pendiente de habilitación; no se habilitó ni se probó pronóstico remoto.
- Pendientes reales: movimiento GPS en calle, caducidad por transcurso real del tiempo, recepción FCM Android productor→comprador en segundo plano y medición de apertura/FPS/batería. No afirmar esas validaciones ni mejoras de rendimiento cuantificadas. No se reprodujeron pantallas dobles persistentes tras terminar las transiciones.
- Se conservaron Gemini v8, inventario, pedidos, ventas externas, OSM/Flutter Map/ORS y permisos del producto; no se implementó administrador. Esos otros módulos no recibieron prueba funcional completa en esta sesión.
- Evidencias adicionales: qa_finished.png, history_records.png, chips_corrected.png y buyer_revoked_all.png en el directorio indicado más abajo. Registros QA conservados para revisión; Ruta 1 anterior de prueba quedó cancelada y sin autorización comercial.
- Commits: el primer intento fue rechazado por falta de identidad Git. El usuario autorizó reutilizar la identidad habitual del historial: dylr (79 commits, mismo correo que Deyller). Usada mediante git -c solo en cada commit, sin cambiar configuración global. Correcciones agrupadas en dos commits españoles en MAYÚSCULAS, sin push. Por instrucción final del usuario no se ejecutaron más pruebas.

## Bitácora cronológica

## Alcance y restricciones
- Sesiones actuales confirmadas por el usuario como pruebas autorizadas.
- Sin subagentes, ramas nuevas, push ni lectura de secretos. Solo dos cambios Supabase aplicados después de aprobación explícita individual.
- Conservar Gemini v8, inventario, pedidos, ventas externas, permisos, OSM/Flutter Map/ORS y clima actual.
- Skills leídas: Ponytail, Context Budget, Impeccable, UI UX Pro Max, Flutter Dart Code Review, Flutter Fix Layout Issues y Security Review. Contexto real: /status.

## Git inicial
- main f307652; git fetch origin y git merge --ff-only origin/main: ya actualizado.
- Cambios ajenos conservados: pubspec.lock, macos/Flutter/GeneratedPluginRegistrant.swift, android/build/ y docs/superpowers/ sin seguimiento. No incluirlos en commits.

## Dispositivos
- 105d60eb0506: Xiaomi 21061119AG, Android 13/API 33, productor.
- 40856178: Xiaomi 23028RA60L, Android 15/API 35, comprador.
- Ambos detectados por ADB y Flutter. Aplicación com.agro.app.proyecto_agro, versionName 1.0.0/versionCode 1; esto solo no demuestra igualdad binaria.
- Android 15 acepta control; Android 13 rechazó input tap con INJECT_EVENTS. Se pidió habilitar Depuración USB (ajustes de seguridad); último intento aún rechazado, no confundir con Depuración USB o Instalar vía USB.

## Cambios y verificación
- Comprador: no presentar una visita completada/omitida como próxima cuando todas terminaron; mostrar Sin visitas pendientes.
- Permitir refresco por arrastre aunque la lista esté vacía o sea corta.
- Un fallo de red/acceso no muestra simultáneamente el mensaje de lista vacía exitosa.
- Regresión agrupada: 89 pruebas aprobadas en sharing, visitas, ejecución, tracking, programación, clima, planificador, refinamientos y paneles.
- flutter analyze ejecutado con SDK local 3.50.1/Dart 3.14: 206 observaciones (mayoría deprecaciones Material del SDK nuevo). Pendiente separar advertencias del cambio; no afirmar análisis limpio.
- Compilación release única arm64 iniciada, sin dart-define de clima. Release conserva clima por parada deshabilitado por defecto.

## Pruebas físicas realizadas antes de instalar
- Comprador: mapa OSM visible; Recorridos compartidos y Solicitudes de visita abren y muestran listas vacías.
- Productor: sesión y rol visibles; control todavía bloqueado por ajuste del dispositivo. Ninguna escritura de recorrido/visita enviada todavía.
- Evidencias: C:/Users/deyll/.codex/visualizations/2026/12/16/01a280cc-6d67-7633-b305-606e91ba87dc/ (android13.png, android15.png, buyer_map.png, buyer_shared.png, buyer_requests.png).

## Próximos pasos
1. Recoger compilación, instalar misma APK con adb install -r en ambos, sin desinstalar. Comparar SHA256 de base.apk con APK compilada; preservar sesiones.
2. Reanudar control del productor cuando INJECT_EVENTS esté resuelto y confirmar registros de prueba antes de escribir.
3. Crear ruta identificada QA 20261216; cálculo/guardado, puntos frecuentes, programación, ejecución, compartir.
4. Comprador: solicitud, aceptar/rechazar/alternativa, incorporar; comprobar Realtime y FCM sin extraer tokens.
5. Revocar, caducidad, desconexión/recuperación restaurando red; clima según bloqueo actual. GPS movimiento requiere desplazamiento físico.
6. Documentar resultados reales, limitaciones y commits en español MAYÚSCULAS solo con archivos propios.

## Actualización de preparación
- APK release arm64 compilada una sola vez en 95,6 s: build/app/outputs/flutter-apk/app-release.apk, 28,2 MB.
- SHA256: 6D714023DF66501F5AD1268C451B2947A4D507943E127606A0E34B594DFA7F12.
- Análisis focalizado: únicamente 2 infos por import material.dart deprecado con Flutter 3.50.1; sin errores/advertencias en los archivos modificados.
- Seguridad ORS y send_push_retry_test.mjs aprobados con transporte simulado.
- Las cuatro pruebas *_sql_test.mjs no arrancaron: exigen argumento de ruta PGlite; no se encontró instalación en el proyecto ni en la ruta temporal probada. No se ejecutó SQL remoto.
- Android 13 mostró finalmente el interruptor de seguridad encendido, pero un toque aún fue rechazado. Tras adb reconnect dejó de aparecer; se pidió reconectar físicamente.
- Android 15 rechazó el primer adb install -r con INSTALL_FAILED_USER_RESTRICTED (confirmación de instalación USB); se pidió mantener desbloqueado y aceptar el reintento. No desinstalar ni recompilar.

## Instalación y primera prueba real
- Comprador instalado por reemplazo, conservando sesión.
- Productor rechazó reemplazo por firma distinta. El usuario autorizó expresamente desinstalar SOLO AGRO+ de ese equipo; se desinstaló, instaló la misma APK y el usuario inició sesión de prueba de nuevo.
- SHA256 de base.apk de AMBOS coincide exactamente con 6D714023DF66501F5AD1268C451B2947A4D507943E127606A0E34B594DFA7F12.
- Control ADB del productor finalmente operativo. Ruta 1 activa existente de prueba, 0/12 paradas y 15,8 km; programación del 17/12 08:00 visible. No confundir con registros creados por esta sesión.
- GPS real activado desde opciones: punto visible, distancia/estimación y aviso de desvío; no se simuló movimiento ni coordenadas.
- Comprador: Wi-Fi desactivado brevemente (datos móviles inicialmente 0); Realtime desconectado y pantalla sin ubicaciones; Wi-Fi restaurado automáticamente y consulta recuperada. Evidencias buyer_offline.png y buyer_recovered.png.
- Hallazgo visual físico: chips inactivos con texto blanco sobre verde claro. Regresión con AppTheme real reprodujo color no resuelto; corregido en JourneyDesign mediante WidgetStateColor (RawChip resuelve el color). Test renderizado pasa; total 4 casos de journey_design aprobados. Test de programación requirió volver a desplazar el chip a la vista tras seleccionar (ListView libera el hijo fuera de vista).
- Pendiente agrupar cualquier otro hallazgo antes de una única compilación correctiva y reemplazo en ambos (firmas ya compatibles).

## Flujo entre roles y error corregido con aprobación
- Autorizada únicamente la parada B de Ruta 1 bajo nombre QA%Mercado_QA_20261216 (el prefijo % procede de entrada ADB). Comprador la recibió sin refresco manual; no muestra origen, otras 11 paradas ni polilínea privada.
- Ubicación compartida autorizada aparte: marcador azul del productor visible y hora actualizada. Revocación posterior retiró el marcador y mostró Ubicación no compartida; privado volvió a verse en productor. Evidencias request_sent2.png y buyer_revoked_location.png.
- Solicitud QA_VISITA_20261216 creada desde comprador para hoy 17:56, 15 min. Recibida y aceptada desde productor; estado Aceptada sincronizado en comprador sin refresco manual.
- Primera incorporación al borrador parada 5 falló: La visita debe estar aceptada y conservar su ubicación. No se afirmó incorporación/cálculo exitosos.
- Diagnóstico remoto SOLO de esquema y fixture constante (sin leer datos de usuarios): funciones corresponden al código local; columnas float8; extra_float_digits=0 hace que JSON pierda precisión (~4e-15 en fixture). La validación exacta rechazaba la coordenada serializada.
- Script supabase/conciliacion/preservar_precision_incorporacion_visitas.sql preparado: SET extra_float_digits=3 solo para rec06_incorporar. Regresión PGlite con coordenadas de precisión alta reproduce el fallo y pasa tras aplicar script; valida que configuración externa permanece 0. RLS, transiciones, duplicados, reordenamiento, avisos y reversión siguen pasando.
- Usuario aprobó expresamente aplicar SOLO ese ajuste y repetir QA. Aplicado vía apply_migration con nombre preservar_precision_incorporacion_visitas. proconfig remoto confirmado: search_path vacío y extra_float_digits=3. No otros cambios remotos de esquema.
- PGlite 0.6.3 descargado del registro npm a C:/Users/deyll/AppData/Local/Temp/agro-recorridos-qa/package (npm no disponible). Sin dependencias del producto ni scripts de instalación. Suites SQL sharing, execution, schedule y visit_requests aprobadas con fixtures locales.
- Productor abrió creación independiente, seleccionó punto frecuente Casa y segunda parada de mapa QA_PARADA_B. Cálculo ORS iniciado; pendiente guardar, incorporar QA aceptada y repetir guardado.

## Validación final de APK y datos QA
- Segunda aprobación expresa recibida para trigger: conservar_coordenadas_visitas_al_guardar. Aplicado; permite exacto o representación PostgreSQL de 15 dígitos y SIEMPRE conserva el original. Rechazo de coordenadas alteradas y RLS siguen probados.
- Migraciones remotas confirmadas y copiadas con versiones reales (CLI no disponible): 20261216220439_preservar_precision_incorporacion_visitas y 20261216221007_conservar_coordenadas_visitas_al_guardar. Los scripts de propuesta se movieron a migrations; tests apuntan a esos archivos, sin copias redundantes.
- Incorporación QA al recorrido QA_RECORRIDO_20261216 comprobada físicamente: 3 paradas, 2,3 km, cálculo ORS y guardado exitoso. Texto Incorporada al recorrido guardado visible. Error previo reproducido, corregido y vuelto a probar.
- APK correctiva única compilada en 54,6 s; instalada por reemplazo en ambos (comprador requirió reintentar confirmación USB). Hash SHA256 de AMBAS base.apk y APK local: 3D1B1E4DB89680AAAD603579B4E08752A228CEB9F0250411552829BB3535F2CF.
- Contraste físico corregido: chips Guardados/Borradores/Programaciones legibles. Evidencia chips_corrected.png.
- Regresión final: 93 tests Flutter aprobados. Análisis focalizado: solo 4 infos Material deprecado del SDK local; sin errores/advertencias de los archivos modificados.
- Programación semanal QA: lunes/viernes 08:00, próxima salida vista previa 18/12. Se mostró advertencia de conflicto con Ruta 1 y se confirmó Guardar igualmente; pendiente verificar tarjeta de programación y suspender la prueba al cerrar para no dejar recurrencia QA activa.
- Android tenía POST_NOTIFICATIONS=false en ambos. Se habilitó TEMPORALMENTE desde ajustes nativos solo para pruebas; restaurar ambos a false al finalizar.
- Segunda solicitud QA_ALTERNATIVA_20261216 enviada con productor en segundo plano. dumpsys notification filtrado SOLO a com.agro.app.proyecto_agro confirmó NotificationRecord con tag visit_request, canal fcm_fallback_notification_channel. No se extrajeron tokens. FCM comprador→productor recibido realmente.

## Casos de cierre en curso
- Horario alternativo QA enviado por productor para 17/12 18:14; comprador mostró Horario alternativo y Te han propuesto este horario. Comprador confirmó Rechazar.
- FCM comprador→productor confirmado por NotificationRecord nativo y aviso foreground AGRO+. Respuesta productor→comprador: proveedor aceptó envío (consulta remota SOLO contadores de entregas del evento QA; versión 2: 1 intento/1 aceptado), pero no se observó NotificationRecord en comprador. No afirmar recepción visible en ambos sentidos.
- Ruta 1 de prueba anterior cancelada desde confirmación nativa del módulo para permitir ejecución QA. Snapshot/historial conservados. Comprador mostró Cancelado, sin ubicación ni botón Solicitar; punto comercial autorizado sigue visible hasta revocar autorización explícitamente (pendiente limpieza).
- QA_RECORRIDO_20261216 iniciado desde Ver recorrido → Iniciar recorrido; 0/3 y geometría recuperados. Llegadas/salidas se registran MANUALMENTE para QA, sin movimiento físico real ni GPS simulado. Pendiente comprobar 3/3 y Finalizar.
- Pendientes antes de cerrar: finalizar ejecución QA, revocar autorización comercial de Ruta 1 desde su historial, verificar/suspender programación semanal QA, restaurar POST_NOTIFICATIONS=false en ambos, documentar limitaciones y hacer commits propios en español MAYÚSCULAS, sin push.
