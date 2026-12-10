-- Ejecutar en una sesión distinta y comparar los conteos con el informe del corte.
BEGIN READ ONLY;
SELECT (SELECT count(*) FROM public.chats_negociacion) AS hilos,
       (SELECT count(*) FROM public.conversaciones_chats_historicos) AS hilos_vinculados,
       (SELECT count(*) FROM private.chat03_hilos_aislados) AS hilos_aislados,
       (SELECT count(*) FROM public.conversaciones_privadas) AS parejas_canonicas,
       (SELECT count(*) FROM public.mensajes WHERE id_chat IS NOT NULL) AS mensajes_historicos,
       (SELECT count(*) FROM public.chats_lecturas) AS lecturas_historicas,
       (SELECT count(*) FROM public.solicitudes_contacto) AS solicitudes;
SELECT tablename, attnames
FROM pg_publication_tables
WHERE pubname = 'supabase_realtime' AND schemaname = 'public'
  AND tablename IN ('mensajes','solicitudes_contacto','conversaciones_privadas','chats_lecturas','chat04_lecturas')
ORDER BY tablename;
SELECT rol,
  has_any_column_privilege(rol, 'public.chats_negociacion', 'INSERT') AS abre_chat_legado,
  has_any_column_privilege(rol, 'public.solicitudes_contacto', 'INSERT') AS inserta_solicitud_legada,
  has_function_privilege(rol, 'public.respond_to_contact_request(uuid,boolean)', 'EXECUTE') AS responde_legado,
  has_function_privilege(rol, 'public.chat05_reclamar_push(uuid,text,uuid)', 'EXECUTE') AS reclama_push
FROM unnest(ARRAY['anon','authenticated','service_role']) AS r(rol);
ROLLBACK;
