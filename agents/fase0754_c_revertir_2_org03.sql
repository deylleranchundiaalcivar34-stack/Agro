-- FASE-07.5.4.C — NIVEL 2 (Paso 2/3): Reversión estructural segura de ORG-03 (20261219000002).
-- Ejecutar SOLO después de revertir ORG-04 (paso 1/3) y antes de revertir FASE-07.3.
-- Protección estricta contra pérdida de datos:
--   * Si existen lotes creados/conciliados/activos u operaciones en org03_recibos,
--     ABORTA para no eliminar datos de operadores; usar Nivel 1 (desactivar).

BEGIN;
SET LOCAL search_path = pg_catalog, pg_temp;
SET LOCAL lock_timeout = '8s';
SET LOCAL statement_timeout = '30s';

DO $preflight$
DECLARE
  datos_operador bigint := 0;
  recibos bigint := 0;
BEGIN
  IF pg_catalog.to_regprocedure('public.agro_consultar_oferta_organica(uuid,uuid,numeric,text)') IS NOT NULL
     OR pg_catalog.to_regprocedure('private.org04_ciclo(public.productos)') IS NOT NULL THEN
    RAISE EXCEPTION 'Debe revertirse primero ORG-04 antes de revertir ORG-03.'
      USING ERRCODE = '55000';
  END IF;

  IF pg_catalog.to_regclass('private.org03_lotes') IS NOT NULL THEN
    EXECUTE 'SELECT count(*) FROM private.org03_lotes WHERE NOT historico OR confirmada IS NOT NULL OR activa'
      INTO datos_operador;
  END IF;

  IF pg_catalog.to_regclass('private.org03_recibos') IS NOT NULL THEN
    EXECUTE 'SELECT count(*) FROM private.org03_recibos'
      INTO recibos;
  END IF;

  IF datos_operador > 0 OR recibos > 0 THEN
    RAISE EXCEPTION
      'Reversión estructural ORG-03 bloqueada: existen % lotes activos/conciliados y % recibos. Usar fase0754_c_desactivar_funcionalidad.sql para preservar datos.',
      datos_operador, recibos
      USING ERRCODE = '55000';
  END IF;
END;
$preflight$;

-- Conservar intactos agro_impedir_venta_organica, productos, movimientos, reservas y pedidos.
DROP TRIGGER IF EXISTS org03_proteger ON public.productos;

DROP FUNCTION IF EXISTS public.agro_consultar_mi_disponibilidad_organica(uuid);
DROP FUNCTION IF EXISTS public.agro_conciliar_organico_historico(uuid, uuid, bigint, numeric);
DROP FUNCTION IF EXISTS public.agro_ofrecer_organico(uuid, uuid, bigint);
DROP FUNCTION IF EXISTS public.agro_retirar_oferta_organica(uuid, uuid, bigint);
DROP FUNCTION IF EXISTS public.agro_listar_ofertas_organicas(uuid, integer);

DROP FUNCTION IF EXISTS private.org03_operar(uuid, text, uuid, bigint, numeric);
DROP FUNCTION IF EXISTS private.org03_saldo(public.productos);
DROP FUNCTION IF EXISTS private.org03_libre(uuid);
DROP FUNCTION IF EXISTS private.org03_proteger();
DROP FUNCTION IF EXISTS private.org03_requerir_activa();
DROP FUNCTION IF EXISTS private.org03_habilitada();

DROP TRIGGER IF EXISTS org03_control_auditoria ON private.org03_control;
DROP FUNCTION IF EXISTS private.org03_auditar_control();

DROP TABLE IF EXISTS private.org03_historia;
DROP TABLE IF EXISTS private.org03_recibos;
DROP TABLE IF EXISTS private.org03_lotes;
DROP TABLE IF EXISTS private.org03_control;
DROP SEQUENCE IF EXISTS private.org03_historia_evento_seq;

COMMIT;
