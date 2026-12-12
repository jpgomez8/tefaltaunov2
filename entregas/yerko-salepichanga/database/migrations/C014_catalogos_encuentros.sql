\set ON_ERROR_STOP on
BEGIN;
SET LOCAL lock_timeout = '5s';
DO $$
BEGIN
  IF current_database() <> 'salepichanga_db' OR to_regprocedure('sp_auth.lock_session(text)') IS NULL
    OR pg_get_functiondef('public.validar_cupo_inscripcion()'::regprocedure) NOT LIKE '%FOR UPDATE NOWAIT%' THEN
    RAISE EXCEPTION 'C014 requiere SalePichanga con C012 y C013';
  END IF;
END $$;

CREATE SCHEMA sp_enc AUTHORIZATION salepichanga_owner;
REVOKE ALL ON SCHEMA sp_enc FROM PUBLIC;
GRANT USAGE ON SCHEMA sp_enc TO comunidad_deportiva_app, salepichanga_auth_gateway;
GRANT USAGE ON SCHEMA sp_auth TO salepichanga_owner;
GRANT EXECUTE ON FUNCTION sp_auth.lock_session(text) TO salepichanga_owner;
-- La función de bloqueo se ejecuta con permisos del propietario de las tablas.
GRANT EXECUTE ON FUNCTION sp_auth.digest_token(text) TO salepichanga_owner;
GRANT EXECUTE ON FUNCTION public.consultar_cupos_publicados(uuid) TO salepichanga_owner;
SET LOCAL ROLE salepichanga_owner;

CREATE TABLE sp_enc.audit_context (
  pid int PRIMARY KEY,
  transaction_id xid8 NOT NULL,
  actor uuid NOT NULL
);
REVOKE ALL ON sp_enc.audit_context FROM PUBLIC;

CREATE FUNCTION sp_enc.attach_actor() RETURNS trigger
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
REVOKE ALL ON FUNCTION sp_enc.attach_actor() FROM PUBLIC;
CREATE TRIGGER trg_auditoria_y03_actor BEFORE INSERT ON public.auditoria
FOR EACH ROW EXECUTE FUNCTION sp_enc.attach_actor();

CREATE FUNCTION sp_enc.catalog(kind text, municipality uuid, page_offset int)
RETURNS SETOF jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
  SELECT item FROM (
    SELECT a.nombre AS name,a.id,to_jsonb(a) - ARRAY['activo','creado_en','actualizado_en'] AS item
    FROM public.actividades a WHERE kind='actividades' AND a.activo
    UNION ALL
    SELECT c.nombre,c.id,to_jsonb(c) - ARRAY['activo','creado_en','actualizado_en']
    FROM public.comunas c WHERE kind='comunas' AND c.activo
    UNION ALL
    SELECT l.nombre,l.id,jsonb_build_object('id',l.id,'nombre',l.nombre,'comuna_id',l.comuna_id)
    FROM public.lugares l JOIN public.comunas c ON c.id=l.comuna_id
    WHERE kind='lugares' AND l.activo AND c.activo AND (municipality IS NULL OR c.id=municipality)
  ) entries
  ORDER BY name,id LIMIT 50 OFFSET greatest(coalesce(page_offset,0),0)
$$;

CREATE FUNCTION sp_enc.public_card(e public.encuentros, available int, now_at timestamptz) RETURNS jsonb
LANGUAGE sql STABLE SET search_path=pg_catalog,pg_temp AS $$
  SELECT jsonb_build_object('id',e.id,'titulo',e.titulo,'actividad_id',e.actividad_id,
    'lugar',l.nombre,'comuna',c.nombre,'comuna_id',c.id,
    'inicio_en',e.inicio_en,'termino_en',e.termino_en,'zona_horaria',e.zona_horaria,
    'aporte_clp',e.aporte_clp,'cupos',coalesce(available,0),'estado',e.estado,
    'convocatoria',CASE WHEN e.estado<>'PUBLICADO' THEN e.estado
      WHEN e.cierre_manual_en IS NOT NULL OR now_at>=e.cierre_postulaciones_en OR now_at>=e.inicio_en THEN 'CERRADA'
      WHEN coalesce(available,0)=0 THEN 'COMPLETA' ELSE 'ABIERTA' END)
  FROM public.lugares l JOIN public.comunas c ON c.id=l.comuna_id WHERE l.id=e.lugar_id
$$;

CREATE FUNCTION sp_enc.browse(municipality uuid, activity uuid, starts_after timestamptz, starts_before timestamptz, page_offset int)
RETURNS SETOF jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
  SELECT sp_enc.public_card(e,public.consultar_cupos_publicados(e.id),statement_timestamp())
  FROM public.encuentros e JOIN public.lugares l ON l.id=e.lugar_id
  WHERE e.estado='PUBLICADO' AND e.cierre_manual_en IS NULL
    AND e.inicio_en>statement_timestamp() AND e.cierre_postulaciones_en>statement_timestamp()
    AND (municipality IS NULL OR l.comuna_id=municipality)
    AND (activity IS NULL OR e.actividad_id=activity)
    AND (starts_after IS NULL OR e.inicio_en>=starts_after)
    AND (starts_before IS NULL OR e.inicio_en<starts_before)
    AND public.consultar_cupos_publicados(e.id)>0
  ORDER BY e.inicio_en,e.id LIMIT 50 OFFSET greatest(coalesce(page_offset,0),0)
$$;

CREATE FUNCTION sp_enc.detail(encounter uuid) RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
  SELECT sp_enc.public_card(e,public.consultar_cupos_publicados(e.id),statement_timestamp())
  FROM public.encuentros e WHERE e.id=encounter AND e.publicado_en IS NOT NULL
$$;

CREATE FUNCTION sp_enc.mine(token text, page_offset int) RETURNS SETOF jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE principal uuid;
BEGIN
  SELECT l.actor INTO principal FROM sp_auth.lock_session(token) l;
  IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE='28000', MESSAGE='Sesión inválida'; END IF;
  RETURN QUERY SELECT to_jsonb(e) FROM public.encuentros e
    WHERE organizador_id=principal ORDER BY inicio_en DESC,id
    LIMIT 50 OFFSET greatest(coalesce(page_offset,0),0);
END $$;

CREATE FUNCTION sp_enc.command(token text, action text, encounter uuid, input jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE principal uuid; e public.encuentros; candidate public.encuentros;
BEGIN
  SELECT l.actor INTO principal FROM sp_auth.lock_session(token) l;
  IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE='28000', MESSAGE='Sesión inválida'; END IF;
  IF action <> 'crear' THEN
    SELECT * INTO e FROM public.encuentros WHERE id=encounter FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE='P0002', MESSAGE='Encuentro inexistente'; END IF;
    IF e.organizador_id<>principal THEN RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='Operación no autorizada'; END IF;
  END IF;

  IF action IN ('crear','editar','duplicar') THEN
    IF action='editar' AND (e.estado NOT IN ('BORRADOR','PUBLICADO') OR e.inicio_en<=clock_timestamp()
      OR (e.estado='PUBLICADO' AND input ?| ARRAY['actividad_id','lugar_id','inicio_en','termino_en','cierre_postulaciones_en'])) THEN
      RAISE EXCEPTION USING ERRCODE='23514', MESSAGE='Edición incompatible con el ciclo';
    END IF;
    IF action='duplicar' THEN
      e.descripcion := NULL;
      e.instrucciones_privadas := NULL;
      e.cierre_postulaciones_en := NULL;
    END IF;
    candidate := jsonb_populate_record(e,input - 'motivo');
    IF action IN ('crear','duplicar') OR input ? 'inicio_en' THEN
      candidate.cierre_postulaciones_en := coalesce((input->>'cierre_postulaciones_en')::timestamptz,candidate.inicio_en);
    END IF;
    IF candidate.inicio_en<=clock_timestamp()
      OR ((action IN ('crear','duplicar') OR input ? 'cierre_postulaciones_en' OR input ? 'inicio_en')
          AND candidate.cierre_postulaciones_en<=clock_timestamp())
      OR nullif(btrim(candidate.titulo),'') IS NULL
      OR NOT EXISTS(SELECT FROM public.actividades a WHERE a.id=candidate.actividad_id AND a.activo)
      OR NOT EXISTS(SELECT FROM public.lugares l JOIN public.comunas c ON c.id=l.comuna_id
        WHERE l.id=candidate.lugar_id AND l.activo AND c.activo) THEN
      RAISE EXCEPTION USING ERRCODE='22023', MESSAGE='Datos de encuentro inválidos';
    END IF;
  END IF;

  INSERT INTO sp_enc.audit_context VALUES (pg_backend_pid(),pg_current_xact_id(),principal);
  CASE action
  WHEN 'crear','duplicar' THEN
    INSERT INTO public.encuentros(organizador_id,actividad_id,lugar_id,titulo,descripcion,instrucciones_privadas,
      inicio_en,termino_en,cierre_postulaciones_en,max_participantes,vacantes_ofertadas,aporte_clp)
    VALUES(principal,candidate.actividad_id,candidate.lugar_id,btrim(candidate.titulo),candidate.descripcion,
      candidate.instrucciones_privadas,candidate.inicio_en,candidate.termino_en,candidate.cierre_postulaciones_en,
      candidate.max_participantes,candidate.vacantes_ofertadas,coalesce(candidate.aporte_clp,0)) RETURNING * INTO e;
  WHEN 'editar' THEN
    UPDATE public.encuentros SET actividad_id=candidate.actividad_id,lugar_id=candidate.lugar_id,
      titulo=btrim(candidate.titulo),descripcion=candidate.descripcion,instrucciones_privadas=candidate.instrucciones_privadas,
      inicio_en=candidate.inicio_en,termino_en=candidate.termino_en,cierre_postulaciones_en=candidate.cierre_postulaciones_en,
      max_participantes=candidate.max_participantes,vacantes_ofertadas=candidate.vacantes_ofertadas,aporte_clp=candidate.aporte_clp
    WHERE id=encounter RETURNING * INTO e;
  WHEN 'publicar' THEN SELECT * INTO e FROM public.publicar_encuentro(encounter,principal);
  WHEN 'cerrar' THEN SELECT * INTO e FROM public.cerrar_convocatoria(encounter,principal);
  WHEN 'cancelar' THEN SELECT * INTO e FROM public.cancelar_encuentro(encounter,principal,input->>'motivo');
  WHEN 'finalizar' THEN SELECT * INTO e FROM public.finalizar_encuentro(encounter,principal);
  WHEN 'invitar' THEN
    IF e.estado<>'PUBLICADO' THEN RAISE EXCEPTION USING ERRCODE='23514', MESSAGE='Encuentro no publicado'; END IF;
  ELSE RAISE EXCEPTION USING ERRCODE='22023', MESSAGE='Acción inválida';
  END CASE;
  DELETE FROM sp_enc.audit_context WHERE pid=pg_backend_pid() AND transaction_id=pg_current_xact_id();
  IF action='invitar' THEN RETURN jsonb_build_object('ruta','/encuentros/'||e.id::text); END IF;
  RETURN to_jsonb(e);
END $$;

REVOKE ALL ON ALL FUNCTIONS IN SCHEMA sp_enc FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sp_enc.catalog(text,uuid,int),sp_enc.browse(uuid,uuid,timestamptz,timestamptz,int),
  sp_enc.detail(uuid) TO comunidad_deportiva_app;
GRANT EXECUTE ON FUNCTION sp_enc.command(text,text,uuid,jsonb),sp_enc.mine(text,int) TO salepichanga_auth_gateway;
RESET ROLE;
COMMIT;
