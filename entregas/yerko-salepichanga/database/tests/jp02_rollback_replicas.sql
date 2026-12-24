\set ON_ERROR_STOP on
BEGIN;
DO $$ BEGIN
 IF NOT EXISTS(SELECT FROM public.usuarios WHERE email LIKE 'jp02-%@example.invalid') THEN
  RAISE EXCEPTION 'Solo fixtures aislados JP02';
 END IF;
END $$;
UPDATE public.reportes SET replica=NULL,replicada_en=NULL WHERE denunciante_id IN
 (SELECT id FROM public.usuarios WHERE email LIKE 'jp02-%@example.invalid');
COMMIT;
