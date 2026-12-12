\set ON_ERROR_STOP on
BEGIN;
SET LOCAL search_path = pg_catalog;
SET LOCAL lock_timeout = '3s';
SET LOCAL statement_timeout = '20s';
DO $guard$
BEGIN
    IF current_database() <> 'salepichanga_db'
       OR (SELECT system_identifier FROM pg_control_system()) <> 7694056213889544028
       OR NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'salepichanga_owner')
    THEN RAISE EXCEPTION 'C009 requiere C007 y el destino original'; END IF;
END;
$guard$;
DROP FUNCTION public.consultar_cupos_publicados(uuid);
REVOKE EXECUTE ON FUNCTION public.obtener_cupos_efectivos(uuid), public.obtener_cupos_disponibles(uuid), public.confirmacion_vigente(uuid,timestamptz,boolean), public.reconfirmaciones_pendientes(uuid,timestamptz) FROM salepichanga_consulta_cupos;
REVOKE SELECT (reprogramacion_id, inscripcion_id, respuesta) ON public.reconfirmaciones FROM salepichanga_consulta_cupos;
REVOKE SELECT (id, orden, encuentro_id, reserva_hasta) ON public.reprogramaciones FROM salepichanga_consulta_cupos;
REVOKE SELECT (id, encuentro_id, estado) ON public.inscripciones FROM salepichanga_consulta_cupos;
REVOKE SELECT (id, estado, inicio_en, cierre_postulaciones_en, cierre_manual_en, vacantes_ofertadas) ON public.encuentros FROM salepichanga_consulta_cupos;
REVOKE USAGE ON SCHEMA public FROM salepichanga_consulta_cupos;
DROP ROLE salepichanga_consulta_cupos;
COMMIT;
