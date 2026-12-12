\set ON_ERROR_STOP on
BEGIN;
SET LOCAL search_path = pg_catalog;
SET LOCAL statement_timeout = '15s';
SET LOCAL lock_timeout = '3s';

DO $test$
DECLARE
    fixture public.encuentros%ROWTYPE;
    first_close timestamptz;
    second_close timestamptz;
    confirmed_id uuid;
    pending_id uuid;
    missing_id uuid := gen_random_uuid();
    players uuid[];
    expected_error_seen boolean;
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
    SELECT organizador_id, actividad_id, lugar_id, 'Prueba B operaciones rollback',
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
        RAISE EXCEPTION 'La prueba requiere dos jugadores';
    END IF;

    INSERT INTO public.inscripciones (encuentro_id, usuario_id)
    VALUES (fixture.id, players[1]) RETURNING id INTO STRICT confirmed_id;
    INSERT INTO public.inscripciones (encuentro_id, usuario_id)
    VALUES (fixture.id, players[2]) RETURNING id INTO STRICT pending_id;
    PERFORM public.confirmar_inscripcion(confirmed_id, fixture.organizador_id);

    SELECT count(*) INTO audit_after FROM public.auditoria
    WHERE entidad_id IN (fixture.id, confirmed_id, pending_id);
    PERFORM public.confirmar_inscripcion(confirmed_id, fixture.organizador_id);
    IF (SELECT count(*) FROM public.auditoria
        WHERE entidad_id IN (fixture.id, confirmed_id, pending_id)) <> audit_after THEN
        RAISE EXCEPTION 'BOP-01: la confirmación repetida escribió auditoría';
    END IF;
    RAISE NOTICE 'BOP-01|APROBADA|confirmación repetida sin escritura';

    expected_error_seen := false;
    BEGIN
        PERFORM public.cerrar_convocatoria(fixture.id, NULL);
    EXCEPTION WHEN raise_exception THEN
        IF SQLERRM <> 'Operacion no autorizada' THEN RAISE; END IF;
        expected_error_seen := true;
    END;
    IF NOT expected_error_seen
       OR EXISTS (SELECT FROM public.encuentros WHERE id = fixture.id AND cierre_manual_en IS NOT NULL)
       OR (SELECT count(*) FROM public.auditoria
           WHERE entidad_id IN (fixture.id, confirmed_id, pending_id)) <> audit_after THEN
        RAISE EXCEPTION 'BOP-02: autorización o atomicidad incorrecta';
    END IF;
    RAISE NOTICE 'BOP-02|APROBADA|P0001|cierre con actor nulo rechazado y sin efectos';

    SELECT e.cierre_manual_en INTO first_close
    FROM public.cerrar_convocatoria(fixture.id, fixture.organizador_id) e;
    IF first_close IS NULL
       OR NOT EXISTS (SELECT FROM public.inscripciones
                      WHERE id = pending_id AND estado = 'VENCIDA' AND resuelta_en = first_close)
       OR NOT EXISTS (SELECT FROM public.inscripciones WHERE id = confirmed_id AND estado = 'CONFIRMADA') THEN
        RAISE EXCEPTION 'BOP-03: cierre manual inconsistente';
    END IF;
    RAISE NOTICE 'BOP-03|APROBADA|cierre vence pendientes y conserva confirmados';

    SELECT count(*) INTO audit_after FROM public.auditoria
    WHERE entidad_id IN (fixture.id, confirmed_id, pending_id);
    SELECT e.cierre_manual_en INTO second_close
    FROM public.cerrar_convocatoria(fixture.id, fixture.organizador_id) e;
    IF second_close IS DISTINCT FROM first_close
       OR (SELECT count(*) FROM public.auditoria
           WHERE entidad_id IN (fixture.id, confirmed_id, pending_id)) <> audit_after THEN
        RAISE EXCEPTION 'BOP-04: cierre repetido modificó el estado';
    END IF;
    RAISE NOTICE 'BOP-04|APROBADA|cierre repetido conserva fecha y auditoría';

    PERFORM public.dar_baja_inscripcion(confirmed_id, players[1]);
    IF public.obtener_cupos_disponibles(fixture.id) IS DISTINCT FROM 2
       OR NOT EXISTS (SELECT FROM public.inscripciones WHERE id = confirmed_id
                      AND estado = 'BAJA_JUGADOR' AND cancelada_en IS NOT NULL) THEN
        RAISE EXCEPTION 'BOP-05: baja o liberación de cupo incorrecta';
    END IF;
    RAISE NOTICE 'BOP-05|APROBADA|baja libera el cupo físico';

    expected_error_seen := false;
    BEGIN
        PERFORM public.confirmar_inscripcion(missing_id, fixture.organizador_id);
    EXCEPTION WHEN raise_exception THEN
        IF SQLERRM <> 'La inscripcion no existe' THEN RAISE; END IF;
        expected_error_seen := true;
    END;
    IF NOT expected_error_seen THEN RAISE EXCEPTION 'BOP-06: se esperaba P0001'; END IF;
    RAISE NOTICE 'BOP-06|APROBADA|P0001|confirmación de UUID inexistente rechazada';
END;
$test$;

ROLLBACK;

DO $verify$
BEGIN
    IF EXISTS (SELECT FROM public.encuentros WHERE titulo = 'Prueba B operaciones rollback')
       OR EXISTS (SELECT FROM public.auditoria
                  WHERE datos_nuevos ->> 'titulo' = 'Prueba B operaciones rollback') THEN
        RAISE EXCEPTION 'BOP-07: quedaron datos de prueba';
    END IF;
    RAISE NOTICE 'BOP-07|APROBADA|ROLLBACK del encuentro y su auditoría';
END;
$verify$;
