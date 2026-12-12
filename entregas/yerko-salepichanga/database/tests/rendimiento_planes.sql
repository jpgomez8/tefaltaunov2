\set ON_ERROR_STOP on
BEGIN READ ONLY;
SET LOCAL statement_timeout = '15s';
SELECT id AS encuentro FROM bench.encuentros WHERE fila=1 \gset
SELECT id AS usuario FROM bench.usuarios WHERE fila=21 \gset
SELECT actividad_id FROM public.encuentros WHERE id=:'encuentro' \gset
SELECT l.comuna_id FROM public.encuentros e JOIN public.lugares l ON l.id=e.lugar_id WHERE e.id=:'encuentro' \gset
\echo PLAN publicados
EXPLAIN (ANALYZE, BUFFERS) SELECT id FROM public.encuentros WHERE estado='PUBLICADO' ORDER BY inicio_en LIMIT 25;
\echo PLAN actividad
EXPLAIN (ANALYZE, BUFFERS) SELECT id FROM public.encuentros WHERE actividad_id=:'actividad_id' AND estado='PUBLICADO' ORDER BY inicio_en LIMIT 25;
\echo PLAN comuna
EXPLAIN (ANALYZE, BUFFERS) SELECT e.id FROM public.encuentros e JOIN public.lugares l ON l.id=e.lugar_id WHERE l.comuna_id=:'comuna_id' ORDER BY e.inicio_en LIMIT 25;
\echo PLAN fecha
EXPLAIN (ANALYZE, BUFFERS) SELECT id FROM public.encuentros WHERE inicio_en>=now() ORDER BY inicio_en LIMIT 25;
\echo PLAN inscripciones_usuario
EXPLAIN (ANALYZE, BUFFERS) SELECT id FROM public.inscripciones WHERE usuario_id=:'usuario';
\echo PLAN inscripciones_encuentro
EXPLAIN (ANALYZE, BUFFERS) SELECT id FROM public.inscripciones WHERE encuentro_id=:'encuentro';
\echo PLAN cupos_fisicos
EXPLAIN (ANALYZE, BUFFERS) SELECT public.obtener_cupos_disponibles(:'encuentro');
\echo PLAN cupos_efectivos
EXPLAIN (ANALYZE, BUFFERS) SELECT public.obtener_cupos_efectivos(:'encuentro');
\echo PLAN asistencias
EXPLAIN (ANALYZE, BUFFERS) SELECT id FROM public.asistencias WHERE estado='SIN_VERIFICAR';
\echo PLAN reportes
EXPLAIN (ANALYZE, BUFFERS) SELECT id FROM public.reportes WHERE estado='RECIBIDO' ORDER BY creado_en LIMIT 25;
\echo PLAN sesiones
EXPLAIN (ANALYZE, BUFFERS) SELECT id FROM public.sesiones WHERE usuario_id=:'usuario' AND expira_en>now();
\echo PLAN reprogramaciones
EXPLAIN (ANALYZE, BUFFERS) SELECT id FROM public.reprogramaciones WHERE encuentro_id=:'encuentro' ORDER BY orden DESC;
\echo PLAN reconfirmaciones
EXPLAIN (ANALYZE, BUFFERS) SELECT inscripcion_id FROM public.reconfirmaciones WHERE respuesta='PENDIENTE';
\echo PLAN auditoria
EXPLAIN (ANALYZE, BUFFERS) SELECT id FROM public.auditoria WHERE entidad='encuentros' ORDER BY creado_en DESC LIMIT 25;
ROLLBACK;
