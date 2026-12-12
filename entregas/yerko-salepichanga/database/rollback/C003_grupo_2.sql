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
DROP FUNCTION public.obtener_cupos_efectivos(uuid);
CREATE OR REPLACE FUNCTION public.validar_asistencia()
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
$function$;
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
COMMIT;
