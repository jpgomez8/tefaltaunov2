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
-- Plantilla: rollback/C005_acl_funciones_nuevas.sql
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
GRANT EXECUTE ON FUNCTION public.publicar_encuentro(uuid, uuid),
    public.finalizar_encuentro(uuid, uuid),
    public.obtener_cupos_efectivos(uuid) TO PUBLIC;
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

-- Plantilla: rollback/C004_reprogramacion.sql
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
LOCK TABLE public.reconfirmaciones, public.reprogramaciones IN ACCESS EXCLUSIVE MODE;
DO $pre$
BEGIN
    IF EXISTS (SELECT FROM public.reconfirmaciones) OR EXISTS (SELECT FROM public.reprogramaciones) THEN
        RAISE EXCEPTION 'La reversión exige tablas de historial vacías; conservar las revisiones registradas';
    END IF;
END;
$pre$;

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
          AND estado = 'CONFIRMADA';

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
    SET estado = 'VENCIDA',
        resuelta_en = v_fecha
    WHERE encuentro_id = p_encuentro_id
      AND estado = 'PENDIENTE';

    RETURN v_encuentro;
END;
$function$;

CREATE OR REPLACE FUNCTION public.obtener_cupos_disponibles(p_encuentro_id uuid)
 RETURNS integer
 LANGUAGE sql
 STABLE
AS $function$
    SELECT GREATEST(
        e.vacantes_ofertadas - (
            SELECT COUNT(*)::INTEGER
            FROM public.inscripciones i
            WHERE i.encuentro_id = e.id
              AND i.estado = 'CONFIRMADA'
        ),
        0
    )
    FROM public.encuentros e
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

DROP FUNCTION public.responder_reconfirmacion(uuid, uuid, uuid, boolean);
DROP FUNCTION public.reprogramar_encuentro(uuid, uuid, uuid, text, timestamptz, timestamptz, timestamptz, integer);
DROP FUNCTION public.reconfirmaciones_pendientes(uuid, timestamptz);
DROP FUNCTION public.confirmacion_vigente(uuid, timestamptz, boolean);
DROP TABLE public.reconfirmaciones;
DROP TABLE public.reprogramaciones;

-- Plantilla: rollback/C003_grupo_2.sql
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
DROP FUNCTION public.obtener_cupos_efectivos(uuid);
CREATE OR REPLACE FUNCTION public.validar_asistencia()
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
$function$;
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

-- Plantilla: rollback/C002_grupo_1.sql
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
DROP TRIGGER trg_encuentros_ciclo ON public.encuentros;
DROP FUNCTION public.validar_ciclo_encuentro();
DROP FUNCTION public.publicar_encuentro(uuid, uuid);
DROP FUNCTION public.finalizar_encuentro(uuid, uuid);

CREATE OR REPLACE FUNCTION public.validar_cupo_inscripcion()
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
        cancelado_en = clock_timestamp(),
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
$function$;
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
COMMIT;
