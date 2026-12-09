import { readFile } from 'node:fs/promises';
import { resolve } from 'node:path';
import { pathToFileURL } from 'node:url';
const { PGlite } = await import(pathToFileURL(resolve(process.argv[2])).href);
const db = new PGlite();
try {
  await db.exec(`
    create role anon; create role authenticated; create role service_role;
    create schema private; create schema auth;
    create function auth.uid() returns uuid language sql stable as
      $$select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid$$;
    create table private.negociaciones_comerciales(
      id_negociacion uuid primary key,id_conversacion uuid,id_solicitud uuid,
      id_comprador uuid,id_productor uuid,origen text);
    create table private.eventos_negociacion(
      id_actor uuid,clave_operacion uuid,id_negociacion uuid,primary key(id_actor,clave_operacion));
    create table public.alertas_notificaciones(
      id_usuario_receptor uuid,titulo text,mensaje_cuerpo text,referencia_tipo text,referencia_id uuid);
    insert into private.negociaciones_comerciales values
      ('10000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000001',null,
       '30000000-0000-0000-0000-000000000001','40000000-0000-0000-0000-000000000001','precio_publicado');
  `);
  await db.exec(await readFile(new URL('../supabase/migrations/20261209185401_avisos_comerciales_y_navegacion.sql',import.meta.url),'utf8'));
  await db.exec(`
    insert into private.eventos_negociacion values (
      '30000000-0000-0000-0000-000000000001','50000000-0000-0000-0000-000000000001',
      '10000000-0000-0000-0000-000000000001');
    insert into private.negociaciones_comerciales values
      ('10000000-0000-0000-0000-000000000002','20000000-0000-0000-0000-000000000001',
       '70000000-0000-0000-0000-000000000001','30000000-0000-0000-0000-000000000001',
       '40000000-0000-0000-0000-000000000001','negociada');
    select set_config('request.jwt.claim.sub','30000000-0000-0000-0000-000000000001',false);
    do $$ begin
      if (select count(*) from public.alertas_notificaciones)<>1 then raise exception 'aviso duplicado o ausente'; end if;
      if (select referencia_tipo from public.alertas_notificaciones)<>'purchase' then raise exception 'tipo incorrecto'; end if;
      if public.chat06_resolver_aviso('purchase','10000000-0000-0000-0000-000000000001')->>'chat_id'
        <> '20000000-0000-0000-0000-000000000001' then raise exception 'ruta incorrecta'; end if;
      if public.chat06_autorizar_push('30000000-0000-0000-0000-000000000001','purchase',
        '50000000-0000-0000-0000-000000000001')->>'receptor'
        <> '40000000-0000-0000-0000-000000000001' then raise exception 'destinatario incorrecto'; end if;
      if public.chat06_resolver_aviso('negotiation','10000000-0000-0000-0000-000000000002')->>'negotiation_id'
        <> '10000000-0000-0000-0000-000000000002' then raise exception 'negociación incorrecta'; end if;
      perform set_config('request.jwt.claim.sub','60000000-0000-0000-0000-000000000001',false);
      if public.chat06_resolver_aviso('purchase','10000000-0000-0000-0000-000000000001') is not null then raise exception 'tercero autorizado'; end if;
      if has_function_privilege('authenticated','public.chat06_autorizar_push(uuid,text,uuid)','EXECUTE') then raise exception 'permiso push público'; end if;
    end $$;
  `);
  console.log('PASS avisos transaccionales, destinatario, rutas y denegación a terceros');
} finally { await db.close(); }
