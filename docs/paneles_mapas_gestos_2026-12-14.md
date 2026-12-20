# Paneles de Mapas y Recorridos

- AgroMapPanel: cabecera sin InkWell ni acción de toque; material sin elevación, sombra ni tinte. Barra de 32 × 4 centrada. Los botones reales no se modifican.
- Arrastre con ajuste a minimizado, intermedio y máximo del 50%; un gesto rápido respeta su dirección. El contenido utiliza el ScrollController del DraggableScrollableSheet y desplaza internamente al alcanzar el máximo.
- Accesibilidad: acciones Aumentar/Disminuir y acciones personalizadas Expandir/Contraer; teclado con flechas arriba/abajo. Respeta movimiento reducido.
- Paneles modales del mapa, selección de paradas y acciones de Recorridos conservan arrastre y grip nativos, sin elevación. El grip nativo no usa respuesta táctil de botón; sus acciones de semántica siguen disponibles.
- Pruebas: 23 casos focalizados de paneles, mapa, filtros y refinamiento aprobados; dos casos del panel repetidos tras añadir comprobación de botón real y scroll interno, también aprobados. Análisis de cinco archivos limpio con Flutter 3.47.7.
- Punto de recuperación: compilación profile agrupada en curso. Pendiente instalar por reemplazo y verificar en Xiaomi 40856178, sin desinstalar ni modificar Supabase. No hubo push.

Avance: compilación profile terminada (46,9 s), instalación por reemplazo completada al segundo intento de la misma APK tras rechazo USB, sin desinstalar. El teléfono entró en Dozing/bloqueo; se solicitó al usuario desbloquearlo. No se inspeccionaron notificaciones ni se intentó eludir el bloqueo. Comprobación gestual física pendiente hasta recuperar AGRO+ visible.

Tras desbloqueo: en el mapa principal, tocar el indicador conservó exactamente sus límites `[405,1637][675,1769]`. Arrastre lento expandió hasta `[405,1213][675,1345]` (máximo). Un gesto rápido inicial produjo una dirección final incorrecta; se corrigió el cálculo usando coordenadas globales y desplazamiento desde el inicio en lugar de deltas locales/velocidad final de una superficie móvil. La prueba de fling y el análisis pasaron. Se realiza una segunda compilación justificada para validar esa corrección; no se da por comprobada todavía en dispositivo.

Verificación final de la segunda versión en Xiaomi: gesto rápido arriba → expandido `[405,1213][675,1345]`; rápido abajo → minimizado `[405,2045][675,2177]`; arrastre lento arriba → intermedio `[405,1637][675,1769]`. El fallo de dirección quedó corregido. Evidencia final: `agro_panel_gestos_final.png` en el directorio de visualizaciones de esta conversación. La comprobación física fue sobre el mapa del productor; comprador y planificador utilizan el mismo componente y sus pruebas focalizadas pasaron. TalkBack no se activó físicamente; las acciones semánticas y teclado se comprobaron mediante pruebas automatizadas. Sin Supabase ni push.
