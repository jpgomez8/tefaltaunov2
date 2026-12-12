\set ON_ERROR_STOP on
BEGIN;
-- deploy/salepichanga_revertir_C009.sql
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

-- deploy/salepichanga_revertir_C008.sql
SET LOCAL search_path = pg_catalog;
SET LOCAL lock_timeout = '3s';
SET LOCAL statement_timeout = '20s';
DO $guard$
BEGIN
    IF current_database() <> 'salepichanga_db'
       OR (SELECT system_identifier FROM pg_control_system()) <> 7694056213889544028
       OR NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'salepichanga_owner')
    THEN RAISE EXCEPTION 'C008 requiere C007 y el destino original'; END IF;
END;
$guard$;
LOCK TABLE public.inscripciones, public.reprogramaciones, public.reconfirmaciones
    IN SHARE ROW EXCLUSIVE MODE;
SET LOCAL ROLE salepichanga_owner;

DROP TRIGGER trg_reconfirmaciones_asignar_encuentro ON public.reconfirmaciones;
DROP FUNCTION public.asignar_encuentro_reconfirmacion();
ALTER TABLE public.reconfirmaciones DROP CONSTRAINT fk_reconfirmacion_revision_encuentro,
    DROP CONSTRAINT fk_reconfirmacion_inscripcion_encuentro, DROP COLUMN encuentro_id;
ALTER TABLE public.reprogramaciones DROP CONSTRAINT uq_reprogramacion_id_encuentro;
ALTER TABLE public.inscripciones DROP CONSTRAINT uq_inscripcion_id_encuentro;
RESET ROLE;
COMMIT;
