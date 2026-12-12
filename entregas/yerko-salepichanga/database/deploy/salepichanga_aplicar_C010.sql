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
ALTER TABLE public.auditoria
    ADD COLUMN rol_conexion text,
    ADD COLUMN rol_ejecucion text,
    ADD CONSTRAINT chk_auditoria_roles_tecnicos CHECK (
        (rol_conexion IS NULL) = (rol_ejecucion IS NULL)
    );

CREATE FUNCTION public.registrar_contexto_tecnico()
RETURNS trigger LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp
AS $body$
BEGIN
    NEW.rol_conexion := session_user;
    NEW.rol_ejecucion := current_user;
    RETURN NEW;
END;
$body$;

CREATE FUNCTION public.auditar_revision_horario()
RETURNS trigger LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp
AS $body$
DECLARE
    anteriores jsonb;
    nuevos jsonb;
    entidad uuid;
BEGIN
    IF TG_TABLE_NAME = 'reprogramaciones' THEN
        IF TG_OP <> 'INSERT' THEN
            anteriores := to_jsonb(OLD) - ARRAY['motivo','aplicando'];
            entidad := OLD.id;
        END IF;
        IF TG_OP <> 'DELETE' THEN
            nuevos := to_jsonb(NEW) - ARRAY['motivo','aplicando'];
            entidad := NEW.id;
        END IF;
    ELSE
        IF TG_OP <> 'INSERT' THEN
            anteriores := to_jsonb(OLD);
            entidad := OLD.reprogramacion_id;
        END IF;
        IF TG_OP <> 'DELETE' THEN
            nuevos := to_jsonb(NEW);
            entidad := NEW.reprogramacion_id;
        END IF;
    END IF;
    IF TG_OP <> 'UPDATE' OR anteriores IS DISTINCT FROM nuevos THEN
        INSERT INTO public.auditoria(entidad, entidad_id, accion, datos_anteriores, datos_nuevos)
        VALUES (TG_TABLE_NAME, entidad, TG_OP, anteriores, nuevos);
    END IF;
    RETURN NULL;
END;
$body$;
REVOKE EXECUTE ON FUNCTION public.registrar_contexto_tecnico(), public.auditar_revision_horario() FROM PUBLIC;
CREATE TRIGGER trg_auditoria_contexto_tecnico BEFORE INSERT ON public.auditoria
FOR EACH ROW EXECUTE FUNCTION public.registrar_contexto_tecnico();
CREATE TRIGGER trg_reprogramaciones_auditoria AFTER INSERT OR UPDATE OR DELETE ON public.reprogramaciones
FOR EACH ROW EXECUTE FUNCTION public.auditar_revision_horario();
CREATE TRIGGER trg_reconfirmaciones_auditoria AFTER INSERT OR UPDATE OR DELETE ON public.reconfirmaciones
FOR EACH ROW EXECUTE FUNCTION public.auditar_revision_horario();
RESET ROLE;
COMMIT;
