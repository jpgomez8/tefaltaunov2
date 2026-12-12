\set ON_ERROR_STOP on
BEGIN;
SET LOCAL search_path = pg_catalog;
DO $deploy$
BEGIN
    IF current_database() <> 'salepichanga_db'
       OR current_user <> 'postgres'
       OR current_setting('server_version_num')::integer / 10000 <> 18
       OR (SELECT system_identifier FROM pg_control_system()) <> 7694056213889544028 THEN
        RAISE EXCEPTION 'Destino de despliegue no autorizado';
    END IF;
END;
$deploy$;
-- Plantilla: migrations/C002_grupo_1.sql
SET LOCAL search_path = pg_catalog;
SET LOCAL lock_timeout = '3s';
SET LOCAL statement_timeout = '20s';
DO $guard$
BEGIN
    IF current_database() <> 'salepichanga_db'
       OR current_setting('server_version_num')::integer / 10000 <> 18
       OR (SELECT system_identifier FROM pg_control_system()) <> 7694056213889544028 THEN
        RAISE EXCEPTION 'Se requiere el clúster original de SalePichanga';
    END IF;
END;
$guard$;

LOCK TABLE public.encuentros, public.inscripciones IN SHARE ROW EXCLUSIVE MODE;
DO $verify$
BEGIN
    IF rtrim(pg_get_functiondef('public.validar_cupo_inscripcion()'::regprocedure), E' \n\r\t') IS DISTINCT FROM rtrim($expected$CREATE OR REPLACE FUNCTION public.validar_cupo_inscripcion()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$
DECLARE
    v_encuentro public.encuentros%ROWTYPE;
    v_confirmados INTEGER;
BEGIN
    IF TG_OP = 'UPDATE' THEN
        IF NEW.encuentro_id IS DISTINCT FROM OLD.encuentro_id
           OR NEW.usuario_id IS DISTINCT FROM OLD.usuario_id THEN
            RAISE EXCEPTION
                'No se puede cambiar el encuentro o usuario de una inscripcion';
        END IF;
    END IF;

    SELECT *
    INTO v_encuentro
    FROM public.encuentros
    WHERE id = NEW.encuentro_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'El encuentro no existe';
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

        IF v_encuentro.inicio_en <= clock_timestamp()
           OR v_encuentro.cierre_postulaciones_en <= clock_timestamp()
           OR v_encuentro.cierre_manual_en IS NOT NULL THEN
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
          AND id <> NEW.id;

        IF v_confirmados >= v_encuentro.vacantes_ofertadas THEN
            RAISE EXCEPTION
                'No existen cupos disponibles';
        END IF;

        IF NEW.estado = 'CONFIRMADA' THEN
            NEW.confirmada_en := clock_timestamp();
            NEW.resuelta_en := NEW.confirmada_en;
        END IF;
    END IF;

    IF NEW.estado = 'BAJA_JUGADOR' THEN
        IF v_encuentro.inicio_en <= clock_timestamp() THEN
            RAISE EXCEPTION
                'No se puede cancelar despues del inicio';
        END IF;

        NEW.cancelada_en := clock_timestamp();
    END IF;

    RETURN NEW;
END;
$function$
$expected$, E' \n\r\t') THEN
        RAISE EXCEPTION 'Definición inesperada: public.validar_cupo_inscripcion()';
    END IF;
    IF rtrim(pg_get_functiondef('public.confirmar_inscripcion(uuid,uuid)'::regprocedure), E' \n\r\t') IS DISTINCT FROM rtrim($expected$CREATE OR REPLACE FUNCTION public.confirmar_inscripcion(p_inscripcion_id uuid, p_organizador_id uuid)
 RETURNS public.inscripciones
 LANGUAGE plpgsql
AS $function$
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
        confirmada_en = clock_timestamp(),
        resuelta_en = clock_timestamp(),
        resuelta_por = p_organizador_id
    WHERE id = p_inscripcion_id
    RETURNING * INTO v_inscripcion;

    RETURN v_inscripcion;
END;
$function$
$expected$, E' \n\r\t') THEN
        RAISE EXCEPTION 'Definición inesperada: public.confirmar_inscripcion(uuid,uuid)';
    END IF;
    IF rtrim(pg_get_functiondef('public.dar_baja_inscripcion(uuid,uuid)'::regprocedure), E' \n\r\t') IS DISTINCT FROM rtrim($expected$CREATE OR REPLACE FUNCTION public.dar_baja_inscripcion(p_inscripcion_id uuid, p_usuario_id uuid)
 RETURNS public.inscripciones
 LANGUAGE plpgsql
AS $function$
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
    SET estado = 'BAJA_JUGADOR',
        cancelada_en = clock_timestamp(),
        motivo_cancelacion = 'Baja voluntaria del jugador'
    WHERE id = p_inscripcion_id
    RETURNING * INTO v_inscripcion;

    RETURN v_inscripcion;
END;
$function$
$expected$, E' \n\r\t') THEN
        RAISE EXCEPTION 'Definición inesperada: public.dar_baja_inscripcion(uuid,uuid)';
    END IF;
    IF rtrim(pg_get_functiondef('public.cancelar_encuentro(uuid,uuid,text)'::regprocedure), E' \n\r\t') IS DISTINCT FROM rtrim($expected$CREATE OR REPLACE FUNCTION public.cancelar_encuentro(p_encuentro_id uuid, p_organizador_id uuid, p_motivo text)
 RETURNS public.encuentros
 LANGUAGE plpgsql
AS $function$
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
        cancelado_en = clock_timestamp(),
        motivo_cancelacion = p_motivo
    WHERE id = p_encuentro_id
    RETURNING * INTO v_encuentro;

    RETURN v_encuentro;
END;
$function$
$expected$, E' \n\r\t') THEN
        RAISE EXCEPTION 'Definición inesperada: public.cancelar_encuentro(uuid,uuid,text)';
    END IF;
    IF rtrim(pg_get_functiondef('public.cancelar_inscripciones_encuentro()'::regprocedure), E' \n\r\t') IS DISTINCT FROM rtrim($expected$CREATE OR REPLACE FUNCTION public.cancelar_inscripciones_encuentro()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$
BEGIN
    IF NEW.estado = 'CANCELADO'
       AND OLD.estado IS DISTINCT FROM NEW.estado THEN

        UPDATE public.inscripciones
        SET
            estado = 'CANCELADA_PARTIDO',
            cancelada_en = NOW(),
            motivo_cancelacion = 'Encuentro cancelado',
            actualizado_en = NOW()
        WHERE encuentro_id = NEW.id
          AND estado IN (
              'PENDIENTE',
              'CONFIRMADA'
          );

    END IF;

    RETURN NEW;
END;
$function$
$expected$, E' \n\r\t') THEN
        RAISE EXCEPTION 'Definición inesperada: public.cancelar_inscripciones_encuentro()';
    END IF;
END;
$verify$;

CREATE OR REPLACE FUNCTION public.validar_cupo_inscripcion()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$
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

    SELECT *
    INTO v_encuentro
    FROM public.encuentros
    WHERE id = NEW.encuentro_id
    FOR UPDATE;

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
           OR v_encuentro.cierre_manual_en IS NOT NULL THEN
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
          AND id <> NEW.id;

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
$function$;

CREATE OR REPLACE FUNCTION public.confirmar_inscripcion(p_inscripcion_id uuid, p_organizador_id uuid)
 RETURNS public.inscripciones
 LANGUAGE plpgsql
AS $function$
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
$function$;

CREATE OR REPLACE FUNCTION public.dar_baja_inscripcion(p_inscripcion_id uuid, p_usuario_id uuid)
 RETURNS public.inscripciones
 LANGUAGE plpgsql
AS $function$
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
$function$;

CREATE OR REPLACE FUNCTION public.cancelar_encuentro(p_encuentro_id uuid, p_organizador_id uuid, p_motivo text)
 RETURNS public.encuentros
 LANGUAGE plpgsql
AS $function$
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
$function$;

CREATE OR REPLACE FUNCTION public.cancelar_inscripciones_encuentro()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$
BEGIN
    IF NEW.estado = 'CANCELADO'
       AND OLD.estado IS DISTINCT FROM NEW.estado THEN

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
$function$;

CREATE FUNCTION public.validar_ciclo_encuentro()
RETURNS trigger LANGUAGE plpgsql
AS $body$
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
                   WHERE encuentro_id = OLD.id AND confirmada_en IS NOT NULL) THEN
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
$body$;

CREATE TRIGGER trg_encuentros_ciclo
BEFORE INSERT OR UPDATE ON public.encuentros
FOR EACH ROW EXECUTE FUNCTION public.validar_ciclo_encuentro();

CREATE FUNCTION public.publicar_encuentro(p_encuentro_id uuid, p_organizador_id uuid)
RETURNS public.encuentros LANGUAGE plpgsql
AS $body$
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
$body$;

CREATE FUNCTION public.finalizar_encuentro(p_encuentro_id uuid, p_organizador_id uuid)
RETURNS public.encuentros LANGUAGE plpgsql
AS $body$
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
$body$;

DO $post$
BEGIN
    IF NOT EXISTS (
        SELECT FROM pg_trigger WHERE tgrelid = 'public.encuentros'::regclass
        AND tgname = 'trg_encuentros_ciclo' AND tgenabled = 'O'
    ) OR NOT EXISTS (
        SELECT FROM pg_trigger
        WHERE tgrelid = 'public.inscripciones'::regclass
          AND tgname = 'trg_inscripciones_actualizado'
          AND tgfoid = 'public.actualizar_fecha_modificacion()'::regprocedure
          AND tgenabled = 'O' AND tgtype = 19
    ) THEN RAISE EXCEPTION 'Dependencia de triggers no disponible'; END IF;
END;
$post$;
DO $verify$
BEGIN
    IF rtrim(pg_get_functiondef('public.validar_cupo_inscripcion()'::regprocedure), E' \n\r\t') IS DISTINCT FROM rtrim($expected$CREATE OR REPLACE FUNCTION public.validar_cupo_inscripcion()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$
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

    SELECT *
    INTO v_encuentro
    FROM public.encuentros
    WHERE id = NEW.encuentro_id
    FOR UPDATE;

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
           OR v_encuentro.cierre_manual_en IS NOT NULL THEN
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
          AND id <> NEW.id;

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
$function$
$expected$, E' \n\r\t') THEN
        RAISE EXCEPTION 'Definición inesperada: public.validar_cupo_inscripcion()';
    END IF;
    IF rtrim(pg_get_functiondef('public.confirmar_inscripcion(uuid,uuid)'::regprocedure), E' \n\r\t') IS DISTINCT FROM rtrim($expected$CREATE OR REPLACE FUNCTION public.confirmar_inscripcion(p_inscripcion_id uuid, p_organizador_id uuid)
 RETURNS public.inscripciones
 LANGUAGE plpgsql
AS $function$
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
$function$
$expected$, E' \n\r\t') THEN
        RAISE EXCEPTION 'Definición inesperada: public.confirmar_inscripcion(uuid,uuid)';
    END IF;
    IF rtrim(pg_get_functiondef('public.dar_baja_inscripcion(uuid,uuid)'::regprocedure), E' \n\r\t') IS DISTINCT FROM rtrim($expected$CREATE OR REPLACE FUNCTION public.dar_baja_inscripcion(p_inscripcion_id uuid, p_usuario_id uuid)
 RETURNS public.inscripciones
 LANGUAGE plpgsql
AS $function$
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
$function$
$expected$, E' \n\r\t') THEN
        RAISE EXCEPTION 'Definición inesperada: public.dar_baja_inscripcion(uuid,uuid)';
    END IF;
    IF rtrim(pg_get_functiondef('public.cancelar_encuentro(uuid,uuid,text)'::regprocedure), E' \n\r\t') IS DISTINCT FROM rtrim($expected$CREATE OR REPLACE FUNCTION public.cancelar_encuentro(p_encuentro_id uuid, p_organizador_id uuid, p_motivo text)
 RETURNS public.encuentros
 LANGUAGE plpgsql
AS $function$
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
$function$
$expected$, E' \n\r\t') THEN
        RAISE EXCEPTION 'Definición inesperada: public.cancelar_encuentro(uuid,uuid,text)';
    END IF;
    IF rtrim(pg_get_functiondef('public.cancelar_inscripciones_encuentro()'::regprocedure), E' \n\r\t') IS DISTINCT FROM rtrim($expected$CREATE OR REPLACE FUNCTION public.cancelar_inscripciones_encuentro()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$
BEGIN
    IF NEW.estado = 'CANCELADO'
       AND OLD.estado IS DISTINCT FROM NEW.estado THEN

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
$function$
$expected$, E' \n\r\t') THEN
        RAISE EXCEPTION 'Definición inesperada: public.cancelar_inscripciones_encuentro()';
    END IF;
END;
$verify$;

-- Plantilla: migrations/C003_grupo_2.sql
SET LOCAL search_path = pg_catalog;
SET LOCAL lock_timeout = '3s';
SET LOCAL statement_timeout = '20s';
DO $guard$
BEGIN
    IF current_database() <> 'salepichanga_db'
       OR current_setting('server_version_num')::integer / 10000 <> 18
       OR (SELECT system_identifier FROM pg_control_system()) <> 7694056213889544028 THEN
        RAISE EXCEPTION 'Se requiere el clúster original de SalePichanga';
    END IF;
END;
$guard$;

LOCK TABLE public.encuentros, public.inscripciones, public.asistencias IN SHARE ROW EXCLUSIVE MODE;
DO $dependencies$
BEGIN
    IF to_regprocedure('public.finalizar_encuentro(uuid,uuid)') IS NULL
       OR NOT EXISTS (SELECT FROM pg_trigger WHERE tgrelid = 'public.asistencias'::regclass
                         AND tgname = 'trg_asistencias_validar' AND tgenabled = 'O') THEN
        RAISE EXCEPTION 'Se requiere el Grupo 1 y el trigger de asistencias habilitado';
    END IF;
END;
$dependencies$;
DO $verify$
BEGIN
    IF rtrim(pg_get_functiondef('public.validar_asistencia()'::regprocedure), E' \n\r\t') IS DISTINCT FROM rtrim($expected$CREATE OR REPLACE FUNCTION public.validar_asistencia()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$
DECLARE
    v_inscripcion RECORD;
BEGIN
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

    IF v_inscripcion.estado_encuentro NOT IN (
        'PUBLICADO', 'FINALIZADO'
    ) THEN
        RAISE EXCEPTION
            'El encuentro no permite registrar asistencia';
    END IF;

    IF v_inscripcion.estado_inscripcion <> 'CONFIRMADA'
       OR v_inscripcion.confirmada_en IS NULL
       OR v_inscripcion.confirmada_en > v_inscripcion.inicio_en
       OR v_inscripcion.cancelada_en IS NOT NULL THEN
        RAISE EXCEPTION
            'El jugador no posee una confirmacion valida';
    END IF;

    IF v_inscripcion.termino_en > clock_timestamp() THEN
        RAISE EXCEPTION
            'El encuentro aun no ha terminado';
    END IF;

    RETURN NEW;
END;
$function$
$expected$, E' \n\r\t') THEN
        RAISE EXCEPTION 'Definición inesperada: public.validar_asistencia()';
    END IF;
END;
$verify$;
CREATE OR REPLACE FUNCTION public.validar_asistencia()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$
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
       OR v_inscripcion.cancelada_en IS NOT NULL THEN
        RAISE EXCEPTION
            'El jugador no posee una confirmacion valida';
    END IF;

    IF v_inscripcion.termino_en > clock_timestamp() THEN
        RAISE EXCEPTION
            'El encuentro aun no ha terminado';
    END IF;

    RETURN NEW;
END;
$function$;
CREATE FUNCTION public.obtener_cupos_efectivos(p_encuentro_id uuid)
RETURNS integer LANGUAGE sql VOLATILE
AS $body$
    WITH instante AS MATERIALIZED (SELECT clock_timestamp() AS ahora)
    SELECT CASE
        WHEN e.estado = 'PUBLICADO'
         AND e.inicio_en > instante.ahora
         AND e.cierre_postulaciones_en > instante.ahora
         AND e.cierre_manual_en IS NULL
        THEN public.obtener_cupos_disponibles(e.id)
        ELSE 0
    END
    FROM public.encuentros e CROSS JOIN instante
    WHERE e.id = p_encuentro_id;
$body$;

COMMENT ON FUNCTION public.obtener_cupos_efectivos(uuid) IS
    'NULL si el encuentro no existe; cero si no admite postulaciones. Vigencia al consultar.';
DO $verify$
BEGIN
    IF rtrim(pg_get_functiondef('public.validar_asistencia()'::regprocedure), E' \n\r\t') IS DISTINCT FROM rtrim($expected$CREATE OR REPLACE FUNCTION public.validar_asistencia()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$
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
       OR v_inscripcion.cancelada_en IS NOT NULL THEN
        RAISE EXCEPTION
            'El jugador no posee una confirmacion valida';
    END IF;

    IF v_inscripcion.termino_en > clock_timestamp() THEN
        RAISE EXCEPTION
            'El encuentro aun no ha terminado';
    END IF;

    RETURN NEW;
END;
$function$
$expected$, E' \n\r\t') THEN
        RAISE EXCEPTION 'Definición inesperada: public.validar_asistencia()';
    END IF;
END;
$verify$;

-- Plantilla: migrations/C004_reprogramacion.sql
SET LOCAL search_path = pg_catalog;
SET LOCAL lock_timeout = '3s';
SET LOCAL statement_timeout = '20s';
DO $guard$
BEGIN
    IF current_database() <> 'salepichanga_db'
       OR current_setting('server_version_num')::integer / 10000 <> 18
       OR (SELECT system_identifier FROM pg_control_system()) <> 7694056213889544028 THEN
        RAISE EXCEPTION 'Se requiere el clúster original de SalePichanga';
    END IF;
END;
$guard$;
LOCK TABLE public.encuentros, public.inscripciones, public.asistencias IN SHARE ROW EXCLUSIVE MODE;
DO $pre$
BEGIN
    IF to_regprocedure('public.obtener_cupos_efectivos(uuid)') IS NULL
       OR to_regprocedure('public.finalizar_encuentro(uuid,uuid)') IS NULL
       OR NOT EXISTS (SELECT FROM pg_trigger WHERE tgrelid = 'public.encuentros'::regclass
                       AND tgname = 'trg_encuentros_ciclo' AND tgenabled = 'O') THEN
        RAISE EXCEPTION 'C004 requiere C002 y C003';
    END IF;
END;
$pre$;

CREATE TABLE public.reprogramaciones (
    id uuid PRIMARY KEY,
    orden bigint GENERATED ALWAYS AS IDENTITY,
    encuentro_id uuid NOT NULL REFERENCES public.encuentros(id) ON DELETE RESTRICT,
    responsable_id uuid NOT NULL REFERENCES public.usuarios(id) ON DELETE RESTRICT,
    motivo text NOT NULL CHECK (btrim(motivo) <> ''),
    creada_en timestamptz NOT NULL,
    inicio_anterior timestamptz NOT NULL,
    termino_anterior timestamptz NOT NULL,
    cierre_anterior timestamptz NOT NULL,
    inicio_nuevo timestamptz NOT NULL,
    termino_nuevo timestamptz NOT NULL,
    cierre_nuevo timestamptz NOT NULL,
    reserva_hasta timestamptz NOT NULL,
    reserva_segundos integer NOT NULL CHECK (reserva_segundos BETWEEN 1 AND 86400),
    aplicando boolean NOT NULL DEFAULT true,
    CHECK (creada_en < reserva_hasta AND reserva_hasta <= least(inicio_nuevo, cierre_nuevo)
           AND reserva_hasta <= creada_en + interval '24 hours'
           AND cierre_nuevo <= inicio_nuevo AND termino_nuevo > inicio_nuevo)
);
CREATE INDEX reprogramaciones_encuentro_orden_idx
    ON public.reprogramaciones (encuentro_id, orden DESC);

CREATE TABLE public.reconfirmaciones (
    reprogramacion_id uuid NOT NULL REFERENCES public.reprogramaciones(id) ON DELETE RESTRICT,
    inscripcion_id uuid NOT NULL REFERENCES public.inscripciones(id) ON DELETE RESTRICT,
    respuesta text NOT NULL DEFAULT 'PENDIENTE'
        CHECK (respuesta IN ('PENDIENTE', 'ACEPTADA', 'RECHAZADA', 'VENCIDA', 'SUSTITUIDA', 'CANCELADA')),
    respondida_en timestamptz,
    PRIMARY KEY (reprogramacion_id, inscripcion_id),
    CHECK ((respuesta = 'PENDIENTE') = (respondida_en IS NULL))
);
CREATE INDEX reconfirmaciones_inscripcion_idx ON public.reconfirmaciones (inscripcion_id);
REVOKE ALL ON public.reprogramaciones, public.reconfirmaciones FROM PUBLIC;

CREATE FUNCTION public.confirmacion_vigente(p_inscripcion uuid, p_instante timestamptz, p_asistencia boolean)
RETURNS boolean LANGUAGE sql STABLE SET search_path = pg_catalog
AS $sql$
    SELECT coalesce((
        SELECT c.respuesta = 'ACEPTADA'
               OR (NOT p_asistencia AND c.respuesta = 'PENDIENTE' AND p_instante < r.reserva_hasta)
        FROM public.reconfirmaciones c JOIN public.reprogramaciones r ON r.id = c.reprogramacion_id
        WHERE c.inscripcion_id = p_inscripcion
        ORDER BY r.orden DESC LIMIT 1
    ), true);
$sql$;

CREATE FUNCTION public.reconfirmaciones_pendientes(p_encuentro uuid, p_instante timestamptz)
RETURNS boolean LANGUAGE sql STABLE SET search_path = pg_catalog
AS $sql$
    SELECT EXISTS (
        SELECT FROM public.reconfirmaciones c JOIN public.reprogramaciones r ON r.id = c.reprogramacion_id
        JOIN public.inscripciones i ON i.id = c.inscripcion_id
        WHERE r.encuentro_id = p_encuentro AND c.respuesta = 'PENDIENTE'
          AND i.estado = 'CONFIRMADA' AND p_instante < r.reserva_hasta
    );
$sql$;

CREATE OR REPLACE FUNCTION public.validar_ciclo_encuentro()
RETURNS trigger LANGUAGE plpgsql
AS $body$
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
$body$;

CREATE OR REPLACE FUNCTION public.validar_cupo_inscripcion()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$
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

    SELECT *
    INTO v_encuentro
    FROM public.encuentros
    WHERE id = NEW.encuentro_id
    FOR UPDATE;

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
$function$;

CREATE OR REPLACE FUNCTION public.validar_capacidad_encuentro()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$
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
$function$;

CREATE OR REPLACE FUNCTION public.cerrar_convocatoria(p_encuentro_id uuid, p_organizador_id uuid)
 RETURNS public.encuentros
 LANGUAGE plpgsql
AS $function$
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
$function$;

CREATE OR REPLACE FUNCTION public.obtener_cupos_disponibles(p_encuentro_id uuid)
 RETURNS integer
 LANGUAGE sql
 VOLATILE
AS $function$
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
$function$;

CREATE OR REPLACE FUNCTION public.obtener_cupos_efectivos(p_encuentro_id uuid)
RETURNS integer LANGUAGE sql VOLATILE
AS $body$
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
$body$;

CREATE OR REPLACE FUNCTION public.validar_asistencia()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$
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
$function$;

CREATE OR REPLACE FUNCTION public.cancelar_inscripciones_encuentro()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$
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
$function$;

CREATE FUNCTION public.reprogramar_encuentro(
    p_solicitud uuid, p_encuentro uuid, p_responsable uuid, p_motivo text,
    p_inicio timestamptz, p_termino timestamptz, p_cierre timestamptz,
    p_reserva_segundos integer DEFAULT 86400
) RETURNS uuid LANGUAGE plpgsql SET search_path = pg_catalog
AS $sql$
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
$sql$;

CREATE FUNCTION public.responder_reconfirmacion(
    p_revision uuid, p_inscripcion uuid, p_jugador uuid, p_aceptar boolean
) RETURNS text LANGUAGE plpgsql SET search_path = pg_catalog
AS $sql$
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
$sql$;

REVOKE EXECUTE ON FUNCTION public.confirmacion_vigente(uuid, timestamptz, boolean),
    public.reconfirmaciones_pendientes(uuid, timestamptz),
    public.reprogramar_encuentro(uuid, uuid, uuid, text, timestamptz, timestamptz, timestamptz, integer),
    public.responder_reconfirmacion(uuid, uuid, uuid, boolean) FROM PUBLIC;

-- Plantilla: migrations/C005_acl_funciones_nuevas.sql
SET LOCAL search_path = pg_catalog;
SET LOCAL statement_timeout = '10s';
DO $guard$
BEGIN
    IF current_database() <> 'salepichanga_db'
       OR (SELECT system_identifier FROM pg_control_system()) <> 7694056213889544028
       OR to_regclass('public.reconfirmaciones') IS NULL THEN
        RAISE EXCEPTION 'Se requiere C004 en el clúster original';
    END IF;
END;
$guard$;
DO $check$
DECLARE
    expected integer := 3;
    actual integer;
BEGIN
    SELECT count(*) INTO actual FROM pg_proc p
    CROSS JOIN LATERAL aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) a
    WHERE p.oid IN ('public.publicar_encuentro(uuid,uuid)'::regprocedure,
                    'public.finalizar_encuentro(uuid,uuid)'::regprocedure,
                    'public.obtener_cupos_efectivos(uuid)'::regprocedure)
      AND a.grantee = 0 AND a.privilege_type = 'EXECUTE';
    IF actual <> expected THEN RAISE EXCEPTION 'ACL de funciones nuevas inesperada'; END IF;
END;
$check$;
REVOKE EXECUTE ON FUNCTION public.publicar_encuentro(uuid, uuid),
    public.finalizar_encuentro(uuid, uuid),
    public.obtener_cupos_efectivos(uuid) FROM PUBLIC;
DO $check$
DECLARE
    expected integer := 0;
    actual integer;
BEGIN
    SELECT count(*) INTO actual FROM pg_proc p
    CROSS JOIN LATERAL aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) a
    WHERE p.oid IN ('public.publicar_encuentro(uuid,uuid)'::regprocedure,
                    'public.finalizar_encuentro(uuid,uuid)'::regprocedure,
                    'public.obtener_cupos_efectivos(uuid)'::regprocedure)
      AND a.grantee = 0 AND a.privilege_type = 'EXECUTE';
    IF actual <> expected THEN RAISE EXCEPTION 'ACL de funciones nuevas inesperada'; END IF;
END;
$check$;
COMMIT;
