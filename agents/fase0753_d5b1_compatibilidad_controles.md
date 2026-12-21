# FASE-07.5.3.D.5.B.1 · Compatibilidad Flutter con controles del servidor

19 de diciembre de 2026 · Agro · feature/products-crud · d6019a41919ffee36e8db7706a193f69ba5991c0

## Resultado local

**D.5.B.1 aprobada localmente.** Los dos rechazos por desactivación se distinguen de conflictos y fallos inciertos.

| Ejecución final | Aprobadas | Omitidas | Fallidas | Código |
|---|---:|---:|---:|---:|
| flutter analyze --no-pub | Sin incidencias | — | — | 0 |
| Dirigidas, nueve archivos | 65 | 0 | 0 | 0 |
| flutter test --no-pub --no-test-assets | 581 | 2 | 0 | 0 |

Las 576 anteriores se mantienen. Se recuperan las dos pruebas de D.5.B y se agregan tres casos, uno de aislamiento de errores y dos de claves, para ofertas y consultas. Las dos omisiones previas de PED-01 corresponden a configuraciones explícitas ausentes. Las dirigidas están incluidas en la suite completa.

Registros finales bajo `%TEMP%\agro_d5b1_final_1912` en codes.log, analyze.log, target.log y full.log. La primera ronda en `%TEMP%\agro_d5b1_1912` registró 63 aprobadas y dos fallos en las nuevas simulaciones HTTP. Faltaba asociar request a la respuesta simulada. PostgREST 2.9.1 consulta response.request!.method antes de decodificar el error. Se corrigió la simulación sin relajar aserciones. La suite intermedia llegó a 581/2/0. Se repitió la validación sobre la versión final.

## Contratos y cambios

- En las migraciones 20261219000001:192–194 y 20261219000002:146–152, PostgreSQL distingue los módulos mediante DETAIL. El cliente PostgREST lo recibe en details. lib/core/network/module_controls.dart exige la combinación exacta de code 55000 y el identificador. No busca texto en message.
- FASE073_DESHABILITADA se reconoce en phase_viewmodel.dart. La interfaz aprovecha el estado existente de indisponibilidad y conserva la consulta de cosecha. En admin_commercial_rules_viewmodel.dart se informa la pausa de tipos y se permite inspeccionar reglas históricas sin marcar toda la administración como indisponible. Se conserva el tratamiento de 40001 y de otros 55000.
- ORG03_DESHABILITADA se traduce en organic_offers_service.dart a unavailable con mensaje en español. chat_room_view.dart comunica la pausa al aceptar una consulta orgánica. No cambian los permisos de sala, el historial, la mensajería ni las restricciones comerciales.
- organic_offers_repository.dart y contact_requests_repository.dart distinguen la clave creada para este envío de una recuperada. En la migración 000002:329–332 el control se evalúa antes de buscar el recibo. En 000003:186 y 269 también se protege la consulta orgánica. Un rechazo del reintento no demuestra que el intento original haya fallado.

## Decisiones sobre claves

| Situación | Tratamiento |
|---|---|
| Primer envío rechazado por el control | Se elimina la clave nueva de esa intención. |
| Error de conexión, tiempo agotado o resultado incierto | Se conserva para recuperación explícita. |
| Se recupera una clave y el módulo está apagado | Se conserva el UUID anterior. |
| Respuesta de oferta sin producto coincidente, cambio de sesión posterior o fallo al recuperar la tarjeta | No se descarta la clave. |
| Respuesta correcta o tarjeta de la solicitud y sala correspondientes | Se cierra la intención. |

No se añadieron reintentos automáticos ni llamadas comerciales alternativas. Las simulaciones verificaron cinco envíos explícitos por flujo y reutilización del UUID tras pérdida de conexión o respuesta incierta.

## Cobertura y límites

Las dirigidas usaron `flutter test --no-pub --no-test-assets --reporter expanded` con los archivos de test/ correspondientes a fase0753_d5b_server_controls, fase074_agricultural_types, admin_commercial_rules, phase_proposals_integration, product_create_autocomplete y organico05_grupo_a, b, c y d (sufijo _test.dart).

El grupo D mantiene los pares de flags de tipos y ofertas 00, 10, 01 y 11 mediante inyección local. Los dos valores por defecto siguen en false. Con ORG-03 apagado, la conversación aceptada mantiene el mensaje anterior y permite otro envío con permiso de escritura, sin negociación, compra, ajuste, venta ni confirmación. Se conserva la limitación documentada en D.5.B para permisos de sala y contexto divergentes.

Los SHA-256 antes y después coinciden con [D.5.B](fase0753_d5b_regresion_flutter.md) para las tres migraciones. No se inició PostgreSQL ni se comprobó producción o un dispositivo físico. Sin activación, commit ni push. D.6 pendiente de autorización.
