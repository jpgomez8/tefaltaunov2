--
-- PostgreSQL database dump
--

\restrict VnRUm9k1QabQ34xTVNtoAeHVahAvQWPfgKECIMs0XpRhKBKCx6hVCi4XtHkNcaC

-- Dumped from database version 18.6
-- Dumped by pg_dump version 18.6

SET statement_timeout = 0;
SET lock_timeout = 0;
SET idle_in_transaction_session_timeout = 0;
SET transaction_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', false);
SET check_function_bodies = false;
SET xmloption = content;
SET client_min_messages = warning;
SET row_security = off;

--
-- Name: actualizar_fecha_modificacion(); Type: FUNCTION; Schema: public; Owner: salepichanga_owner
--

CREATE FUNCTION public.actualizar_fecha_modificacion() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
BEGIN
    NEW.actualizado_en := NOW();

    RETURN NEW;
END;
$$;


ALTER FUNCTION public.actualizar_fecha_modificacion() OWNER TO salepichanga_owner;

--
-- Name: asignar_encuentro_reconfirmacion(); Type: FUNCTION; Schema: public; Owner: salepichanga_owner
--

CREATE FUNCTION public.asignar_encuentro_reconfirmacion() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
BEGIN
    IF NEW.encuentro_id IS NULL THEN
        SELECT r.encuentro_id INTO NEW.encuentro_id
        FROM public.reprogramaciones r WHERE r.id = NEW.reprogramacion_id;
        IF NOT FOUND THEN RAISE foreign_key_violation USING MESSAGE = 'La revisión no existe'; END IF;
    END IF;
    RETURN NEW;
END;
$$;


ALTER FUNCTION public.asignar_encuentro_reconfirmacion() OWNER TO salepichanga_owner;

--
-- Name: auditar_revision_horario(); Type: FUNCTION; Schema: public; Owner: salepichanga_owner
--

CREATE FUNCTION public.auditar_revision_horario() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
DECLARE
    anteriores jsonb;
    nuevos jsonb;
    entidad uuid;
BEGIN
    IF TG_TABLE_NAME = 'reprogramaciones' THEN
        IF TG_OP <> 'INSERT' THEN
            anteriores := to_jsonb(OLD) - ARRAY['motivo','aplicando'];
            entidad := OLD.id;
        END IF;
        IF TG_OP <> 'DELETE' THEN
            nuevos := to_jsonb(NEW) - ARRAY['motivo','aplicando'];
            entidad := NEW.id;
        END IF;
    ELSE
        IF TG_OP <> 'INSERT' THEN
            anteriores := to_jsonb(OLD);
            entidad := OLD.reprogramacion_id;
        END IF;
        IF TG_OP <> 'DELETE' THEN
            nuevos := to_jsonb(NEW);
            entidad := NEW.reprogramacion_id;
        END IF;
    END IF;
    IF TG_OP <> 'UPDATE' OR anteriores IS DISTINCT FROM nuevos THEN
        INSERT INTO public.auditoria(entidad, entidad_id, accion, datos_anteriores, datos_nuevos)
        VALUES (TG_TABLE_NAME, entidad, TG_OP, anteriores, nuevos);
    END IF;
    RETURN NULL;
END;
$$;


ALTER FUNCTION public.auditar_revision_horario() OWNER TO salepichanga_owner;

SET default_tablespace = '';

SET default_table_access_method = heap;

--
-- Name: encuentros; Type: TABLE; Schema: public; Owner: salepichanga_owner
--

CREATE TABLE public.encuentros (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    organizador_id uuid NOT NULL,
    actividad_id uuid NOT NULL,
    lugar_id uuid NOT NULL,
    titulo character varying(150) NOT NULL,
    descripcion text,
    instrucciones_privadas text,
    inicio_en timestamp with time zone NOT NULL,
    termino_en timestamp with time zone NOT NULL,
    cierre_postulaciones_en timestamp with time zone NOT NULL,
    cierre_manual_en timestamp with time zone,
    zona_horaria character varying(100) DEFAULT 'America/Santiago'::character varying NOT NULL,
    max_participantes integer NOT NULL,
    vacantes_ofertadas integer NOT NULL,
    aporte_clp integer DEFAULT 0 NOT NULL,
    estado character varying(20) DEFAULT 'BORRADOR'::character varying NOT NULL,
    publicado_en timestamp with time zone,
    cancelado_en timestamp with time zone,
    motivo_cancelacion text,
    creado_en timestamp with time zone DEFAULT now() NOT NULL,
    actualizado_en timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT chk_encuentro_aporte CHECK ((aporte_clp >= 0)),
    CONSTRAINT chk_encuentro_capacidad CHECK ((max_participantes > 0)),
    CONSTRAINT chk_encuentro_cierre CHECK ((cierre_postulaciones_en <= inicio_en)),
    CONSTRAINT chk_encuentro_estado CHECK (((estado)::text = ANY ((ARRAY['BORRADOR'::character varying, 'PUBLICADO'::character varying, 'FINALIZADO'::character varying, 'CANCELADO'::character varying])::text[]))),
    CONSTRAINT chk_encuentro_horario CHECK ((termino_en > inicio_en)),
    CONSTRAINT chk_encuentro_vacantes CHECK (((vacantes_ofertadas > 0) AND (vacantes_ofertadas <= max_participantes)))
);


ALTER TABLE public.encuentros OWNER TO salepichanga_owner;

--
-- Name: cancelar_encuentro(uuid, uuid, text); Type: FUNCTION; Schema: public; Owner: salepichanga_owner
--

CREATE FUNCTION public.cancelar_encuentro(p_encuentro_id uuid, p_organizador_id uuid, p_motivo text) RETURNS public.encuentros
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
DECLARE
    v_encuentro public.encuentros%ROWTYPE;
BEGIN
    SELECT *
    INTO v_encuentro
    FROM public.encuentros
    WHERE id = p_encuentro_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'El encuentro no existe';
    END IF;

    IF v_encuentro.organizador_id
       IS DISTINCT FROM p_organizador_id THEN
        RAISE EXCEPTION 'Operacion no autorizada';
    END IF;

    IF v_encuentro.estado = 'CANCELADO' THEN
        RETURN v_encuentro;
    END IF;

    IF v_encuentro.estado NOT IN ('BORRADOR', 'PUBLICADO')
       OR v_encuentro.inicio_en <= clock_timestamp() THEN
        RAISE EXCEPTION 'El encuentro no puede cancelarse';
    END IF;

    IF p_motivo IS NULL OR TRIM(p_motivo) = '' THEN
        RAISE EXCEPTION 'Debe indicar un motivo';
    END IF;

    UPDATE public.encuentros
    SET estado = 'CANCELADO',
        motivo_cancelacion = p_motivo
    WHERE id = p_encuentro_id
    RETURNING * INTO v_encuentro;

    RETURN v_encuentro;
END;
$$;


ALTER FUNCTION public.cancelar_encuentro(p_encuentro_id uuid, p_organizador_id uuid, p_motivo text) OWNER TO salepichanga_owner;

--
-- Name: cancelar_inscripciones_encuentro(); Type: FUNCTION; Schema: public; Owner: salepichanga_owner
--

CREATE FUNCTION public.cancelar_inscripciones_encuentro() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
BEGIN
    IF NEW.estado = 'CANCELADO'
       AND OLD.estado IS DISTINCT FROM NEW.estado THEN
        UPDATE public.reconfirmaciones c SET respuesta = CASE WHEN r.reserva_hasta <= NEW.cancelado_en
            THEN 'VENCIDA' ELSE 'CANCELADA' END,
            respondida_en = least(r.reserva_hasta, NEW.cancelado_en)
        FROM public.reprogramaciones r WHERE c.reprogramacion_id = r.id
          AND r.encuentro_id = NEW.id AND c.respuesta = 'PENDIENTE';

        UPDATE public.inscripciones
        SET
            estado = 'CANCELADA_PARTIDO',
            cancelada_en = NOW(),
            motivo_cancelacion = 'Encuentro cancelado'
        WHERE encuentro_id = NEW.id
          AND estado IN (
              'PENDIENTE',
              'CONFIRMADA'
          );

    END IF;

    RETURN NEW;
END;
$$;


ALTER FUNCTION public.cancelar_inscripciones_encuentro() OWNER TO salepichanga_owner;

--
-- Name: cerrar_convocatoria(uuid, uuid); Type: FUNCTION; Schema: public; Owner: salepichanga_owner
--

CREATE FUNCTION public.cerrar_convocatoria(p_encuentro_id uuid, p_organizador_id uuid) RETURNS public.encuentros
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
DECLARE
    v_encuentro public.encuentros%ROWTYPE;
    v_fecha TIMESTAMPTZ;
BEGIN
    SELECT *
    INTO v_encuentro
    FROM public.encuentros
    WHERE id = p_encuentro_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'El encuentro no existe';
    END IF;

    IF v_encuentro.organizador_id
       IS DISTINCT FROM p_organizador_id THEN
        RAISE EXCEPTION 'Operacion no autorizada';
    END IF;

    IF v_encuentro.cierre_manual_en IS NOT NULL THEN
        RETURN v_encuentro;
    END IF;

    v_fecha := clock_timestamp();

    IF v_encuentro.estado <> 'PUBLICADO'
       OR v_encuentro.inicio_en <= v_fecha
       OR v_encuentro.cierre_postulaciones_en <= v_fecha THEN
        RAISE EXCEPTION 'La convocatoria no esta abierta';
    END IF;

    UPDATE public.encuentros
    SET cierre_manual_en = v_fecha
    WHERE id = p_encuentro_id
    RETURNING * INTO v_encuentro;

    UPDATE public.inscripciones
    SET estado = 'VENCIDA'
    WHERE encuentro_id = p_encuentro_id
      AND estado = 'PENDIENTE';

    RETURN v_encuentro;
END;
$$;


ALTER FUNCTION public.cerrar_convocatoria(p_encuentro_id uuid, p_organizador_id uuid) OWNER TO salepichanga_owner;

--
-- Name: confirmacion_vigente(uuid, timestamp with time zone, boolean); Type: FUNCTION; Schema: public; Owner: salepichanga_owner
--

CREATE FUNCTION public.confirmacion_vigente(p_inscripcion uuid, p_instante timestamp with time zone, p_asistencia boolean) RETURNS boolean
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT coalesce((
        SELECT c.respuesta = 'ACEPTADA'
               OR (NOT p_asistencia AND c.respuesta = 'PENDIENTE' AND p_instante < r.reserva_hasta)
        FROM public.reconfirmaciones c JOIN public.reprogramaciones r ON r.id = c.reprogramacion_id
        WHERE c.inscripcion_id = p_inscripcion
        ORDER BY r.orden DESC LIMIT 1
    ), true);
$$;


ALTER FUNCTION public.confirmacion_vigente(p_inscripcion uuid, p_instante timestamp with time zone, p_asistencia boolean) OWNER TO salepichanga_owner;

--
-- Name: inscripciones; Type: TABLE; Schema: public; Owner: salepichanga_owner
--

CREATE TABLE public.inscripciones (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    encuentro_id uuid NOT NULL,
    usuario_id uuid NOT NULL,
    estado character varying(30) DEFAULT 'PENDIENTE'::character varying NOT NULL,
    mensaje text,
    postulada_en timestamp with time zone DEFAULT now() NOT NULL,
    confirmada_en timestamp with time zone,
    resuelta_en timestamp with time zone,
    resuelta_por uuid,
    cancelada_en timestamp with time zone,
    motivo_cancelacion text,
    actualizado_en timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT chk_inscripcion_confirmacion CHECK ((((estado)::text <> 'CONFIRMADA'::text) OR (confirmada_en IS NOT NULL))),
    CONSTRAINT chk_inscripcion_estado CHECK (((estado)::text = ANY ((ARRAY['PENDIENTE'::character varying, 'CONFIRMADA'::character varying, 'RECHAZADA'::character varying, 'RETIRADA'::character varying, 'VENCIDA'::character varying, 'BAJA_JUGADOR'::character varying, 'CANCELADA_PARTIDO'::character varying])::text[])))
);


ALTER TABLE public.inscripciones OWNER TO salepichanga_owner;

--
-- Name: confirmar_inscripcion(uuid, uuid); Type: FUNCTION; Schema: public; Owner: salepichanga_owner
--

CREATE FUNCTION public.confirmar_inscripcion(p_inscripcion_id uuid, p_organizador_id uuid) RETURNS public.inscripciones
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
DECLARE
    v_encuentro_id UUID;
    v_encuentro public.encuentros%ROWTYPE;
    v_inscripcion public.inscripciones%ROWTYPE;
BEGIN
    SELECT encuentro_id
    INTO v_encuentro_id
    FROM public.inscripciones
    WHERE id = p_inscripcion_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'La inscripcion no existe';
    END IF;

    -- Bloquear primero el encuentro.
    SELECT *
    INTO v_encuentro
    FROM public.encuentros
    WHERE id = v_encuentro_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'El encuentro no existe';
    END IF;

    IF v_encuentro.organizador_id
       IS DISTINCT FROM p_organizador_id THEN
        RAISE EXCEPTION
            'No autorizado para confirmar jugadores';
    END IF;

    -- Bloquear posteriormente la inscripcion.
    SELECT *
    INTO v_inscripcion
    FROM public.inscripciones
    WHERE id = p_inscripcion_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'La inscripcion no existe';
    END IF;

    -- Permitir reintentos sin duplicar confirmaciones.
    IF v_inscripcion.estado = 'CONFIRMADA' THEN
        RETURN v_inscripcion;
    END IF;

    IF v_inscripcion.estado <> 'PENDIENTE' THEN
        RAISE EXCEPTION
            'La inscripcion no se encuentra pendiente';
    END IF;

    IF v_encuentro.estado <> 'PUBLICADO'
       OR v_encuentro.cierre_manual_en IS NOT NULL
       OR v_encuentro.inicio_en <= clock_timestamp()
       OR v_encuentro.cierre_postulaciones_en
          <= clock_timestamp() THEN

        RAISE EXCEPTION
            'La convocatoria se encuentra cerrada';
    END IF;

    IF public.obtener_cupos_disponibles(
        v_encuentro_id
    ) <= 0 THEN
        RAISE EXCEPTION
            'No existen cupos disponibles';
    END IF;

    UPDATE public.inscripciones
    SET estado = 'CONFIRMADA',
        resuelta_por = p_organizador_id
    WHERE id = p_inscripcion_id
    RETURNING * INTO v_inscripcion;

    RETURN v_inscripcion;
END;
$$;


ALTER FUNCTION public.confirmar_inscripcion(p_inscripcion_id uuid, p_organizador_id uuid) OWNER TO salepichanga_owner;

--
-- Name: consultar_cupos_publicados(uuid); Type: FUNCTION; Schema: public; Owner: salepichanga_consulta_cupos
--

CREATE FUNCTION public.consultar_cupos_publicados(p_encuentro uuid) RETURNS integer
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
    SELECT public.obtener_cupos_efectivos(e.id)
    FROM public.encuentros e WHERE e.id = p_encuentro AND e.estado = 'PUBLICADO';
$$;


ALTER FUNCTION public.consultar_cupos_publicados(p_encuentro uuid) OWNER TO salepichanga_consulta_cupos;

--
-- Name: FUNCTION consultar_cupos_publicados(p_encuentro uuid); Type: COMMENT; Schema: public; Owner: salepichanga_consulta_cupos
--

COMMENT ON FUNCTION public.consultar_cupos_publicados(p_encuentro uuid) IS 'Solo encuentros publicados: NULL si no es visible o no existe; cero si no hay postulaciones disponibles.';


--
-- Name: dar_baja_inscripcion(uuid, uuid); Type: FUNCTION; Schema: public; Owner: salepichanga_owner
--

CREATE FUNCTION public.dar_baja_inscripcion(p_inscripcion_id uuid, p_usuario_id uuid) RETURNS public.inscripciones
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
DECLARE
    v_encuentro_id UUID;
    v_encuentro public.encuentros%ROWTYPE;
    v_inscripcion public.inscripciones%ROWTYPE;
BEGIN
    SELECT encuentro_id
    INTO v_encuentro_id
    FROM public.inscripciones
    WHERE id = p_inscripcion_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'La inscripcion no existe';
    END IF;

    SELECT *
    INTO v_encuentro
    FROM public.encuentros
    WHERE id = v_encuentro_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'El encuentro no existe';
    END IF;

    SELECT *
    INTO v_inscripcion
    FROM public.inscripciones
    WHERE id = p_inscripcion_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'La inscripcion no existe';
    END IF;

    IF v_inscripcion.usuario_id
       IS DISTINCT FROM p_usuario_id THEN
        RAISE EXCEPTION 'Operacion no autorizada';
    END IF;

    IF v_inscripcion.estado = 'BAJA_JUGADOR' THEN
        RETURN v_inscripcion;
    END IF;

    IF v_inscripcion.estado <> 'CONFIRMADA' THEN
        RAISE EXCEPTION 'La inscripcion no esta confirmada';
    END IF;

    IF v_encuentro.estado <> 'PUBLICADO'
       OR v_encuentro.inicio_en <= clock_timestamp() THEN
        RAISE EXCEPTION 'No se permite cancelar la participacion';
    END IF;

    UPDATE public.inscripciones
    SET estado = 'BAJA_JUGADOR'
    WHERE id = p_inscripcion_id
    RETURNING * INTO v_inscripcion;

    RETURN v_inscripcion;
END;
$$;


ALTER FUNCTION public.dar_baja_inscripcion(p_inscripcion_id uuid, p_usuario_id uuid) OWNER TO salepichanga_owner;

--
-- Name: finalizar_encuentro(uuid, uuid); Type: FUNCTION; Schema: public; Owner: salepichanga_owner
--

CREATE FUNCTION public.finalizar_encuentro(p_encuentro_id uuid, p_organizador_id uuid) RETURNS public.encuentros
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
DECLARE
    encuentro public.encuentros%ROWTYPE;
BEGIN
    SELECT * INTO encuentro FROM public.encuentros
    WHERE id = p_encuentro_id FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'El encuentro no existe'; END IF;
    IF encuentro.organizador_id IS DISTINCT FROM p_organizador_id THEN
        RAISE EXCEPTION 'Operacion no autorizada';
    END IF;
    IF encuentro.estado = 'FINALIZADO' THEN RETURN encuentro; END IF;
    IF encuentro.estado <> 'PUBLICADO' THEN
        RAISE EXCEPTION 'Transición de encuentro no permitida' USING ERRCODE = '23514';
    END IF;
    UPDATE public.encuentros SET estado = 'FINALIZADO'
    WHERE id = p_encuentro_id RETURNING * INTO STRICT encuentro;
    RETURN encuentro;
END;
$$;


ALTER FUNCTION public.finalizar_encuentro(p_encuentro_id uuid, p_organizador_id uuid) OWNER TO salepichanga_owner;

--
-- Name: obtener_cupos_disponibles(uuid); Type: FUNCTION; Schema: public; Owner: salepichanga_owner
--

CREATE FUNCTION public.obtener_cupos_disponibles(p_encuentro_id uuid) RETURNS integer
    LANGUAGE sql
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
    WITH instante AS MATERIALIZED (SELECT clock_timestamp() AS ahora)
    SELECT GREATEST(
        e.vacantes_ofertadas - (
            SELECT COUNT(*)::INTEGER
            FROM public.inscripciones i
            WHERE i.encuentro_id = e.id
              AND i.estado = 'CONFIRMADA'
              AND public.confirmacion_vigente(i.id, instante.ahora, false)
        ),
        0
    )
    FROM public.encuentros e CROSS JOIN instante
    WHERE e.id = p_encuentro_id;
$$;


ALTER FUNCTION public.obtener_cupos_disponibles(p_encuentro_id uuid) OWNER TO salepichanga_owner;

--
-- Name: obtener_cupos_efectivos(uuid); Type: FUNCTION; Schema: public; Owner: salepichanga_owner
--

CREATE FUNCTION public.obtener_cupos_efectivos(p_encuentro_id uuid) RETURNS integer
    LANGUAGE sql
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
    WITH instante AS MATERIALIZED (SELECT clock_timestamp() AS ahora)
    SELECT CASE
        WHEN e.estado = 'PUBLICADO'
         AND e.inicio_en > instante.ahora
         AND e.cierre_postulaciones_en > instante.ahora
         AND e.cierre_manual_en IS NULL
         AND NOT public.reconfirmaciones_pendientes(e.id, instante.ahora)
        THEN public.obtener_cupos_disponibles(e.id)
        ELSE 0
    END
    FROM public.encuentros e CROSS JOIN instante
    WHERE e.id = p_encuentro_id;
$$;


ALTER FUNCTION public.obtener_cupos_efectivos(p_encuentro_id uuid) OWNER TO salepichanga_owner;

--
-- Name: FUNCTION obtener_cupos_efectivos(p_encuentro_id uuid); Type: COMMENT; Schema: public; Owner: salepichanga_owner
--

COMMENT ON FUNCTION public.obtener_cupos_efectivos(p_encuentro_id uuid) IS 'NULL si el encuentro no existe; cero si no admite postulaciones. Vigencia al consultar.';


--
-- Name: publicar_encuentro(uuid, uuid); Type: FUNCTION; Schema: public; Owner: salepichanga_owner
--

CREATE FUNCTION public.publicar_encuentro(p_encuentro_id uuid, p_organizador_id uuid) RETURNS public.encuentros
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
DECLARE
    encuentro public.encuentros%ROWTYPE;
BEGIN
    SELECT * INTO encuentro FROM public.encuentros
    WHERE id = p_encuentro_id FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'El encuentro no existe'; END IF;
    IF encuentro.organizador_id IS DISTINCT FROM p_organizador_id THEN
        RAISE EXCEPTION 'Operacion no autorizada';
    END IF;
    IF encuentro.estado = 'PUBLICADO' THEN RETURN encuentro; END IF;
    IF encuentro.estado <> 'BORRADOR' THEN
        RAISE EXCEPTION 'Transición de encuentro no permitida' USING ERRCODE = '23514';
    END IF;
    UPDATE public.encuentros SET estado = 'PUBLICADO'
    WHERE id = p_encuentro_id RETURNING * INTO STRICT encuentro;
    RETURN encuentro;
END;
$$;


ALTER FUNCTION public.publicar_encuentro(p_encuentro_id uuid, p_organizador_id uuid) OWNER TO salepichanga_owner;

--
-- Name: rechazar_escritura_repeatable_read(); Type: FUNCTION; Schema: public; Owner: salepichanga_owner
--

CREATE FUNCTION public.rechazar_escritura_repeatable_read() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
BEGIN
    IF current_setting('transaction_isolation')='repeatable read' THEN
        RAISE EXCEPTION 'Aislamiento no admitido para escrituras de encuentros'
            USING ERRCODE='0A000', HINT='Inicie una nueva transacción READ COMMITTED.';
    END IF;
    RETURN NULL;
END;
$$;


ALTER FUNCTION public.rechazar_escritura_repeatable_read() OWNER TO salepichanga_owner;

--
-- Name: reconfirmaciones_pendientes(uuid, timestamp with time zone); Type: FUNCTION; Schema: public; Owner: salepichanga_owner
--

CREATE FUNCTION public.reconfirmaciones_pendientes(p_encuentro uuid, p_instante timestamp with time zone) RETURNS boolean
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT EXISTS (
        SELECT FROM public.reconfirmaciones c JOIN public.reprogramaciones r ON r.id = c.reprogramacion_id
        JOIN public.inscripciones i ON i.id = c.inscripcion_id
        WHERE r.encuentro_id = p_encuentro AND c.respuesta = 'PENDIENTE'
          AND i.estado = 'CONFIRMADA' AND p_instante < r.reserva_hasta
    );
$$;


ALTER FUNCTION public.reconfirmaciones_pendientes(p_encuentro uuid, p_instante timestamp with time zone) OWNER TO salepichanga_owner;

--
-- Name: registrar_auditoria(); Type: FUNCTION; Schema: public; Owner: salepichanga_owner
--

CREATE FUNCTION public.registrar_auditoria() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
DECLARE
    v_anteriores JSONB;
    v_nuevos JSONB;
    v_entidad_id UUID;

    v_campos_excluidos TEXT[] := ARRAY[
        'password_hash',
        'token_hash',
        'email',
        'telefono',
        'direccion_ip',
        'user_agent',
        'instrucciones_privadas',
        'descripcion',
        'observaciones',
        'mensaje',
        'motivo_revision',
        'motivo_resolucion',
        'motivo_cancelacion',
        'resolucion'
    ];
BEGIN
    IF TG_OP = 'INSERT' THEN

        v_entidad_id := NEW.id;
        v_nuevos := to_jsonb(NEW) - v_campos_excluidos;

    ELSIF TG_OP = 'UPDATE' THEN

        v_entidad_id := NEW.id;
        v_anteriores := to_jsonb(OLD) - v_campos_excluidos;
        v_nuevos := to_jsonb(NEW) - v_campos_excluidos;

    ELSIF TG_OP = 'DELETE' THEN

        v_entidad_id := OLD.id;
        v_anteriores := to_jsonb(OLD) - v_campos_excluidos;

    END IF;

    INSERT INTO public.auditoria (
        entidad,
        entidad_id,
        accion,
        datos_anteriores,
        datos_nuevos,
        creado_en
    )
    VALUES (
        TG_TABLE_NAME,
        v_entidad_id,
        TG_OP,
        v_anteriores,
        v_nuevos,
        NOW()
    );

    IF TG_OP = 'DELETE' THEN
        RETURN OLD;
    END IF;

    RETURN NEW;
END;
$$;


ALTER FUNCTION public.registrar_auditoria() OWNER TO salepichanga_owner;

--
-- Name: registrar_contexto_tecnico(); Type: FUNCTION; Schema: public; Owner: salepichanga_owner
--

CREATE FUNCTION public.registrar_contexto_tecnico() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
BEGIN
    NEW.rol_conexion := session_user;
    NEW.rol_ejecucion := current_user;
    RETURN NEW;
END;
$$;


ALTER FUNCTION public.registrar_contexto_tecnico() OWNER TO salepichanga_owner;

--
-- Name: reprogramar_encuentro(uuid, uuid, uuid, text, timestamp with time zone, timestamp with time zone, timestamp with time zone, integer); Type: FUNCTION; Schema: public; Owner: salepichanga_owner
--

CREATE FUNCTION public.reprogramar_encuentro(p_solicitud uuid, p_encuentro uuid, p_responsable uuid, p_motivo text, p_inicio timestamp with time zone, p_termino timestamp with time zone, p_cierre timestamp with time zone, p_reserva_segundos integer DEFAULT 86400) RETURNS uuid
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    e public.encuentros%ROWTYPE;
    anterior public.reprogramaciones%ROWTYPE;
    instante timestamptz;
    limite timestamptz;
BEGIN
    SELECT * INTO e FROM public.encuentros WHERE id = p_encuentro FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'El encuentro no existe'; END IF;
    IF e.organizador_id IS DISTINCT FROM p_responsable THEN
        RAISE EXCEPTION 'Operacion no autorizada';
    END IF;
    IF p_solicitud IS NULL OR p_motivo IS NULL OR btrim(p_motivo) = ''
       OR p_inicio IS NULL OR p_termino IS NULL OR p_cierre IS NULL
       OR p_reserva_segundos IS NULL OR p_reserva_segundos NOT BETWEEN 1 AND 86400 THEN
        RAISE EXCEPTION 'Argumentos de reprogramación inválidos' USING ERRCODE = '22023';
    END IF;
    SELECT * INTO anterior FROM public.reprogramaciones WHERE id = p_solicitud;
    IF FOUND THEN
        IF ROW(anterior.encuentro_id, anterior.responsable_id, anterior.motivo,
               anterior.inicio_nuevo, anterior.termino_nuevo, anterior.cierre_nuevo, anterior.reserva_segundos)
           IS DISTINCT FROM ROW(p_encuentro, p_responsable, p_motivo, p_inicio, p_termino, p_cierre, p_reserva_segundos) THEN
            RAISE EXCEPTION 'La solicitud ya se usó con argumentos diferentes' USING ERRCODE = '22023';
        END IF;
        RETURN anterior.id;
    END IF;

    instante := clock_timestamp();
    IF e.estado <> 'PUBLICADO' OR e.inicio_en <= instante OR p_cierre <= instante
       OR p_inicio <= instante OR p_termino <= p_inicio OR p_cierre > p_inicio
       OR ROW(e.inicio_en, e.termino_en, e.cierre_postulaciones_en) =
          ROW(p_inicio, p_termino, p_cierre)
       OR EXISTS (
          SELECT FROM public.asistencias a JOIN public.inscripciones i ON i.id = a.inscripcion_id
          WHERE i.encuentro_id = e.id
       ) THEN
        RAISE EXCEPTION 'Horario o estado incompatible con reprogramación' USING ERRCODE = '23514';
    END IF;
    limite := least(instante + make_interval(secs => p_reserva_segundos), p_cierre, p_inicio);

    INSERT INTO public.reprogramaciones (
        id, encuentro_id, responsable_id, motivo, creada_en, inicio_anterior, termino_anterior,
        cierre_anterior, inicio_nuevo, termino_nuevo, cierre_nuevo, reserva_hasta, reserva_segundos
    ) VALUES (p_solicitud, e.id, p_responsable, p_motivo, instante, e.inicio_en, e.termino_en,
              e.cierre_postulaciones_en, p_inicio, p_termino, p_cierre, limite, p_reserva_segundos);

    -- Seleccionar primero las confirmaciones vigentes en la revisión previa.
    INSERT INTO public.reconfirmaciones (reprogramacion_id, inscripcion_id)
    SELECT p_solicitud, i.id FROM public.inscripciones i
    WHERE i.encuentro_id = e.id AND i.estado = 'CONFIRMADA'
      AND public.confirmacion_vigente(i.id, instante, false);

    UPDATE public.reconfirmaciones c SET respuesta =
        CASE WHEN instante >= r.reserva_hasta THEN 'VENCIDA' ELSE 'SUSTITUIDA' END,
        respondida_en = CASE WHEN instante >= r.reserva_hasta THEN r.reserva_hasta ELSE instante END
    FROM public.reprogramaciones r WHERE r.id = c.reprogramacion_id
      AND r.encuentro_id = e.id AND r.id <> p_solicitud AND c.respuesta = 'PENDIENTE';

    UPDATE public.encuentros SET inicio_en = p_inicio, termino_en = p_termino,
           cierre_postulaciones_en = p_cierre WHERE id = e.id;
    UPDATE public.reprogramaciones SET aplicando = false WHERE id = p_solicitud;
    RETURN p_solicitud;
END;
$$;


ALTER FUNCTION public.reprogramar_encuentro(p_solicitud uuid, p_encuentro uuid, p_responsable uuid, p_motivo text, p_inicio timestamp with time zone, p_termino timestamp with time zone, p_cierre timestamp with time zone, p_reserva_segundos integer) OWNER TO salepichanga_owner;

--
-- Name: responder_reconfirmacion(uuid, uuid, uuid, boolean); Type: FUNCTION; Schema: public; Owner: salepichanga_owner
--

CREATE FUNCTION public.responder_reconfirmacion(p_revision uuid, p_inscripcion uuid, p_jugador uuid, p_aceptar boolean) RETURNS text
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    e public.encuentros%ROWTYPE;
    revision public.reprogramaciones%ROWTYPE;
    resultado text;
    instante timestamptz;
BEGIN
    IF p_aceptar IS NULL THEN RAISE EXCEPTION 'Respuesta requerida' USING ERRCODE = '22023'; END IF;
    SELECT * INTO revision FROM public.reprogramaciones WHERE id = p_revision;
    IF NOT FOUND THEN RAISE EXCEPTION 'La revisión no existe'; END IF;
    SELECT * INTO e FROM public.encuentros WHERE id = revision.encuentro_id FOR UPDATE;
    SELECT c.respuesta INTO resultado FROM public.reconfirmaciones c
    JOIN public.inscripciones i ON i.id = c.inscripcion_id
    WHERE c.reprogramacion_id = p_revision AND c.inscripcion_id = p_inscripcion
      AND i.usuario_id = p_jugador AND i.encuentro_id = e.id AND i.estado = 'CONFIRMADA';
    IF NOT FOUND THEN RAISE EXCEPTION 'Reconfirmación no disponible'; END IF;
    IF resultado <> 'PENDIENTE' THEN RETURN resultado; END IF;
    instante := clock_timestamp();
    IF instante >= revision.reserva_hasta THEN
        resultado := 'VENCIDA';
    ELSIF e.estado <> 'PUBLICADO' OR instante >= e.inicio_en THEN
        RAISE EXCEPTION 'El encuentro no admite respuestas' USING ERRCODE = '23514';
    ELSE
        resultado := CASE WHEN p_aceptar THEN 'ACEPTADA' ELSE 'RECHAZADA' END;
    END IF;
    UPDATE public.reconfirmaciones SET respuesta = resultado,
        respondida_en = CASE WHEN resultado = 'VENCIDA' THEN revision.reserva_hasta ELSE instante END
    WHERE reprogramacion_id = p_revision AND inscripcion_id = p_inscripcion;
    RETURN resultado;
END;
$$;


ALTER FUNCTION public.responder_reconfirmacion(p_revision uuid, p_inscripcion uuid, p_jugador uuid, p_aceptar boolean) OWNER TO salepichanga_owner;

--
-- Name: validar_asistencia(); Type: FUNCTION; Schema: public; Owner: salepichanga_owner
--

CREATE FUNCTION public.validar_asistencia() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
DECLARE
    v_inscripcion RECORD;
BEGIN
    IF TG_OP = 'UPDATE' AND NEW.inscripcion_id IS DISTINCT FROM OLD.inscripcion_id THEN
        RAISE EXCEPTION 'No se puede reasignar una asistencia' USING ERRCODE = '23514';
    END IF;
    SELECT
        i.estado AS estado_inscripcion,
        i.confirmada_en,
        i.cancelada_en,
        e.estado AS estado_encuentro,
        e.inicio_en,
        e.termino_en
    INTO v_inscripcion
    FROM public.inscripciones i
    INNER JOIN public.encuentros e
        ON e.id = i.encuentro_id
    WHERE i.id = NEW.inscripcion_id
    FOR UPDATE OF e;

    IF NOT FOUND THEN
        RAISE EXCEPTION
            'La inscripcion no existe';
    END IF;

    IF v_inscripcion.estado_encuentro <> 'FINALIZADO' THEN
        RAISE EXCEPTION
            'El encuentro no permite registrar asistencia';
    END IF;

    IF v_inscripcion.estado_inscripcion <> 'CONFIRMADA'
       OR v_inscripcion.confirmada_en IS NULL
       OR v_inscripcion.confirmada_en > v_inscripcion.inicio_en
       OR v_inscripcion.cancelada_en IS NOT NULL
       OR NOT public.confirmacion_vigente(NEW.inscripcion_id, clock_timestamp(), true) THEN
        RAISE EXCEPTION
            'El jugador no posee una confirmacion valida';
    END IF;

    IF v_inscripcion.termino_en > clock_timestamp() THEN
        RAISE EXCEPTION
            'El encuentro aun no ha terminado';
    END IF;

    RETURN NEW;
END;
$$;


ALTER FUNCTION public.validar_asistencia() OWNER TO salepichanga_owner;

--
-- Name: validar_capacidad_encuentro(); Type: FUNCTION; Schema: public; Owner: salepichanga_owner
--

CREATE FUNCTION public.validar_capacidad_encuentro() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
DECLARE
    v_confirmados INTEGER;
BEGIN
    IF NEW.max_participantes <= 0 THEN
        RAISE EXCEPTION
            'La capacidad debe ser mayor que cero';
    END IF;

    IF NEW.vacantes_ofertadas <= 0
       OR NEW.vacantes_ofertadas > NEW.max_participantes THEN
        RAISE EXCEPTION
            'Cantidad de vacantes invalida';
    END IF;

    IF TG_OP = 'UPDATE' THEN
        SELECT COUNT(*)::INTEGER
        INTO v_confirmados
        FROM public.inscripciones
        WHERE encuentro_id = OLD.id
          AND estado = 'CONFIRMADA'
          AND public.confirmacion_vigente(id, clock_timestamp(), false);

        IF NEW.vacantes_ofertadas < v_confirmados THEN
            RAISE EXCEPTION
                'Las vacantes no pueden ser inferiores a los jugadores confirmados';
        END IF;
    END IF;

    RETURN NEW;
END;
$$;


ALTER FUNCTION public.validar_capacidad_encuentro() OWNER TO salepichanga_owner;

--
-- Name: validar_ciclo_encuentro(); Type: FUNCTION; Schema: public; Owner: salepichanga_owner
--

CREATE FUNCTION public.validar_ciclo_encuentro() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
DECLARE
    instante timestamptz := clock_timestamp();
BEGIN
    IF TG_OP = 'INSERT' THEN
        IF NEW.estado <> 'BORRADOR' OR NEW.publicado_en IS NOT NULL
           OR NEW.cancelado_en IS NOT NULL OR NEW.motivo_cancelacion IS NOT NULL
           OR NEW.cierre_manual_en IS NOT NULL THEN
            RAISE EXCEPTION 'El encuentro debe comenzar como borrador sin marcas de ciclo'
                USING ERRCODE = '23514';
        END IF;
        RETURN NEW;
    END IF;

    IF OLD.estado IN ('FINALIZADO', 'CANCELADO') THEN
        IF (to_jsonb(NEW) - 'actualizado_en') IS DISTINCT FROM (to_jsonb(OLD) - 'actualizado_en') THEN
            RAISE EXCEPTION 'Un encuentro terminal no admite modificaciones ordinarias'
                USING ERRCODE = '23514';
        END IF;
        RETURN NEW;
    END IF;
    IF ROW(NEW.inicio_en, NEW.termino_en, NEW.cierre_postulaciones_en, NEW.zona_horaria)
       IS DISTINCT FROM ROW(OLD.inicio_en, OLD.termino_en, OLD.cierre_postulaciones_en, OLD.zona_horaria)
       AND EXISTS (SELECT FROM public.inscripciones
                   WHERE encuentro_id = OLD.id AND confirmada_en IS NOT NULL)
       AND NOT EXISTS (
           SELECT FROM public.reprogramaciones r
           WHERE r.encuentro_id = OLD.id AND r.aplicando AND OLD.estado = 'PUBLICADO'
             AND NEW.estado = OLD.estado AND NEW.zona_horaria = OLD.zona_horaria
             AND ROW(r.inicio_anterior, r.termino_anterior, r.cierre_anterior) =
                 ROW(OLD.inicio_en, OLD.termino_en, OLD.cierre_postulaciones_en)
             AND ROW(r.inicio_nuevo, r.termino_nuevo, r.cierre_nuevo) =
                 ROW(NEW.inicio_en, NEW.termino_en, NEW.cierre_postulaciones_en)
       ) THEN
        RAISE EXCEPTION 'El cambio de horario requiere una reprogramación explícita'
            USING ERRCODE = '23514';
    END IF;

    IF NEW.cierre_manual_en IS DISTINCT FROM OLD.cierre_manual_en AND
       (OLD.cierre_manual_en IS NOT NULL OR NEW.cierre_manual_en IS NULL
        OR OLD.estado <> 'PUBLICADO' OR NEW.estado <> 'PUBLICADO'
        OR NEW.cierre_manual_en < OLD.publicado_en
        OR NEW.cierre_manual_en >= least(NEW.inicio_en, NEW.cierre_postulaciones_en)
        OR NEW.cierre_manual_en > instante) THEN
        RAISE EXCEPTION 'Fecha de cierre manual incompatible' USING ERRCODE = '23514';
    END IF;

    IF NEW.estado = OLD.estado THEN
        IF ROW(NEW.publicado_en, NEW.cancelado_en, NEW.motivo_cancelacion)
           IS DISTINCT FROM ROW(OLD.publicado_en, OLD.cancelado_en, OLD.motivo_cancelacion) THEN
            RAISE EXCEPTION 'Las marcas del ciclo solo cambian con la transición'
                USING ERRCODE = '23514';
        END IF;
    ELSIF OLD.estado = 'BORRADOR' AND NEW.estado = 'PUBLICADO' THEN
        IF instante >= least(NEW.inicio_en, NEW.cierre_postulaciones_en) THEN
            RAISE EXCEPTION 'La convocatoria ya venció' USING ERRCODE = '23514';
        END IF;
        NEW.publicado_en := instante;
        NEW.cancelado_en := OLD.cancelado_en;
        NEW.motivo_cancelacion := OLD.motivo_cancelacion;
    ELSIF OLD.estado = 'PUBLICADO' AND NEW.estado = 'FINALIZADO' THEN
        IF instante < NEW.termino_en THEN
            RAISE EXCEPTION 'El encuentro aún no ha terminado' USING ERRCODE = '23514';
        END IF;
        NEW.publicado_en := OLD.publicado_en;
        NEW.cancelado_en := OLD.cancelado_en;
        NEW.motivo_cancelacion := OLD.motivo_cancelacion;
    ELSIF OLD.estado IN ('BORRADOR', 'PUBLICADO') AND NEW.estado = 'CANCELADO' THEN
        IF instante >= NEW.inicio_en OR nullif(btrim(NEW.motivo_cancelacion), '') IS NULL THEN
            RAISE EXCEPTION 'La cancelación requiere inicio futuro y un motivo'
                USING ERRCODE = '23514';
        END IF;
        NEW.publicado_en := OLD.publicado_en;
        NEW.cancelado_en := instante;
    ELSE
        RAISE EXCEPTION 'Transición de encuentro no permitida' USING ERRCODE = '23514';
    END IF;
    RETURN NEW;
END;
$$;


ALTER FUNCTION public.validar_ciclo_encuentro() OWNER TO salepichanga_owner;

--
-- Name: validar_cupo_inscripcion(); Type: FUNCTION; Schema: public; Owner: salepichanga_owner
--

CREATE FUNCTION public.validar_cupo_inscripcion() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
DECLARE
    v_encuentro public.encuentros%ROWTYPE;
    v_confirmados INTEGER;
    v_fecha timestamptz;
BEGIN
    IF TG_OP = 'UPDATE' THEN
        IF NEW.encuentro_id IS DISTINCT FROM OLD.encuentro_id
           OR NEW.usuario_id IS DISTINCT FROM OLD.usuario_id THEN
            RAISE EXCEPTION
                'No se puede cambiar el encuentro o usuario de una inscripcion';
        END IF;
    END IF;

    IF TG_OP = 'UPDATE' THEN
        -- El UPDATE ya tiene la fila de inscripción. Evitar esperar con orden inverso.
        SELECT * INTO v_encuentro FROM public.encuentros
        WHERE id = NEW.encuentro_id FOR UPDATE NOWAIT;
    ELSE
        SELECT * INTO v_encuentro FROM public.encuentros
        WHERE id = NEW.encuentro_id FOR UPDATE;
    END IF;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'El encuentro no existe';
    END IF;

    v_fecha := clock_timestamp();

    IF TG_OP = 'INSERT' THEN
        IF NEW.postulada_en > v_fecha OR NEW.confirmada_en IS NOT NULL
           OR NEW.resuelta_en IS NOT NULL OR NEW.resuelta_por IS NOT NULL
           OR NEW.cancelada_en IS NOT NULL OR NEW.motivo_cancelacion IS NOT NULL THEN
            RAISE EXCEPTION 'Metadatos iniciales de inscripción inválidos' USING ERRCODE = '23514';
        END IF;
    ELSE
        IF NEW.postulada_en IS DISTINCT FROM OLD.postulada_en THEN
            RAISE EXCEPTION 'La fecha de postulación es inmutable' USING ERRCODE = '23514';
        END IF;
        IF NEW.mensaje IS DISTINCT FROM OLD.mensaje
           AND (OLD.estado <> 'PENDIENTE' OR NEW.estado <> 'PENDIENTE') THEN
            RAISE EXCEPTION 'Solo se puede editar el mensaje mientras siga pendiente' USING ERRCODE = '23514';
        END IF;
        IF NEW.estado = OLD.estado AND
           ROW(NEW.confirmada_en, NEW.resuelta_en, NEW.resuelta_por, NEW.cancelada_en, NEW.motivo_cancelacion)
           IS DISTINCT FROM
           ROW(OLD.confirmada_en, OLD.resuelta_en, OLD.resuelta_por, OLD.cancelada_en, OLD.motivo_cancelacion) THEN
            RAISE EXCEPTION 'Los metadatos históricos no se editan sin una transición' USING ERRCODE = '23514';
        END IF;
    END IF;

    IF TG_OP = 'INSERT' AND NEW.estado <> 'PENDIENTE' THEN
        RAISE EXCEPTION
            'Una inscripcion debe comenzar como pendiente';
    END IF;

    IF TG_OP = 'UPDATE' THEN
        IF NEW.estado = OLD.estado THEN
            RETURN NEW;
        END IF;

        IF NOT (
            (
                OLD.estado = 'PENDIENTE'
                AND NEW.estado IN (
                    'CONFIRMADA',
                    'RECHAZADA',
                    'RETIRADA',
                    'VENCIDA',
                    'CANCELADA_PARTIDO'
                )
            )
            OR (
                OLD.estado = 'CONFIRMADA'
                AND NEW.estado IN (
                    'BAJA_JUGADOR',
                    'CANCELADA_PARTIDO'
                )
            )
        ) THEN
            RAISE EXCEPTION
                'Transicion de estado no permitida';
        END IF;
    END IF;

    IF NEW.estado IN ('PENDIENTE', 'CONFIRMADA') THEN
        IF v_encuentro.estado <> 'PUBLICADO' THEN
            RAISE EXCEPTION
                'El encuentro no esta disponible';
        END IF;

        IF v_encuentro.inicio_en <= v_fecha
           OR v_encuentro.cierre_postulaciones_en <= v_fecha
           OR v_encuentro.cierre_manual_en IS NOT NULL
           OR public.reconfirmaciones_pendientes(NEW.encuentro_id, v_fecha) THEN
            RAISE EXCEPTION
                'La convocatoria se encuentra cerrada';
        END IF;

        IF NEW.usuario_id = v_encuentro.organizador_id THEN
            RAISE EXCEPTION
                'El organizador no puede postular a su propio encuentro';
        END IF;

        SELECT COUNT(*)::INTEGER
        INTO v_confirmados
        FROM public.inscripciones
        WHERE encuentro_id = NEW.encuentro_id
          AND estado = 'CONFIRMADA'
          AND id <> NEW.id
          AND public.confirmacion_vigente(id, v_fecha, false);

        IF v_confirmados >= v_encuentro.vacantes_ofertadas THEN
            RAISE EXCEPTION
                'No existen cupos disponibles';
        END IF;

        IF NEW.estado = 'CONFIRMADA' THEN
            IF NEW.resuelta_por IS NOT NULL AND NEW.resuelta_por <> v_encuentro.organizador_id THEN
                RAISE EXCEPTION 'Responsable de confirmación incompatible' USING ERRCODE = '23514';
            END IF;
            NEW.confirmada_en := v_fecha;
            NEW.resuelta_en := NEW.confirmada_en;
        END IF;
    END IF;

    IF TG_OP = 'UPDATE' THEN
        IF NEW.estado <> 'CONFIRMADA' THEN
            NEW.confirmada_en := OLD.confirmada_en;
        END IF;
        IF NEW.estado IN ('BAJA_JUGADOR', 'CANCELADA_PARTIDO') THEN
            NEW.resuelta_en := OLD.resuelta_en;
            NEW.resuelta_por := OLD.resuelta_por;
            IF NEW.estado = 'CANCELADA_PARTIDO' THEN
                IF v_encuentro.estado <> 'CANCELADO' OR v_encuentro.cancelado_en IS NULL THEN
                    RAISE EXCEPTION 'La cancelación de la inscripción requiere un encuentro cancelado'
                        USING ERRCODE = '23514';
                END IF;
                NEW.cancelada_en := v_encuentro.cancelado_en;
            END IF;
        ELSE
            NEW.cancelada_en := OLD.cancelada_en;
            NEW.motivo_cancelacion := OLD.motivo_cancelacion;
            IF NEW.estado IN ('RECHAZADA', 'RETIRADA', 'VENCIDA') THEN
                NEW.resuelta_por := OLD.resuelta_por;
                NEW.resuelta_en := CASE WHEN NEW.estado = 'VENCIDA'
                    AND v_encuentro.cierre_manual_en >= NEW.postulada_en
                    THEN v_encuentro.cierre_manual_en ELSE v_fecha END;
            END IF;
        END IF;
        IF NEW.confirmada_en < NEW.postulada_en OR NEW.resuelta_en < NEW.postulada_en
           OR NEW.cancelada_en < NEW.postulada_en OR NEW.cancelada_en < NEW.confirmada_en THEN
            RAISE EXCEPTION 'Cronología de inscripción inválida' USING ERRCODE = '23514';
        END IF;
    END IF;

    IF NEW.estado = 'BAJA_JUGADOR' THEN
        IF v_encuentro.inicio_en <= v_fecha THEN
            RAISE EXCEPTION
                'No se puede cancelar despues del inicio';
        END IF;

        NEW.cancelada_en := v_fecha;
        NEW.motivo_cancelacion := 'Baja voluntaria del jugador';
    END IF;

    RETURN NEW;
END;
$$;


ALTER FUNCTION public.validar_cupo_inscripcion() OWNER TO salepichanga_owner;

--
-- Name: actividades; Type: TABLE; Schema: public; Owner: salepichanga_owner
--

CREATE TABLE public.actividades (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    nombre character varying(100) NOT NULL,
    slug character varying(100) NOT NULL,
    descripcion text,
    icono character varying(255),
    activo boolean DEFAULT true NOT NULL,
    creado_en timestamp with time zone DEFAULT now() NOT NULL,
    actualizado_en timestamp with time zone DEFAULT now() NOT NULL
);


ALTER TABLE public.actividades OWNER TO salepichanga_owner;

--
-- Name: asistencias; Type: TABLE; Schema: public; Owner: salepichanga_owner
--

CREATE TABLE public.asistencias (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    inscripcion_id uuid NOT NULL,
    estado character varying(20) DEFAULT 'SIN_VERIFICAR'::character varying NOT NULL,
    registrada_por uuid,
    registrada_en timestamp with time zone,
    observaciones text,
    revision_solicitada_en timestamp with time zone,
    motivo_revision text,
    resuelta_por uuid,
    resuelta_en timestamp with time zone,
    motivo_resolucion text,
    creado_en timestamp with time zone DEFAULT now() NOT NULL,
    actualizado_en timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT chk_asistencia_estado CHECK (((estado)::text = ANY ((ARRAY['SIN_VERIFICAR'::character varying, 'PRESENTE'::character varying, 'AUSENTE'::character varying, 'EN_REVISION'::character varying])::text[]))),
    CONSTRAINT chk_asistencia_registro CHECK ((((estado)::text = 'SIN_VERIFICAR'::text) OR ((registrada_por IS NOT NULL) AND (registrada_en IS NOT NULL)))),
    CONSTRAINT chk_asistencia_revision CHECK ((((estado)::text <> 'EN_REVISION'::text) OR ((revision_solicitada_en IS NOT NULL) AND (motivo_revision IS NOT NULL))))
);


ALTER TABLE public.asistencias OWNER TO salepichanga_owner;

--
-- Name: auditoria; Type: TABLE; Schema: public; Owner: salepichanga_owner
--

CREATE TABLE public.auditoria (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    usuario_id uuid,
    entidad character varying(100) NOT NULL,
    entidad_id uuid NOT NULL,
    accion character varying(50) NOT NULL,
    datos_anteriores jsonb,
    datos_nuevos jsonb,
    motivo text,
    direccion_ip inet,
    user_agent text,
    creado_en timestamp with time zone DEFAULT now() NOT NULL,
    rol_conexion text,
    rol_ejecucion text,
    CONSTRAINT chk_auditoria_roles_tecnicos CHECK (((rol_conexion IS NULL) = (rol_ejecucion IS NULL)))
);


ALTER TABLE public.auditoria OWNER TO salepichanga_owner;

--
-- Name: comunas; Type: TABLE; Schema: public; Owner: salepichanga_owner
--

CREATE TABLE public.comunas (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    codigo_comuna character varying(10) NOT NULL,
    nombre character varying(100) NOT NULL,
    provincia character varying(100) NOT NULL,
    region character varying(100) NOT NULL,
    activo boolean DEFAULT true NOT NULL,
    creado_en timestamp with time zone DEFAULT now() NOT NULL,
    actualizado_en timestamp with time zone DEFAULT now() NOT NULL
);


ALTER TABLE public.comunas OWNER TO salepichanga_owner;

--
-- Name: lugares; Type: TABLE; Schema: public; Owner: salepichanga_owner
--

CREATE TABLE public.lugares (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    comuna_id uuid NOT NULL,
    nombre character varying(150) NOT NULL,
    direccion character varying(255) NOT NULL,
    descripcion text,
    latitud numeric(9,6),
    longitud numeric(9,6),
    activo boolean DEFAULT true NOT NULL,
    creado_en timestamp with time zone DEFAULT now() NOT NULL,
    actualizado_en timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT chk_lugar_latitud CHECK (((latitud >= ('-90'::integer)::numeric) AND (latitud <= (90)::numeric))),
    CONSTRAINT chk_lugar_longitud CHECK (((longitud >= ('-180'::integer)::numeric) AND (longitud <= (180)::numeric)))
);


ALTER TABLE public.lugares OWNER TO salepichanga_owner;

--
-- Name: reconfirmaciones; Type: TABLE; Schema: public; Owner: salepichanga_owner
--

CREATE TABLE public.reconfirmaciones (
    reprogramacion_id uuid NOT NULL,
    inscripcion_id uuid NOT NULL,
    respuesta text DEFAULT 'PENDIENTE'::text NOT NULL,
    respondida_en timestamp with time zone,
    encuentro_id uuid NOT NULL,
    CONSTRAINT reconfirmaciones_check CHECK (((respuesta = 'PENDIENTE'::text) = (respondida_en IS NULL))),
    CONSTRAINT reconfirmaciones_respuesta_check CHECK ((respuesta = ANY (ARRAY['PENDIENTE'::text, 'ACEPTADA'::text, 'RECHAZADA'::text, 'VENCIDA'::text, 'SUSTITUIDA'::text, 'CANCELADA'::text])))
);


ALTER TABLE public.reconfirmaciones OWNER TO salepichanga_owner;

--
-- Name: reportes; Type: TABLE; Schema: public; Owner: salepichanga_owner
--

CREATE TABLE public.reportes (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    encuentro_id uuid NOT NULL,
    denunciante_id uuid NOT NULL,
    denunciado_id uuid,
    categoria character varying(50) NOT NULL,
    descripcion text NOT NULL,
    estado character varying(20) DEFAULT 'RECIBIDO'::character varying NOT NULL,
    moderador_id uuid,
    resolucion text,
    resuelto_en timestamp with time zone,
    creado_en timestamp with time zone DEFAULT now() NOT NULL,
    actualizado_en timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT chk_reporte_categoria CHECK (((categoria)::text = ANY ((ARRAY['CONDUCTA_INADECUADA'::character varying, 'AGRESION_VERBAL'::character varying, 'AGRESION_FISICA'::character varying, 'INFORMACION_FALSA'::character varying, 'DISCRIMINACION'::character varying, 'OTRO'::character varying])::text[]))),
    CONSTRAINT chk_reporte_estado CHECK (((estado)::text = ANY ((ARRAY['RECIBIDO'::character varying, 'EN_REVISION'::character varying, 'RESUELTO'::character varying])::text[]))),
    CONSTRAINT chk_reporte_resolucion CHECK ((((estado)::text <> 'RESUELTO'::text) OR ((moderador_id IS NOT NULL) AND (resolucion IS NOT NULL) AND (resuelto_en IS NOT NULL)))),
    CONSTRAINT chk_reporte_usuarios CHECK (((denunciado_id IS NULL) OR (denunciante_id <> denunciado_id)))
);


ALTER TABLE public.reportes OWNER TO salepichanga_owner;

--
-- Name: reprogramaciones; Type: TABLE; Schema: public; Owner: salepichanga_owner
--

CREATE TABLE public.reprogramaciones (
    id uuid NOT NULL,
    orden bigint NOT NULL,
    encuentro_id uuid NOT NULL,
    responsable_id uuid NOT NULL,
    motivo text NOT NULL,
    creada_en timestamp with time zone NOT NULL,
    inicio_anterior timestamp with time zone NOT NULL,
    termino_anterior timestamp with time zone NOT NULL,
    cierre_anterior timestamp with time zone NOT NULL,
    inicio_nuevo timestamp with time zone NOT NULL,
    termino_nuevo timestamp with time zone NOT NULL,
    cierre_nuevo timestamp with time zone NOT NULL,
    reserva_hasta timestamp with time zone NOT NULL,
    reserva_segundos integer NOT NULL,
    aplicando boolean DEFAULT true NOT NULL,
    CONSTRAINT reprogramaciones_check CHECK (((creada_en < reserva_hasta) AND (reserva_hasta <= LEAST(inicio_nuevo, cierre_nuevo)) AND (reserva_hasta <= (creada_en + '24:00:00'::interval)) AND (cierre_nuevo <= inicio_nuevo) AND (termino_nuevo > inicio_nuevo))),
    CONSTRAINT reprogramaciones_motivo_check CHECK ((btrim(motivo) <> ''::text)),
    CONSTRAINT reprogramaciones_reserva_segundos_check CHECK (((reserva_segundos >= 1) AND (reserva_segundos <= 86400)))
);


ALTER TABLE public.reprogramaciones OWNER TO salepichanga_owner;

--
-- Name: reprogramaciones_orden_seq; Type: SEQUENCE; Schema: public; Owner: salepichanga_owner
--

ALTER TABLE public.reprogramaciones ALTER COLUMN orden ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.reprogramaciones_orden_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: sesiones; Type: TABLE; Schema: public; Owner: salepichanga_owner
--

CREATE TABLE public.sesiones (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    usuario_id uuid NOT NULL,
    token_hash text NOT NULL,
    direccion_ip inet,
    user_agent text,
    creado_en timestamp with time zone DEFAULT now() NOT NULL,
    ultima_actividad_en timestamp with time zone DEFAULT now() NOT NULL,
    expira_en timestamp with time zone NOT NULL,
    revocada_en timestamp with time zone,
    CONSTRAINT chk_sesion_expiracion CHECK ((expira_en > creado_en))
);


ALTER TABLE public.sesiones OWNER TO salepichanga_owner;

--
-- Name: usuarios; Type: TABLE; Schema: public; Owner: salepichanga_owner
--

CREATE TABLE public.usuarios (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    nombres character varying(100) NOT NULL,
    apellidos character varying(100) NOT NULL,
    nombre_publico character varying(100) NOT NULL,
    email character varying(255) NOT NULL,
    password_hash text NOT NULL,
    telefono character varying(20),
    foto_perfil text,
    rol character varying(20) DEFAULT 'USUARIO'::character varying NOT NULL,
    activo boolean DEFAULT true NOT NULL,
    email_verificado boolean DEFAULT false NOT NULL,
    creado_en timestamp with time zone DEFAULT now() NOT NULL,
    actualizado_en timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT chk_usuario_email CHECK (((email)::text = lower(TRIM(BOTH FROM email)))),
    CONSTRAINT chk_usuario_rol CHECK (((rol)::text = ANY ((ARRAY['USUARIO'::character varying, 'MODERADOR'::character varying, 'ADMIN'::character varying])::text[])))
);


ALTER TABLE public.usuarios OWNER TO salepichanga_owner;

--
-- Name: actividades actividades_nombre_key; Type: CONSTRAINT; Schema: public; Owner: salepichanga_owner
--

ALTER TABLE ONLY public.actividades
    ADD CONSTRAINT actividades_nombre_key UNIQUE (nombre);


--
-- Name: actividades actividades_pkey; Type: CONSTRAINT; Schema: public; Owner: salepichanga_owner
--

ALTER TABLE ONLY public.actividades
    ADD CONSTRAINT actividades_pkey PRIMARY KEY (id);


--
-- Name: actividades actividades_slug_key; Type: CONSTRAINT; Schema: public; Owner: salepichanga_owner
--

ALTER TABLE ONLY public.actividades
    ADD CONSTRAINT actividades_slug_key UNIQUE (slug);


--
-- Name: asistencias asistencias_inscripcion_id_key; Type: CONSTRAINT; Schema: public; Owner: salepichanga_owner
--

ALTER TABLE ONLY public.asistencias
    ADD CONSTRAINT asistencias_inscripcion_id_key UNIQUE (inscripcion_id);


--
-- Name: asistencias asistencias_pkey; Type: CONSTRAINT; Schema: public; Owner: salepichanga_owner
--

ALTER TABLE ONLY public.asistencias
    ADD CONSTRAINT asistencias_pkey PRIMARY KEY (id);


--
-- Name: auditoria auditoria_pkey; Type: CONSTRAINT; Schema: public; Owner: salepichanga_owner
--

ALTER TABLE ONLY public.auditoria
    ADD CONSTRAINT auditoria_pkey PRIMARY KEY (id);


--
-- Name: comunas comunas_codigo_comuna_key; Type: CONSTRAINT; Schema: public; Owner: salepichanga_owner
--

ALTER TABLE ONLY public.comunas
    ADD CONSTRAINT comunas_codigo_comuna_key UNIQUE (codigo_comuna);


--
-- Name: comunas comunas_pkey; Type: CONSTRAINT; Schema: public; Owner: salepichanga_owner
--

ALTER TABLE ONLY public.comunas
    ADD CONSTRAINT comunas_pkey PRIMARY KEY (id);


--
-- Name: encuentros encuentros_pkey; Type: CONSTRAINT; Schema: public; Owner: salepichanga_owner
--

ALTER TABLE ONLY public.encuentros
    ADD CONSTRAINT encuentros_pkey PRIMARY KEY (id);


--
-- Name: inscripciones inscripciones_pkey; Type: CONSTRAINT; Schema: public; Owner: salepichanga_owner
--

ALTER TABLE ONLY public.inscripciones
    ADD CONSTRAINT inscripciones_pkey PRIMARY KEY (id);


--
-- Name: lugares lugares_pkey; Type: CONSTRAINT; Schema: public; Owner: salepichanga_owner
--

ALTER TABLE ONLY public.lugares
    ADD CONSTRAINT lugares_pkey PRIMARY KEY (id);


--
-- Name: reconfirmaciones reconfirmaciones_pkey; Type: CONSTRAINT; Schema: public; Owner: salepichanga_owner
--

ALTER TABLE ONLY public.reconfirmaciones
    ADD CONSTRAINT reconfirmaciones_pkey PRIMARY KEY (reprogramacion_id, inscripcion_id);


--
-- Name: reportes reportes_pkey; Type: CONSTRAINT; Schema: public; Owner: salepichanga_owner
--

ALTER TABLE ONLY public.reportes
    ADD CONSTRAINT reportes_pkey PRIMARY KEY (id);


--
-- Name: reprogramaciones reprogramaciones_pkey; Type: CONSTRAINT; Schema: public; Owner: salepichanga_owner
--

ALTER TABLE ONLY public.reprogramaciones
    ADD CONSTRAINT reprogramaciones_pkey PRIMARY KEY (id);


--
-- Name: sesiones sesiones_pkey; Type: CONSTRAINT; Schema: public; Owner: salepichanga_owner
--

ALTER TABLE ONLY public.sesiones
    ADD CONSTRAINT sesiones_pkey PRIMARY KEY (id);


--
-- Name: sesiones sesiones_token_hash_key; Type: CONSTRAINT; Schema: public; Owner: salepichanga_owner
--

ALTER TABLE ONLY public.sesiones
    ADD CONSTRAINT sesiones_token_hash_key UNIQUE (token_hash);


--
-- Name: comunas uq_comuna_region; Type: CONSTRAINT; Schema: public; Owner: salepichanga_owner
--

ALTER TABLE ONLY public.comunas
    ADD CONSTRAINT uq_comuna_region UNIQUE (nombre, region);


--
-- Name: inscripciones uq_inscripcion_encuentro_usuario; Type: CONSTRAINT; Schema: public; Owner: salepichanga_owner
--

ALTER TABLE ONLY public.inscripciones
    ADD CONSTRAINT uq_inscripcion_encuentro_usuario UNIQUE (encuentro_id, usuario_id);


--
-- Name: inscripciones uq_inscripcion_id_encuentro; Type: CONSTRAINT; Schema: public; Owner: salepichanga_owner
--

ALTER TABLE ONLY public.inscripciones
    ADD CONSTRAINT uq_inscripcion_id_encuentro UNIQUE (id, encuentro_id);


--
-- Name: lugares uq_lugar_direccion; Type: CONSTRAINT; Schema: public; Owner: salepichanga_owner
--

ALTER TABLE ONLY public.lugares
    ADD CONSTRAINT uq_lugar_direccion UNIQUE (comuna_id, nombre, direccion);


--
-- Name: reprogramaciones uq_reprogramacion_id_encuentro; Type: CONSTRAINT; Schema: public; Owner: salepichanga_owner
--

ALTER TABLE ONLY public.reprogramaciones
    ADD CONSTRAINT uq_reprogramacion_id_encuentro UNIQUE (id, encuentro_id);


--
-- Name: usuarios usuarios_email_key; Type: CONSTRAINT; Schema: public; Owner: salepichanga_owner
--

ALTER TABLE ONLY public.usuarios
    ADD CONSTRAINT usuarios_email_key UNIQUE (email);


--
-- Name: usuarios usuarios_pkey; Type: CONSTRAINT; Schema: public; Owner: salepichanga_owner
--

ALTER TABLE ONLY public.usuarios
    ADD CONSTRAINT usuarios_pkey PRIMARY KEY (id);


--
-- Name: idx_asistencias_registrada_por; Type: INDEX; Schema: public; Owner: salepichanga_owner
--

CREATE INDEX idx_asistencias_registrada_por ON public.asistencias USING btree (registrada_por);


--
-- Name: idx_asistencias_resuelta_por; Type: INDEX; Schema: public; Owner: salepichanga_owner
--

CREATE INDEX idx_asistencias_resuelta_por ON public.asistencias USING btree (resuelta_por);


--
-- Name: idx_asistencias_revision; Type: INDEX; Schema: public; Owner: salepichanga_owner
--

CREATE INDEX idx_asistencias_revision ON public.asistencias USING btree (revision_solicitada_en) WHERE ((estado)::text = 'EN_REVISION'::text);


--
-- Name: idx_auditoria_entidad; Type: INDEX; Schema: public; Owner: salepichanga_owner
--

CREATE INDEX idx_auditoria_entidad ON public.auditoria USING btree (entidad, entidad_id, creado_en DESC);


--
-- Name: idx_auditoria_fecha; Type: INDEX; Schema: public; Owner: salepichanga_owner
--

CREATE INDEX idx_auditoria_fecha ON public.auditoria USING btree (creado_en DESC);


--
-- Name: idx_auditoria_usuario; Type: INDEX; Schema: public; Owner: salepichanga_owner
--

CREATE INDEX idx_auditoria_usuario ON public.auditoria USING btree (usuario_id, creado_en DESC);


--
-- Name: idx_comunas_region_provincia; Type: INDEX; Schema: public; Owner: salepichanga_owner
--

CREATE INDEX idx_comunas_region_provincia ON public.comunas USING btree (region, provincia);


--
-- Name: idx_encuentros_actividad; Type: INDEX; Schema: public; Owner: salepichanga_owner
--

CREATE INDEX idx_encuentros_actividad ON public.encuentros USING btree (actividad_id);


--
-- Name: idx_encuentros_cierre; Type: INDEX; Schema: public; Owner: salepichanga_owner
--

CREATE INDEX idx_encuentros_cierre ON public.encuentros USING btree (cierre_postulaciones_en) WHERE ((estado)::text = 'PUBLICADO'::text);


--
-- Name: idx_encuentros_estado_inicio; Type: INDEX; Schema: public; Owner: salepichanga_owner
--

CREATE INDEX idx_encuentros_estado_inicio ON public.encuentros USING btree (estado, inicio_en, id);


--
-- Name: idx_encuentros_lugar; Type: INDEX; Schema: public; Owner: salepichanga_owner
--

CREATE INDEX idx_encuentros_lugar ON public.encuentros USING btree (lugar_id, inicio_en);


--
-- Name: idx_encuentros_organizador; Type: INDEX; Schema: public; Owner: salepichanga_owner
--

CREATE INDEX idx_encuentros_organizador ON public.encuentros USING btree (organizador_id, inicio_en DESC);


--
-- Name: idx_inscripciones_encuentro_estado; Type: INDEX; Schema: public; Owner: salepichanga_owner
--

CREATE INDEX idx_inscripciones_encuentro_estado ON public.inscripciones USING btree (encuentro_id, estado);


--
-- Name: idx_inscripciones_resuelta_por; Type: INDEX; Schema: public; Owner: salepichanga_owner
--

CREATE INDEX idx_inscripciones_resuelta_por ON public.inscripciones USING btree (resuelta_por);


--
-- Name: idx_inscripciones_usuario_estado; Type: INDEX; Schema: public; Owner: salepichanga_owner
--

CREATE INDEX idx_inscripciones_usuario_estado ON public.inscripciones USING btree (usuario_id, estado);


--
-- Name: idx_reportes_denunciado; Type: INDEX; Schema: public; Owner: salepichanga_owner
--

CREATE INDEX idx_reportes_denunciado ON public.reportes USING btree (denunciado_id);


--
-- Name: idx_reportes_denunciante; Type: INDEX; Schema: public; Owner: salepichanga_owner
--

CREATE INDEX idx_reportes_denunciante ON public.reportes USING btree (denunciante_id);


--
-- Name: idx_reportes_encuentro; Type: INDEX; Schema: public; Owner: salepichanga_owner
--

CREATE INDEX idx_reportes_encuentro ON public.reportes USING btree (encuentro_id);


--
-- Name: idx_reportes_estado_fecha; Type: INDEX; Schema: public; Owner: salepichanga_owner
--

CREATE INDEX idx_reportes_estado_fecha ON public.reportes USING btree (estado, creado_en DESC);


--
-- Name: idx_reportes_moderador; Type: INDEX; Schema: public; Owner: salepichanga_owner
--

CREATE INDEX idx_reportes_moderador ON public.reportes USING btree (moderador_id);


--
-- Name: idx_sesiones_expiracion; Type: INDEX; Schema: public; Owner: salepichanga_owner
--

CREATE INDEX idx_sesiones_expiracion ON public.sesiones USING btree (expira_en) WHERE (revocada_en IS NULL);


--
-- Name: idx_sesiones_usuario; Type: INDEX; Schema: public; Owner: salepichanga_owner
--

CREATE INDEX idx_sesiones_usuario ON public.sesiones USING btree (usuario_id);


--
-- Name: reconfirmaciones_inscripcion_idx; Type: INDEX; Schema: public; Owner: salepichanga_owner
--

CREATE INDEX reconfirmaciones_inscripcion_idx ON public.reconfirmaciones USING btree (inscripcion_id);


--
-- Name: reprogramaciones_encuentro_orden_idx; Type: INDEX; Schema: public; Owner: salepichanga_owner
--

CREATE INDEX reprogramaciones_encuentro_orden_idx ON public.reprogramaciones USING btree (encuentro_id, orden DESC);


--
-- Name: actividades trg_actividades_actualizado; Type: TRIGGER; Schema: public; Owner: salepichanga_owner
--

CREATE TRIGGER trg_actividades_actualizado BEFORE UPDATE ON public.actividades FOR EACH ROW EXECUTE FUNCTION public.actualizar_fecha_modificacion();


--
-- Name: asistencias trg_asistencias_actualizado; Type: TRIGGER; Schema: public; Owner: salepichanga_owner
--

CREATE TRIGGER trg_asistencias_actualizado BEFORE UPDATE ON public.asistencias FOR EACH ROW EXECUTE FUNCTION public.actualizar_fecha_modificacion();


--
-- Name: asistencias trg_asistencias_aislamiento_escritura; Type: TRIGGER; Schema: public; Owner: salepichanga_owner
--

CREATE TRIGGER trg_asistencias_aislamiento_escritura BEFORE INSERT OR DELETE OR UPDATE ON public.asistencias FOR EACH STATEMENT EXECUTE FUNCTION public.rechazar_escritura_repeatable_read();


--
-- Name: asistencias trg_asistencias_auditoria; Type: TRIGGER; Schema: public; Owner: salepichanga_owner
--

CREATE TRIGGER trg_asistencias_auditoria AFTER INSERT OR DELETE OR UPDATE ON public.asistencias FOR EACH ROW EXECUTE FUNCTION public.registrar_auditoria();


--
-- Name: asistencias trg_asistencias_validar; Type: TRIGGER; Schema: public; Owner: salepichanga_owner
--

CREATE TRIGGER trg_asistencias_validar BEFORE INSERT OR UPDATE ON public.asistencias FOR EACH ROW EXECUTE FUNCTION public.validar_asistencia();


--
-- Name: auditoria trg_auditoria_contexto_tecnico; Type: TRIGGER; Schema: public; Owner: salepichanga_owner
--

CREATE TRIGGER trg_auditoria_contexto_tecnico BEFORE INSERT ON public.auditoria FOR EACH ROW EXECUTE FUNCTION public.registrar_contexto_tecnico();


--
-- Name: comunas trg_comunas_actualizado; Type: TRIGGER; Schema: public; Owner: salepichanga_owner
--

CREATE TRIGGER trg_comunas_actualizado BEFORE UPDATE ON public.comunas FOR EACH ROW EXECUTE FUNCTION public.actualizar_fecha_modificacion();


--
-- Name: encuentros trg_encuentros_actualizado; Type: TRIGGER; Schema: public; Owner: salepichanga_owner
--

CREATE TRIGGER trg_encuentros_actualizado BEFORE UPDATE ON public.encuentros FOR EACH ROW EXECUTE FUNCTION public.actualizar_fecha_modificacion();


--
-- Name: encuentros trg_encuentros_aislamiento_escritura; Type: TRIGGER; Schema: public; Owner: salepichanga_owner
--

CREATE TRIGGER trg_encuentros_aislamiento_escritura BEFORE INSERT OR DELETE OR UPDATE ON public.encuentros FOR EACH STATEMENT EXECUTE FUNCTION public.rechazar_escritura_repeatable_read();


--
-- Name: encuentros trg_encuentros_auditoria; Type: TRIGGER; Schema: public; Owner: salepichanga_owner
--

CREATE TRIGGER trg_encuentros_auditoria AFTER INSERT OR DELETE OR UPDATE ON public.encuentros FOR EACH ROW EXECUTE FUNCTION public.registrar_auditoria();


--
-- Name: encuentros trg_encuentros_cancelar_inscripciones; Type: TRIGGER; Schema: public; Owner: salepichanga_owner
--

CREATE TRIGGER trg_encuentros_cancelar_inscripciones AFTER UPDATE OF estado ON public.encuentros FOR EACH ROW WHEN ((((new.estado)::text = 'CANCELADO'::text) AND ((old.estado)::text IS DISTINCT FROM (new.estado)::text))) EXECUTE FUNCTION public.cancelar_inscripciones_encuentro();


--
-- Name: encuentros trg_encuentros_ciclo; Type: TRIGGER; Schema: public; Owner: salepichanga_owner
--

CREATE TRIGGER trg_encuentros_ciclo BEFORE INSERT OR UPDATE ON public.encuentros FOR EACH ROW EXECUTE FUNCTION public.validar_ciclo_encuentro();


--
-- Name: encuentros trg_encuentros_validar_capacidad; Type: TRIGGER; Schema: public; Owner: salepichanga_owner
--

CREATE TRIGGER trg_encuentros_validar_capacidad BEFORE INSERT OR UPDATE ON public.encuentros FOR EACH ROW EXECUTE FUNCTION public.validar_capacidad_encuentro();


--
-- Name: inscripciones trg_inscripciones_actualizado; Type: TRIGGER; Schema: public; Owner: salepichanga_owner
--

CREATE TRIGGER trg_inscripciones_actualizado BEFORE UPDATE ON public.inscripciones FOR EACH ROW EXECUTE FUNCTION public.actualizar_fecha_modificacion();


--
-- Name: inscripciones trg_inscripciones_aislamiento_escritura; Type: TRIGGER; Schema: public; Owner: salepichanga_owner
--

CREATE TRIGGER trg_inscripciones_aislamiento_escritura BEFORE INSERT OR DELETE OR UPDATE ON public.inscripciones FOR EACH STATEMENT EXECUTE FUNCTION public.rechazar_escritura_repeatable_read();


--
-- Name: inscripciones trg_inscripciones_auditoria; Type: TRIGGER; Schema: public; Owner: salepichanga_owner
--

CREATE TRIGGER trg_inscripciones_auditoria AFTER INSERT OR DELETE OR UPDATE ON public.inscripciones FOR EACH ROW EXECUTE FUNCTION public.registrar_auditoria();


--
-- Name: inscripciones trg_inscripciones_validar_cupo; Type: TRIGGER; Schema: public; Owner: salepichanga_owner
--

CREATE TRIGGER trg_inscripciones_validar_cupo BEFORE INSERT OR UPDATE ON public.inscripciones FOR EACH ROW EXECUTE FUNCTION public.validar_cupo_inscripcion();


--
-- Name: lugares trg_lugares_actualizado; Type: TRIGGER; Schema: public; Owner: salepichanga_owner
--

CREATE TRIGGER trg_lugares_actualizado BEFORE UPDATE ON public.lugares FOR EACH ROW EXECUTE FUNCTION public.actualizar_fecha_modificacion();


--
-- Name: reconfirmaciones trg_reconfirmaciones_aislamiento_escritura; Type: TRIGGER; Schema: public; Owner: salepichanga_owner
--

CREATE TRIGGER trg_reconfirmaciones_aislamiento_escritura BEFORE INSERT OR DELETE OR UPDATE ON public.reconfirmaciones FOR EACH STATEMENT EXECUTE FUNCTION public.rechazar_escritura_repeatable_read();


--
-- Name: reconfirmaciones trg_reconfirmaciones_asignar_encuentro; Type: TRIGGER; Schema: public; Owner: salepichanga_owner
--

CREATE TRIGGER trg_reconfirmaciones_asignar_encuentro BEFORE INSERT ON public.reconfirmaciones FOR EACH ROW EXECUTE FUNCTION public.asignar_encuentro_reconfirmacion();


--
-- Name: reconfirmaciones trg_reconfirmaciones_auditoria; Type: TRIGGER; Schema: public; Owner: salepichanga_owner
--

CREATE TRIGGER trg_reconfirmaciones_auditoria AFTER INSERT OR DELETE OR UPDATE ON public.reconfirmaciones FOR EACH ROW EXECUTE FUNCTION public.auditar_revision_horario();


--
-- Name: reportes trg_reportes_actualizado; Type: TRIGGER; Schema: public; Owner: salepichanga_owner
--

CREATE TRIGGER trg_reportes_actualizado BEFORE UPDATE ON public.reportes FOR EACH ROW EXECUTE FUNCTION public.actualizar_fecha_modificacion();


--
-- Name: reportes trg_reportes_auditoria; Type: TRIGGER; Schema: public; Owner: salepichanga_owner
--

CREATE TRIGGER trg_reportes_auditoria AFTER INSERT OR DELETE OR UPDATE ON public.reportes FOR EACH ROW EXECUTE FUNCTION public.registrar_auditoria();


--
-- Name: reprogramaciones trg_reprogramaciones_aislamiento_escritura; Type: TRIGGER; Schema: public; Owner: salepichanga_owner
--

CREATE TRIGGER trg_reprogramaciones_aislamiento_escritura BEFORE INSERT OR DELETE OR UPDATE ON public.reprogramaciones FOR EACH STATEMENT EXECUTE FUNCTION public.rechazar_escritura_repeatable_read();


--
-- Name: reprogramaciones trg_reprogramaciones_auditoria; Type: TRIGGER; Schema: public; Owner: salepichanga_owner
--

CREATE TRIGGER trg_reprogramaciones_auditoria AFTER INSERT OR DELETE OR UPDATE ON public.reprogramaciones FOR EACH ROW EXECUTE FUNCTION public.auditar_revision_horario();


--
-- Name: usuarios trg_usuarios_actualizado; Type: TRIGGER; Schema: public; Owner: salepichanga_owner
--

CREATE TRIGGER trg_usuarios_actualizado BEFORE UPDATE ON public.usuarios FOR EACH ROW EXECUTE FUNCTION public.actualizar_fecha_modificacion();


--
-- Name: asistencias fk_asistencia_inscripcion; Type: FK CONSTRAINT; Schema: public; Owner: salepichanga_owner
--

ALTER TABLE ONLY public.asistencias
    ADD CONSTRAINT fk_asistencia_inscripcion FOREIGN KEY (inscripcion_id) REFERENCES public.inscripciones(id) ON DELETE RESTRICT;


--
-- Name: asistencias fk_asistencia_registrador; Type: FK CONSTRAINT; Schema: public; Owner: salepichanga_owner
--

ALTER TABLE ONLY public.asistencias
    ADD CONSTRAINT fk_asistencia_registrador FOREIGN KEY (registrada_por) REFERENCES public.usuarios(id) ON DELETE RESTRICT;


--
-- Name: asistencias fk_asistencia_responsable; Type: FK CONSTRAINT; Schema: public; Owner: salepichanga_owner
--

ALTER TABLE ONLY public.asistencias
    ADD CONSTRAINT fk_asistencia_responsable FOREIGN KEY (resuelta_por) REFERENCES public.usuarios(id) ON DELETE RESTRICT;


--
-- Name: auditoria fk_auditoria_usuario; Type: FK CONSTRAINT; Schema: public; Owner: salepichanga_owner
--

ALTER TABLE ONLY public.auditoria
    ADD CONSTRAINT fk_auditoria_usuario FOREIGN KEY (usuario_id) REFERENCES public.usuarios(id) ON DELETE RESTRICT;


--
-- Name: encuentros fk_encuentro_actividad; Type: FK CONSTRAINT; Schema: public; Owner: salepichanga_owner
--

ALTER TABLE ONLY public.encuentros
    ADD CONSTRAINT fk_encuentro_actividad FOREIGN KEY (actividad_id) REFERENCES public.actividades(id) ON DELETE RESTRICT;


--
-- Name: encuentros fk_encuentro_lugar; Type: FK CONSTRAINT; Schema: public; Owner: salepichanga_owner
--

ALTER TABLE ONLY public.encuentros
    ADD CONSTRAINT fk_encuentro_lugar FOREIGN KEY (lugar_id) REFERENCES public.lugares(id) ON DELETE RESTRICT;


--
-- Name: encuentros fk_encuentro_organizador; Type: FK CONSTRAINT; Schema: public; Owner: salepichanga_owner
--

ALTER TABLE ONLY public.encuentros
    ADD CONSTRAINT fk_encuentro_organizador FOREIGN KEY (organizador_id) REFERENCES public.usuarios(id) ON DELETE RESTRICT;


--
-- Name: inscripciones fk_inscripcion_encuentro; Type: FK CONSTRAINT; Schema: public; Owner: salepichanga_owner
--

ALTER TABLE ONLY public.inscripciones
    ADD CONSTRAINT fk_inscripcion_encuentro FOREIGN KEY (encuentro_id) REFERENCES public.encuentros(id) ON DELETE RESTRICT;


--
-- Name: inscripciones fk_inscripcion_responsable; Type: FK CONSTRAINT; Schema: public; Owner: salepichanga_owner
--

ALTER TABLE ONLY public.inscripciones
    ADD CONSTRAINT fk_inscripcion_responsable FOREIGN KEY (resuelta_por) REFERENCES public.usuarios(id) ON DELETE RESTRICT;


--
-- Name: inscripciones fk_inscripcion_usuario; Type: FK CONSTRAINT; Schema: public; Owner: salepichanga_owner
--

ALTER TABLE ONLY public.inscripciones
    ADD CONSTRAINT fk_inscripcion_usuario FOREIGN KEY (usuario_id) REFERENCES public.usuarios(id) ON DELETE RESTRICT;


--
-- Name: lugares fk_lugar_comuna; Type: FK CONSTRAINT; Schema: public; Owner: salepichanga_owner
--

ALTER TABLE ONLY public.lugares
    ADD CONSTRAINT fk_lugar_comuna FOREIGN KEY (comuna_id) REFERENCES public.comunas(id) ON DELETE RESTRICT;


--
-- Name: reconfirmaciones fk_reconfirmacion_inscripcion_encuentro; Type: FK CONSTRAINT; Schema: public; Owner: salepichanga_owner
--

ALTER TABLE ONLY public.reconfirmaciones
    ADD CONSTRAINT fk_reconfirmacion_inscripcion_encuentro FOREIGN KEY (inscripcion_id, encuentro_id) REFERENCES public.inscripciones(id, encuentro_id);


--
-- Name: reconfirmaciones fk_reconfirmacion_revision_encuentro; Type: FK CONSTRAINT; Schema: public; Owner: salepichanga_owner
--

ALTER TABLE ONLY public.reconfirmaciones
    ADD CONSTRAINT fk_reconfirmacion_revision_encuentro FOREIGN KEY (reprogramacion_id, encuentro_id) REFERENCES public.reprogramaciones(id, encuentro_id);


--
-- Name: reportes fk_reporte_denunciado; Type: FK CONSTRAINT; Schema: public; Owner: salepichanga_owner
--

ALTER TABLE ONLY public.reportes
    ADD CONSTRAINT fk_reporte_denunciado FOREIGN KEY (denunciado_id) REFERENCES public.usuarios(id) ON DELETE RESTRICT;


--
-- Name: reportes fk_reporte_denunciante; Type: FK CONSTRAINT; Schema: public; Owner: salepichanga_owner
--

ALTER TABLE ONLY public.reportes
    ADD CONSTRAINT fk_reporte_denunciante FOREIGN KEY (denunciante_id) REFERENCES public.usuarios(id) ON DELETE RESTRICT;


--
-- Name: reportes fk_reporte_encuentro; Type: FK CONSTRAINT; Schema: public; Owner: salepichanga_owner
--

ALTER TABLE ONLY public.reportes
    ADD CONSTRAINT fk_reporte_encuentro FOREIGN KEY (encuentro_id) REFERENCES public.encuentros(id) ON DELETE RESTRICT;


--
-- Name: reportes fk_reporte_moderador; Type: FK CONSTRAINT; Schema: public; Owner: salepichanga_owner
--

ALTER TABLE ONLY public.reportes
    ADD CONSTRAINT fk_reporte_moderador FOREIGN KEY (moderador_id) REFERENCES public.usuarios(id) ON DELETE RESTRICT;


--
-- Name: sesiones fk_sesion_usuario; Type: FK CONSTRAINT; Schema: public; Owner: salepichanga_owner
--

ALTER TABLE ONLY public.sesiones
    ADD CONSTRAINT fk_sesion_usuario FOREIGN KEY (usuario_id) REFERENCES public.usuarios(id) ON DELETE CASCADE;


--
-- Name: reconfirmaciones reconfirmaciones_inscripcion_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: salepichanga_owner
--

ALTER TABLE ONLY public.reconfirmaciones
    ADD CONSTRAINT reconfirmaciones_inscripcion_id_fkey FOREIGN KEY (inscripcion_id) REFERENCES public.inscripciones(id) ON DELETE RESTRICT;


--
-- Name: reconfirmaciones reconfirmaciones_reprogramacion_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: salepichanga_owner
--

ALTER TABLE ONLY public.reconfirmaciones
    ADD CONSTRAINT reconfirmaciones_reprogramacion_id_fkey FOREIGN KEY (reprogramacion_id) REFERENCES public.reprogramaciones(id) ON DELETE RESTRICT;


--
-- Name: reprogramaciones reprogramaciones_encuentro_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: salepichanga_owner
--

ALTER TABLE ONLY public.reprogramaciones
    ADD CONSTRAINT reprogramaciones_encuentro_id_fkey FOREIGN KEY (encuentro_id) REFERENCES public.encuentros(id) ON DELETE RESTRICT;


--
-- Name: reprogramaciones reprogramaciones_responsable_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: salepichanga_owner
--

ALTER TABLE ONLY public.reprogramaciones
    ADD CONSTRAINT reprogramaciones_responsable_id_fkey FOREIGN KEY (responsable_id) REFERENCES public.usuarios(id) ON DELETE RESTRICT;


--
-- Name: SCHEMA public; Type: ACL; Schema: -; Owner: pg_database_owner
--

GRANT ALL ON SCHEMA public TO salepichanga_owner;
GRANT USAGE ON SCHEMA public TO salepichanga_consulta_cupos;


--
-- Name: FUNCTION actualizar_fecha_modificacion(); Type: ACL; Schema: public; Owner: salepichanga_owner
--

REVOKE ALL ON FUNCTION public.actualizar_fecha_modificacion() FROM PUBLIC;


--
-- Name: FUNCTION asignar_encuentro_reconfirmacion(); Type: ACL; Schema: public; Owner: salepichanga_owner
--

REVOKE ALL ON FUNCTION public.asignar_encuentro_reconfirmacion() FROM PUBLIC;


--
-- Name: FUNCTION auditar_revision_horario(); Type: ACL; Schema: public; Owner: salepichanga_owner
--

REVOKE ALL ON FUNCTION public.auditar_revision_horario() FROM PUBLIC;


--
-- Name: COLUMN encuentros.id; Type: ACL; Schema: public; Owner: salepichanga_owner
--

GRANT SELECT(id) ON TABLE public.encuentros TO salepichanga_consulta_cupos;


--
-- Name: COLUMN encuentros.inicio_en; Type: ACL; Schema: public; Owner: salepichanga_owner
--

GRANT SELECT(inicio_en) ON TABLE public.encuentros TO salepichanga_consulta_cupos;


--
-- Name: COLUMN encuentros.cierre_postulaciones_en; Type: ACL; Schema: public; Owner: salepichanga_owner
--

GRANT SELECT(cierre_postulaciones_en) ON TABLE public.encuentros TO salepichanga_consulta_cupos;


--
-- Name: COLUMN encuentros.cierre_manual_en; Type: ACL; Schema: public; Owner: salepichanga_owner
--

GRANT SELECT(cierre_manual_en) ON TABLE public.encuentros TO salepichanga_consulta_cupos;


--
-- Name: COLUMN encuentros.vacantes_ofertadas; Type: ACL; Schema: public; Owner: salepichanga_owner
--

GRANT SELECT(vacantes_ofertadas) ON TABLE public.encuentros TO salepichanga_consulta_cupos;


--
-- Name: COLUMN encuentros.estado; Type: ACL; Schema: public; Owner: salepichanga_owner
--

GRANT SELECT(estado) ON TABLE public.encuentros TO salepichanga_consulta_cupos;


--
-- Name: FUNCTION cancelar_encuentro(p_encuentro_id uuid, p_organizador_id uuid, p_motivo text); Type: ACL; Schema: public; Owner: salepichanga_owner
--

REVOKE ALL ON FUNCTION public.cancelar_encuentro(p_encuentro_id uuid, p_organizador_id uuid, p_motivo text) FROM PUBLIC;


--
-- Name: FUNCTION cancelar_inscripciones_encuentro(); Type: ACL; Schema: public; Owner: salepichanga_owner
--

REVOKE ALL ON FUNCTION public.cancelar_inscripciones_encuentro() FROM PUBLIC;


--
-- Name: FUNCTION cerrar_convocatoria(p_encuentro_id uuid, p_organizador_id uuid); Type: ACL; Schema: public; Owner: salepichanga_owner
--

REVOKE ALL ON FUNCTION public.cerrar_convocatoria(p_encuentro_id uuid, p_organizador_id uuid) FROM PUBLIC;


--
-- Name: FUNCTION confirmacion_vigente(p_inscripcion uuid, p_instante timestamp with time zone, p_asistencia boolean); Type: ACL; Schema: public; Owner: salepichanga_owner
--

REVOKE ALL ON FUNCTION public.confirmacion_vigente(p_inscripcion uuid, p_instante timestamp with time zone, p_asistencia boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION public.confirmacion_vigente(p_inscripcion uuid, p_instante timestamp with time zone, p_asistencia boolean) TO salepichanga_consulta_cupos;


--
-- Name: COLUMN inscripciones.id; Type: ACL; Schema: public; Owner: salepichanga_owner
--

GRANT SELECT(id) ON TABLE public.inscripciones TO salepichanga_consulta_cupos;


--
-- Name: COLUMN inscripciones.encuentro_id; Type: ACL; Schema: public; Owner: salepichanga_owner
--

GRANT SELECT(encuentro_id) ON TABLE public.inscripciones TO salepichanga_consulta_cupos;


--
-- Name: COLUMN inscripciones.estado; Type: ACL; Schema: public; Owner: salepichanga_owner
--

GRANT SELECT(estado) ON TABLE public.inscripciones TO salepichanga_consulta_cupos;


--
-- Name: FUNCTION confirmar_inscripcion(p_inscripcion_id uuid, p_organizador_id uuid); Type: ACL; Schema: public; Owner: salepichanga_owner
--

REVOKE ALL ON FUNCTION public.confirmar_inscripcion(p_inscripcion_id uuid, p_organizador_id uuid) FROM PUBLIC;


--
-- Name: FUNCTION consultar_cupos_publicados(p_encuentro uuid); Type: ACL; Schema: public; Owner: salepichanga_consulta_cupos
--

REVOKE ALL ON FUNCTION public.consultar_cupos_publicados(p_encuentro uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION public.consultar_cupos_publicados(p_encuentro uuid) TO comunidad_deportiva_app;


--
-- Name: FUNCTION dar_baja_inscripcion(p_inscripcion_id uuid, p_usuario_id uuid); Type: ACL; Schema: public; Owner: salepichanga_owner
--

REVOKE ALL ON FUNCTION public.dar_baja_inscripcion(p_inscripcion_id uuid, p_usuario_id uuid) FROM PUBLIC;


--
-- Name: FUNCTION finalizar_encuentro(p_encuentro_id uuid, p_organizador_id uuid); Type: ACL; Schema: public; Owner: salepichanga_owner
--

REVOKE ALL ON FUNCTION public.finalizar_encuentro(p_encuentro_id uuid, p_organizador_id uuid) FROM PUBLIC;


--
-- Name: FUNCTION obtener_cupos_disponibles(p_encuentro_id uuid); Type: ACL; Schema: public; Owner: salepichanga_owner
--

REVOKE ALL ON FUNCTION public.obtener_cupos_disponibles(p_encuentro_id uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION public.obtener_cupos_disponibles(p_encuentro_id uuid) TO salepichanga_consulta_cupos;


--
-- Name: FUNCTION obtener_cupos_efectivos(p_encuentro_id uuid); Type: ACL; Schema: public; Owner: salepichanga_owner
--

REVOKE ALL ON FUNCTION public.obtener_cupos_efectivos(p_encuentro_id uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION public.obtener_cupos_efectivos(p_encuentro_id uuid) TO salepichanga_consulta_cupos;


--
-- Name: FUNCTION publicar_encuentro(p_encuentro_id uuid, p_organizador_id uuid); Type: ACL; Schema: public; Owner: salepichanga_owner
--

REVOKE ALL ON FUNCTION public.publicar_encuentro(p_encuentro_id uuid, p_organizador_id uuid) FROM PUBLIC;


--
-- Name: FUNCTION rechazar_escritura_repeatable_read(); Type: ACL; Schema: public; Owner: salepichanga_owner
--

REVOKE ALL ON FUNCTION public.rechazar_escritura_repeatable_read() FROM PUBLIC;


--
-- Name: FUNCTION reconfirmaciones_pendientes(p_encuentro uuid, p_instante timestamp with time zone); Type: ACL; Schema: public; Owner: salepichanga_owner
--

REVOKE ALL ON FUNCTION public.reconfirmaciones_pendientes(p_encuentro uuid, p_instante timestamp with time zone) FROM PUBLIC;
GRANT ALL ON FUNCTION public.reconfirmaciones_pendientes(p_encuentro uuid, p_instante timestamp with time zone) TO salepichanga_consulta_cupos;


--
-- Name: FUNCTION registrar_auditoria(); Type: ACL; Schema: public; Owner: salepichanga_owner
--

REVOKE ALL ON FUNCTION public.registrar_auditoria() FROM PUBLIC;


--
-- Name: FUNCTION registrar_contexto_tecnico(); Type: ACL; Schema: public; Owner: salepichanga_owner
--

REVOKE ALL ON FUNCTION public.registrar_contexto_tecnico() FROM PUBLIC;


--
-- Name: FUNCTION reprogramar_encuentro(p_solicitud uuid, p_encuentro uuid, p_responsable uuid, p_motivo text, p_inicio timestamp with time zone, p_termino timestamp with time zone, p_cierre timestamp with time zone, p_reserva_segundos integer); Type: ACL; Schema: public; Owner: salepichanga_owner
--

REVOKE ALL ON FUNCTION public.reprogramar_encuentro(p_solicitud uuid, p_encuentro uuid, p_responsable uuid, p_motivo text, p_inicio timestamp with time zone, p_termino timestamp with time zone, p_cierre timestamp with time zone, p_reserva_segundos integer) FROM PUBLIC;


--
-- Name: FUNCTION responder_reconfirmacion(p_revision uuid, p_inscripcion uuid, p_jugador uuid, p_aceptar boolean); Type: ACL; Schema: public; Owner: salepichanga_owner
--

REVOKE ALL ON FUNCTION public.responder_reconfirmacion(p_revision uuid, p_inscripcion uuid, p_jugador uuid, p_aceptar boolean) FROM PUBLIC;


--
-- Name: FUNCTION validar_asistencia(); Type: ACL; Schema: public; Owner: salepichanga_owner
--

REVOKE ALL ON FUNCTION public.validar_asistencia() FROM PUBLIC;


--
-- Name: FUNCTION validar_capacidad_encuentro(); Type: ACL; Schema: public; Owner: salepichanga_owner
--

REVOKE ALL ON FUNCTION public.validar_capacidad_encuentro() FROM PUBLIC;


--
-- Name: FUNCTION validar_ciclo_encuentro(); Type: ACL; Schema: public; Owner: salepichanga_owner
--

REVOKE ALL ON FUNCTION public.validar_ciclo_encuentro() FROM PUBLIC;


--
-- Name: FUNCTION validar_cupo_inscripcion(); Type: ACL; Schema: public; Owner: salepichanga_owner
--

REVOKE ALL ON FUNCTION public.validar_cupo_inscripcion() FROM PUBLIC;


--
-- Name: COLUMN reconfirmaciones.reprogramacion_id; Type: ACL; Schema: public; Owner: salepichanga_owner
--

GRANT SELECT(reprogramacion_id) ON TABLE public.reconfirmaciones TO salepichanga_consulta_cupos;


--
-- Name: COLUMN reconfirmaciones.inscripcion_id; Type: ACL; Schema: public; Owner: salepichanga_owner
--

GRANT SELECT(inscripcion_id) ON TABLE public.reconfirmaciones TO salepichanga_consulta_cupos;


--
-- Name: COLUMN reconfirmaciones.respuesta; Type: ACL; Schema: public; Owner: salepichanga_owner
--

GRANT SELECT(respuesta) ON TABLE public.reconfirmaciones TO salepichanga_consulta_cupos;


--
-- Name: COLUMN reprogramaciones.id; Type: ACL; Schema: public; Owner: salepichanga_owner
--

GRANT SELECT(id) ON TABLE public.reprogramaciones TO salepichanga_consulta_cupos;


--
-- Name: COLUMN reprogramaciones.orden; Type: ACL; Schema: public; Owner: salepichanga_owner
--

GRANT SELECT(orden) ON TABLE public.reprogramaciones TO salepichanga_consulta_cupos;


--
-- Name: COLUMN reprogramaciones.encuentro_id; Type: ACL; Schema: public; Owner: salepichanga_owner
--

GRANT SELECT(encuentro_id) ON TABLE public.reprogramaciones TO salepichanga_consulta_cupos;


--
-- Name: COLUMN reprogramaciones.reserva_hasta; Type: ACL; Schema: public; Owner: salepichanga_owner
--

GRANT SELECT(reserva_hasta) ON TABLE public.reprogramaciones TO salepichanga_consulta_cupos;


--
-- Name: DEFAULT PRIVILEGES FOR FUNCTIONS; Type: DEFAULT ACL; Schema: -; Owner: salepichanga_owner
--

ALTER DEFAULT PRIVILEGES FOR ROLE salepichanga_owner REVOKE ALL ON FUNCTIONS FROM PUBLIC;


--
-- PostgreSQL database dump complete
--

\unrestrict VnRUm9k1QabQ34xTVNtoAeHVahAvQWPfgKECIMs0XpRhKBKCx6hVCi4XtHkNcaC

