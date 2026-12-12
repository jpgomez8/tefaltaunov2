\set ON_ERROR_STOP on
BEGIN;
SET LOCAL lock_timeout='5s';
DROP TRIGGER trg_auditoria_y03_actor ON public.auditoria;
DROP FUNCTION sp_enc.command(text,text,uuid,jsonb),sp_enc.mine(text,int),
  sp_enc.detail(uuid),sp_enc.browse(uuid,uuid,timestamptz,timestamptz,int),sp_enc.catalog(text,uuid,int),
  sp_enc.attach_actor(),sp_enc.public_card(public.encuentros,int,timestamptz);
DROP TABLE sp_enc.audit_context;
DROP SCHEMA sp_enc;
REVOKE EXECUTE ON FUNCTION sp_auth.lock_session(text),sp_auth.digest_token(text) FROM salepichanga_owner;
REVOKE USAGE ON SCHEMA sp_auth FROM salepichanga_owner;
REVOKE EXECUTE ON FUNCTION public.consultar_cupos_publicados(uuid) FROM salepichanga_owner;
COMMIT;
