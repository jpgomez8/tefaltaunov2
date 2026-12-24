\set ON_ERROR_STOP on
BEGIN;
SET LOCAL lock_timeout='5s';
SET LOCAL ROLE salepichanga_owner;
CREATE OR REPLACE FUNCTION sp_enc.registration_view(i public.inscripciones,e public.encuentros,now_at timestamptz)
RETURNS jsonb LANGUAGE sql STABLE SET search_path=pg_catalog,pg_temp AS $$
  SELECT jsonb_build_object('id',i.id,'encuentro_id',i.encuentro_id,'estado_persistido',i.estado,
    'estado',CASE WHEN i.estado='PENDIENTE' AND
      (e.cierre_manual_en IS NOT NULL OR now_at>=least(e.inicio_en,e.cierre_postulaciones_en))
      THEN 'VENCIDA' ELSE i.estado END,
    'postulada_en',i.postulada_en,'confirmada_en',i.confirmada_en,'resuelta_en',i.resuelta_en)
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
        'historial_asistencia',jsonb_build_object('estado','PENDIENTE_INTEGRACION'))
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
     AND NEW.usuario_id IS NULL AND NEW.entidad IN ('encuentros','inscripciones','reconfirmaciones','reprogramaciones')
     AND NEW.accion IN ('INSERT','UPDATE','DELETE') THEN
    SELECT actor INTO NEW.usuario_id FROM sp_enc.audit_context
      WHERE pid=pg_backend_pid() AND transaction_id=pg_current_xact_id();
  END IF;
  RETURN NEW;
END $$;
DROP FUNCTION sp_enc.attendance_record(text,uuid,text),sp_enc.attendance_list(text,uuid,int),sp_enc.my_attendance_summary(text);
DROP FUNCTION sp_enc.attendance_summary(uuid);
RESET ROLE;
COMMIT;
