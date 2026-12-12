\set ON_ERROR_STOP on
BEGIN;
SET LOCAL search_path = pg_catalog;
SET LOCAL statement_timeout = '15s';
SET LOCAL lock_timeout = '3s';

DO $test$
DECLARE
    fixture public.encuentros%ROWTYPE;
    confirmed public.inscripciones%ROWTYPE;
    pending public.inscripciones%ROWTYPE;
    cancelled public.encuentros%ROWTYPE;
    repeat_cancel public.encuentros%ROWTYPE;
    players uuid[];
    baseline_audit bigint;
    audit_after bigint;
    sample_time timestamptz := clock_timestamp();
BEGIN
    IF current_database() <> 'salepichanga_db'
       OR (SELECT system_identifier FROM pg_control_system()) <> 7715991822231725152 THEN
        RAISE EXCEPTION 'Prueba reservada para el clúster aislado de la Etapa A';
    END IF;

    INSERT INTO public.encuentros (
        organizador_id, actividad_id, lugar_id, titulo, inicio_en, termino_en,
        cierre_postulaciones_en, max_participantes, vacantes_ofertadas, estado, publicado_en
    )
    SELECT organizador_id, actividad_id, lugar_id, 'Prueba C001 rollback',
           sample_time + interval '2 days', sample_time + interval '2 days 1 hour',
           sample_time + interval '1 day', 4, 2, 'BORRADOR', NULL
    FROM public.encuentros ORDER BY id LIMIT 1
    RETURNING * INTO STRICT fixture;

    IF to_regprocedure('public.publicar_encuentro(uuid,uuid)') IS NULL THEN
        UPDATE public.encuentros SET estado = 'PUBLICADO', publicado_en = sample_time
        WHERE id = fixture.id RETURNING * INTO STRICT fixture;
    ELSE
        SELECT * INTO STRICT fixture FROM public.publicar_encuentro(fixture.id, fixture.organizador_id);
    END IF;

    SELECT array_agg(id ORDER BY id) INTO players
    FROM public.usuarios WHERE id <> fixture.organizador_id;
    IF coalesce(cardinality(players), 0) < 2 THEN
        RAISE EXCEPTION 'C001 requiere dos jugadores disponibles';
    END IF;

    INSERT INTO public.inscripciones (encuentro_id, usuario_id, actualizado_en)
    VALUES (fixture.id, players[1], now() - interval '1 hour')
    RETURNING * INTO STRICT confirmed;
    INSERT INTO public.inscripciones (encuentro_id, usuario_id, actualizado_en)
    VALUES (fixture.id, players[2], now() - interval '1 hour')
    RETURNING * INTO STRICT pending;

    SELECT * INTO STRICT confirmed
    FROM public.confirmar_inscripcion(confirmed.id, fixture.organizador_id);
    IF confirmed.estado <> 'CONFIRMADA' OR confirmed.confirmada_en IS NULL
       OR public.obtener_cupos_disponibles(fixture.id) IS DISTINCT FROM 1 THEN
        RAISE EXCEPTION 'C001-01: confirmación o saldo físico inesperado';
    END IF;
    RAISE NOTICE 'C001-01|APROBADA|confirmación y saldo físico';

    SELECT count(*) INTO baseline_audit FROM public.auditoria
    WHERE entidad_id IN (fixture.id, confirmed.id, pending.id);
    SELECT * INTO STRICT cancelled
    FROM public.cancelar_encuentro(fixture.id, fixture.organizador_id, 'Prueba C001');
    IF cancelled.estado <> 'CANCELADO' OR cancelled.cancelado_en IS NULL
       OR (SELECT count(*) FROM public.inscripciones
           WHERE encuentro_id = fixture.id AND estado = 'CANCELADA_PARTIDO'
             AND cancelada_en IS NOT NULL AND actualizado_en = now()) <> 2
       OR NOT EXISTS (SELECT FROM public.inscripciones WHERE id = confirmed.id
                      AND confirmada_en = confirmed.confirmada_en) THEN
        RAISE EXCEPTION 'C001-02: cascada, fecha de actualización o historia incorrecta';
    END IF;
    RAISE NOTICE 'C001-02|APROBADA|cascada, fecha de actualización e historia';

    SELECT count(*) INTO audit_after FROM public.auditoria
    WHERE entidad_id IN (fixture.id, confirmed.id, pending.id);
    IF audit_after <> baseline_audit + 3 THEN
        RAISE EXCEPTION 'C001-03: se esperaban tres entradas de auditoría';
    END IF;
    RAISE NOTICE 'C001-03|APROBADA|tres entradas de auditoría';

    SELECT * INTO STRICT repeat_cancel
    FROM public.cancelar_encuentro(fixture.id, fixture.organizador_id, 'Reintento C001');
    IF repeat_cancel.cancelado_en IS DISTINCT FROM cancelled.cancelado_en
       OR repeat_cancel.motivo_cancelacion IS DISTINCT FROM cancelled.motivo_cancelacion
       OR (SELECT count(*) FROM public.auditoria
           WHERE entidad_id IN (fixture.id, confirmed.id, pending.id)) <> audit_after THEN
        RAISE EXCEPTION 'C001-04: el reintento cambió los datos o la auditoría';
    END IF;
    RAISE NOTICE 'C001-04|APROBADA|reintento de cancelación idempotente';
END;
$test$;

ROLLBACK;

DO $verify_rollback$
BEGIN
    IF EXISTS (SELECT FROM public.encuentros WHERE titulo = 'Prueba C001 rollback')
       OR EXISTS (SELECT FROM public.auditoria
                  WHERE datos_nuevos ->> 'titulo' = 'Prueba C001 rollback') THEN
        RAISE EXCEPTION 'C001-05: quedaron datos de prueba después del rollback';
    END IF;
    RAISE NOTICE 'C001-05|APROBADA|rollback de datos y auditoría';
END;
$verify_rollback$;
