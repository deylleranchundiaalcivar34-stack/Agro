# FASE-07.5.3.D.6 · Cierre de la validación local

19 de diciembre de 2026 · Agro · feature/products-crud · HEAD d6019a41919ffee36e8db7706a193f69ba5991c0

**Dictamen favorable para cerrar FASE-07.5.3 en local.** Los entregables A–D están presentes y los resultados finales cumplen los criterios locales. El despliegue y la activación quedan pendientes de autorización. FASE-07.5.4 no se inició.

D.6 consolidó informes y verificó archivos, Git, hashes y valores iniciales. No repitió suites, inició servicios ni consultó Supabase. El árbol de trabajo tenía 34 archivos modificados y 149 entradas sin seguimiento antes del cierre. Las tres migraciones figuran como `??`. HEAD por sí solo no reproduce la versión validada.

## Evidencia y entregables

| Grupo | Evidencia comprobada en agents/ | Resultado previo |
|---|---|---|
| A · FASE-07.3 | [Formalización](fase0753_a_formalizacion.md) y [suite A](pruebas_fase0753_a_local.cjs) | D.2 manual 5/5. Motor histórico, periodos independientes 120/60 y reservas |
| B · ORG-03 | [Formalización](fase0753_b_formalizacion.md) y [suite B](pruebas_fase0753_b_local.cjs) | D.3 3/3. Conciliación, privacidad, ofertas y protección comercial |
| C · ORG-04 | [Formalización](fase0753_c_formalizacion.md) y [suite C](pruebas_fase0753_c_local.cjs) | D.4 5/5. Historial, ciclos, salas mixtas y permisos |
| D.1–D.4 | [Entorno](fase0753_d1_entorno_validacion.md), [auxiliar](ejecutar_validacion_pg17_local.ps1), [estado](ESTADO_ACTUAL.md) y [relevo](HANDOFF.md) | 13/13 grupos individuales. El total corresponde a A+B+C |
| D.5.A | [Informe PostgreSQL 17](fase0753_d5a_regresion_postgresql.md) y [suite conjunta](pruebas_fase0753_d5a_local.cjs) | 11/11 suites históricas en sus esquemas y 5/5 grupos tras instalar A→B→C en una base. Controles 4/4 |
| D.5.B y B.1 | [Regresión](fase0753_d5b_regresion_flutter.md), [corrección](fase0753_d5b1_compatibilidad_controles.md), [pruebas de controles](../test/fase0753_d5b_server_controls_test.dart), fase074_agricultural_types y organico05_grupo_a..d en test/ | Flutter 3.47.6, Dart 3.13.5. Análisis limpio, 65/65 dirigidas, 581 aprobadas, 2 omisiones previas PED-01 y 0 fallidas. Flags 4/4 |

Las dirigidas forman parte de la suite completa. Las matrices independientes cubrieron 00, 10, 01 y 11 en orden tipos/ofertas. No se ensayaron 16 cruces reales. Los dos fallos iniciales de Flutter se resolvieron distinguiendo SQLSTATE 55000 por DETAIL y conservando claves ante resultados inciertos. Los informes de cada etapa conservan los intentos previos.

## Integridad y configuración inicial

SHA-256 recalculados en supabase/migrations y cotejados con D.5.A y D.5.B.

| Orden | Archivo | SHA-256 |
|---|---|---|
| A | 20261219000001_fase073_tipos_agricolas_relojes.sql | `48531F4BADD678C03ABA4992860E5A899F8B51FED3E38EE4AD444CCA394B4D8F` |
| B | 20261219000002_org03_ofertas_aprovechamiento_organico.sql | `B31CAE7DC7F642BD2BDD35F42C63C0BB0A00870924B911CC8576158953F289B7` |
| C | 20261219000003_org04_chat_consultas_organicas.sql | `93522F6ABAFE0B3351ACF55B0688654895F1C7194AB5432C2D09C164BE4CD799` |

- A, líneas 68–74 y 896, y B, líneas 58–64 y 487, definen DEFAULT false, insertan false y verifican la instalación pasiva de private.fase073_control y private.org03_control. C usa el control de B para nuevas consultas y aceptaciones. Las salas aceptadas mantienen el acceso permitido.
- En lib/features/products/data/models, phase_proposal.dart:10–12 y organic_offer.dart:6–8 usan bool.fromEnvironment sin valor alternativo. AGRO_AGRICULTURAL_TYPES_ENABLED y AGRO_ORGANIC_OFFERS_ENABLED son false sin definición explícita. Esto no acredita los valores de una APK distribuida ni de un servidor remoto.

## Lista previa al despliegue y criterios de parada

Todas las casillas quedan pendientes para una etapa autorizada. Usar el [plan de migraciones](fase0752_e_plan_migraciones.md) y detener la instalación ante cualquier discrepancia sin resolver.

- [ ] **Coordinación.** Acordar con el equipo ventana, responsables de instalación, verificación y recuperación, aviso a usuarios y criterio de suspensión. Evitar cambios simultáneos, horas de alta escritura y solapamiento con el evaluador.
- [ ] **Respaldo recuperable.** Conservar un paquete revisado de los archivos locales incluidos los no rastreados, sin secretos, y comprobar su extracción y hashes. Confirmar copia recuperable de datos y esquema remoto, definiciones previas, ACL, políticas, trabajos y configuración. Registrar punto de restauración, responsable y evidencia de recuperación ensayada en aislamiento.
- [ ] **Versiones y cambios remotos.** Repetir bajo autorización la inspección de solo lectura y contrastar con resultados_fase0752.csv y resultados_fase0752_d.csv. Verificar que 20261219000001, 20261219000002 y 20261219000003 estén libres en el historial remoto y en el trabajo del equipo. Revisar orden, extensiones, tablas, firmas, propietarios, RLS, triggers, controles comerciales, Cron y versión real de send-push. Ante colisión o deriva, detenerse y reconciliar antes de aplicar.
- [ ] **Línea base comercial.** Tomar capturas comparables de saldos por producto y unidad, último movimiento, reservas abiertas, pedidos y detalles, ventas, negociaciones, propuestas y controles. Distinguir escrituras legítimas concurrentes. Registrar lotes orgánicos históricos, solicitudes, lecturas y avisos sin copiar datos personales. No inferir saldo físico de un histórico sin conciliar.
- [ ] **Instalación pasiva.** Aprobar el mecanismo de registro de versiones y aplicar solo A, luego B y luego C, con sus transacciones individuales y límites de 8 s para bloqueos y 30 s por sentencia. Verificar cada confirmación, versión, seguridad y controles apagados antes de continuar. Sin sincronización masiva ni reparación del historial.
- [ ] **Verificación posterior.** Reconciliar la línea base, comprobar el motor anterior y los contratos comerciales, ausencia de ofertas activadas por el alta inicial y permisos reales por rol. Detenerse ante pérdida de reservas, movimientos inexplicados, exposición de datos, fallos de acceso o duplicados.
- [ ] **Recuperación.** Un fallo revierte la transacción en curso, no los pasos ya confirmados. Detener la secuencia, comprobar el estado real antes de reintentar y conservar registros. Si hay incidente tras activar, apagar solo el módulo afectado bajo autorización. Preservar recibos, ciclos, mensajes y movimientos. Evaluar corrección versionada o restauración coordinada con conciliación de escrituras posteriores. No borrar históricos ni reaplicar a ciegas.
- [ ] **Activación independiente.** Obtener aprobación separada por módulo. Validar con el cliente anterior y ambos controles apagados, luego un módulo por vez con cliente piloto y flag correspondiente. Probar desactivación y reactivación antes de combinar. Mantener los controles comerciales independientes. No ampliar la distribución si falla una verificación real.

## Evidencia real pendiente

- **Android y APK anteriores.** Seguir las matrices de [tipos](fase074_pruebas_android.md) y [orgánico](organico05_pruebas_android.md) en dispositivos físicos. Verificar JWT de comprador, productor, administrador en modo productor, tercero y anónimo, privacidad, reconexión, reintentos, mensajería aceptada y salas mixtas. Contrastar permisos de sala y contexto cuando diverjan. En APK anteriores comprobar publicaciones, compra, reservas y chat sin las RPC nuevas. La compatibilidad SQL local no prueba esos binarios.
- **Cron.** Confirmar horarios reales, tarea única y ejecuciones exitosas del evaluador cada seis horas y del despacho cada dos minutos. Comparar antes y después, sin crear trabajos duplicados. Validar ausencia de solapamientos, propuestas repetidas y mutaciones automáticas de stock o fase.
- **FCM.** Con autorización y cuentas de prueba verificar extremo a extremo cola, función desplegada, recepción en primer plano, segundo plano y app cerrada, apertura del destino correcto, lectura y deduplicación. Las simulaciones locales no certifican entrega real.

Este cierre no incluye ORG-07 ni autoriza despliegue.
