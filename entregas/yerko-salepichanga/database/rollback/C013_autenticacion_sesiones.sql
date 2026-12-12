\set ON_ERROR_STOP on
BEGIN;
SET LOCAL lock_timeout = '5s';
DROP FUNCTION sp_auth.update_profile(text,text,text,text,text,boolean),
  sp_auth.revoke(text), sp_auth.public_name(uuid), sp_auth.profile(text),
  sp_auth.issue(text,text,text,text), sp_auth.credential(text),
  sp_auth.register(text,text,text,text,text,text), sp_auth.lock_session(text), sp_auth.digest_token(text);
DROP SCHEMA sp_auth;
SET LOCAL ROLE salepichanga_auth_executor;
ALTER DEFAULT PRIVILEGES GRANT EXECUTE ON FUNCTIONS TO PUBLIC;
RESET ROLE;
REVOKE CONNECT ON DATABASE salepichanga_db FROM salepichanga_auth_gateway;
REVOKE USAGE ON SCHEMA public FROM salepichanga_auth_executor;
REVOKE SELECT (id,nombres,apellidos,nombre_publico,email,password_hash,telefono,rol,activo,email_verificado),
  INSERT (nombres,apellidos,nombre_publico,email,password_hash,telefono),
  UPDATE (nombres,apellidos,nombre_publico,telefono) ON public.usuarios FROM salepichanga_auth_executor;
REVOKE SELECT (id,usuario_id,token_hash,expira_en,revocada_en), INSERT (usuario_id,token_hash,expira_en),
  UPDATE (revocada_en) ON public.sesiones FROM salepichanga_auth_executor;
REVOKE INSERT (usuario_id,entidad,entidad_id,accion) ON public.auditoria FROM salepichanga_auth_executor;
DROP ROLE salepichanga_auth_gateway, salepichanga_auth_executor;
COMMIT;
