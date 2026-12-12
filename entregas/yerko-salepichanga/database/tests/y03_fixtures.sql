\set ON_ERROR_STOP on
BEGIN;
INSERT INTO public.actividades(id,nombre,slug) VALUES ('20000000-0000-4000-8000-000000000001','Futbolito Y03','futbolito-y03');
INSERT INTO public.comunas(id,codigo_comuna,nombre,provincia,region) VALUES
 ('20000000-0000-4000-8000-000000000002','99998','Comuna Y03','Provincia Y03','Región Y03');
INSERT INTO public.lugares(id,comuna_id,nombre,direccion) VALUES
 ('20000000-0000-4000-8000-000000000003','20000000-0000-4000-8000-000000000002','Cancha Y03','Dirección de prueba');
COMMIT;
