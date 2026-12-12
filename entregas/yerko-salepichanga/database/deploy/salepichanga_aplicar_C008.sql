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
    THEN RAISE EXCEPTION 'C008 requiere C007 y el destino original'; END IF;
END;
$guard$;
LOCK TABLE public.inscripciones, public.reprogramaciones, public.reconfirmaciones
    IN SHARE ROW EXCLUSIVE MODE;
SET LOCAL ROLE salepichanga_owner;

ALTER TABLE public.inscripciones ADD CONSTRAINT uq_inscripcion_id_encuentro UNIQUE (id, encuentro_id);
ALTER TABLE public.reprogramaciones ADD CONSTRAINT uq_reprogramacion_id_encuentro UNIQUE (id, encuentro_id);
ALTER TABLE public.reconfirmaciones ADD COLUMN encuentro_id uuid;
UPDATE public.reconfirmaciones c SET encuentro_id = r.encuentro_id
FROM public.reprogramaciones r WHERE r.id = c.reprogramacion_id;
ALTER TABLE public.reconfirmaciones
    ALTER COLUMN encuentro_id SET NOT NULL,
    ADD CONSTRAINT fk_reconfirmacion_revision_encuentro
        FOREIGN KEY (reprogramacion_id, encuentro_id) REFERENCES public.reprogramaciones(id, encuentro_id),
    ADD CONSTRAINT fk_reconfirmacion_inscripcion_encuentro
        FOREIGN KEY (inscripcion_id, encuentro_id) REFERENCES public.inscripciones(id, encuentro_id);

CREATE FUNCTION public.asignar_encuentro_reconfirmacion() RETURNS trigger
LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp
AS $body$
BEGIN
    IF NEW.encuentro_id IS NULL THEN
        SELECT r.encuentro_id INTO NEW.encuentro_id
        FROM public.reprogramaciones r WHERE r.id = NEW.reprogramacion_id;
        IF NOT FOUND THEN RAISE foreign_key_violation USING MESSAGE = 'La revisión no existe'; END IF;
    END IF;
    RETURN NEW;
END;
$body$;
REVOKE EXECUTE ON FUNCTION public.asignar_encuentro_reconfirmacion() FROM PUBLIC;
CREATE TRIGGER trg_reconfirmaciones_asignar_encuentro BEFORE INSERT ON public.reconfirmaciones
FOR EACH ROW EXECUTE FUNCTION public.asignar_encuentro_reconfirmacion();
RESET ROLE;
COMMIT;
