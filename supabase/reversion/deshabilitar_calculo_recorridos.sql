-- Reversión operativa: bloquea solo el nuevo guardado. Conserva tablas, planes y RPC anterior.
revoke execute on function public.rec02_guardar_plan(uuid,text,jsonb,timestamptz,jsonb) from authenticated;
