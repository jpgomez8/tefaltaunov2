\set ON_ERROR_STOP on
BEGIN;
SET LOCAL search_path = pg_catalog;
SET LOCAL statement_timeout = '15s';
SET LOCAL lock_timeout = '3s';

DO $test$
DECLARE
    fuente public.encuentros%ROWTYPE;
    ids uuid[] := ARRAY[]::uuid[];
    estados text[] := ARRAY['BORRADOR','PUBLICADO','FINALIZADO','CANCELADO'];
    base timestamptz := clock_timestamp();
    inicio timestamptz;
    id_nuevo uuid;
    id_publicado_pasado uuid;
    origen integer;
    destino integer;
    permiten boolean;
    obtuvo text;
    estado_resultante text;
    reporte uuid;
    sesion uuid;
    jugador uuid;
BEGIN
    IF current_database() <> 'salepichanga_db'
       OR (SELECT system_identifier FROM pg_control_system()) <> 7715991822231725152 THEN
        RAISE EXCEPTION 'Clúster de prueba incorrecto';
    END IF;
    SELECT * INTO STRICT fuente FROM public.encuentros ORDER BY id LIMIT 1;
    SELECT id INTO STRICT jugador FROM public.usuarios WHERE id <> fuente.organizador_id ORDER BY id LIMIT 1;

    FOR origen IN 1..5 LOOP
        inicio := base + CASE WHEN origen IN (3,5) THEN interval '1 second' ELSE interval '2 days' END;
        INSERT INTO public.encuentros (organizador_id, actividad_id, lugar_id, titulo,
            inicio_en, termino_en, cierre_postulaciones_en, max_participantes, vacantes_ofertadas)
        VALUES (fuente.organizador_id, fuente.actividad_id, fuente.lugar_id, 'Matriz terminal',
            inicio, inicio + interval '1 second', inicio, 2, 1)
        RETURNING id INTO STRICT id_nuevo;
        ids := array_append(ids, id_nuevo);
        IF origen IN (2,3,5) THEN PERFORM public.publicar_encuentro(id_nuevo, fuente.organizador_id); END IF;
        IF origen = 4 THEN PERFORM public.cancelar_encuentro(id_nuevo, fuente.organizador_id, 'Prueba'); END IF;
    END LOOP;
    PERFORM pg_sleep(greatest(0, extract(epoch FROM base + interval '2 seconds' - clock_timestamp()) + 0.03));
    PERFORM public.finalizar_encuentro(ids[3], fuente.organizador_id);
    id_publicado_pasado := ids[5];

    FOR origen IN 1..4 LOOP
        FOR destino IN 1..4 LOOP
            permiten := origen = destino OR (origen = 1 AND destino IN (2,4))
                         OR (origen = 2 AND destino IN (3,4));
            obtuvo := '00000';
            id_nuevo := CASE WHEN origen = 2 AND destino = 3 THEN id_publicado_pasado ELSE ids[origen] END;
            BEGIN
                UPDATE public.encuentros SET estado = estados[destino],
                    motivo_cancelacion = CASE WHEN destino = 4 THEN coalesce(motivo_cancelacion, 'Matriz') ELSE motivo_cancelacion END
                WHERE id = id_nuevo RETURNING estado INTO STRICT estado_resultante;
                IF estado_resultante <> estados[destino] THEN RAISE EXCEPTION 'Estado resultante inesperado'; END IF;
                RAISE SQLSTATE 'P9001';
            EXCEPTION WHEN SQLSTATE 'P9001' THEN NULL;
                      WHEN check_violation THEN obtuvo := SQLSTATE;
            END;
            IF obtuvo <> (CASE WHEN permiten THEN '00000' ELSE '23514' END) THEN
                RAISE EXCEPTION 'Matriz % -> % obtuvo %', estados[origen], estados[destino], obtuvo;
            END IF;
            RAISE NOTICE 'MATRIX-%-%|APROBADA|%|% -> %', origen, destino, obtuvo, estados[origen], estados[destino];
        END LOOP;
    END LOOP;

    INSERT INTO public.reportes (encuentro_id, denunciante_id, categoria, descripcion)
    VALUES (ids[2], jugador, 'OTRO', 'Matriz sintética') RETURNING id INTO STRICT reporte;
    UPDATE public.reportes SET estado = 'RESUELTO', moderador_id = fuente.organizador_id,
        resolucion = 'Prueba', resuelto_en = clock_timestamp() WHERE id = reporte;
    IF NOT EXISTS (SELECT FROM public.reportes WHERE id = reporte AND estado = 'RESUELTO'
                   AND resuelto_en >= creado_en) THEN RAISE EXCEPTION 'No se conservó la resolución'; END IF;
    RAISE NOTICE 'EDGE-01|APROBADA|reporte resuelto con responsable y fecha';

    INSERT INTO public.sesiones (usuario_id, token_hash, expira_en)
    VALUES (jugador, 'matrix-' || gen_random_uuid(), now() + interval '1 day') RETURNING id INTO STRICT sesion;
    UPDATE public.sesiones SET ultima_actividad_en = clock_timestamp() WHERE id = sesion;
    UPDATE public.sesiones SET revocada_en = clock_timestamp() WHERE id = sesion;
    IF NOT EXISTS (SELECT FROM public.sesiones WHERE id = sesion
                   AND creado_en <= ultima_actividad_en AND ultima_actividad_en <= revocada_en) THEN
        RAISE EXCEPTION 'No se conservó la cronología de la sesión';
    END IF;
    RAISE NOTICE 'EDGE-02|APROBADA|actividad y revocación persistidas en orden';
END;
$test$;

ROLLBACK;
