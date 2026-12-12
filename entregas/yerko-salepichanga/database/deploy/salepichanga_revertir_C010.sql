\set ON_ERROR_STOP on
BEGIN;
SET LOCAL search_path = pg_catalog;
SET LOCAL lock_timeout = '3s';
SET LOCAL statement_timeout = '20s';
DO $guard$
BEGIN
    IF current_database() <> 'salepichanga_db'
       OR (SELECT system_identifier FROM pg_control_system()) <> 7694056213889544028
       OR to_regprocedure('public.consultar_cupos_publicados(uuid)') IS NULL
    THEN RAISE EXCEPTION 'C010 requiere C009 y el clúster original'; END IF;
END;
$guard$;
LOCK TABLE public.reprogramaciones, public.reconfirmaciones, public.auditoria
    IN SHARE ROW EXCLUSIVE MODE;
SET LOCAL ROLE salepichanga_owner;
DO $guard_data$
BEGIN
    IF EXISTS (SELECT FROM public.auditoria WHERE rol_conexion IS NOT NULL OR rol_ejecucion IS NOT NULL) THEN
        RAISE EXCEPTION 'La reversión requiere un plan que conserve los roles técnicos de la auditoría existente';
    END IF;
END;
$guard_data$;
DROP TRIGGER trg_reconfirmaciones_auditoria ON public.reconfirmaciones;
DROP TRIGGER trg_reprogramaciones_auditoria ON public.reprogramaciones;
DROP TRIGGER trg_auditoria_contexto_tecnico ON public.auditoria;
DROP FUNCTION public.auditar_revision_horario();
DROP FUNCTION public.registrar_contexto_tecnico();
ALTER TABLE public.auditoria DROP CONSTRAINT chk_auditoria_roles_tecnicos,
    DROP COLUMN rol_conexion, DROP COLUMN rol_ejecucion;
RESET ROLE;
COMMIT;
