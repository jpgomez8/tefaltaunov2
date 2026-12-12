\set ON_ERROR_STOP on
BEGIN;
SET LOCAL search_path = pg_catalog;
SET LOCAL lock_timeout = '3s';
SET LOCAL statement_timeout = '20s';
DO $guard$
BEGIN
    IF current_database() <> 'salepichanga_db'
       OR current_setting('server_version_num')::integer / 10000 <> 18
       OR (SELECT system_identifier FROM pg_control_system()) <> 7715991822231725152 THEN
        RAISE EXCEPTION 'Se requiere el clúster aislado de la Etapa A';
    END IF;
END;
$guard$;

LOCK TABLE public.encuentros, public.inscripciones, public.asistencias IN SHARE ROW EXCLUSIVE MODE;
DO $dependencies$
BEGIN
    IF to_regprocedure('public.finalizar_encuentro(uuid,uuid)') IS NULL
       OR NOT EXISTS (SELECT FROM pg_trigger WHERE tgrelid = 'public.asistencias'::regclass
                         AND tgname = 'trg_asistencias_validar' AND tgenabled = 'O') THEN
        RAISE EXCEPTION 'Se requiere el Grupo 1 y el trigger de asistencias habilitado';
    END IF;
END;
$dependencies$;
DO $verify$
BEGIN
    IF rtrim(pg_get_functiondef('public.validar_asistencia()'::regprocedure), E' \n\r\t') IS DISTINCT FROM rtrim($expected$CREATE OR REPLACE FUNCTION public.validar_asistencia()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$
DECLARE
    v_inscripcion RECORD;
BEGIN
    SELECT
        i.estado AS estado_inscripcion,
        i.confirmada_en,
        i.cancelada_en,
        e.estado AS estado_encuentro,
        e.inicio_en,
        e.termino_en
    INTO v_inscripcion
    FROM public.inscripciones i
    INNER JOIN public.encuentros e
        ON e.id = i.encuentro_id
    WHERE i.id = NEW.inscripcion_id
    FOR UPDATE OF e;

    IF NOT FOUND THEN
        RAISE EXCEPTION
            'La inscripcion no existe';
    END IF;

    IF v_inscripcion.estado_encuentro NOT IN (
        'PUBLICADO', 'FINALIZADO'
    ) THEN
        RAISE EXCEPTION
            'El encuentro no permite registrar asistencia';
    END IF;

    IF v_inscripcion.estado_inscripcion <> 'CONFIRMADA'
       OR v_inscripcion.confirmada_en IS NULL
       OR v_inscripcion.confirmada_en > v_inscripcion.inicio_en
       OR v_inscripcion.cancelada_en IS NOT NULL THEN
        RAISE EXCEPTION
            'El jugador no posee una confirmacion valida';
    END IF;

    IF v_inscripcion.termino_en > clock_timestamp() THEN
        RAISE EXCEPTION
            'El encuentro aun no ha terminado';
    END IF;

    RETURN NEW;
END;
$function$
$expected$, E' \n\r\t') THEN
        RAISE EXCEPTION 'Definición inesperada: public.validar_asistencia()';
    END IF;
END;
$verify$;
CREATE OR REPLACE FUNCTION public.validar_asistencia()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$
DECLARE
    v_inscripcion RECORD;
BEGIN
    IF TG_OP = 'UPDATE' AND NEW.inscripcion_id IS DISTINCT FROM OLD.inscripcion_id THEN
        RAISE EXCEPTION 'No se puede reasignar una asistencia' USING ERRCODE = '23514';
    END IF;
    SELECT
        i.estado AS estado_inscripcion,
        i.confirmada_en,
        i.cancelada_en,
        e.estado AS estado_encuentro,
        e.inicio_en,
        e.termino_en
    INTO v_inscripcion
    FROM public.inscripciones i
    INNER JOIN public.encuentros e
        ON e.id = i.encuentro_id
    WHERE i.id = NEW.inscripcion_id
    FOR UPDATE OF e;

    IF NOT FOUND THEN
        RAISE EXCEPTION
            'La inscripcion no existe';
    END IF;

    IF v_inscripcion.estado_encuentro <> 'FINALIZADO' THEN
        RAISE EXCEPTION
            'El encuentro no permite registrar asistencia';
    END IF;

    IF v_inscripcion.estado_inscripcion <> 'CONFIRMADA'
       OR v_inscripcion.confirmada_en IS NULL
       OR v_inscripcion.confirmada_en > v_inscripcion.inicio_en
       OR v_inscripcion.cancelada_en IS NOT NULL THEN
        RAISE EXCEPTION
            'El jugador no posee una confirmacion valida';
    END IF;

    IF v_inscripcion.termino_en > clock_timestamp() THEN
        RAISE EXCEPTION
            'El encuentro aun no ha terminado';
    END IF;

    RETURN NEW;
END;
$function$;
CREATE FUNCTION public.obtener_cupos_efectivos(p_encuentro_id uuid)
RETURNS integer LANGUAGE sql VOLATILE
AS $body$
    WITH instante AS MATERIALIZED (SELECT clock_timestamp() AS ahora)
    SELECT CASE
        WHEN e.estado = 'PUBLICADO'
         AND e.inicio_en > instante.ahora
         AND e.cierre_postulaciones_en > instante.ahora
         AND e.cierre_manual_en IS NULL
        THEN public.obtener_cupos_disponibles(e.id)
        ELSE 0
    END
    FROM public.encuentros e CROSS JOIN instante
    WHERE e.id = p_encuentro_id;
$body$;

COMMENT ON FUNCTION public.obtener_cupos_efectivos(uuid) IS
    'NULL si el encuentro no existe; cero si no admite postulaciones. Vigencia al consultar.';
DO $verify$
BEGIN
    IF rtrim(pg_get_functiondef('public.validar_asistencia()'::regprocedure), E' \n\r\t') IS DISTINCT FROM rtrim($expected$CREATE OR REPLACE FUNCTION public.validar_asistencia()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$
DECLARE
    v_inscripcion RECORD;
BEGIN
    IF TG_OP = 'UPDATE' AND NEW.inscripcion_id IS DISTINCT FROM OLD.inscripcion_id THEN
        RAISE EXCEPTION 'No se puede reasignar una asistencia' USING ERRCODE = '23514';
    END IF;
    SELECT
        i.estado AS estado_inscripcion,
        i.confirmada_en,
        i.cancelada_en,
        e.estado AS estado_encuentro,
        e.inicio_en,
        e.termino_en
    INTO v_inscripcion
    FROM public.inscripciones i
    INNER JOIN public.encuentros e
        ON e.id = i.encuentro_id
    WHERE i.id = NEW.inscripcion_id
    FOR UPDATE OF e;

    IF NOT FOUND THEN
        RAISE EXCEPTION
            'La inscripcion no existe';
    END IF;

    IF v_inscripcion.estado_encuentro <> 'FINALIZADO' THEN
        RAISE EXCEPTION
            'El encuentro no permite registrar asistencia';
    END IF;

    IF v_inscripcion.estado_inscripcion <> 'CONFIRMADA'
       OR v_inscripcion.confirmada_en IS NULL
       OR v_inscripcion.confirmada_en > v_inscripcion.inicio_en
       OR v_inscripcion.cancelada_en IS NOT NULL THEN
        RAISE EXCEPTION
            'El jugador no posee una confirmacion valida';
    END IF;

    IF v_inscripcion.termino_en > clock_timestamp() THEN
        RAISE EXCEPTION
            'El encuentro aun no ha terminado';
    END IF;

    RETURN NEW;
END;
$function$
$expected$, E' \n\r\t') THEN
        RAISE EXCEPTION 'Definición inesperada: public.validar_asistencia()';
    END IF;
END;
$verify$;
COMMIT;
