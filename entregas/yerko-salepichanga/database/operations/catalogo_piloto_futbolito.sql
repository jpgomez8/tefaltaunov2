\set ON_ERROR_STOP on
-- Requiere aprobación de carga. Referencia: Requerimientos del piloto, v0.3, alcance futbolito.
BEGIN;
SET LOCAL lock_timeout='5s';
INSERT INTO public.actividades(nombre,slug)
VALUES ('Futbolito','futbolito') ON CONFLICT (slug) DO NOTHING;
COMMIT;
