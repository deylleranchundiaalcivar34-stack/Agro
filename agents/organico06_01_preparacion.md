# ORG-06.1 · Inspección previa y preparación del ensayo Android

20/12/2026 · Agro · feature/products-crud · d6019a41919ffee36e8db7706a193f69ba5991c0

**Actualización ORG-06.2 · No activar.** La inspección remota reportó 10/11, con alerta solo en el registro de migraciones. Hay 68 versiones según la responsable. [Revisión de COMP-01](organico06_02_compatibilidad_comp01.md). Sigue pendiente verificar las 67 previas y recuperar el SQL de 20261220045051. La base de 67 se mantiene como referencia de los scripts, sin autorizar su sustitución. Bloque A pendiente. [FASE-07.6](fase076_pruebas_android.md) conserva su aprobación principal y sus secundarias pendientes.

## Qué se reutiliza

- [ORG-03](organico03_ofertas.md) y [formalización B](fase0753_b_formalizacion.md). La migración 20261219000002 separa la oferta del estado de venta, exige titular y disponibilidad, protege las tablas privadas y limita la proyección pública. El histórico de 5 lb sigue privado y sin conciliación.
- [ORG-04](organico04_chat.md) y [formalización C](fase0753_c_formalizacion.md). La migración 20261219000003 protege inserción y aceptación, distingue ciclos, mantiene consultas aceptadas y restringe private.neg01_contexto al contexto comercial. No reinstalar las migraciones. Los postchecks históricos que exigían FASE073 apagado ya no describen el estado actual.
- [ORG-05 A–D](organico05_matriz_trazabilidad.md), [matriz Android original](organico05_pruebas_android.md) y [D.5.B.1](fase0753_d5b1_compatibilidad_controles.md). Se reutilizan gestión, catálogo, chat y compatibilidad. El escenario A03 original sin RPC queda sustituido aquí por el rechazo específico del módulo instalado. La prueba simulada de chat aceptado no sustituye el ensayo físico. No se cambiaron flags ni código funcional.

## Paso actual · Recuperar el registro de la versión 68

Desde Agro, copiar solo la [consulta ORG-06.2](organico06_02_recuperar_comp01.sql) y exportar el resultado completo para revisión. No ejecutar el archivo de activación.

```powershell
Get-Content -LiteralPath '.\agents\organico06_02_recuperar_comp01.sql' -Raw -Encoding UTF8 | Set-Clipboard
```

## Inspección ORG-06.1 · Referencia anterior, no repetir hasta resolver la alerta

Desde Agro, copiar **solo** la [inspección previa](organico06_01_inspeccion.sql). Revisarla y ejecutarla manualmente en el SQL Editor del proyecto correcto con visibilidad de private, catálogos y Cron. Conservar el resultado completo con hora y sin datos privados.

```powershell
Get-Content -LiteralPath '.\agents\organico06_01_inspeccion.sql' -Raw -Encoding UTF8 | Set-Clipboard
```

Exigir `00_RESUMEN_GLOBAL = OK_PREVIA`, once controles OK y cero alertas. Si falta visibilidad, cambia la huella o aparece una excepción, detenerse. No interpretar una consulta fallida o una ausencia de datos como aprobación.

| Grupo | Evidencia requerida |
|---|---|
| 01–02 | 67 migraciones, 64 previas intactas por versión y nombre, tres registros esperados, FASE073=true, ORG03=false, inventario, ventas externas y confirmación activos, dos tareas activas y evaluador sin fallos consecutivos |
| 03–05 | Cinco RPC de gestión/listado y dos de chat con permisos de authenticated, sin acceso de anon, PUBLIC ni service_role. Cuatro tablas privadas con RLS y sin privilegios directos de las cuentas de aplicación. Funciones internas protegidas |
| 06–08 | Triggers de aislamiento y auditoría, visibilidad comercial falsa, sin reservas abiertas en orgánicos, seis campos públicos, RLS de solicitudes, vista security_invoker, índices por contexto y filtro comercial de negociación |
| 09–11 | Cero vínculos comerciales orgánicos, histórico 5 lb sin conciliar ni ofrecer, sin activas, consultas ni recibos previos. Guardar huella_stock para comparar en la misma ventana |

Una consulta de catálogo con permisos elevados no simula JWT reales. La inspección revisa metadatos y estado. La autorización efectiva se comprueba con las cuentas Android. La ausencia inicial de consultas únicamente acredita la línea base.

## Bloque A · ORG03=false

Todos los casos están **pendientes**. Registrar por caso fecha, rol, versión y hash de APK, flags, resultado y captura redactada. Usar el piloto FASE-07.6 con tipos, automatización, inventario, ventas y pedidos activos y flag orgánico apagado. Para A03–A05 se necesita posteriormente un piloto separado autorizado con el flag de cliente orgánico encendido y el servidor aún apagado. No se compiló ni instaló en esta etapa.

| Caso | Cuenta y acción de lectura | Resultado que permite aprobar |
|---|---|---|
| A01 | Titular, APK vigente. Mis publicaciones → orgánico → detalle | Conserva el lote, recomendaciones e historial. No aparecen acciones de oferta o venta. No conciliar |
| A02 | Comprador y segundo productor, APK vigente. Comprar, búsqueda, chat y pedidos existentes | Sin pestaña orgánica ni orgánicos en ventas. Historial y contexto comercial intactos. No enviar ni confirmar |
| A03 | Piloto orgánico, comprador y segundo productor. Comprar → Aprovechamiento orgánico | La RPC de listado rechaza con 55000 y ORG03_DESHABILITADA. Aviso comprensible, sin sustitución comercial. PGRST202 o 42883 indica incidencia |
| A04 | Piloto orgánico, titular y administrador en modo productor. Consultar disponibilidad sin pulsar acciones | Indisponibilidad controlada para titular. Administrador de solo lectura. Sin publicación, conciliación ni reintentos automáticos |
| A05 | Revisar Papa, Cebada y reglas sin editar. Volver al chat y reiniciar la app | Papa mantiene 2 kg libres y 1 reservado, Cebada y regla histórica sin cambios atribuibles al ensayo. Sin pedidos ni movimientos nuevos por navegación |

Repetir la inspección al cerrar A. Comparar ambas capturas. Omitir con motivo cualquier caso sin cuenta, APK o lote y mantenerlo pendiente. Evitar acciones comerciales incluso para probar bloqueos sobre productos reales.

## Lotes y cuentas para una ventana posterior autorizada

No crear ni modificar lotes ahora. Proteger Papa, Cebada, Maíz y Uvas Patateñas. No usar el histórico de 5 lb ni corregir su saldo. Registrar UUID de cada ensayo en evidencia restringida, nunca en el informe público.

| Alias | Requisitos para preparar la prueba |
|---|---|
| O1 | Productor T1, lote orgánico dedicado de 2 kg con destino orgánico acreditado, privado, foto y zona pública. Sin pedidos, reservas, ventas, negociaciones ni consultas previas |
| O2 | Otro productor T2, lote dedicado de 3 unidades en iguales condiciones. Probar exclusión del propio, cantidades enteras y visibilidad cruzada |
| O3 | Opcional, histórico sintético autorizado, privado y sin libro. Solo para conciliación con autorización específica. Si no existe, dejar B02 pendiente |
| C1 | Contexto comercial anterior entre T1 y comprador C, de otro producto, para sala mixta. No crear un pedido para preparar el ensayo |

## Puerta de activación y recuperación

La activación es global para las cuentas elegibles, aunque solo se distribuya una APK piloto. Existe una excepción previa sin pg_dump recuperable. Confirmar expresamente con la responsable su alcance para ORG-06, coordinación, ventana sin otras escrituras y operador de pausa. Si no se acepta el riesgo o falta alguna evidencia, no activar.

1. **Solo con nueva autorización**, previa limpia, A aprobado y lotes autorizados, revisar [02 activar](organico06_02_activar.sql). En una copia sustituir únicamente el literal PENDIENTE por ACTIVAR_SOLO_ORG03. La transacción vuelve a comprobar la línea base, bloquea el control y exige cambio auditado. No reutilizar para reactivar tras ensayos con historial.
2. Antes de publicar o consultar, ejecutar [03 verificación inmediata](organico06_03_verificar.sql) y exigir OK_ACTIVACION con doce controles, auditoría y huella_stock igual. Si falla, detener el ensayo y coordinar la pausa. No usar 01 o 03 tras crear consultas, pues exigen un primer arranque vacío.
3. **Pausa autorizada** mediante [04 revertir](organico06_04_revertir.sql) con PAUSAR_SOLO_ORG03 en una copia. No ejecutar scripts que apaguen FASE073. Verificar [06 comprobar pausa](organico06_06_verificar_pausa.sql) con OK_PAUSA y revisar cualquier oferta guardada. La pausa bloquea nuevas consultas y aceptaciones, pero no elimina ofertas, conciliaciones, recibos o chats. Una futura reactivación podría volver a exponer ofertas. Revisarlas antes de cualquier reapertura.
4. Ante timeout o resultado incierto, comprobar el control y la auditoría antes de reintentar. Si una transacción queda abortada, cerrarla con ROLLBACK. Ninguna pausa sustituye la recuperación de datos.

## Bloque B · Pendiente de autorización y postcheck

- **T1 y T2.** Consultar saldo acreditado, ofrecer y retirar solo O1/O2, verificar exclusión del propio y permanencia en Mis publicaciones. Nunca publicar en ventas. Probar retiro con consulta pendiente y nueva oferta en ciclo distinto.
- **C y T2.** Comprobar visibilidad ajena, nombre, fotografía, cantidad, unidad y zona aproximada. Sin precio, dirección ni coordenadas. Enviar una consulta de 1 kg sobre O1, repetir ante incertidumbre sin duplicarla. Documentar aceptación de C, rechazo de T2, mensajes, lectura, aviso y navegación. Probar sala mixta con C1. Sin negociar, comprar, confirmar pedidos ni entregar desde contexto orgánico.
- **Después de una pausa autorizada.** Mantener historial y mensajería aceptada cuando la sala y agro_contexto_consulta permitan escribir. Comprobar bloqueo de nuevas consultas y de aceptar pendientes. Si los permisos difieren, detenerse y registrar la divergencia. No ejecutar ORG-07.

### Prueba de que la consulta no compromete stock

Usar [05 aislamiento por lote](organico06_05_aislamiento.sql) en copias, una por lote. Sustituir NULL::uuid por el UUID de ensayo entre comillas con conversión a uuid. Antes de ofrecer, exigir BASE_CAPTURADA y guardar la huella. Tras ofrecer y antes de enviar, comparar manualmente saldo y huella. Sin consultas aún, SIN_CONSULTAS_NO_APROBADO es esperado y no acredita el caso.

Tras enviar, aceptar, rechazar, retirar y reabrir, repetir con el mismo UUID y la huella inicial entre comillas en lugar de NULL::text. Exigir OK_SIN_EFECTO_COMERCIAL, conteos de consultas y aceptaciones acordes a cada acción, libro y saldo idénticos y cero vínculos, detalles, reservas o ventas del lote. Asociar por solicitud → negociación → pedido → reserva y comprobar también el producto completo. No atribuir pedidos anteriores de la sala a la consulta orgánica. Si cambia una huella o aparece un vínculo, detenerse y conservar evidencia. El resultado real queda pendiente hasta disponer de consultas de ensayo.
