\set ON_ERROR_STOP on
BEGIN;
SET LOCAL search_path = pg_catalog;

DO $$
DECLARE
  a uuid;
  b uuid;
  expired text := repeat('e',64);
  stored text := 'y02:sha256:' || encode(sha256(convert_to(repeat('e',64),'UTF8')),'hex');
BEGIN
  SELECT id INTO STRICT a FROM public.usuarios WHERE nombre_publico='Alpha Y02' ORDER BY creado_en DESC LIMIT 1;
  SELECT id INTO STRICT b FROM public.usuarios WHERE nombre_publico='Bravo Y02' ORDER BY creado_en DESC LIMIT 1;
  IF a=b OR NOT EXISTS (
    SELECT FROM public.auditoria WHERE entidad_id=a AND accion='AUTH_REGISTRO' AND usuario_id IS NULL
  ) OR EXISTS (
    SELECT FROM public.auditoria
    WHERE accion LIKE 'AUTH_%' AND (datos_nuevos IS NOT NULL OR datos_anteriores IS NOT NULL)
  ) OR (SELECT count(*) FROM public.auditoria
    WHERE usuario_id IN (a,b) AND entidad_id=usuario_id AND accion='AUTH_PERFIL'
      AND rol_conexion='salepichanga_auth_gateway' AND rol_ejecucion='salepichanga_auth_executor') <> 2
    OR NOT EXISTS (SELECT FROM public.auditoria x JOIN public.sesiones s ON s.id=x.entidad_id
      WHERE x.accion='AUTH_LOGOUT' AND x.usuario_id=a AND s.usuario_id=a AND s.revocada_en IS NOT NULL)
    OR EXISTS (SELECT FROM public.auditoria x JOIN public.sesiones s ON s.id=x.entidad_id
      WHERE x.accion IN ('AUTH_LOGIN','AUTH_ROTACION','AUTH_LOGOUT') AND
        (x.usuario_id IS DISTINCT FROM s.usuario_id
        OR x.rol_conexion IS DISTINCT FROM 'salepichanga_auth_gateway'
        OR x.rol_ejecucion IS DISTINCT FROM 'salepichanga_auth_executor')) THEN
    RAISE EXCEPTION 'Y02: falla de atribución o rollback';
  END IF;

  INSERT INTO public.sesiones(usuario_id,token_hash,creado_en,expira_en)
    VALUES (a,stored,clock_timestamp()-interval '2 days',clock_timestamp()-interval '1 day');
  IF EXISTS (SELECT FROM sp_auth.profile(expired)) OR sp_auth.revoke(expired) THEN
    RAISE EXCEPTION 'Y02: sesión expirada aceptada';
  END IF;
  INSERT INTO public.sesiones(usuario_id,token_hash,expira_en)
    VALUES (b,'y02:sha256:' || encode(sha256(convert_to(repeat('d',64),'UTF8')),'hex'),
      clock_timestamp()+interval '1 hour');
  IF NOT EXISTS (SELECT FROM sp_auth.profile(repeat('d',64))) THEN
    RAISE EXCEPTION 'Y02: fixture activa no autenticable';
  END IF;
  UPDATE public.usuarios SET activo=false WHERE id=b;
  IF EXISTS (SELECT FROM sp_auth.profile(repeat('d',64))) THEN
    RAISE EXCEPTION 'Y02: sesión activa de cuenta inactiva aceptada';
  END IF;
  IF EXISTS (
    SELECT FROM public.usuarios u WHERE u.id=b AND sp_auth.credential(u.email) IS NOT NULL
  ) OR EXISTS (
    SELECT FROM public.sesiones s JOIN public.usuarios u ON u.id=s.usuario_id
      WHERE u.id=b AND sp_auth.issue(u.email,repeat('a',64),repeat('d',64),NULL) IS NOT NULL
  ) THEN
    RAISE EXCEPTION 'Y02: cuenta inactiva aceptada';
  END IF;
  RAISE NOTICE 'Y02: auditoría, conservación del actor histórico, expiración y cuenta inactiva verificados';
END
$$;
ROLLBACK;

BEGIN ISOLATION LEVEL REPEATABLE READ;
DO $$
BEGIN
  BEGIN
    UPDATE public.encuentros SET estado=estado WHERE false;
    RAISE EXCEPTION 'C012: faltó SQLSTATE 0A000';
  EXCEPTION WHEN feature_not_supported THEN
    RAISE NOTICE 'C012: aislamiento rechazado con SQLSTATE %', SQLSTATE;
  END;
END
$$;
ROLLBACK;
