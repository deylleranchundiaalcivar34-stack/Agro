# Descripción de productos

Según las pruebas reales comunicadas, `public.productos.descripcion` ya existe en Supabase como text nullable, con límite de 500, restricción validada y permisos efectivos SELECT, INSERT y UPDATE para authenticated; UPDATE fue concedido manualmente. No se ha ejecutado SQL remoto en esta tarea ni modificado RLS.

La migración local `20261124235959_product_description.sql` verifica la columna y la restricción existente, agrega lo que falte y registra GRANT UPDATE. Es anterior a la propuesta administrativa `20261125000001`; no se renombró ninguna migración previa. Como la migración de usuarios con versión posterior ya se aplicó manualmente, revisar el historial real y el procedimiento de reparación/reconciliación del gestor antes de intentar aplicarla: el orden de archivos no demuestra el historial remoto. La verificación de la expresión de la restricción es conservadora y puede rechazar una definición equivalente no prevista; inspeccionarla si ocurre. La migración no se ha probado en una base real.

Los formularios de Preventa y Venta directa y el formulario de edición completa aceptan texto opcional de hasta 500 caracteres. Texto vacío se guarda como NULL; la edición de solo cantidad no lo modifica. El repositorio valida la longitud y confirma el valor devuelto al guardar; si no se confirma tras crear, informa guardado parcial para evitar duplicar. El modelo de lectura conserva el texto en las copias de visibilidad, cantidad y fases. La sección se oculta sin texto y las recomendaciones orgánicas siguen independientes.

La propuesta de RPC administrativa lee `p.descripcion` explícitamente. Su migración sigue pendiente de rediseño de seguridad de mínimo privilegio; no debe instalarse en su estado actual por exigir BYPASSRLS. El futuro `agro_admin_read_executor` necesitará SELECT sobre esa columna, junto con permisos y políticas mínimos revisados.

Pendiente probar en teléfono con productor propietario y cuentas autorizadas: ambas fases iniciales, textos con tildes, edición, eliminación, pantallas pequeñas y texto ampliado, detalle para roles autorizados y conservación tras cada transición. Las pruebas locales simuladas no demuestran RLS ni comportamiento remoto.

## Resultados locales

`flutter analyze --no-pub` terminó sin incidencias. La suite completa `flutter test --no-pub --reporter expanded` aprobó 252 pruebas después de actualizar una prueba que dependía de los índices de los campos. La prueba adicional del detalle administrativo aprobó por separado. Las pruebas usan respuestas simuladas; la migración y la escritura real no se ejecutaron en Supabase durante esta tarea.

Actualización posterior: la propuesta administrativa ya fue rediseñada localmente con `agro_admin_read_executor` sin BYPASSRLS; consultar el informe de etapa 03. La migración sigue pendiente de revisión y pruebas reales antes de instalarla.
