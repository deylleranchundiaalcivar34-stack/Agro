-- HAB-06.1 · Una fila por versión, incluidas las que solo existen en Supabase.
BEGIN ISOLATION LEVEL REPEATABLE READ READ ONLY;
SET LOCAL search_path = pg_catalog, pg_temp;
SET LOCAL statement_timeout = '45s';
SET LOCAL lock_timeout = '3s';
SET LOCAL row_security = off;

-- Los seis marcadores representan versiones previas sin cuerpo local instalable.
WITH local_hab(version,nombre,paso,marcador) AS (
  VALUES
    ('20261030210826','security_foundation',0,false),
    ('20261030211840','phase0_preorders',0,false),
    ('20261030213802','registration_profiles',0,false),
    ('20261030220422','remove_public_admin_requests',0,false),
    ('20261107160013','public_producer_locations',0,false),
    ('20261107161259','chat_unique_realtime',0,false),
    ('20261108133128','allow_producer_interest',0,false),
    ('20261108180000','chat_authenticated_marketplace_initiation',0,false),
    ('20261108180259','restore_chat_participant_roles',0,false),
    ('20261108190919','public_chat_contact_profiles_and_typing',0,false),
    ('20261117120000','add_legumbres_category',0,false),
    ('20261118032308','contact_requests_and_notifications',0,false),
    ('20261118033120','show_contact_request_message_in_chat',0,false),
    ('20261118035024','product_favorites',0,false),
    ('20261118041109','chat_read_receipts_and_images',0,false),
    ('20261118135349','unified_profile_private_phone',0,false),
    ('20261121204148','add_public_location_admin_fields',0,false),
    ('20261122040126','fcm_device_tokens_and_message_notifications',0,false),
    ('20261202000000','admin_gestionar_categorias',0,false),
    ('20261202000001','admin_eliminar_categoria',0,false),
    ('20261204000000','base_inventario',0,true),
    ('20261204000001','historial_inventario',0,true),
    ('20261204000002','recibo_inventario',0,true),
    ('20261204182954','notification_created_at',0,false),
    ('20261205000001','ventas_externas',0,true),
    ('20261205223622','catalogo_agricola_referencia',0,false),
    ('20261206221926','admin_actualizar_mi_perfil',0,false),
    ('20261206221936','admin_catalogo_agricola',0,false),
    ('20261206221939','admin_estadisticas',0,false),
    ('20261208000000','piloto_inventario_basico',0,true),
    ('20261208000001','piloto_ventas_externas',0,true),
    ('20261208000002','chat_conversaciones_unificadas',0,false),
    ('20261208000003','chat_lecturas_y_escritura',0,false),
    ('20261208000004','chat_realtime_y_push',0,false),
    ('20261208000005','negociacion_canonica',0,false),
    ('20261208184643','recorridos_privados',0,false),
    ('20261209000000','compra_directa_canonica',0,false),
    ('20261209000001','pedidos_reservas',0,false),
    ('20261209000002','resolucion_reservas',0,false),
    ('20261209000003','pedidos_lectura_chat',0,false),
    ('20261209000004','mis_pedidos',0,false),
    ('20261210000100','revocar_truncate_roles_aplicacion',0,false),
    ('20261210001317','reintentos_push_por_dispositivo',0,false),
    ('20261210001320','avisos_comerciales_y_navegacion',0,false),
    ('20261210002458','limitar_consultas_openrouteservice',0,false),
    ('20261210035127','indices_consultas_frecuentes',0,false),
    ('20261214000000','inventario_automatico',47,false),
    ('20261214000001','autorizacion_comercial_general',48,false),
    ('20261215000000','hab031_resumen_publicaciones',49,false)
), remoto AS (
  SELECT version::text AS version, name AS nombre, cardinality(statements) AS sentencias,
    count(*) OVER (PARTITION BY version) AS registros
  FROM supabase_migrations.schema_migrations
)
SELECT version, l.nombre AS archivo_local, r.nombre AS nombre_remoto, l.marcador,
  r.sentencias, count(r.version) OVER () AS total_remoto,
  CASE WHEN l.version IS NULL THEN 'SOLO REMOTO'
       WHEN r.registros > 1 THEN 'DUPLICADA'
       WHEN r.version IS NULL AND l.paso = 0 THEN 'FALTA BASE'
       WHEN r.version IS NULL THEN 'PENDIENTE ' || l.paso
       WHEN r.nombre IS DISTINCT FROM l.nombre THEN 'REVISAR NOMBRE'
       WHEN l.marcador THEN 'MARCADOR REGISTRADO'
       WHEN coalesce(r.sentencias,0) = 0 THEN 'SIN CUERPO REGISTRADO'
       ELSE 'VERSION Y NOMBRE COINCIDEN' END AS estado
FROM local_hab l FULL JOIN remoto r USING (version)
ORDER BY version;
ROLLBACK;
