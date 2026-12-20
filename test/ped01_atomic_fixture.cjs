const snapshot = require('./fixtures/ped01_catalog_snapshot.json');
const q = s => '"' + s.replaceAll('"', '""') + '"';

// Fixture DESECHABLE, no dump: auth/usuarios sintéticos; omite FK externas,
// notificaciones y altas de producto. Conserva constraints y triggers PED-01 reales.
function fixture() {
  const sql = [`CREATE SCHEMA private; CREATE SCHEMA auth;
    CREATE TABLE public.usuarios(id_usuario uuid PRIMARY KEY,rol text NOT NULL);
    CREATE TABLE public.conversaciones_chats_historicos(id_chat uuid,id_conversacion uuid);
    CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS $$
      SELECT nullif(current_setting('request.jwt.claim.sub',true),'')::uuid $$;
    CREATE FUNCTION private.has_role(text) RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER AS $$
      SELECT EXISTS(SELECT FROM public.usuarios WHERE id_usuario=auth.uid() AND rol=$1) $$;`];
  const names = new Set(snapshot.tables.map(t => `${t.schema}.${t.relname}`));
  names.add('public.usuarios');
  for (const t of snapshot.tables) for (const c of t.columns) {
    const sequence = c.default?.match(/nextval\('([\w.]+)'/)?.[1];
    if (sequence) sql.push(`CREATE SEQUENCE ${sequence};`);
  }
  for (const t of snapshot.tables) {
    const columns = t.columns.map(c => {
      const generated = snapshot.generated.some(g => g.schema === t.schema && g.relname === t.relname && g.attname === c.name);
      return `${q(c.name)} ${c.type}` + (generated ? ` GENERATED ALWAYS AS (${c.default}) STORED` :
        c.identity ? ` GENERATED ${c.identity === 'a' ? 'ALWAYS' : 'BY DEFAULT'} AS IDENTITY` :
        c.default ? ` DEFAULT ${c.default}` : '') + (c.notnull ? ' NOT NULL' : '');
    });
    sql.push(`CREATE TABLE ${t.schema}.${t.relname}(${columns.join(',')});`);
  }
  for (const type of ['p','u','c','f']) for (const t of snapshot.tables) {
    for (const c of (t.constraints || []).filter(c => c.type === type)) {
      const ref = c.definition.match(/REFERENCES ([\w.]+)/)?.[1];
      if (ref && !names.has(ref.includes('.') ? ref : 'public.' + ref)) continue;
      sql.push(`ALTER TABLE ${t.schema}.${t.relname} ADD CONSTRAINT ${q(c.name)} ${c.definition};`);
    }
  }
  for (const t of snapshot.tables) for (const index of t.indexes || []) sql.push(index + ';');
  for (const f of snapshot.functions) sql.push(f.definition + ';');
  sql.push(`CREATE FUNCTION private.owns_product(uuid) RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER AS $$
      SELECT EXISTS(SELECT FROM public.productos WHERE id_producto=$1 AND id_productor=auth.uid()) $$;
    CREATE FUNCTION private.can_access_order(uuid) RETURNS boolean LANGUAGE sql AS $$ SELECT false $$;`);
  for (const t of snapshot.tables) {
    if (t.relrowsecurity) sql.push(`ALTER TABLE ${t.schema}.${t.relname} ENABLE ROW LEVEL SECURITY;`);
    for (const p of t.policies || []) {
      if (p.name.startsWith('agro_rpc_')) continue;
      sql.push(`CREATE POLICY ${q(p.name)} ON ${t.schema}.${t.relname} AS ${p.permissive ? 'PERMISSIVE' : 'RESTRICTIVE'}
        FOR ${{r:'SELECT',a:'INSERT',w:'UPDATE',d:'DELETE','*':'ALL'}[p.command]} TO ${p.roles?.map(q).join(',') || 'PUBLIC'}
        ${p.using ? `USING (${p.using})` : ''} ${p.check ? `WITH CHECK (${p.check})` : ''};`);
    }
  }
  sql.push(`REVOKE ALL ON ALL FUNCTIONS IN SCHEMA private FROM PUBLIC,anon,authenticated,service_role,agro_direct_sale_executor;
    GRANT USAGE ON SCHEMA public,private,auth TO authenticated;
    GRANT EXECUTE ON FUNCTION private.has_role(text),private.owns_product(uuid),private.can_access_order(uuid) TO authenticated;
    GRANT SELECT ON public.productos,public.pedidos,public.detalles_pedido TO authenticated;`);
  for (const f of snapshot.functions.filter(f => f.schema === 'public')) {
    sql.push(`REVOKE ALL ON FUNCTION ${f.schema}.${f.proname}(${f.args}) FROM PUBLIC,anon,authenticated,service_role,agro_direct_sale_executor;
      GRANT EXECUTE ON FUNCTION ${f.schema}.${f.proname}(${f.args}) TO authenticated;`);
  }
  return sql.join('\n');
}
function protectedTriggers() {
  return snapshot.tables.flatMap(t => (t.triggers || []).filter(g =>
    g.name.startsWith('ped01_') || g.name === 'agro_inventario_proteger_saldo').map(g => g.definition + ';')).join('\n');
}
module.exports = { fixture, protectedTriggers, snapshot };
