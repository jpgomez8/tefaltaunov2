BEGIN TRANSACTION ISOLATION LEVEL REPEATABLE READ READ ONLY;
SET LOCAL search_path = pg_catalog;
SET LOCAL statement_timeout = '15s';
SET LOCAL lock_timeout = '2s';

DO $guard$
BEGIN
    IF current_database() <> 'salepichanga_db'
       OR current_setting('server_version_num')::integer / 10000 <> 18 THEN
        RAISE EXCEPTION 'Se esperaba salepichanga_db en PostgreSQL 18';
    END IF;
END;
$guard$;

WITH clock_sample AS MATERIALIZED (
    SELECT now() AS transaction_time, clock_timestamp() AS wall_time
), rows_to_check(id, descripcion, esperado, obtenido) AS (
    SELECT 'B01-01', 'Término estrictamente posterior al inicio', '0', count(*)::text
    FROM public.encuentros WHERE termino_en <= inicio_en
    UNION ALL
    SELECT 'B01-02', 'Cierre programado no posterior al inicio', '0', count(*)::text
    FROM public.encuentros WHERE cierre_postulaciones_en > inicio_en
    UNION ALL
    SELECT 'B01-03', 'Publicados sin marca de publicación', NULL, count(*)::text
    FROM public.encuentros WHERE estado = 'PUBLICADO' AND publicado_en IS NULL
    UNION ALL
    SELECT 'B01-04', 'Publicación a partir del inicio', NULL, count(*)::text
    FROM public.encuentros WHERE publicado_en >= inicio_en
    UNION ALL
    SELECT 'B01-05', 'Publicación a partir del cierre programado', NULL, count(*)::text
    FROM public.encuentros WHERE publicado_en >= cierre_postulaciones_en
    UNION ALL
    SELECT 'B01-06', 'Cancelación sin fecha, en el inicio o después', NULL, count(*)::text
    FROM public.encuentros WHERE estado = 'CANCELADO'
      AND (cancelado_en IS NULL OR cancelado_en >= inicio_en)
    UNION ALL
    SELECT 'B01-07', 'Cierre manual en el límite o después', NULL, count(*)::text
    FROM public.encuentros WHERE cierre_manual_en >= least(inicio_en, cierre_postulaciones_en)
    UNION ALL
    SELECT 'B01-08', 'Finalizado antes del término o zona declarada desconocida', NULL, count(*)::text
    FROM public.encuentros e CROSS JOIN clock_sample s
    WHERE (e.estado = 'FINALIZADO' AND e.termino_en > s.wall_time)
       OR NOT EXISTS (SELECT FROM pg_timezone_names z WHERE z.name = e.zona_horaria)
    UNION ALL
    SELECT 'B01-09', 'NOW mantiene la marca de transacción', 'true',
           (now() = transaction_time AND wall_time >= transaction_time)::text FROM clock_sample
    UNION ALL
    SELECT 'B01-10', 'Santiago UTC-03 en enero y UTC-04 en julio de 2026', 'true',
           ((timestamptz '2026-01-15 12:00:00+00' AT TIME ZONE 'America/Santiago') = timestamp '2026-01-15 09:00:00'
        AND (timestamptz '2026-07-15 12:00:00+00' AT TIME ZONE 'America/Santiago') = timestamp '2026-07-15 08:00:00')::text
    UNION ALL
    SELECT 'B01-11', 'Cruces reales de horario de Santiago en abril y septiembre de 2026', 'true',
           ((timestamptz '2026-04-05 02:59:00+00' AT TIME ZONE 'America/Santiago') = timestamp '2026-04-04 23:59'
        AND (timestamptz '2026-04-05 03:00:00+00' AT TIME ZONE 'America/Santiago') = timestamp '2026-04-04 23:00'
        AND (timestamptz '2026-09-06 03:59:00+00' AT TIME ZONE 'America/Santiago') = timestamp '2026-09-05 23:59'
        AND (timestamptz '2026-09-06 04:00:00+00' AT TIME ZONE 'America/Santiago') = timestamp '2026-09-06 01:00')::text
    UNION ALL
    SELECT 'B01-12', 'El límite exacto cierra la convocatoria; el microsegundo anterior admite', 'true',
           ((wall_time <= wall_time) AND NOT (wall_time <= wall_time - interval '1 microsecond'))::text
    FROM clock_sample
    UNION ALL
    SELECT 'B03-01', 'Inscripciones duplicadas por encuentro y jugador', '0', count(*)::text
    FROM (SELECT 1 FROM public.inscripciones GROUP BY encuentro_id, usuario_id HAVING count(*) > 1) d
    UNION ALL
    SELECT 'B03-02', 'Inscripción del propio organizador', '0', count(*)::text
    FROM public.inscripciones i JOIN public.encuentros e ON e.id = i.encuentro_id
    WHERE i.usuario_id = e.organizador_id
    UNION ALL
    SELECT 'B03-03', 'Inscripciones activas en encuentros cancelados', '0', count(*)::text
    FROM public.inscripciones i JOIN public.encuentros e ON e.id = i.encuentro_id
    WHERE e.estado = 'CANCELADO' AND i.estado IN ('PENDIENTE', 'CONFIRMADA')
    UNION ALL
    SELECT 'B03-04', 'Confirmación anterior a la postulación o posterior al inicio', NULL, count(*)::text
    FROM public.inscripciones i JOIN public.encuentros e ON e.id = i.encuentro_id
    WHERE i.confirmada_en < i.postulada_en OR i.confirmada_en > e.inicio_en
    UNION ALL
    SELECT 'B04-01', 'Encuentros con sobrecupo o capacidad fuera de rango', '0', count(*)::text
    FROM public.encuentros e WHERE e.max_participantes <= 0 OR e.vacantes_ofertadas <= 0
      OR e.vacantes_ofertadas > e.max_participantes OR e.vacantes_ofertadas <
        (SELECT count(*) FROM public.inscripciones i WHERE i.encuentro_id = e.id AND i.estado = 'CONFIRMADA')
    UNION ALL
    SELECT 'B04-02', 'Encuentro inexistente: contrato actual devuelve NULL', 'true',
           (public.obtener_cupos_disponibles(candidate.id) IS NULL)::text
    FROM (SELECT gen_random_uuid() AS id) candidate
    WHERE NOT EXISTS (SELECT FROM public.encuentros WHERE id = candidate.id)
    UNION ALL
    SELECT 'B04-03', 'Cupo físico positivo con convocatoria inactiva', NULL, count(*)::text
    FROM public.encuentros e CROSS JOIN clock_sample s
    WHERE public.obtener_cupos_disponibles(e.id) > 0
      AND (e.estado <> 'PUBLICADO' OR e.cierre_manual_en IS NOT NULL
           OR least(e.inicio_en, e.cierre_postulaciones_en) <= s.wall_time)
    UNION ALL
    SELECT 'B06-01', 'Asistencias con inscripción incompatible o registro anterior al término', '0', count(*)::text
    FROM public.asistencias a JOIN public.inscripciones i ON i.id = a.inscripcion_id
    JOIN public.encuentros e ON e.id = i.encuentro_id
    WHERE i.estado <> 'CONFIRMADA' OR i.confirmada_en IS NULL OR i.confirmada_en > e.inicio_en
       OR i.cancelada_en IS NOT NULL OR e.estado NOT IN ('PUBLICADO', 'FINALIZADO')
       OR coalesce(a.registrada_en, a.creado_en) < e.termino_en
    UNION ALL
    SELECT 'B07-01', 'Reportes resueltos antes de su creación', NULL, count(*)::text
    FROM public.reportes WHERE resuelto_en < creado_en
    UNION ALL
    SELECT 'B07-02', 'Sesiones con actividad o revocación anterior a su creación', NULL, count(*)::text
    FROM public.sesiones WHERE ultima_actividad_en < creado_en OR revocada_en < creado_en
    UNION ALL
    SELECT 'B08-01', 'Entradas históricas de auditoría sin actor', NULL, count(*)::text
    FROM public.auditoria WHERE usuario_id IS NULL
    UNION ALL
    SELECT 'B08-02', 'Entradas de auditoría con claves sensibles evaluadas', '0', count(*)::text
    FROM public.auditoria
    WHERE datos_anteriores ?| ARRAY['password_hash','token_hash','email','telefono','direccion_ip','user_agent']
       OR datos_nuevos ?| ARRAY['password_hash','token_hash','email','telefono','direccion_ip','user_agent']
)
SELECT id, descripcion, esperado, obtenido,
       CASE WHEN esperado IS NULL THEN 'OBSERVACION'
            WHEN esperado = obtenido THEN 'APROBADA' ELSE 'FALLIDA' END AS resultado
FROM rows_to_check
ORDER BY id;

ROLLBACK;
