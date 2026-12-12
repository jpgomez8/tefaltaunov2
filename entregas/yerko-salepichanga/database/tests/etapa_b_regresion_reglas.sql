\set ON_ERROR_STOP on
BEGIN;
SET LOCAL search_path = pg_catalog;
SET LOCAL statement_timeout = '20s';
SET LOCAL lock_timeout = '3s';

DO $test$
DECLARE
    source public.encuentros%ROWTYPE;
    fixture public.encuentros%ROWTYPE;
    state_after public.encuentros%ROWTYPE;
    player uuid;
    application_id uuid;
    report_id uuid;
    session_id uuid;
    token text := 'synthetic-' || gen_random_uuid();
    sample_time timestamptz := clock_timestamp();
BEGIN
    IF current_database() <> 'salepichanga_db'
       OR (SELECT system_identifier FROM pg_control_system()) <> 7715991822231725152 THEN
        RAISE EXCEPTION 'Prueba reservada para el clúster aislado';
    END IF;

    SELECT * INTO STRICT source FROM public.encuentros ORDER BY id LIMIT 1;
    SELECT id INTO STRICT player FROM public.usuarios WHERE id <> source.organizador_id ORDER BY id LIMIT 1;

    INSERT INTO public.encuentros (
        organizador_id, actividad_id, lugar_id, titulo, inicio_en, termino_en,
        cierre_postulaciones_en, max_participantes, vacantes_ofertadas
    ) VALUES (
        source.organizador_id, source.actividad_id, source.lugar_id, 'Fixture regresión paquetizada',
        sample_time + interval '2 seconds', sample_time + interval '3 seconds',
        sample_time + interval '2 seconds', 4, 2
    ) RETURNING * INTO STRICT fixture;

    IF public.obtener_cupos_efectivos(fixture.id) IS DISTINCT FROM 0
       OR public.obtener_cupos_efectivos(NULL) IS NOT NULL
       OR public.obtener_cupos_efectivos(gen_random_uuid()) IS NOT NULL THEN
        RAISE EXCEPTION 'R01: contrato de cupos incorrecto';
    END IF;
    RAISE NOTICE 'R01|APROBADA|borrador sin disponibilidad y UUID inexistente devuelve NULL';

    SELECT * INTO STRICT fixture FROM public.publicar_encuentro(fixture.id, fixture.organizador_id);
    IF fixture.publicado_en IS NULL OR fixture.estado <> 'PUBLICADO'
       OR public.obtener_cupos_efectivos(fixture.id) IS DISTINCT FROM 2 THEN
        RAISE EXCEPTION 'R02: publicación incorrecta';
    END IF;
    SELECT * INTO STRICT state_after FROM public.publicar_encuentro(fixture.id, fixture.organizador_id);
    IF state_after.publicado_en IS DISTINCT FROM fixture.publicado_en THEN
        RAISE EXCEPTION 'R02: publicación no idempotente';
    END IF;
    RAISE NOTICE 'R02|APROBADA|publicación idempotente y saldo efectivo activo';

    BEGIN
        PERFORM public.finalizar_encuentro(fixture.id, fixture.organizador_id);
        RAISE EXCEPTION 'R03: finalización anticipada aceptada';
    EXCEPTION WHEN check_violation THEN
        IF SQLERRM <> 'El encuentro aún no ha terminado' THEN RAISE; END IF;
    END;
    RAISE NOTICE 'R03|APROBADA|23514|finalización anticipada rechazada';

    INSERT INTO public.inscripciones (encuentro_id, usuario_id, mensaje)
    VALUES (fixture.id, player, 'Inicial') RETURNING id INTO STRICT application_id;
    UPDATE public.inscripciones SET mensaje = 'Editado pendiente' WHERE id = application_id;
    PERFORM public.confirmar_inscripcion(application_id, fixture.organizador_id);
    IF NOT EXISTS (SELECT FROM public.inscripciones
        WHERE id = application_id AND mensaje = 'Editado pendiente'
          AND confirmada_en >= postulada_en AND resuelta_en = confirmada_en
          AND resuelta_por = fixture.organizador_id) THEN
        RAISE EXCEPTION 'R04: mensaje o metadatos de confirmación incorrectos';
    END IF;
    RAISE NOTICE 'R04|APROBADA|mensaje pendiente y cronología de confirmación';

    BEGIN
        UPDATE public.encuentros SET termino_en = termino_en + interval '1 minute' WHERE id = fixture.id;
        RAISE EXCEPTION 'R05: reprogramación ordinaria aceptada';
    EXCEPTION WHEN check_violation THEN
        IF SQLERRM <> 'El cambio de horario requiere una reprogramación explícita' THEN RAISE; END IF;
    END;
    RAISE NOTICE 'R05|APROBADA|23514|reprogramación ordinaria con confirmados bloqueada';

    PERFORM pg_sleep(greatest(0, extract(epoch FROM fixture.termino_en - clock_timestamp()) + 0.05));
    IF public.obtener_cupos_efectivos(fixture.id) IS DISTINCT FROM 0
       OR public.obtener_cupos_disponibles(fixture.id) IS DISTINCT FROM 1 THEN
        RAISE EXCEPTION 'R06: saldo efectivo y físico incorrectos';
    END IF;
    BEGIN
        INSERT INTO public.asistencias (inscripcion_id) VALUES (application_id);
        RAISE EXCEPTION 'R06: asistencia de encuentro publicado aceptada';
    EXCEPTION WHEN raise_exception THEN
        IF SQLERRM <> 'El encuentro no permite registrar asistencia' THEN RAISE; END IF;
    END;
    RAISE NOTICE 'R06|APROBADA|P0001|convocatoria vencida y asistencia publicada rechazada';

    SELECT * INTO STRICT fixture FROM public.finalizar_encuentro(fixture.id, fixture.organizador_id);
    PERFORM public.finalizar_encuentro(fixture.id, fixture.organizador_id);
    INSERT INTO public.asistencias (inscripcion_id) VALUES (application_id);
    BEGIN
        INSERT INTO public.asistencias (inscripcion_id) VALUES (application_id);
        RAISE EXCEPTION 'R07: asistencia duplicada aceptada';
    EXCEPTION WHEN unique_violation THEN NULL;
    END;
    BEGIN
        UPDATE public.encuentros SET titulo = 'Edición terminal' WHERE id = fixture.id;
        RAISE EXCEPTION 'R07: edición terminal aceptada';
    EXCEPTION WHEN check_violation THEN
        IF SQLERRM <> 'Un encuentro terminal no admite modificaciones ordinarias' THEN RAISE; END IF;
    END;
    RAISE NOTICE 'R07|APROBADA|23505;23514|asistencia válida única y encuentro terminal protegido';

    INSERT INTO public.reportes (encuentro_id, denunciante_id, categoria, descripcion)
    VALUES (fixture.id, player, 'OTRO', 'Prueba controlada') RETURNING id INTO STRICT report_id;
    BEGIN
        UPDATE public.reportes SET estado = 'RESUELTO' WHERE id = report_id;
        RAISE EXCEPTION 'R08: reporte incompleto resuelto';
    EXCEPTION WHEN check_violation THEN NULL;
    END;
    DELETE FROM public.reportes WHERE id = report_id;
    IF NOT EXISTS (SELECT FROM public.auditoria
        WHERE entidad = 'reportes' AND entidad_id = report_id AND accion = 'DELETE'
          AND datos_anteriores ->> 'estado' = 'RECIBIDO' AND datos_nuevos IS NULL
          AND NOT (datos_anteriores ? 'descripcion')) THEN
        RAISE EXCEPTION 'R08: auditoría DELETE incorrecta';
    END IF;
    RAISE NOTICE 'R08|APROBADA|23514|reporte incompleto rechazado y DELETE auditado';

    INSERT INTO public.sesiones (usuario_id, token_hash, expira_en)
    VALUES (player, token, now() + interval '1 day') RETURNING id INTO STRICT session_id;
    BEGIN
        INSERT INTO public.sesiones (usuario_id, token_hash, expira_en)
        VALUES (player, token, now() + interval '1 day');
        RAISE EXCEPTION 'R09: sesión duplicada aceptada';
    EXCEPTION WHEN unique_violation THEN NULL;
    END;
    BEGIN
        UPDATE public.sesiones SET expira_en = creado_en WHERE id = session_id;
        RAISE EXCEPTION 'R09: expiración inválida aceptada';
    EXCEPTION WHEN check_violation THEN NULL;
    END;
    RAISE NOTICE 'R09|APROBADA|23505;23514|token único y expiración posterior a creación';
END;
$test$;

ROLLBACK;
