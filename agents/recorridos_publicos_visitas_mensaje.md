# Recorridos públicos y solicitudes: mejora focalizada sobre 287fe6e

Se mantienen los servicios, mapas, navegación raíz, fade de 240 ms y movimiento
reducido existentes. La imagen adjunta se usó como referencia de jerarquía visual;
no se dibujó un trayecto ficticio ni se añadieron datos a las paradas publicadas.

## Presentación y gestión

- Perfil: acción «Ver recorrido» visible sin añadir otro botón o pantalla.
- Detalle público: título del recorrido, productor/estado, aviso discreto de
  trayecto no compartido y paradas ordenadas con sus fechas/horarios autorizados.
  Se eliminó información repetida del panel. Sigue sin mostrar GPS ni geometría
  privada; las horas de las paradas no se presentan como inicio/fin del recorrido.
- Productor: tarjetas compactas de recorridos y solicitudes. Se conserva creación,
  edición, programación, aceptación/rechazo/alternativa de visitas, inicio y cierre.
  La pausa existente es «Pausar GPS»; no se inventó otro estado de ejecución.
  Se aclara que compartir paradas no comparte ubicación. El consentimiento de
  ubicación existente no se cambia ni se activa automáticamente.

## Mensaje revisado junto a la solicitud

El formulario prepara un mensaje editable usando el nombre público de la cuenta y
solo la parada/horario compartidos disponibles. Omite los datos faltantes y no
llama a Gemini. Una respuesta tardía de nombre no sobrescribe ediciones del usuario.
La parada mencionada es referencia del anuncio: el mapa y horario del formulario
siguen definiendo la solicitud estructurada mediante el mecanismo existente.

«Enviar solicitud» abre una revisión desplazable y requiere «Confirmar solicitud».
Cancelar conserva el borrador en el formulario. Se evita el doble cierre del
diálogo y el envío tras un cambio de cuenta. Nunca se envía un mensaje de chat.

El servidor declara soporte mediante `rec06_capacidades`. Si no lo declara o falla
la consulta, la pantalla explica que el mensaje es un borrador local no adjunto;
la confirmación vuelve a indicar que solo se enviará la solicitud estructurada.
Ese borrador permanece únicamente en el formulario mientras está abierto.
No hay degradación automática a otra operación después de un fallo de envío.

## SQL pendiente, exclusivamente local

La migración `20261222000005_mensaje_opcional_solicitud_visita.sql` añade el campo
opcional `mensaje` a la MISMA solicitud y la RPC `rec06_crear_con_mensaje` que
delega permisos/disponibilidad y validaciones a `rec06_crear`. Usa el mismo UUID y
bloqueo transaccional; un reintento conserva el mensaje y evento originales, y
no puede cambiarlos silenciosamente. El adjunto no es otra transición: no genera
otra notificación. El mensaje se lee mediante `rec06_listar` y la RLS de
participantes existente; no se incluye en Broadcast ni notificaciones push.
El productor lo consulta dentro de su solicitud actual, en «Mensaje del comprador».

Se conserva el contrato antiguo y no se habilita la función en el cliente por una
bandera local. Revocar el acceso a `rec06_crear` también bloquea la capacidad y el
nuevo envío: la extensión no elude la reversión existente del módulo de visitas.
La migración de identidad/horarios `20261222000004` de 287fe6e también sigue
pendiente. No se consultó ni modificó Supabase remoto ni se supone desplegado
ninguno de estos contratos.

## Validación y pendientes

- 134 pruebas Flutter aprobadas en 15 suites: flujos comprador/productor,
  conservación de estado, datos autorizados, revocación, formularios, confirmación,
  roles, GPS, navegación y accesibilidad. Incluye teclado y texto ampliado; se
  corrigió un desbordamiento detectado por la prueba de la nueva confirmación.
- Dos suites SQL aprobadas con PostgreSQL embebido PGlite ya instalado:
  compatibilidad, permisos, privacidad, mensaje inmutable, idempotencia,
  notificaciones sin duplicados y reversión conservando datos.
- `flutter analyze --no-pub`: sin errores ni advertencias. Diff sin errores de espacios.
- No se compiló APK, instaló, desplegó, activó PED-01 ni hizo push.

Pendiente: revisión física en Android de transiciones, paneles, teclado y regreso.
Después del despliegue autorizado, verificar con cuentas reales la publicación
del recorrido y la recepción del mensaje adjunto. Hasta entonces, no se presenta
como verificado contra producción.
