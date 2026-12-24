\set ON_ERROR_STOP on
BEGIN;
SET LOCAL lock_timeout='5s';
DO $$ BEGIN
 IF to_regprocedure('sp_enc.attendance_record(text,uuid,text)') IS NULL THEN RAISE EXCEPTION 'C017 requiere C016'; END IF;
END $$;
SET LOCAL ROLE salepichanga_owner;
ALTER TABLE public.reportes ADD COLUMN replica text, ADD COLUMN replicada_en timestamptz;
ALTER TABLE public.reportes ADD CONSTRAINT chk_reporte_replica CHECK (
 (replica IS NULL AND replicada_en IS NULL) OR
 (replica IS NOT NULL AND length(btrim(replica)) BETWEEN 1 AND 2000 AND replicada_en IS NOT NULL AND categoria<>'AGRESION_FISICA'));
CREATE FUNCTION sp_enc.incident_command(token text, operation text, resource uuid, player uuid, category text, description text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE principal uuid; e public.encuentros; r public.reportes; encounter uuid;
BEGIN
 SELECT l.actor INTO principal FROM sp_auth.lock_session(token) l;
 IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE='28000',MESSAGE='Sesión inválida'; END IF;
 IF operation='crear' THEN encounter:=resource;
 ELSIF operation='replicar' THEN
   SELECT encuentro_id INTO encounter FROM public.reportes WHERE id=resource;
   IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE='P0002',MESSAGE='Incidente inexistente'; END IF;
 ELSE RAISE EXCEPTION USING ERRCODE='22023',MESSAGE='Acción inválida'; END IF;
 SELECT * INTO e FROM public.encuentros WHERE id=encounter FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE='P0002',MESSAGE='Partido inexistente'; END IF;
 IF description IS NULL OR length(btrim(description)) NOT BETWEEN 1 AND 2000 THEN
   RAISE EXCEPTION USING ERRCODE='22023',MESSAGE='Descripción inválida'; END IF;
 IF operation='crear' THEN
   IF e.organizador_id<>principal THEN RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='Solo el organizador'; END IF;
   IF category IS NULL OR category NOT IN ('CONDUCTA_INADECUADA','AGRESION_VERBAL','AGRESION_FISICA','INFORMACION_FALSA','DISCRIMINACION','OTRO') THEN
     RAISE EXCEPTION USING ERRCODE='22023',MESSAGE='Categoría inválida'; END IF;
   IF e.estado<>'FINALIZADO' OR e.termino_en>clock_timestamp() OR NOT EXISTS(
     SELECT FROM public.inscripciones i JOIN public.asistencias a ON a.inscripcion_id=i.id
     WHERE i.encuentro_id=e.id AND i.usuario_id=player AND i.estado='CONFIRMADA'
       AND i.confirmada_en<=e.inicio_en AND i.cancelada_en IS NULL AND a.estado='PRESENTE') THEN
     RAISE EXCEPTION USING ERRCODE='23514',MESSAGE='Se requiere participante presente de un partido finalizado'; END IF;
   SELECT * INTO r FROM public.reportes WHERE encuentro_id=e.id AND denunciado_id=player
     AND categoria=category AND descripcion=btrim(description) AND denunciante_id=principal;
   IF FOUND THEN RETURN jsonb_build_object('id',r.id,'creado_en',r.creado_en); END IF;
   INSERT INTO sp_enc.audit_context VALUES(pg_backend_pid(),pg_current_xact_id(),principal);
   INSERT INTO public.reportes(encuentro_id,denunciante_id,denunciado_id,categoria,descripcion)
     VALUES(e.id,principal,player,category,btrim(description)) RETURNING * INTO r;
 ELSE
   SELECT * INTO r FROM public.reportes WHERE id=resource FOR UPDATE;
   IF r.denunciado_id<>principal OR r.denunciado_id IS NULL THEN RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='Solo el jugador involucrado'; END IF;
   IF r.categoria='AGRESION_FISICA' THEN RAISE EXCEPTION USING ERRCODE='23514',MESSAGE='Esta categoría no admite réplica'; END IF;
   IF r.replica IS NOT NULL THEN
     IF r.replica=btrim(description) THEN RETURN jsonb_build_object('id',r.id,'replica',r.replica,'replicada_en',r.replicada_en); END IF;
     RAISE EXCEPTION USING ERRCODE='23514',MESSAGE='La réplica ya existe'; END IF;
   INSERT INTO sp_enc.audit_context VALUES(pg_backend_pid(),pg_current_xact_id(),principal);
   UPDATE public.reportes SET replica=btrim(description),replicada_en=clock_timestamp() WHERE id=r.id RETURNING * INTO r;
 END IF;
 DELETE FROM sp_enc.audit_context WHERE pid=pg_backend_pid() AND transaction_id=pg_current_xact_id();
 RETURN jsonb_build_object('id',r.id,'creado_en',r.creado_en,'replica',r.replica,'replicada_en',r.replicada_en);
END $$;
CREATE FUNCTION sp_enc.incident_history(token text, registration uuid, page_offset int)
RETURNS SETOF jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE principal uuid; target uuid; organizer uuid;
BEGIN
 SELECT l.actor INTO principal FROM sp_auth.lock_session(token) l;
 IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE='28000',MESSAGE='Sesión inválida'; END IF;
 target:=principal;
 IF registration IS NOT NULL THEN
   SELECT i.usuario_id,e.organizador_id INTO target,organizer FROM public.inscripciones i
     JOIN public.encuentros e ON e.id=i.encuentro_id WHERE i.id=registration;
   IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE='P0002',MESSAGE='Postulación inexistente'; END IF;
   IF organizer<>principal THEN RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='Solo su organizador'; END IF;
 END IF;
 RETURN QUERY SELECT jsonb_build_object('id',r.id,'encuentro_id',e.id,'partido',e.titulo,'inicio_en',e.inicio_en,
   'organizador',u.nombre_publico,'categoria',r.categoria,'descripcion',r.descripcion,'creado_en',r.creado_en,
   'replica',r.replica,'replicada_en',r.replicada_en,'puede_replicar',target=principal AND r.replica IS NULL AND r.categoria<>'AGRESION_FISICA')
 FROM public.reportes r JOIN public.encuentros e ON e.id=r.encuentro_id JOIN public.usuarios u ON u.id=r.denunciante_id
 WHERE r.denunciado_id=target ORDER BY r.creado_en DESC,r.id DESC LIMIT 50 OFFSET greatest(coalesce(page_offset,0),0);
END $$;
REVOKE ALL ON FUNCTION sp_enc.incident_command(text,text,uuid,uuid,text,text),sp_enc.incident_history(text,uuid,int) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sp_enc.incident_command(text,text,uuid,uuid,text,text),sp_enc.incident_history(text,uuid,int) TO salepichanga_auth_gateway;

CREATE OR REPLACE FUNCTION sp_enc.registration_list(token text, encounter uuid, filter_state text, page_offset int)
RETURNS SETOF jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE principal uuid; organizer uuid;
BEGIN
  SELECT l.actor INTO principal FROM sp_auth.lock_session(token) l;
  IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE='28000', MESSAGE='Sesión inválida'; END IF;
  IF encounter IS NOT NULL THEN
    SELECT organizador_id INTO organizer FROM public.encuentros WHERE id=encounter;
    IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE='P0002', MESSAGE='Encuentro inexistente'; END IF;
    IF organizer<>principal THEN RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='Operación no autorizada'; END IF;
  END IF;
  RETURN QUERY
    SELECT v.item || CASE WHEN encounter IS NOT NULL THEN
      jsonb_build_object('nombre_publico',u.nombre_publico,'mensaje',i.mensaje,
        'historial_asistencia',sp_enc.attendance_summary(i.usuario_id),
        'incidentes_reportados',(SELECT count(*) FROM public.reportes r WHERE r.denunciado_id=i.usuario_id))
      ELSE jsonb_build_object('encuentro',jsonb_build_object('id',e.id,'titulo',e.titulo,
        'actividad',a.nombre,'lugar',l.nombre,'comuna',c.nombre,'inicio_en',e.inicio_en,'termino_en',e.termino_en,
        'estado',e.estado),'acciones',CASE
          WHEN v.item->>'estado'='PENDIENTE' AND e.estado='PUBLICADO' THEN jsonb_build_array('retirar')
          WHEN i.estado='CONFIRMADA' AND e.estado='PUBLICADO' AND e.inicio_en>statement_timestamp()
            THEN jsonb_build_array('dar-de-baja') ELSE '[]'::jsonb END)
      END
    FROM public.inscripciones i JOIN public.encuentros e ON e.id=i.encuentro_id
      JOIN public.usuarios u ON u.id=i.usuario_id JOIN public.actividades a ON a.id=e.actividad_id
      JOIN public.lugares l ON l.id=e.lugar_id JOIN public.comunas c ON c.id=l.comuna_id
      CROSS JOIN LATERAL (SELECT sp_enc.registration_view(i,e,statement_timestamp()) AS item) v
    WHERE (encounter IS NOT NULL AND i.encuentro_id=encounter OR encounter IS NULL AND i.usuario_id=principal)
      AND (filter_state IS NULL OR v.item->>'estado'=filter_state)
    ORDER BY i.postulada_en DESC,i.id DESC LIMIT 50 OFFSET greatest(coalesce(page_offset,0),0);
END $$;
CREATE OR REPLACE FUNCTION sp_enc.attach_actor() RETURNS trigger
LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
BEGIN
  IF current_user = 'salepichanga_owner' AND session_user = 'salepichanga_auth_gateway'
     AND NEW.usuario_id IS NULL AND NEW.entidad IN ('encuentros','inscripciones','reconfirmaciones','reprogramaciones','asistencias','reportes')
     AND NEW.accion IN ('INSERT','UPDATE','DELETE') THEN
    SELECT actor INTO NEW.usuario_id FROM sp_enc.audit_context
      WHERE pid=pg_backend_pid() AND transaction_id=pg_current_xact_id();
  END IF;
  RETURN NEW;
END $$;

CREATE FUNCTION sp_enc.incident_for_match(token text, encounter uuid, page_offset int)
RETURNS SETOF jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE principal uuid; organizer uuid;
BEGIN
 SELECT l.actor INTO principal FROM sp_auth.lock_session(token) l;
 IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE='28000',MESSAGE='Sesión inválida'; END IF;
 SELECT organizador_id INTO organizer FROM public.encuentros WHERE id=encounter;
 IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE='P0002',MESSAGE='Partido inexistente'; END IF;
 IF organizer<>principal THEN RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='Solo el organizador'; END IF;
 RETURN QUERY SELECT jsonb_build_object('id',r.id,'jugador',u.nombre_publico,'categoria',r.categoria,
  'descripcion',r.descripcion,'creado_en',r.creado_en,'replica',r.replica,'replicada_en',r.replicada_en)
 FROM public.reportes r JOIN public.usuarios u ON u.id=r.denunciado_id
 WHERE r.encuentro_id=encounter AND r.denunciante_id=principal
 ORDER BY r.creado_en DESC,r.id DESC LIMIT 50 OFFSET greatest(coalesce(page_offset,0),0);
END $$;
REVOKE ALL ON FUNCTION sp_enc.incident_for_match(text,uuid,int) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sp_enc.incident_for_match(text,uuid,int) TO salepichanga_auth_gateway;

RESET ROLE;
COMMIT;
