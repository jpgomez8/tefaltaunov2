\set ON_ERROR_STOP on
BEGIN;
SET LOCAL lock_timeout='5s';
DO $$ BEGIN
  IF to_regprocedure('sp_enc.registration_list(text,uuid,text,integer)') IS NULL THEN
    RAISE EXCEPTION 'C016 requiere C015';
  END IF;
END $$;
SET LOCAL ROLE salepichanga_owner;

CREATE FUNCTION sp_enc.attendance_summary(player uuid) RETURNS jsonb
LANGUAGE sql STABLE SET search_path=pg_catalog,pg_temp AS $$
  SELECT jsonb_build_object(
    'estado',CASE WHEN h.presentes+h.ausentes+b.total=0 THEN 'SIN_HISTORIAL' ELSE 'CON_HISTORIAL' END,
    'presentes',h.presentes,'ausentes',h.ausentes,'bajas',b.total,
    'bajas_ultimas_4_horas',b.late,'bajas_mismo_dia',b.same_day)
  FROM (
    SELECT count(*) FILTER (WHERE a.estado='PRESENTE') AS presentes,
      count(*) FILTER (WHERE a.estado='AUSENTE') AS ausentes
    FROM public.inscripciones i JOIN public.encuentros e ON e.id=i.encuentro_id
    JOIN public.asistencias a ON a.inscripcion_id=i.id
    WHERE i.usuario_id=player AND i.estado='CONFIRMADA' AND e.estado='FINALIZADO'
      AND e.termino_en<=statement_timestamp() AND i.confirmada_en<=e.inicio_en
      AND i.cancelada_en IS NULL AND a.estado IN ('PRESENTE','AUSENTE')
      AND a.revision_solicitada_en IS NULL
  ) h CROSS JOIN (
    SELECT count(*) AS total,
      count(*) FILTER (WHERE e.inicio_en-i.cancelada_en<=interval '4 hours') AS late,
      count(*) FILTER (WHERE (i.cancelada_en AT TIME ZONE e.zona_horaria)::date=
        (e.inicio_en AT TIME ZONE e.zona_horaria)::date) AS same_day
    FROM public.inscripciones i JOIN public.encuentros e ON e.id=i.encuentro_id
    WHERE i.usuario_id=player AND i.estado='BAJA_JUGADOR' AND i.cancelada_en IS NOT NULL
      AND i.cancelada_en<e.inicio_en AND e.estado<>'CANCELADO'
  ) b
$$;

CREATE FUNCTION sp_enc.my_attendance_summary(token text) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE principal uuid;
BEGIN
  SELECT l.actor INTO principal FROM sp_auth.lock_session(token) l;
  IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE='28000', MESSAGE='Sesión inválida'; END IF;
  RETURN sp_enc.attendance_summary(principal);
END $$;

CREATE FUNCTION sp_enc.attendance_record(token text, registration uuid, result text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE principal uuid; encounter uuid; e public.encuentros; i public.inscripciones; a public.asistencias;
BEGIN
  IF result IS NULL OR result NOT IN ('PRESENTE','AUSENTE') OR registration IS NULL THEN
    RAISE EXCEPTION USING ERRCODE='22023', MESSAGE='Resultado inválido';
  END IF;
  SELECT l.actor INTO principal FROM sp_auth.lock_session(token) l;
  IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE='28000', MESSAGE='Sesión inválida'; END IF;
  SELECT encuentro_id INTO encounter FROM public.inscripciones WHERE id=registration;
  IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE='P0002', MESSAGE='Postulación inexistente'; END IF;
  SELECT * INTO e FROM public.encuentros WHERE id=encounter FOR UPDATE;
  IF e.organizador_id<>principal THEN
    RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='Operación no autorizada';
  END IF;
  SELECT * INTO i FROM public.inscripciones WHERE id=registration FOR UPDATE;
  IF e.estado<>'FINALIZADO' OR e.termino_en>clock_timestamp()
    OR i.estado<>'CONFIRMADA' OR i.confirmada_en IS NULL OR i.confirmada_en>e.inicio_en
    OR i.cancelada_en IS NOT NULL OR NOT public.confirmacion_vigente(i.id,clock_timestamp(),true) THEN
    RAISE EXCEPTION USING ERRCODE='23514', MESSAGE='El encuentro o la confirmación no permiten asistencia';
  END IF;
  SELECT * INTO a FROM public.asistencias WHERE inscripcion_id=registration FOR UPDATE;
  IF FOUND AND (a.estado<>'SIN_VERIFICAR' OR a.revision_solicitada_en IS NOT NULL) THEN
    IF a.estado=result AND a.revision_solicitada_en IS NULL THEN
      RETURN jsonb_build_object('inscripcion_id',i.id,'encuentro_id',e.id,'estado',a.estado,'registrada_en',a.registrada_en);
    END IF;
    RAISE EXCEPTION USING ERRCODE='23514', MESSAGE='La asistencia ya fue registrada';
  END IF;
  INSERT INTO sp_enc.audit_context VALUES(pg_backend_pid(),pg_current_xact_id(),principal);
  INSERT INTO public.asistencias(inscripcion_id,estado,registrada_por,registrada_en)
    VALUES(registration,result,principal,clock_timestamp())
  ON CONFLICT(inscripcion_id) DO UPDATE SET estado=EXCLUDED.estado,
    registrada_por=EXCLUDED.registrada_por,registrada_en=EXCLUDED.registrada_en
  RETURNING * INTO a;
  DELETE FROM sp_enc.audit_context WHERE pid=pg_backend_pid() AND transaction_id=pg_current_xact_id();
  RETURN jsonb_build_object('inscripcion_id',i.id,'encuentro_id',e.id,'estado',a.estado,'registrada_en',a.registrada_en);
END $$;

CREATE FUNCTION sp_enc.attendance_list(token text, encounter uuid, page_offset int)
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
  RETURN QUERY SELECT jsonb_build_object('inscripcion_id',i.id,'encuentro_id',e.id,
      'titulo',e.titulo,'inicio_en',e.inicio_en,'termino_en',e.termino_en,
      'estado',coalesce(a.estado,'SIN_VERIFICAR'),'registrada_en',a.registrada_en)
    || CASE WHEN encounter IS NOT NULL THEN jsonb_build_object('nombre_publico',u.nombre_publico) ELSE '{}'::jsonb END
  FROM public.inscripciones i JOIN public.encuentros e ON e.id=i.encuentro_id
    JOIN public.usuarios u ON u.id=i.usuario_id LEFT JOIN public.asistencias a ON a.inscripcion_id=i.id
  WHERE i.estado='CONFIRMADA' AND i.confirmada_en<=e.inicio_en AND i.cancelada_en IS NULL
    AND e.estado='FINALIZADO' AND e.termino_en<=statement_timestamp()
    AND (encounter IS NOT NULL AND i.encuentro_id=encounter OR encounter IS NULL AND i.usuario_id=principal)
  ORDER BY e.inicio_en DESC,i.id LIMIT 50 OFFSET greatest(coalesce(page_offset,0),0);
END $$;
CREATE OR REPLACE FUNCTION sp_enc.registration_view(i public.inscripciones,e public.encuentros,now_at timestamptz)
RETURNS jsonb LANGUAGE sql STABLE SET search_path=pg_catalog,pg_temp AS $$
  SELECT jsonb_build_object('id',i.id,'encuentro_id',i.encuentro_id,'estado_persistido',i.estado,
    'estado',CASE WHEN i.estado='PENDIENTE' AND
      (e.cierre_manual_en IS NOT NULL OR now_at>=least(e.inicio_en,e.cierre_postulaciones_en))
      THEN 'VENCIDA' ELSE i.estado END,
    'postulada_en',i.postulada_en,'confirmada_en',i.confirmada_en,'resuelta_en',i.resuelta_en,
    'baja',CASE WHEN i.estado='BAJA_JUGADOR' AND i.cancelada_en IS NOT NULL THEN
      jsonb_build_object('cancelada_en',i.cancelada_en,
        'anticipacion_segundos',extract(epoch FROM e.inicio_en-i.cancelada_en),
        'mismo_dia',(i.cancelada_en AT TIME ZONE e.zona_horaria)::date=(e.inicio_en AT TIME ZONE e.zona_horaria)::date,
        'ultimo_momento',i.cancelada_en<e.inicio_en AND e.inicio_en-i.cancelada_en<=interval '4 hours')
      ELSE NULL END)
$$;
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
        'historial_asistencia',sp_enc.attendance_summary(i.usuario_id))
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
     AND NEW.usuario_id IS NULL AND NEW.entidad IN ('encuentros','inscripciones','reconfirmaciones','reprogramaciones','asistencias')
     AND NEW.accion IN ('INSERT','UPDATE','DELETE') THEN
    SELECT actor INTO NEW.usuario_id FROM sp_enc.audit_context
      WHERE pid=pg_backend_pid() AND transaction_id=pg_current_xact_id();
  END IF;
  RETURN NEW;
END $$;

REVOKE ALL ON FUNCTION sp_enc.attendance_summary(uuid),sp_enc.my_attendance_summary(text),
  sp_enc.attendance_record(text,uuid,text),sp_enc.attendance_list(text,uuid,int) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sp_enc.my_attendance_summary(text),sp_enc.attendance_record(text,uuid,text),
  sp_enc.attendance_list(text,uuid,int) TO salepichanga_auth_gateway;
RESET ROLE;
COMMIT;
