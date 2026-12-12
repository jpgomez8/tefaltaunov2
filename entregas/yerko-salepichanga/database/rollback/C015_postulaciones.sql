\set ON_ERROR_STOP on
BEGIN;
SET LOCAL lock_timeout='5s';
DROP FUNCTION sp_enc.registration_list(text,uuid,text,int),sp_enc.registration_command(text,text,uuid,text),
  sp_enc.registration_view(public.inscripciones,public.encuentros,timestamptz);
COMMIT;
