import { pathToFileURL } from 'node:url';
import { resolve } from 'node:path';
const { PGlite } = await import(pathToFileURL(resolve(process.argv[2])).href);
import { readFile } from 'node:fs/promises';
const db=new PGlite();
try {
  await db.exec(`
    create role anon; create role authenticated; create role service_role;
    create schema private;
    create table public.solicitudes_contacto(id_solicitud uuid,id_conversacion uuid,id_comprador uuid,id_destinatario uuid,estado_solicitud text);
    create table public.mensajes(id_mensaje uuid,id_remitente uuid,id_conversacion uuid,id_chat uuid);
    create table public.conversaciones_privadas(id_conversacion uuid,usuario_menor uuid,usuario_mayor uuid,habilitada_en timestamptz);
    create table public.conversaciones_chats_historicos(id_conversacion uuid,id_chat uuid);
    create table private.chat05_push_emitidos(evento text,referencia uuid,primary key(evento,referencia));
    insert into public.conversaciones_privadas values ('10000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000001','30000000-0000-0000-0000-000000000001',now());
    insert into public.mensajes values ('40000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000001','10000000-0000-0000-0000-000000000001',null);
  `);
  await db.exec(await readFile(new URL('../supabase/migrations/20261210001317_reintentos_push_por_dispositivo.sql',import.meta.url),'utf8'));
  await db.exec(`
  do $test$ declare a uuid; b uuid; c uuid; h text := repeat('a',64); h2 text := repeat('b',64); begin
    if (public.chat05_autorizar_push_v2('20000000-0000-0000-0000-000000000001','message','40000000-0000-0000-0000-000000000001')->>'receptor') <> '30000000-0000-0000-0000-000000000001' then raise exception 'destinatario incorrecto'; end if;
    begin
      perform public.chat05_autorizar_push_v2('20000000-0000-0000-0000-000000000002','message','40000000-0000-0000-0000-000000000001');
      raise exception 'autorización indebida';
    exception when insufficient_privilege then null; end;
    a:=(public.chat05_reservar_dispositivo_v2('message','40000000-0000-0000-0000-000000000001',h)->>'intento')::uuid;
    if public.chat05_reservar_dispositivo_v2('message','40000000-0000-0000-0000-000000000001',h)->>'estado' <> 'ocupado' then raise exception 'no informó reserva activa'; end if;
    if a is null or b is not null then raise exception 'reserva concurrente'; end if;
    if not public.chat05_finalizar_dispositivo_v2('message','40000000-0000-0000-0000-000000000001',h,a,false) then raise exception 'no liberó'; end if;
    c:=(public.chat05_reservar_dispositivo_v2('message','40000000-0000-0000-0000-000000000001',h)->>'intento')::uuid;
    if c is null or c=a then raise exception 'no reintenta'; end if;
    if public.chat05_finalizar_dispositivo_v2('message','40000000-0000-0000-0000-000000000001',h,a,true) then raise exception 'intento antiguo aceptado'; end if;
    if not public.chat05_finalizar_dispositivo_v2('message','40000000-0000-0000-0000-000000000001',h,c,true) then raise exception 'no confirmó'; end if;
    if public.chat05_reservar_dispositivo_v2('message','40000000-0000-0000-0000-000000000001',h)->>'estado' <> 'aceptado' then raise exception 'duplicó'; end if;
    if public.chat05_reservar_dispositivo_v2('message','40000000-0000-0000-0000-000000000001',h2)->>'estado' <> 'reservado' then raise exception 'otro dispositivo bloqueado'; end if;
    UPDATE private.chat05_entregas_v2 SET reservado_hasta=clock_timestamp()-interval '1 second'
      WHERE dispositivo_hash=h2;
    b:=(public.chat05_reservar_dispositivo_v2('message','40000000-0000-0000-0000-000000000001',h2)->>'intento')::uuid;
    IF b IS NULL THEN RAISE EXCEPTION 'no recupera reserva vencida'; END IF;
    BEGIN
      PERFORM public.chat05_reservar_dispositivo_v2('message','40000000-0000-0000-0000-000000000001',NULL);
      RAISE EXCEPTION 'hash nulo permitido';
    EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
    INSERT INTO private.chat05_push_emitidos VALUES ('message','40000000-0000-0000-0000-000000000002');
    IF public.chat05_reservar_dispositivo_v2('message','40000000-0000-0000-0000-000000000002',h)->>'estado'<>'aceptado'
      THEN RAISE EXCEPTION 'no conserva deduplicacion historica'; END IF;
    if has_function_privilege('authenticated','public.chat05_reservar_dispositivo_v2(text,uuid,text)','EXECUTE') then raise exception 'acceso indebido'; end if;
  end $test$;`);
  process.stdout.write('PASS autorización, reserva, reintento, duplicados y permisos.\n');
} catch(e) { process.stderr.write((e.code??'')+' '+e.message+'\n');process.exitCode=1; } finally { await db.close(); }
