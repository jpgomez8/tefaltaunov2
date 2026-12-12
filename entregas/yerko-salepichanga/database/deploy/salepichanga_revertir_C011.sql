\set ON_ERROR_STOP on
BEGIN;
SET LOCAL search_path=pg_catalog;
SET LOCAL lock_timeout='3s';
SET LOCAL statement_timeout='20s';
DO $guard$
BEGIN
    IF current_database()<>'salepichanga_db'
       OR (SELECT system_identifier FROM pg_control_system())<>7694056213889544028
       OR to_regprocedure('public.registrar_contexto_tecnico()') IS NULL THEN
        RAISE EXCEPTION 'C011 requiere C010 y el destino original';
    END IF;
END;
$guard$;
LOCK TABLE public.encuentros, public.inscripciones, public.asistencias,
    public.reprogramaciones, public.reconfirmaciones IN SHARE ROW EXCLUSIVE MODE;
SET LOCAL ROLE salepichanga_owner;
DROP TRIGGER trg_reconfirmaciones_aislamiento_escritura ON public.reconfirmaciones;
DROP TRIGGER trg_reprogramaciones_aislamiento_escritura ON public.reprogramaciones;
DROP TRIGGER trg_asistencias_aislamiento_escritura ON public.asistencias;
DROP TRIGGER trg_inscripciones_aislamiento_escritura ON public.inscripciones;
DROP TRIGGER trg_encuentros_aislamiento_escritura ON public.encuentros;
DROP FUNCTION public.rechazar_escritura_repeatable_read();
RESET ROLE;
COMMIT;
