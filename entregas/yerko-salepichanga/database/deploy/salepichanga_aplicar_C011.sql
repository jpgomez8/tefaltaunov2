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
CREATE FUNCTION public.rechazar_escritura_repeatable_read()
RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp
AS $body$
BEGIN
    IF current_setting('transaction_isolation')='repeatable read' THEN
        RAISE EXCEPTION 'Aislamiento no admitido para escrituras de encuentros'
            USING ERRCODE='0A000', HINT='Inicie una nueva transacción READ COMMITTED.';
    END IF;
    RETURN NULL;
END;
$body$;
REVOKE EXECUTE ON FUNCTION public.rechazar_escritura_repeatable_read() FROM PUBLIC;
CREATE TRIGGER trg_encuentros_aislamiento_escritura
BEFORE INSERT OR UPDATE OR DELETE ON public.encuentros
FOR EACH STATEMENT EXECUTE FUNCTION public.rechazar_escritura_repeatable_read();
CREATE TRIGGER trg_inscripciones_aislamiento_escritura
BEFORE INSERT OR UPDATE OR DELETE ON public.inscripciones
FOR EACH STATEMENT EXECUTE FUNCTION public.rechazar_escritura_repeatable_read();
CREATE TRIGGER trg_asistencias_aislamiento_escritura
BEFORE INSERT OR UPDATE OR DELETE ON public.asistencias
FOR EACH STATEMENT EXECUTE FUNCTION public.rechazar_escritura_repeatable_read();
CREATE TRIGGER trg_reprogramaciones_aislamiento_escritura
BEFORE INSERT OR UPDATE OR DELETE ON public.reprogramaciones
FOR EACH STATEMENT EXECUTE FUNCTION public.rechazar_escritura_repeatable_read();
CREATE TRIGGER trg_reconfirmaciones_aislamiento_escritura
BEFORE INSERT OR UPDATE OR DELETE ON public.reconfirmaciones
FOR EACH STATEMENT EXECUTE FUNCTION public.rechazar_escritura_repeatable_read();
RESET ROLE;
COMMIT;
