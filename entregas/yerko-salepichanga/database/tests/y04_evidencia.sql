\set ON_ERROR_STOP on
BEGIN READ ONLY;
DO $$
BEGIN
  IF EXISTS (SELECT FROM sp_enc.audit_context)
    OR has_function_privilege('comunidad_deportiva_app','sp_enc.registration_command(text,text,uuid,text)','EXECUTE')
    OR NOT has_function_privilege('salepichanga_auth_gateway','sp_enc.registration_list(text,uuid,text,int)','EXECUTE')
    OR has_function_privilege('salepichanga_auth_gateway','public.confirmar_inscripcion(uuid,uuid)','EXECUTE')
    OR has_table_privilege('salepichanga_auth_gateway','public.inscripciones','UPDATE')
    OR has_table_privilege('salepichanga_auth_gateway','public.auditoria','UPDATE')
    OR EXISTS (
      SELECT FROM public.inscripciones GROUP BY encuentro_id,usuario_id HAVING count(*)>1
    ) OR EXISTS (
      SELECT FROM public.inscripciones i JOIN public.encuentros e ON e.id=i.encuentro_id
      WHERE i.estado='CONFIRMADA' AND public.confirmacion_vigente(i.id,statement_timestamp(),false)
      GROUP BY e.id,e.vacantes_ofertadas HAVING count(*)>e.vacantes_ofertadas
    ) OR EXISTS (
      SELECT FROM public.auditoria a JOIN public.inscripciones i ON i.id=a.entidad_id
      JOIN public.encuentros e ON e.id=i.encuentro_id
      WHERE a.entidad='inscripciones' AND (
       a.rol_conexion IS DISTINCT FROM 'salepichanga_auth_gateway'
       OR a.rol_ejecucion IS DISTINCT FROM 'salepichanga_owner'
       OR a.datos_nuevos ? 'mensaje'
       OR a.usuario_id IS DISTINCT FROM CASE
        WHEN a.datos_nuevos->>'estado' IN ('CONFIRMADA','RECHAZADA','VENCIDA','CANCELADA_PARTIDO')
          THEN e.organizador_id ELSE i.usuario_id END)
    ) OR EXISTS (
      SELECT FROM public.auditoria WHERE entidad='inscripciones'
      GROUP BY entidad_id,accion,(datos_nuevos->>'estado') HAVING count(*)>1
    ) OR NOT EXISTS (
      SELECT FROM public.auditoria WHERE entidad='inscripciones' AND datos_nuevos->>'estado'='CONFIRMADA'
    ) THEN
    RAISE EXCEPTION 'Y04: prueba de auditoría, capacidad o permisos falló';
  END IF;
  RAISE NOTICE 'Y04: actor, roles técnicos, privacidad, unicidad, ausencia de sobrecupos y auditoría idempotente verificados';
END $$;
ROLLBACK;

BEGIN;
-- Prueba transaccional de expiración efectiva e identidad, sobre fixtures del desechable.
SELECT i.id::text AS test_id,i.usuario_id::text AS player,e.id::text AS match_id,
  e.organizador_id::text AS organizer,replace(gen_random_uuid()::text||gen_random_uuid()::text,'-','') AS sample_token
FROM public.inscripciones i JOIN public.encuentros e ON e.id=i.encuentro_id
WHERE i.estado='PENDIENTE' AND e.estado='PUBLICADO'
  AND NOT EXISTS (SELECT FROM public.inscripciones x WHERE x.encuentro_id=e.id AND x.confirmada_en IS NOT NULL)
ORDER BY i.id LIMIT 1 \gset
INSERT INTO public.sesiones(usuario_id,token_hash,creado_en,expira_en) VALUES
 (:'organizer','y02:sha256:'||encode(sha256(convert_to(:'sample_token','UTF8')),'hex'),statement_timestamp(),statement_timestamp()+interval '1 hour'),
 (:'player','y02:sha256:'||encode(sha256(convert_to(repeat('e',64),'UTF8')),'hex'),statement_timestamp()-interval '2 hours',statement_timestamp()-interval '1 hour')
 ON CONFLICT (token_hash) DO NOTHING;
INSERT INTO public.sesiones(usuario_id,token_hash,creado_en,expira_en,revocada_en) VALUES
 (:'player','y02:sha256:'||encode(sha256(convert_to(repeat('b',64),'UTF8')),'hex'),
    statement_timestamp(),statement_timestamp()+interval '1 hour',statement_timestamp()),
 (:'player','y02:sha256:'||encode(sha256(convert_to(repeat('c',64),'UTF8')),'hex'),
    statement_timestamp(),statement_timestamp()+interval '1 hour',NULL);
UPDATE public.encuentros SET cierre_postulaciones_en=statement_timestamp()-interval '1 second' WHERE id=:'match_id'::uuid;
SELECT set_config('proof.y04_id',:'test_id',true) AS fixture_id,
  set_config('proof.y04_match',:'match_id',true) AS fixture_match,
  set_config('proof.y04_token',:'sample_token',true) AS fixture_token \gset
SET SESSION AUTHORIZATION salepichanga_auth_gateway;
DO $$
DECLARE id uuid:=current_setting('proof.y04_id')::uuid;
encounter uuid:=current_setting('proof.y04_match')::uuid;
token text:=current_setting('proof.y04_token');
BEGIN
  IF NOT EXISTS (SELECT FROM sp_enc.registration_list(token,encounter,'VENCIDA',0) item
    WHERE item->>'id'=id::text AND item->>'estado_persistido'='PENDIENTE') THEN
    RAISE EXCEPTION 'Y04: expiración efectiva incorrecta';
  END IF;
  BEGIN
    PERFORM sp_enc.registration_command(token,'aceptar',id,NULL);
    RAISE EXCEPTION 'Y04: aceptación posterior al cierre efectivo';
  EXCEPTION WHEN check_violation THEN NULL; END;
  BEGIN
    PERFORM sp_enc.registration_command(repeat('e',64),'postular',encounter,NULL);
    RAISE EXCEPTION 'Y04: sesión expirada aceptada';
  EXCEPTION WHEN invalid_authorization_specification THEN NULL; END;
  BEGIN
    PERFORM sp_enc.registration_command(repeat('b',64),'postular',encounter,NULL);
    RAISE EXCEPTION 'Y04: sesión revocada aceptada';
  EXCEPTION WHEN invalid_authorization_specification THEN NULL; END;
END $$;
RESET SESSION AUTHORIZATION;
UPDATE public.usuarios SET activo=false WHERE id=:'player'::uuid;
SET SESSION AUTHORIZATION salepichanga_auth_gateway;
DO $$
BEGIN
  BEGIN
    PERFORM sp_enc.registration_command(repeat('c',64),'postular',current_setting('proof.y04_match')::uuid,NULL);
    RAISE EXCEPTION 'Y04: cuenta inactiva aceptada';
  EXCEPTION WHEN invalid_authorization_specification THEN NULL; END;
  RAISE NOTICE 'Y04: vencimiento efectivo y denegación de sesiones vencidas, revocadas o inactivas comprobados';
END $$;
RESET SESSION AUTHORIZATION;
ROLLBACK;
