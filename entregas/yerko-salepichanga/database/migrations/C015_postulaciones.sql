\set ON_ERROR_STOP on
BEGIN;
SET LOCAL lock_timeout='5s';
DO $$
BEGIN
  IF current_database()<>'salepichanga_db'
     OR to_regprocedure('sp_enc.command(text,text,uuid,jsonb)') IS NULL
     OR to_regclass('sp_enc.audit_context') IS NULL
     OR pg_get_functiondef('public.validar_cupo_inscripcion()'::regprocedure) NOT LIKE '%FOR UPDATE NOWAIT%' THEN
    RAISE EXCEPTION 'C015 requiere SalePichanga C014 con la guarda C012';
  END IF;
END $$;
SET LOCAL ROLE salepichanga_owner;

CREATE FUNCTION sp_enc.registration_view(i public.inscripciones,e public.encuentros,now_at timestamptz)
RETURNS jsonb LANGUAGE sql STABLE SET search_path=pg_catalog,pg_temp AS $$
  SELECT jsonb_build_object('id',i.id,'encuentro_id',i.encuentro_id,'estado_persistido',i.estado,
    'estado',CASE WHEN i.estado='PENDIENTE' AND
      (e.cierre_manual_en IS NOT NULL OR now_at>=least(e.inicio_en,e.cierre_postulaciones_en))
      THEN 'VENCIDA' ELSE i.estado END,
    'postulada_en',i.postulada_en,'confirmada_en',i.confirmada_en,'resuelta_en',i.resuelta_en)
$$;

CREATE FUNCTION sp_enc.registration_command(token text, operation text, resource uuid, note text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE
  principal uuid; encounter_id uuid; e public.encuentros; i public.inscripciones;
  target text; open_now boolean; new_row boolean := false;
BEGIN
  IF operation IS NULL OR operation NOT IN ('postular','aceptar','rechazar','retirar','dar-de-baja')
     OR resource IS NULL OR length(note)>500 THEN
    RAISE EXCEPTION USING ERRCODE='22023', MESSAGE='Solicitud inválida';
  END IF;
  SELECT l.actor INTO principal FROM sp_auth.lock_session(token) l;
  IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE='28000', MESSAGE='Sesión inválida'; END IF;
  IF operation='postular' THEN
    encounter_id := resource;
  ELSE
    SELECT s.encuentro_id INTO encounter_id FROM public.inscripciones s WHERE s.id=resource;
    IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE='P0002', MESSAGE='Postulación inexistente'; END IF;
  END IF;
  SELECT * INTO e FROM public.encuentros WHERE id=encounter_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE='P0002', MESSAGE='Encuentro inexistente'; END IF;

  IF operation='postular' THEN
    IF e.organizador_id=principal THEN
      RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='Operación no autorizada';
    END IF;
    SELECT * INTO i FROM public.inscripciones s WHERE s.encuentro_id=encounter_id AND s.usuario_id=principal FOR UPDATE;
    IF FOUND THEN
      IF i.estado IN ('PENDIENTE','CONFIRMADA') THEN
        RETURN sp_enc.registration_view(i,e,clock_timestamp())||jsonb_build_object('creada',false);
      END IF;
      RAISE EXCEPTION USING ERRCODE='23514', MESSAGE='Ya existe una postulación resuelta';
    END IF;
  ELSE
    SELECT * INTO i FROM public.inscripciones s WHERE s.id=resource FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE='P0002', MESSAGE='Postulación inexistente'; END IF;
    IF (operation IN ('aceptar','rechazar') AND e.organizador_id<>principal)
      OR (operation IN ('retirar','dar-de-baja') AND i.usuario_id<>principal) THEN
      RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='Operación no autorizada';
    END IF;
    target := CASE operation WHEN 'aceptar' THEN 'CONFIRMADA' WHEN 'rechazar' THEN 'RECHAZADA'
      WHEN 'retirar' THEN 'RETIRADA' ELSE 'BAJA_JUGADOR' END;
    IF i.estado=target THEN RETURN sp_enc.registration_view(i,e,clock_timestamp()); END IF;
    IF i.estado <> (CASE WHEN operation='dar-de-baja' THEN 'CONFIRMADA' ELSE 'PENDIENTE' END) THEN
      RAISE EXCEPTION USING ERRCODE='23514', MESSAGE='Transición incompatible';
    END IF;
  END IF;

  open_now := e.estado='PUBLICADO' AND e.cierre_manual_en IS NULL
    AND clock_timestamp()<least(e.inicio_en,e.cierre_postulaciones_en);
  IF operation <> 'dar-de-baja' AND NOT open_now THEN
    RAISE EXCEPTION USING ERRCODE='23514', MESSAGE='Convocatoria cerrada';
  END IF;
  IF operation='postular' AND coalesce(public.consultar_cupos_publicados(encounter_id),0)<=0 THEN
    RAISE EXCEPTION USING ERRCODE='23514', MESSAGE='No hay cupos disponibles';
  END IF;

  INSERT INTO sp_enc.audit_context VALUES (pg_backend_pid(),pg_current_xact_id(),principal);
  CASE operation
    WHEN 'postular' THEN
      INSERT INTO public.inscripciones(encuentro_id,usuario_id,mensaje)
      VALUES(encounter_id,principal,nullif(btrim(note),'')) RETURNING * INTO i;
      new_row := true;
    WHEN 'aceptar' THEN SELECT * INTO i FROM public.confirmar_inscripcion(resource,principal);
    WHEN 'dar-de-baja' THEN SELECT * INTO i FROM public.dar_baja_inscripcion(resource,principal);
    ELSE UPDATE public.inscripciones SET estado=target WHERE id=resource RETURNING * INTO i;
  END CASE;
  DELETE FROM sp_enc.audit_context WHERE pid=pg_backend_pid() AND transaction_id=pg_current_xact_id();
  RETURN sp_enc.registration_view(i,e,clock_timestamp()) ||
    CASE WHEN operation='postular' THEN jsonb_build_object('creada',new_row) ELSE '{}'::jsonb END;
END $$;

CREATE FUNCTION sp_enc.registration_list(token text, encounter uuid, filter_state text, page_offset int)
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

REVOKE ALL ON FUNCTION sp_enc.registration_view(public.inscripciones,public.encuentros,timestamptz),
  sp_enc.registration_command(text,text,uuid,text),sp_enc.registration_list(text,uuid,text,int) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sp_enc.registration_command(text,text,uuid,text),
  sp_enc.registration_list(text,uuid,text,int) TO salepichanga_auth_gateway;
RESET ROLE;
COMMIT;
