# Integración y fases: verificación del 21-12-2026

- Integradas las capacidades agrícolas, orgánicas, administración y avisos de Mirian con publicación 10A–10E, visión/descripción Gemini, COMP-01 versionado, chat compacto, respuestas rápidas y navegación existente. Jhonatan aporta exclusiones privadas de entrenamiento y actualización de dependencia.
- El alta y la clasificación son operaciones separadas del contrato existente: se conserva el ID creado y se reintenta la clasificación sin volver a publicar. Corregir identidad limpia el tipo seleccionado.
- Supabase se consultó únicamente en lectura. No se aplicaron migraciones ni se activó PED-01. La migración atómica antigua continúa pendiente y exige revisión coordinada; no ejecutar un despliegue SQL masivo.

## Automatización comprobada

- Evaluación de servidor activa cada seis horas: `0 5,11,17,23 * * *` UTC (00, 06, 12 y 18 h de Ecuador). No depende de abrir la app. Última evaluación observada: 13 productos, completada, sin propuestas nuevas.
- Motor FASE073 habilitado. Las migraciones de cosecha pública, compatibilidad COMP-01 y entregas orgánicas ya constan en el historial remoto, aunque algunos informes anteriores las describen como pendientes.
- Es automatización de evaluación y propuestas, no de todas las transiciones. El productor debe aceptar con confirmación explícita; el servidor revalida fase, cantidades, unidad, precio, cosecha y bloqueos/reservas.
- Preventa: la fecha estimada vencida permite pedir confirmación de cosecha; no garantiza disponibilidad ni cambia de fase sola. El formulario y contrato actuales permiten fecha estimada opcional; volverla obligatoria requiere una decisión funcional, no se cambió en esta integración.
- Directa y alternativos: periodos comerciales configurables, con prioridad publicación → tipo → categoría. El reloj usa el ingreso efectivo a la fase; exige historial válido y cosecha confirmada cuando corresponda. No son plazos de inocuidad.
- La fase final implementada se denomina «Aprovechamiento orgánico», no «Compostaje». Compostaje es un posible aprovechamiento; no se implementó una transición adicional automática ni una declaración de aptitud humana/animal.
- Avisos vinculados a propuestas, resolución y reactivación; despacho de servidor activo cada dos minutos. No se verificó entrega FCM física ni una alerta anticipada universal antes de cada vencimiento.
- Flutter mantiene las capacidades ampliadas bajo sus banderas existentes. Instalación remota y disponibilidad de interfaz son estados diferentes.

## Gemini y límites

No se modificó Gemini. Las recomendaciones existentes de aprovechamiento no constituyen un modelo predictivo ni autorización sanitaria. Sugerir periodos o destinos con Gemini requerirá un flujo consultivo revisado: datos verificables, sin decidir fases y sin afirmar aptitud alimentaria.

Análisis y pruebas focalizadas cubren publicación, reconocimiento/descripción, clasificación y recuperación, catálogo orgánico, acuerdos/versiones, permisos, inventario, pedidos, notificaciones y regresión FCM. No se compiló ni instaló APK; no hubo operaciones comerciales reales.
