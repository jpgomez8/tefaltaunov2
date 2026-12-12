\set ON_ERROR_STOP on
BEGIN;
SET LOCAL search_path = pg_catalog;
SET LOCAL statement_timeout = '15s';
SET LOCAL lock_timeout = '3s';

DO $test$
DECLARE
    fuente public.encuentros%ROWTYPE;
    encuentro uuid;
    jugadores uuid[];
    primera uuid;
    segunda uuid;
    confirmacion_original timestamptz;
    revision uuid := gen_random_uuid();
    segunda_revision uuid := gen_random_uuid();
    tercera_revision uuid := gen_random_uuid();
    base timestamptz := clock_timestamp();
    limite timestamptz;
    inscripcion_ajena uuid;
    restriccion text;
BEGIN
    IF current_database() <> 'salepichanga_db'
       OR (SELECT system_identifier FROM pg_control_system()) <> 7715991822231725152 THEN
        RAISE EXCEPTION 'Clúster de prueba incorrecto';
    END IF;
    SELECT * INTO STRICT fuente FROM public.encuentros ORDER BY id LIMIT 1;
    SELECT array_agg(id ORDER BY id) INTO jugadores FROM public.usuarios WHERE id <> fuente.organizador_id;
    IF coalesce(cardinality(jugadores), 0) < 2 THEN RAISE EXCEPTION 'Se necesitan dos jugadores'; END IF;

    INSERT INTO public.encuentros (
        organizador_id, actividad_id, lugar_id, titulo, inicio_en, termino_en,
        cierre_postulaciones_en, max_participantes, vacantes_ofertadas
    ) VALUES (fuente.organizador_id, fuente.actividad_id, fuente.lugar_id, 'Fixture C004',
              base + interval '4 days', base + interval '5 days', base + interval '3 days', 3, 3)
    RETURNING id INTO STRICT encuentro;
    PERFORM public.publicar_encuentro(encuentro, fuente.organizador_id);
    INSERT INTO public.inscripciones (encuentro_id, usuario_id) VALUES (encuentro, jugadores[1])
    RETURNING id INTO STRICT primera;
    INSERT INTO public.inscripciones (encuentro_id, usuario_id) VALUES (encuentro, jugadores[2])
    RETURNING id INTO STRICT segunda;
    SELECT i.confirmada_en INTO STRICT confirmacion_original
    FROM public.confirmar_inscripcion(primera, fuente.organizador_id) i;
    PERFORM public.confirmar_inscripcion(segunda, fuente.organizador_id);

    PERFORM public.reprogramar_encuentro(revision, encuentro, fuente.organizador_id, 'Prueba inicial',
             base + interval '5 days', base + interval '6 days', base + interval '4 days', 86400);
    IF public.reprogramar_encuentro(revision, encuentro, fuente.organizador_id, 'Prueba inicial',
             base + interval '5 days', base + interval '6 days', base + interval '4 days', 86400) <> revision
       OR (SELECT count(*) FROM public.reprogramaciones WHERE encuentro_id = encuentro) <> 1
       OR (SELECT count(*) FROM public.reconfirmaciones WHERE reprogramacion_id = revision) <> 2
       OR public.obtener_cupos_disponibles(encuentro) IS DISTINCT FROM 1
       OR public.obtener_cupos_efectivos(encuentro) IS DISTINCT FROM 0 THEN
        RAISE EXCEPTION 'C004-01: historial, reservas o idempotencia incorrectos';
    END IF;
    SELECT reserva_hasta INTO STRICT limite FROM public.reprogramaciones WHERE id = revision;
    IF NOT public.confirmacion_vigente(primera, limite - interval '1 microsecond', false)
       OR public.confirmacion_vigente(primera, limite, false)
       OR public.reconfirmaciones_pendientes(encuentro, limite) THEN
        RAISE EXCEPTION 'C004-02: borde de vencimiento incorrecto';
    END IF;
    RAISE NOTICE 'C004-01|APROBADA|historial; idempotencia; reserva y pausa';
    RAISE NOTICE 'C004-02|APROBADA|vigente un microsegundo antes y vencida en el límite exacto';

    IF EXISTS (SELECT FROM pg_constraint WHERE conname = 'fk_reconfirmacion_inscripcion_encuentro'
               AND conrelid = 'public.reconfirmaciones'::regclass) THEN
        SELECT id INTO STRICT inscripcion_ajena FROM public.inscripciones WHERE encuentro_id <> encuentro ORDER BY id LIMIT 1;
        BEGIN
            INSERT INTO public.reconfirmaciones (reprogramacion_id, inscripcion_id)
            VALUES (revision, inscripcion_ajena);
            RAISE EXCEPTION 'C008: referencia incompatible aceptada';
        EXCEPTION WHEN foreign_key_violation THEN
            GET STACKED DIAGNOSTICS restriccion = CONSTRAINT_NAME;
            IF restriccion <> 'fk_reconfirmacion_inscripcion_encuentro' THEN RAISE; END IF;
        END;
        RAISE NOTICE 'C008-01|APROBADA|23503|la integridad declarativa exige el mismo encuentro';
    END IF;

    IF public.responder_reconfirmacion(revision, primera, jugadores[1], true) IS DISTINCT FROM 'ACEPTADA'
       OR public.responder_reconfirmacion(revision, primera, jugadores[1], true) IS DISTINCT FROM 'ACEPTADA'
       OR public.responder_reconfirmacion(revision, segunda, jugadores[2], false) IS DISTINCT FROM 'RECHAZADA'
       OR public.obtener_cupos_disponibles(encuentro) IS DISTINCT FROM 2
       OR public.obtener_cupos_efectivos(encuentro) IS DISTINCT FROM 2 THEN
        RAISE EXCEPTION 'C004-03: aceptación o rechazo no reflejados en los cupos';
    END IF;
    RAISE NOTICE 'C004-03|APROBADA|aceptación idempotente y rechazo libera cupo';

    PERFORM public.reprogramar_encuentro(segunda_revision, encuentro, fuente.organizador_id, 'Revisión intermedia',
             base + interval '6 days', base + interval '7 days', base + interval '5 days', 86400);
    PERFORM public.reprogramar_encuentro(tercera_revision, encuentro, fuente.organizador_id, 'Revisión breve',
             base + interval '7 days', base + interval '8 days', base + interval '6 days', 1);
    IF (SELECT respuesta FROM public.reconfirmaciones WHERE reprogramacion_id = segunda_revision
         AND inscripcion_id = primera) IS DISTINCT FROM 'SUSTITUIDA'
       OR (SELECT count(*) FROM public.reconfirmaciones WHERE reprogramacion_id = tercera_revision) <> 1
       OR (SELECT confirmada_en FROM public.inscripciones WHERE id = primera) IS DISTINCT FROM confirmacion_original THEN
        RAISE EXCEPTION 'C004-04: sustitución o historial incorrectos';
    END IF;
    RAISE NOTICE 'C004-04|APROBADA|sustitución preserva revisión, rechazo y confirmación original';

    SELECT reserva_hasta INTO STRICT limite FROM public.reprogramaciones WHERE id = tercera_revision;
    PERFORM pg_sleep(greatest(0, extract(epoch FROM limite - clock_timestamp()) + 0.03));
    IF public.obtener_cupos_disponibles(encuentro) IS DISTINCT FROM 3
       OR public.obtener_cupos_efectivos(encuentro) IS DISTINCT FROM 3
       OR public.responder_reconfirmacion(tercera_revision, primera, jugadores[1], true) IS DISTINCT FROM 'VENCIDA' THEN
        RAISE EXCEPTION 'C004-05: reserva vencida todavía utilizable';
    END IF;
    RAISE NOTICE 'C004-05|APROBADA|vencimiento libera cupo sin tarea programada';

    PERFORM public.cancelar_encuentro(encuentro, fuente.organizador_id, 'Fin de prueba');
    BEGIN
        PERFORM public.reprogramar_encuentro(gen_random_uuid(), encuentro, fuente.organizador_id, 'Terminal',
                 base + interval '8 days', base + interval '9 days', base + interval '7 days');
        RAISE EXCEPTION 'C004-06: reprogramación terminal aceptada';
    EXCEPTION WHEN check_violation THEN NULL;
    END;
    RAISE NOTICE 'C004-06|APROBADA|23514|encuentro cancelado no se reprograma';
    IF EXISTS (SELECT FROM pg_attribute WHERE attrelid='public.auditoria'::regclass
               AND attname='rol_conexion' AND NOT attisdropped) THEN
        IF NOT EXISTS (SELECT FROM public.auditoria WHERE entidad='reprogramaciones'
            AND entidad_id=revision AND accion='INSERT' AND rol_conexion=session_user
            AND rol_ejecucion=current_user AND usuario_id IS NULL
            AND NOT (datos_nuevos ? 'motivo'))
           OR NOT EXISTS (SELECT FROM public.auditoria WHERE entidad='reconfirmaciones'
              AND entidad_id=revision AND accion='UPDATE' AND rol_conexion=session_user
              AND datos_nuevos->>'respuesta'='ACEPTADA')
           OR NOT EXISTS (SELECT FROM public.auditoria WHERE entidad='inscripciones'
              AND entidad_id=primera AND accion='UPDATE' AND rol_conexion=session_user
              AND datos_nuevos->>'estado'='CANCELADA_PARTIDO' AND usuario_id IS NULL) THEN
            RAISE EXCEPTION 'C010: auditoría de reprogramación o cascada incompleta';
        END IF;
        RAISE NOTICE 'C010-01|APROBADA|reprogramación reconfirmación y cascada registran conexión técnica';
    END IF;
END;
$test$;

ROLLBACK;
