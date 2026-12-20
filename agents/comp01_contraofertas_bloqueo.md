# COMP-01: contraofertas bloqueadas por compatibilidad

## Actualización 20-12-2026

Aplicada en Agro `20261220045051_comp01_contraofertas_versionadas`: respuestas
con propuesta y versión obligatorias, historial completo y contraofertas de ambos
participantes. El lector anterior permanece compatible y el RPC antiguo rechaza
responder versiones posteriores a la primera. Flutter utiliza los nuevos RPC.
QA transaccional en PostgreSQL real antes/después, con las dos cuentas autorizadas
y rollback: aceptación, rechazo, contraoferta bilateral, versiones antiguas,
idempotencia, totales, cancelación, límites y terceros. Ningún producto QA persistió.
RLS sin cambios; RPC nuevos solo para authenticated, con validación de participantes.
El advisor señala ambos RPC SECURITY DEFINER: exposición intencional, no acceso
directo al inventario. No equivale a comprobar sesiones JWT desde la aplicación.

PED-01 sigue desactivado. La migración atómica anterior NO se debe aplicar:
su fingerprint y predicado de versión 1 requieren adaptación coordinada. Faltan
pruebas reales de concurrencia, reserva, entrega y restitución; no se han declarado
verificadas. Las tarjetas indican acuerdo aceptado, sin afirmar reserva.

La revisión siguiente se conserva como antecedente, no como estado actual.

Estado: revisión local; sin cambios de contratos, SQL ejecutado ni activación de PED-01.
Git: los archivos comerciales revisados no presentan cambios locales ajenos. Se conservan
`pubspec.lock`, el registrador macOS, el estado de `test/product_description_test.dart`
y las carpetas locales existentes.

## Incompatibilidades verificadas

- `supabase/migrations/20261219185053_aceptacion_reserva_ped01_atomica.sql`,
  `private.agro_motivo_reserva_atomica`: para `precio_publicado` exige versión 1,
  autor comprador y respuesta del productor. Rechazaría una contraoferta aceptada
  por el comprador. No debe eludirse ni reemplazarse por otra reserva.
- `CanonicalPurchasesRepository.respond` envía acción, negociación y clave;
  no incluye propuesta ni versión. El servidor COMP-01 responde sobre la vigente.
  Ampliarlo sin controlar la versión permitiría aceptar una oferta no revisada.
  Su clave de respuesta también omite la versión.
- `comp01_listar` local proyecta solo la propuesta actual; `CanonicalPurchaseCard`
  usa `proposals.single`. El historial requiere ampliar la lectura y adaptar
  consumidores conjuntamente, conservando campos y recibos anteriores.
- NEG-01 sí versiona propuestas, pero `neg01_contexto` exige una solicitud de
  contacto aceptada. Una compra COMP-01 no tiene ese contexto: no se deben crear
  contactos artificiales ni convertir silenciosamente su origen a `negociada`.

## Alcance necesario para desbloquear

1. Definir un contrato compatible de contraoferta/respuesta con propuesta y versión
   obligatorias. Las respuestas antiguas deben fallar de forma segura si ya hubo
   una contraoferta, sin aceptar otra versión por defecto.
2. Reutilizar las reglas NEG-01 de autor, participante receptor, unidades, importes
   y propuesta anterior; conservar cada versión y los acuerdos históricos.
3. Revisar conjuntamente el significado del origen y los predicados PED-01.
   Mantener una única reserva, creada por la aceptación atómica validada; no
   relajar el predicado de versión 1 sin sustituir sus garantías de autorización.
4. Incluir versión y condiciones en el diario idempotente; ampliar lectura,
   tarjetas y etiquetas para distinguir precio publicado de precio contraofertado.
5. Ensayar en PostgreSQL 17: propuestas antiguas, aceptación/contraoferta simultáneas,
   reintentos, cambio de actor, saldo insuficiente, rollback, entrega y restitución.
   Las comprobaciones estáticas y los servicios simulados no acreditan concurrencia.

La migración atómica existente queda intacta. No se ha preparado una migración
parcial ni habilitado un botón que invoque una operación aún no soportada.
