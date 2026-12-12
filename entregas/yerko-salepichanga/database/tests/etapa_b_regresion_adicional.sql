\set ON_ERROR_STOP on
BEGIN;
SET LOCAL search_path = pg_catalog;
SET LOCAL statement_timeout = '15s';
SET LOCAL lock_timeout = '3s';

DO $test$
DECLARE
    fixture public.encuentros%ROWTYPE;
    source public.encuentros%ROWTYPE;
    players uuid[];
    application_id uuid;
    audit_count bigint;
BEGIN
    IF current_database() <> 'salepichanga_db'
       OR (SELECT system_identifier FROM pg_control_system()) <> 7715991822231725152 THEN
        RAISE EXCEPTION 'Prueba reservada para el clúster aislado';
    END IF;
    SELECT * INTO STRICT source FROM public.encuentros ORDER BY id LIMIT 1;
    SELECT array_agg(id ORDER BY id) INTO players FROM public.usuarios WHERE id <> source.organizador_id;
    IF coalesce(cardinality(players), 0) < 2 THEN RAISE EXCEPTION 'Se necesitan dos jugadores'; END IF;

    INSERT INTO public.encuentros (
        organizador_id, actividad_id, lugar_id, titulo, inicio_en, termino_en,
        cierre_postulaciones_en, max_participantes, vacantes_ofertadas
    ) VALUES (source.organizador_id, source.actividad_id, source.lugar_id, 'Fixture validaciones adicionales',
              clock_timestamp() + interval '2 days', clock_timestamp() + interval '3 days',
              clock_timestamp() - interval '1 second', 3, 2)
    RETURNING * INTO STRICT fixture;
    BEGIN
        PERFORM public.publicar_encuentro(fixture.id, fixture.organizador_id);
        RAISE EXCEPTION 'A01: publicación vencida aceptada';
    EXCEPTION WHEN check_violation THEN
        IF SQLERRM <> 'La convocatoria ya venció' THEN RAISE; END IF;
    END;
    RAISE NOTICE 'A01|APROBADA|23514|publicación vencida rechazada';

    UPDATE public.encuentros SET cierre_postulaciones_en = clock_timestamp() + interval '1 day'
    WHERE id = fixture.id;
    PERFORM public.publicar_encuentro(fixture.id, fixture.organizador_id);
    INSERT INTO public.inscripciones (encuentro_id, usuario_id)
    VALUES (fixture.id, players[1]) RETURNING id INTO STRICT application_id;
    PERFORM public.confirmar_inscripcion(application_id, fixture.organizador_id);
    INSERT INTO public.inscripciones (encuentro_id, usuario_id)
    VALUES (fixture.id, players[2]) RETURNING id INTO STRICT application_id;
    PERFORM public.confirmar_inscripcion(application_id, fixture.organizador_id);
    BEGIN
        UPDATE public.encuentros SET vacantes_ofertadas = 1 WHERE id = fixture.id;
        RAISE EXCEPTION 'A02: reducción por debajo de los confirmados aceptada';
    EXCEPTION WHEN raise_exception THEN
        IF SQLERRM <> 'Las vacantes no pueden ser inferiores a los jugadores confirmados' THEN RAISE; END IF;
    END;
    IF public.obtener_cupos_disponibles(fixture.id) IS DISTINCT FROM 0
       OR public.obtener_cupos_efectivos(fixture.id) IS DISTINCT FROM 0 THEN
        RAISE EXCEPTION 'A02: saldos esperados en cero';
    END IF;
    RAISE NOTICE 'A02|APROBADA|P0001|capacidad inferior a confirmados rechazada';

    SELECT count(*) INTO audit_count FROM public.auditoria WHERE entidad_id = fixture.id;
    UPDATE public.encuentros SET titulo = titulo WHERE id = fixture.id;
    IF (SELECT count(*) FROM public.auditoria WHERE entidad_id = fixture.id) <> audit_count + 1 THEN
        RAISE EXCEPTION 'A03: política observada de auditoría sin cambios funcionales difiere';
    END IF;
    RAISE NOTICE 'A03|APROBADA||la actualización sin cambios funcionales se audita';

    PERFORM public.cerrar_convocatoria(fixture.id, fixture.organizador_id);
    PERFORM public.dar_baja_inscripcion(application_id, players[2]);
    IF public.obtener_cupos_disponibles(fixture.id) IS DISTINCT FROM 1
       OR public.obtener_cupos_efectivos(fixture.id) IS DISTINCT FROM 0 THEN
        RAISE EXCEPTION 'A04: cierre manual y saldos incorrectos';
    END IF;
    RAISE NOTICE 'A04|APROBADA||cierre manual mantiene cero efectivo aunque se libere un cupo';
END;
$test$;

ROLLBACK;
