\set ON_ERROR_STOP on
BEGIN;
SET LOCAL search_path = pg_catalog;
SET LOCAL lock_timeout = '3s';
SET LOCAL statement_timeout = '20s';
DO $guard$
BEGIN
    IF current_database() <> 'salepichanga_db'
       OR current_setting('server_version_num')::integer / 10000 <> 18
       OR (SELECT system_identifier FROM pg_control_system()) <> 7715991822231725152 THEN
        RAISE EXCEPTION 'Se requiere el clúster aislado de la Etapa A';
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
COMMIT;
