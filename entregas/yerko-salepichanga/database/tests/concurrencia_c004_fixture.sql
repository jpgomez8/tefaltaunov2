\set ON_ERROR_STOP on
DO $guard$
BEGIN
    IF current_database() NOT LIKE 'c004_concurrencia_%'
       OR (SELECT system_identifier FROM pg_control_system()) <> 7715991822231725152 THEN
        RAISE EXCEPTION 'Se requiere una base desechable del clúster aislado';
    END IF;
END;
$guard$;
CREATE TABLE public.fixture_concurrencia_c004 (
    caso text PRIMARY KEY, encuentro uuid NOT NULL, organizador uuid NOT NULL,
    jugador_a uuid NOT NULL, jugador_b uuid NOT NULL, inscripcion_a uuid NOT NULL, inscripcion_b uuid NOT NULL,
    solicitud uuid NOT NULL
);
DO $fixture$
DECLARE
    origen public.encuentros%ROWTYPE;
    jugadores uuid[];
    encuentro_id uuid;
    a uuid;
    b uuid;
    revision uuid;
    tipo text;
    instante timestamptz;
    inicio timestamptz;
BEGIN
    SELECT * INTO STRICT origen FROM public.encuentros ORDER BY id LIMIT 1;
    SELECT array_agg(id ORDER BY id) INTO jugadores FROM public.usuarios WHERE id <> origen.organizador_id;
    IF coalesce(cardinality(jugadores), 0) < 2 THEN RAISE EXCEPTION 'Fixture incompleto'; END IF;
    FOREACH tipo IN ARRAY ARRAY['ultima_vacante','ultima_rr','ultima_ser','reprogramar','reconfirmar',
        'cancelar','asistencia','vencimiento','capacidad','cierre','interrupcion','orden_dml',
        'asis_finalizar','asis_baja','asis_edicion','asis_admin','cancelar_confirmar','cancelar_baja',
        'cancelar_cierre','cierre_postular','doble_cancelar','doble_cerrar','doble_reprogramar',
        'revision_obsoleta','vencimiento_rechazo','capacidad_reserva'] LOOP
        instante := clock_timestamp();
        inicio := instante + CASE WHEN tipo = 'asistencia' OR tipo LIKE 'asis_%'
            THEN interval '2 seconds' ELSE interval '2 days' END;
        INSERT INTO public.encuentros (organizador_id, actividad_id, lugar_id, titulo, inicio_en,
            termino_en, cierre_postulaciones_en, max_participantes, vacantes_ofertadas)
        VALUES (origen.organizador_id, origen.actividad_id, origen.lugar_id, 'Fixture concurrente ' || tipo,
            inicio, inicio + interval '1 second', inicio, 3, CASE WHEN tipo LIKE 'ultima%' THEN 1 ELSE 2 END)
        RETURNING id INTO STRICT encuentro_id;
        PERFORM public.publicar_encuentro(encuentro_id, origen.organizador_id);
        INSERT INTO public.inscripciones (encuentro_id, usuario_id)
        VALUES (encuentro_id, jugadores[1]) RETURNING id INTO STRICT a;
        IF tipo = 'cierre_postular' THEN
            b := gen_random_uuid();
        ELSE
            INSERT INTO public.inscripciones (encuentro_id, usuario_id)
            VALUES (encuentro_id, jugadores[2]) RETURNING id INTO STRICT b;
        END IF;
        revision := gen_random_uuid();
        IF tipo NOT LIKE 'ultima%' AND tipo <> 'interrupcion' THEN
            PERFORM public.confirmar_inscripcion(a, origen.organizador_id);
        END IF;
        IF tipo = 'capacidad_reserva' THEN
            PERFORM public.confirmar_inscripcion(b, origen.organizador_id);
        END IF;
        IF tipo IN ('reconfirmar', 'cancelar', 'revision_obsoleta') THEN
            PERFORM public.reprogramar_encuentro(revision, encuentro_id, origen.organizador_id, 'Concurrencia',
                inicio + interval '1 day', inicio + interval '2 days', inicio + interval '12 hours');
        END IF;
        IF tipo = 'asistencia' OR tipo LIKE 'asis_%' THEN
            PERFORM pg_sleep(greatest(0, extract(epoch FROM inicio + interval '1 second' - clock_timestamp()) + 0.03));
            IF tipo <> 'asis_finalizar' THEN
                PERFORM public.finalizar_encuentro(encuentro_id, origen.organizador_id);
            END IF;
            IF tipo = 'asis_edicion' THEN
                INSERT INTO public.asistencias (inscripcion_id) VALUES (a);
            END IF;
        END IF;
        INSERT INTO public.fixture_concurrencia_c004 VALUES
            (tipo, encuentro_id, origen.organizador_id, jugadores[1], jugadores[2], a, b, revision);
    END LOOP;
END;
$fixture$;
