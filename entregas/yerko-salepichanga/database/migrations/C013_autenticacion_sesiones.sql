\set ON_ERROR_STOP on
BEGIN;
SET LOCAL lock_timeout = '5s';
SET LOCAL search_path = pg_catalog;

DO $$
BEGIN
  IF current_database() <> 'salepichanga_db'
     OR current_setting('server_version_num')::int <> 180006
     OR pg_get_functiondef('public.validar_cupo_inscripcion()'::regprocedure) NOT LIKE '%FOR UPDATE NOWAIT%'
     OR to_regprocedure('public.consultar_cupos_publicados(uuid)') IS NULL THEN
    RAISE EXCEPTION 'C013 requiere SalePichanga PostgreSQL 18.6 con C012';
  END IF;
END
$$;

CREATE ROLE salepichanga_auth_gateway LOGIN NOINHERIT NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS;
CREATE ROLE salepichanga_auth_executor NOLOGIN NOINHERIT NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS;
GRANT CONNECT ON DATABASE salepichanga_db TO salepichanga_auth_gateway;
CREATE SCHEMA sp_auth AUTHORIZATION salepichanga_auth_executor;
REVOKE ALL ON SCHEMA sp_auth FROM PUBLIC;
GRANT USAGE ON SCHEMA sp_auth TO salepichanga_auth_gateway;
GRANT USAGE ON SCHEMA public TO salepichanga_auth_executor;
GRANT SELECT (id,nombres,apellidos,nombre_publico,email,password_hash,telefono,rol,activo,email_verificado)
  ON public.usuarios TO salepichanga_auth_executor;
GRANT INSERT (nombres,apellidos,nombre_publico,email,password_hash,telefono),
      UPDATE (nombres,apellidos,nombre_publico,telefono)
  ON public.usuarios TO salepichanga_auth_executor;
GRANT SELECT (id,usuario_id,token_hash,expira_en,revocada_en),
      INSERT (usuario_id,token_hash,expira_en),
      UPDATE (revocada_en)
  ON public.sesiones TO salepichanga_auth_executor;
GRANT INSERT (usuario_id,entidad,entidad_id,accion) ON public.auditoria TO salepichanga_auth_executor;

SET LOCAL ROLE salepichanga_auth_executor;
ALTER DEFAULT PRIVILEGES REVOKE EXECUTE ON FUNCTIONS FROM PUBLIC;

CREATE FUNCTION sp_auth.digest_token(token text) RETURNS text
LANGUAGE sql IMMUTABLE STRICT SET search_path = pg_catalog, pg_temp AS $$
  SELECT CASE WHEN token ~ '^[a-f0-9]{64}$'
    THEN 'y02:sha256:' || encode(sha256(convert_to(token, 'UTF8')), 'hex') END
$$;

CREATE FUNCTION sp_auth.register(first_name text, last_name text, display_name text, address text, verifier text, phone text)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
DECLARE account uuid;
BEGIN
  IF first_name IS NULL OR btrim(first_name) = '' OR last_name IS NULL OR btrim(last_name) = ''
    OR display_name IS NULL OR btrim(display_name) = '' OR address IS NULL
    OR address !~ '^[^[:space:]@]+@[^[:space:]@]+$'
    OR verifier IS NULL OR verifier NOT LIKE '$argon2id$v=19$%' OR length(verifier) > 512 THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'Registro inválido';
  END IF;
  INSERT INTO public.usuarios(nombres,apellidos,nombre_publico,email,password_hash,telefono)
    VALUES (btrim(first_name),btrim(last_name),btrim(display_name),lower(btrim(address)),verifier,phone)
    ON CONFLICT ON CONSTRAINT usuarios_email_key DO NOTHING
    RETURNING id INTO account;
  IF NOT FOUND THEN RETURN NULL; END IF;
  INSERT INTO public.auditoria(usuario_id,entidad,entidad_id,accion)
    VALUES (NULL,'usuarios',account,'AUTH_REGISTRO');
  RETURN account;
END
$$;

CREATE FUNCTION sp_auth.credential(address text) RETURNS text
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
  SELECT u.password_hash FROM public.usuarios u WHERE u.email = lower(btrim(address))
    AND u.activo AND u.password_hash LIKE '$argon2id$v=19$%'
$$;

CREATE FUNCTION sp_auth.issue(address text, proof text, token text, previous_token text)
RETURNS timestamptz LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
DECLARE account uuid; issued uuid; previous_id uuid; previous_user uuid;
  expires timestamptz := clock_timestamp() + interval '8 hours';
BEGIN
  IF sp_auth.digest_token(token) IS NULL OR token = previous_token THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'Sesión inválida';
  END IF;
  IF previous_token IS NOT NULL THEN
    SELECT s.id,s.usuario_id INTO previous_id,previous_user FROM public.sesiones s
    WHERE s.token_hash=sp_auth.digest_token(previous_token) AND s.revocada_en IS NULL FOR UPDATE;
  END IF;
  SELECT u.id INTO account FROM public.usuarios u
  WHERE u.email=lower(btrim(address)) AND u.activo AND u.password_hash LIKE '$argon2id$v=19$%'
    AND encode(sha256(convert_to(u.password_hash,'UTF8')),'hex')=proof
  FOR SHARE;
  IF NOT FOUND THEN RETURN NULL; END IF;
  IF previous_user = account THEN
    UPDATE public.sesiones SET revocada_en=clock_timestamp() WHERE id=previous_id;
    INSERT INTO public.auditoria(usuario_id,entidad,entidad_id,accion)
      VALUES (account,'sesiones',previous_id,'AUTH_ROTACION');
  END IF;
  INSERT INTO public.sesiones(usuario_id,token_hash,expira_en)
    VALUES (account,sp_auth.digest_token(token),expires) RETURNING id INTO issued;
  INSERT INTO public.auditoria(usuario_id,entidad,entidad_id,accion)
    VALUES (account,'sesiones',issued,'AUTH_LOGIN');
  RETURN expires;
END
$$;

CREATE FUNCTION sp_auth.profile(token text)
RETURNS TABLE(id uuid,nombres text,apellidos text,nombre_publico text,email text,telefono text,rol text,email_verificado boolean)
LANGUAGE sql VOLATILE SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
  SELECT u.id,u.nombres::text,u.apellidos::text,u.nombre_publico::text,u.email::text,u.telefono::text,
         u.rol::text,u.email_verificado
  FROM public.sesiones s JOIN public.usuarios u ON s.usuario_id=u.id
  WHERE s.token_hash=sp_auth.digest_token(token) AND s.revocada_en IS NULL
    AND s.expira_en>clock_timestamp() AND u.activo
$$;

CREATE FUNCTION sp_auth.lock_session(token text) RETURNS TABLE(sid uuid, actor uuid)
LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp AS $$
DECLARE expiration timestamptz;
BEGIN
  SELECT s.id,s.usuario_id,s.expira_en INTO sid,actor,expiration
  FROM public.sesiones s WHERE s.token_hash=sp_auth.digest_token(token) AND s.revocada_en IS NULL
  FOR UPDATE;
  IF NOT FOUND THEN RETURN; END IF;
  PERFORM 1 FROM public.usuarios u WHERE u.id=actor AND u.activo FOR NO KEY UPDATE;
  IF FOUND AND expiration>clock_timestamp() THEN RETURN NEXT; END IF;
END
$$;

CREATE FUNCTION sp_auth.update_profile(token text, first_name text, last_name text, display_name text, phone text, set_phone boolean)
RETURNS TABLE(id uuid,nombres text,apellidos text,nombre_publico text,email text,telefono text,rol text,email_verificado boolean)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
DECLARE account uuid;
BEGIN
  SELECT l.actor INTO account FROM sp_auth.lock_session(token) l;
  IF NOT FOUND THEN RETURN; END IF;
  IF first_name IS NOT NULL AND btrim(first_name)='' OR last_name IS NOT NULL AND btrim(last_name)=''
    OR display_name IS NOT NULL AND btrim(display_name)='' THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'Perfil inválido';
  END IF;
  UPDATE public.usuarios u SET nombres=coalesce(btrim(first_name),u.nombres),
    apellidos=coalesce(btrim(last_name),u.apellidos),nombre_publico=coalesce(btrim(display_name),u.nombre_publico),
    telefono=CASE WHEN set_phone THEN phone ELSE u.telefono END
    WHERE u.id=account AND (u.nombres,u.apellidos,u.nombre_publico,u.telefono) IS DISTINCT FROM
      (coalesce(btrim(first_name),u.nombres),coalesce(btrim(last_name),u.apellidos),
       coalesce(btrim(display_name),u.nombre_publico),CASE WHEN set_phone THEN phone ELSE u.telefono END);
  IF FOUND THEN
    INSERT INTO public.auditoria(usuario_id,entidad,entidad_id,accion)
      VALUES (account,'usuarios',account,'AUTH_PERFIL');
  END IF;
  RETURN QUERY
    SELECT u.id,u.nombres::text,u.apellidos::text,u.nombre_publico::text,u.email::text,u.telefono::text,
           u.rol::text,u.email_verificado
    FROM public.usuarios u WHERE u.id=account;
END
$$;

CREATE FUNCTION sp_auth.revoke(token text) RETURNS boolean
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
DECLARE session_id uuid; account uuid;
BEGIN
  SELECT l.sid,l.actor INTO session_id,account FROM sp_auth.lock_session(token) l;
  IF NOT FOUND THEN RETURN false; END IF;
  UPDATE public.sesiones SET revocada_en=clock_timestamp() WHERE id=session_id;
  INSERT INTO public.auditoria(usuario_id,entidad,entidad_id,accion)
    VALUES (account,'sesiones',session_id,'AUTH_LOGOUT');
  RETURN true;
END
$$;

CREATE FUNCTION sp_auth.public_name(account uuid) RETURNS text
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
  SELECT u.nombre_publico::text FROM public.usuarios u WHERE id=account AND activo
$$;

GRANT EXECUTE ON FUNCTION sp_auth.register(text,text,text,text,text,text),
  sp_auth.credential(text), sp_auth.issue(text,text,text,text), sp_auth.profile(text),
  sp_auth.update_profile(text,text,text,text,text,boolean), sp_auth.revoke(text),
  sp_auth.public_name(uuid) TO salepichanga_auth_gateway;
RESET ROLE;
COMMIT;
