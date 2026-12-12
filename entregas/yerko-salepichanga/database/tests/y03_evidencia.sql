\set ON_ERROR_STOP on
BEGIN READ ONLY;
DO $$
BEGIN
  IF EXISTS (SELECT FROM sp_enc.audit_context)
    OR has_table_privilege('salepichanga_auth_gateway','sp_enc.audit_context','INSERT')
    OR has_table_privilege('comunidad_deportiva_app','public.encuentros','UPDATE')
    OR has_function_privilege('comunidad_deportiva_app','sp_enc.command(text,text,uuid,jsonb)','EXECUTE')
    OR has_function_privilege('salepichanga_auth_gateway','public.publicar_encuentro(uuid,uuid)','EXECUTE')
    OR EXISTS (
      SELECT FROM public.auditoria a JOIN public.encuentros e ON a.entidad_id=e.id
      WHERE a.entidad='encuentros' AND a.rol_conexion='salepichanga_auth_gateway'
        AND (a.usuario_id IS DISTINCT FROM e.organizador_id
          OR a.rol_ejecucion<>'salepichanga_owner'
          OR a.datos_nuevos ? 'instrucciones_privadas')
    ) OR NOT EXISTS (
      SELECT FROM public.auditoria a JOIN public.encuentros e ON a.entidad_id=e.id
      WHERE a.entidad='encuentros' AND a.rol_conexion='salepichanga_auth_gateway'
        AND a.usuario_id=e.organizador_id AND a.accion='UPDATE'
    ) OR EXISTS (
      SELECT FROM public.auditoria a JOIN public.encuentros e ON a.entidad_id=e.id
      WHERE a.entidad='encuentros' AND e.titulo='Prueba Y03' AND a.datos_nuevos->>'titulo'='Rollback Y03'
    ) THEN RAISE EXCEPTION 'Falló auditoría, rol o aislamiento Y03'; END IF;
  RAISE NOTICE 'Y03: auditoría sin contexto residual, actor real, privacidad y ACL verificadas';
END $$;
ROLLBACK;

-- Se prepara un encuentro ya transcurrido solo en el clúster desechable.
BEGIN;
INSERT INTO public.sesiones(usuario_id,token_hash,expira_en)
SELECT u.id,'y02:sha256:'||encode(sha256(convert_to(repeat('f',64),'UTF8')),'hex'),statement_timestamp()+interval '1 hour'
FROM public.usuarios u WHERE u.email LIKE 'y03-%@example.invalid' ORDER BY u.id LIMIT 1;
INSERT INTO public.encuentros(id,organizador_id,actividad_id,lugar_id,titulo,inicio_en,termino_en,
  cierre_postulaciones_en,max_participantes,vacantes_ofertadas)
SELECT '20000000-0000-4000-8000-000000000004',s.usuario_id,'20000000-0000-4000-8000-000000000001',
  '20000000-0000-4000-8000-000000000003','Finalización de prueba',
  statement_timestamp()+interval '2 hours',statement_timestamp()+interval '3 hours',
  statement_timestamp()+interval '2 hours',10,1
FROM public.sesiones s WHERE s.token_hash='y02:sha256:'||encode(sha256(convert_to(repeat('f',64),'UTF8')),'hex');
UPDATE public.encuentros SET estado='PUBLICADO' WHERE id='20000000-0000-4000-8000-000000000004';
UPDATE public.encuentros SET inicio_en=statement_timestamp()-interval '3 hours',
  termino_en=statement_timestamp()-interval '2 hours',
  cierre_postulaciones_en=statement_timestamp()-interval '3 hours' WHERE id='20000000-0000-4000-8000-000000000004';
SET SESSION AUTHORIZATION salepichanga_auth_gateway;
DO $$
DECLARE result jsonb;
BEGIN
  result := sp_enc.command(repeat('f',64),'finalizar','20000000-0000-4000-8000-000000000004','{}');
  IF result->>'estado' IS DISTINCT FROM 'FINALIZADO' THEN
    RAISE EXCEPTION 'Y03: no se finalizó el encuentro transcurrido';
  END IF;
END $$;
RESET SESSION AUTHORIZATION;
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT FROM public.auditoria a JOIN public.encuentros e ON e.id=a.entidad_id
    WHERE e.id='20000000-0000-4000-8000-000000000004' AND a.usuario_id=e.organizador_id
      AND a.rol_conexion='salepichanga_auth_gateway' AND a.datos_nuevos->>'estado'='FINALIZADO'
  ) THEN RAISE EXCEPTION 'Y03: la finalización no atribuyó el actor'; END IF;
  RAISE NOTICE 'Y03: finalización válida y actor de auditoría verificados';
END $$;
ROLLBACK;
