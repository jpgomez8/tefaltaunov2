\set ON_ERROR_STOP on
BEGIN;
SET LOCAL search_path=pg_catalog;
SET LOCAL lock_timeout='3s';
SET LOCAL statement_timeout='20s';
DO $guard$
BEGIN
    IF current_database()<>'salepichanga_db'
       OR (SELECT system_identifier FROM pg_control_system())<>7694056213889544028
       OR to_regprocedure('public.rechazar_escritura_repeatable_read()') IS NULL THEN
        RAISE EXCEPTION 'C012 requiere C011 y el destino original';
    END IF;
END;
$guard$;
LOCK TABLE public.encuentros, public.inscripciones IN SHARE ROW EXCLUSIVE MODE;
SET LOCAL ROLE salepichanga_owner;
DO $migration$
DECLARE
    definition text := pg_get_functiondef('public.validar_cupo_inscripcion()'::regprocedure);
    previous constant text := $old$    IF TG_OP = 'UPDATE' THEN
        -- El UPDATE ya tiene la fila de inscripción. Evitar esperar con orden inverso.
        SELECT * INTO v_encuentro FROM public.encuentros
        WHERE id = NEW.encuentro_id FOR UPDATE NOWAIT;
    ELSE
        SELECT * INTO v_encuentro FROM public.encuentros
        WHERE id = NEW.encuentro_id FOR UPDATE;
    END IF;$old$;
    replacement constant text := $new$    SELECT *
    INTO v_encuentro
    FROM public.encuentros
    WHERE id = NEW.encuentro_id
    FOR UPDATE;$new$;
    updated text;
BEGIN
    IF length(definition) - length(replace(definition,previous,'')) <> length(previous) THEN
        RAISE EXCEPTION 'La función no coincide con la versión esperada para C012';
    END IF;
    updated := replace(definition,previous,replacement);
    EXECUTE updated;
    IF pg_get_functiondef('public.validar_cupo_inscripcion()'::regprocedure) IS DISTINCT FROM updated THEN
        RAISE EXCEPTION 'Definición posterior distinta de la esperada para C012';
    END IF;
END;
$migration$;
RESET ROLE;
COMMIT;
