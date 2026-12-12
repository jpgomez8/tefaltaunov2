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
CREATE ROLE salepichanga_consulta_cupos NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS;
GRANT USAGE ON SCHEMA public TO salepichanga_consulta_cupos;
GRANT SELECT (id, estado, inicio_en, cierre_postulaciones_en, cierre_manual_en, vacantes_ofertadas) ON public.encuentros TO salepichanga_consulta_cupos;
GRANT SELECT (id, encuentro_id, estado) ON public.inscripciones TO salepichanga_consulta_cupos;
GRANT SELECT (id, orden, encuentro_id, reserva_hasta) ON public.reprogramaciones TO salepichanga_consulta_cupos;
GRANT SELECT (reprogramacion_id, inscripcion_id, respuesta) ON public.reconfirmaciones TO salepichanga_consulta_cupos;
GRANT EXECUTE ON FUNCTION public.obtener_cupos_efectivos(uuid), public.obtener_cupos_disponibles(uuid), public.confirmacion_vigente(uuid,timestamptz,boolean), public.reconfirmaciones_pendientes(uuid,timestamptz) TO salepichanga_consulta_cupos;
GRANT CREATE ON SCHEMA public TO salepichanga_consulta_cupos;

CREATE FUNCTION public.consultar_cupos_publicados(p_encuentro uuid)
RETURNS integer
LANGUAGE sql VOLATILE SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $body$
    SELECT public.obtener_cupos_efectivos(e.id)
    FROM public.encuentros e WHERE e.id = p_encuentro AND e.estado = 'PUBLICADO';
$body$;
REVOKE ALL ON FUNCTION public.consultar_cupos_publicados(uuid) FROM PUBLIC;
ALTER FUNCTION public.consultar_cupos_publicados(uuid) OWNER TO salepichanga_consulta_cupos;
REVOKE CREATE ON SCHEMA public FROM salepichanga_consulta_cupos;
GRANT EXECUTE ON FUNCTION public.consultar_cupos_publicados(uuid) TO comunidad_deportiva_app;
COMMENT ON FUNCTION public.consultar_cupos_publicados(uuid) IS
    'Solo encuentros publicados: NULL si no es visible o no existe; cero si no hay postulaciones disponibles.';
COMMIT;
