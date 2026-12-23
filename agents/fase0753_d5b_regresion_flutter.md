# FASE-07.5.3.D.5.B · Regresión Flutter

19 de diciembre de 2026 · feature/products-crud · d6019a41919ffee36e8db7706a193f69ba5991c0

## Dictamen

**Cierre tras [D.5.B.1](fase0753_d5b1_compatibilidad_controles.md).** Se corrigieron los dos casos de SQLSTATE 55000. Análisis limpio, 65/65 dirigidas y 581 aprobadas, 2 omitidas y 0 fallidas en la suite completa. Los cruces marcados con ! ahora comunican indisponibilidad. Se conserva a continuación el diagnóstico original de D.5.B y sus registros.

## Ejecución local

Flutter 3.47.6 estable, Dart 3.13.5, Windows x64. Se conservaron los cambios locales. Tras una interrupción sin resultado final se repitió la ejecución con registros en `%TEMP%\agro_d5b_1912`. La corrida parcial anterior no se suma.

| Verificación | Aprobadas | Omitidas | Fallidas | Salida |
|---|---:|---:|---:|---:|
| Referencia anterior | 576 | 2 | 0 | — |
| Dirigidas, 46 archivos | 391 | 2 | 2 | 1 |
| Completa | 576 | 2 | 2 | 1 |
| ORG-05 D aislado, matrix.log | 7 | 0 | 0 | 0 |

- `flutter analyze --no-pub` con resultado en analyze.log. Código 0, sin incidencias en 140,6 s.
- `flutter test --no-pub --no-test-assets --reporter expanded` con los archivos de files.log, salida en target.log. Incluye FASE-07.4, ORG-05 A–D, administración comercial, propuestas, publicaciones, catálogo, productos, inventario, ventas externas, chat, NEG-01, COMP-01 y PED-01.
- `flutter test --no-pub --no-test-assets` con salida en full.log. Los códigos de los tres procesos están en codes.log. Las pruebas dirigidas también pertenecen a la suite completa.
- Las dos omisiones previstas corresponden a los valores explícitos de AGRO_PED01_ENABLED en test/ped01_chat_order_test.dart, líneas 208–223. La configuración predeterminada cubre su ausencia.

## Matriz de compatibilidad

Cada par sigue el orden **tipos agrícolas, ofertas orgánicas**. La columna representa fase073_control y org03_control. La fila representa AGRO_AGRICULTURAL_TYPES_ENABLED y AGRO_ORGANIC_OFFERS_ENABLED. Ambos bool.fromEnvironment mantienen false por defecto en phase_proposal.dart:10 y organic_offer.dart:6. Sin dart-define ni activación de producción.

| Flutter / servidor | 00 | 10 | 01 | 11 |
|---|---|---|---|---|
| 00 | Base | Base | Base | Base |
| 10 | F! | F | F! | F |
| 01 | O! | O! | O | O |
| 11 | F! y O! | F y O! | F! y O | F y O |

Base significa que el cliente oculta las funciones nuevas. F y O indican acceso al módulo correspondiente sujeto a permisos. El signo ! identifica una llamada habilitada en Flutter que el servidor rechaza por desactivación. La tabla combina la matriz de widgets de test/organico05_grupo_d_test.dart:156–399, los errores simulados y la evidencia SQL previa de [D.5.A](fase0753_d5a_regresion_postgresql.md). Son cuatro combinaciones de cliente con servicios simulados y una deducción de compatibilidad para los 16 cruces. No se ejecutaron 16 conexiones reales.

## Incompatibilidades y corrección propuesta

El archivo test/fase0753_d5b_server_controls_test.dart reproduce los dos PostgrestException con los detalles exactos de las migraciones. No se cambió lib/.

1. **FASE073_DESHABILITADA.** 20261219000001, líneas 192–194. PhaseViewModel.isRpcUnavailable solo reconoce PGRST202 y 42883. Su método message agrupa 55000 con 40001 y recomienda actualizar el producto (phase_viewmodel.dart:51–64). El indicador del productor no entra en la consulta alternativa de cosecha (product_commercial_indicators_card.dart:98–117). Propuesta pendiente de autorización: reconocer exclusivamente 55000 con ese detalle, mostrar que los tipos están desactivados y conservar la consulta histórica de cosecha. Aplicar el mismo criterio en selectores, clasificación y administración sin confundirlo con un conflicto real de revisión.
2. **ORG03_DESHABILITADA.** 20261219000002, líneas 150–152. OrganicOffersService.mapFailure cae en unknown, comunica un fallo genérico y conserva la clave de reintento (organic_offers_service.dart:190–230). Los repositorios de oferta y contacto usan preserveRetryKey. Propuesta pendiente de autorización: clasificar el par exacto como unavailable, comunicar la desactivación y evitar un reintento pendiente por rechazo confirmado. Conservar las claves de operaciones realmente inciertas. No convertir errores 55000 ajenos, incluidos los de inventario y pedidos, ni sustituir una consulta orgánica por una comercial.

## Conversación aceptada

El grupo D aislado confirmó las cuatro combinaciones y el flujo ampliado en test/organico05_grupo_d_test.dart:509–528 y 715–763. Al apagar ORG-03 sin retirar la oferta, agro_contexto_consulta simulado devolvió oferta no disponible, entrega y comercio prohibidos y escritura permitida. La sala mantuvo el primer mensaje, permitió enviar otro y recuperó disponibilidad al reactivar. Se mantuvieron las aserciones de retiro y ausencia de llamadas de negociación, compra, venta externa, ajuste y confirmación.

Límite de la comprobación: consultation_context.dart:131 interpreta puede_escribir, pero chat_room_view.dart:99–102, 214 y 261–264 habilita el editor según la sala unificada, derivada de habilitada_en en unified_chat_queries.dart:59 y 278. El caso aprobado reproduce permisos coincidentes. No demuestra que un permiso contextual negativo prevalezca sobre una sala habilitada. Antes de cambiar esta lógica conviene validar la divergencia en salas mixtas. Con el flag orgánico del cliente apagado se omite la lectura de contexto (contact_requests_repository.dart:227). No se constató una vía comercial alternativa en el escenario probado.

## Integridad

Los SHA-256 antes y después coinciden con D.5.A en orden de instalación.

- 000001 `48531F4BADD678C03ABA4992860E5A899F8B51FED3E38EE4AD444CCA394B4D8F`
- 000002 `B31CAE7DC7F642BD2BDD35F42C63C0BB0A00870924B911CC8576158953F289B7`
- 000003 `93522F6ABAFE0B3351ACF55B0688654895F1C7194AB5432C2D09C164BE4CD799`

Sin PostgreSQL, SQL remoto, conexión a producción ni validación en teléfono. D.6 pendiente de autorización.
