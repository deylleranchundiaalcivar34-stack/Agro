const test = require('node:test');
const assert = require('node:assert/strict');
const { createHash } = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const { fixture, protectedTriggers, snapshot } = require('./ped01_atomic_fixture.cjs');
const sql = fs.readFileSync(path.join(__dirname, '../supabase/migrations/20261219185053_aceptacion_reserva_ped01_atomica.sql'), 'utf8');

test('la base recuperada coincide con las huellas leídas del servidor', () => {
  for (const expected of snapshot.definitionHashes) {
    const f = snapshot.functions.find(f => `${f.schema}.${f.proname}` === expected.name);
    assert(f, expected.name);
    assert.equal(createHash('md5').update(f.definition.replaceAll('\r\n','\n')).digest('hex'), expected.definition_md5);
    assert(sql.includes(expected.definition_md5));
  }
});
test('una reserva PED-01 compartida, RPC compatibles y entrega/cancelación intactas', () => {
  assert.equal((sql.match(/INSERT INTO private\.reservas_pedido/g) || []).length, 1);
  assert.equal((sql.match(/INSERT INTO public\.pedidos/g) || []).length, 1);
  assert.match(sql, /propuesta\.id_propuesta,true/);
  assert.match(sql, /p_clave,false/);
  assert.match(sql, /WHERE id_producto=negocio\.id_producto FOR UPDATE/);
  assert.match(sql, /p_accion = 'aceptar' THEN\s+SELECT \* INTO producto[^;]+FOR UPDATE/);
  assert.doesNotMatch(sql, /CREATE(?: OR REPLACE)? FUNCTION public\.agro_operar_pedido/);
  assert.doesNotMatch(sql, /CREATE TABLE|ALTER POLICY|CREATE POLICY|SET.*request\.jwt|set_config\(/i);
  assert.match(sql, /REVOKE ALL ON FUNCTION/);
  assert.match(sql, /FROM PUBLIC,anon,authenticated,service_role,agro_direct_sale_executor/);
});
test('fixture derivado de catálogos conserva restricciones y trigger de conversión', () => {
  const ddl = fixture();
  assert.match(ddl, /GENERATED ALWAYS AS \(round\(\(cantidad \* precio_unitario\), 2\)\) STORED/);
  assert.match(ddl, /negociacion_propuesta_actual/);
  assert.match(ddl, /DEFERRABLE INITIALLY DEFERRED/);
  assert.match(ddl, /ENABLE ROW LEVEL SECURITY/);
  assert.match(protectedTriggers(), /ped01_verificar_conversion/);
  assert.match(protectedTriggers(), /ped01_guardar_capacidad/);
});

test('las firmas públicas, parámetros y valores predeterminados conservan su contrato', () => {
  for (const name of ['comp01_operar','neg01_operar','agro_confirmar_pedido']) {
    const original = snapshot.functions.find(f => f.schema === 'public' && f.proname === name);
    const declaration = original.definition.split('\n')[0].trim();
    assert(sql.includes(declaration), name);
  }
  assert.match(sql, /actor IS DISTINCT FROM p_propuesta\.id_responde/);
  assert.match(sql, /p_producto\.id_productor IS DISTINCT FROM p_acuerdo\.id_productor/);
  assert.match(sql, /a\.grantee <> p\.proowner/);
  assert.equal((sql.match(/El acuerdo histórico requiere revisar su reserva/g) || []).length, 2);
});
