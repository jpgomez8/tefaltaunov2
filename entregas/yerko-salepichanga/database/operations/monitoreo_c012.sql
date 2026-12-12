\set ON_ERROR_STOP on
BEGIN READ ONLY;
SET LOCAL search_path=pg_catalog;
SET LOCAL statement_timeout='10s';

SELECT 'configuracion' AS seccion, jsonb_object_agg(name, setting || coalesce(unit,'')) AS datos
FROM pg_settings
WHERE name IN ('server_version','TimeZone','server_encoding','listen_addresses','port','ssl',
               'ssl_min_protocol_version','password_encryption','max_connections','superuser_reserved_connections',
               'shared_buffers','work_mem','maintenance_work_mem','autovacuum','autovacuum_max_workers',
               'wal_level','archive_mode','max_wal_size','checkpoint_timeout','log_connections','log_disconnections',
               'log_min_duration_statement','logging_collector','statement_timeout','lock_timeout',
               'idle_in_transaction_session_timeout','track_activities','track_counts')
UNION ALL
SELECT 'autenticacion',jsonb_build_object('reglas',count(*),'errores',count(*) FILTER (WHERE error IS NOT NULL),
    'metodos',array_agg(DISTINCT auth_method) FILTER (WHERE auth_method IS NOT NULL))
FROM pg_hba_file_rules
UNION ALL
SELECT 'base',jsonb_build_object('base',current_database(),'recuperacion',pg_is_in_recovery(),
    'tamano_bytes',pg_database_size(current_database()),'conexiones',numbackends,
    'deadlocks_acumulados',deadlocks,'fatal_acumulados',sessions_fatal,
    'sesiones_abandonadas',sessions_abandoned,'sesiones_terminadas',sessions_killed,
    'reinicio_estadisticas',stats_reset)
FROM pg_stat_database WHERE datname=current_database()
UNION ALL
SELECT 'sesiones',jsonb_build_object(
    'activas',count(*) FILTER (WHERE a.state='active'),
    'inactivas',count(*) FILTER (WHERE a.state='idle'),
    'idle_en_transaccion',count(*) FILTER (WHERE a.state LIKE 'idle in transaction%'),
    'transacciones_mas_60s',count(*) FILTER (WHERE a.xact_start<statement_timestamp()-interval '60 seconds'),
    'consultas_mas_30s',count(*) FILTER (WHERE a.state='active' AND a.query_start<statement_timestamp()-interval '30 seconds'),
    'en_espera_de_lock',count(*) FILTER (WHERE a.wait_event_type='Lock'),
    'sesiones_tls',count(*) FILTER (WHERE s.ssl))
FROM pg_stat_activity a LEFT JOIN pg_stat_ssl s USING(pid)
WHERE a.datname=current_database() AND a.backend_type='client backend' AND a.pid<>pg_backend_pid()
UNION ALL
SELECT 'bloqueos',coalesce(jsonb_agg(jsonb_build_object(
    'pid',a.pid,'bloqueadores',pg_blocking_pids(a.pid),'espera',a.wait_event,
    'segundos_desde_inicio_consulta',round(extract(epoch FROM statement_timestamp()-a.query_start)::numeric,1)
)), '[]'::jsonb)
FROM pg_stat_activity a WHERE a.datname=current_database() AND a.wait_event_type='Lock'
UNION ALL
SELECT 'almacenamiento',coalesce(jsonb_agg(jsonb_build_object('tabla',relname,
    'total_bytes',pg_total_relation_size(relid),'indices_bytes',pg_indexes_size(relid),
    'filas_estimadas',n_live_tup,'muertas_estimadas',n_dead_tup,
    'ultimo_autovacuum',last_autovacuum,'ultimo_autoanalyze',last_autoanalyze)
    ORDER BY pg_total_relation_size(relid) DESC), '[]'::jsonb)
FROM pg_stat_user_tables WHERE schemaname='public'
UNION ALL
SELECT 'wal',jsonb_build_object('archivos_ok',archived_count,'archivos_fallidos',failed_count,
    'ultimo_exito',last_archived_time,'ultimo_fallo',last_failed_time)
FROM pg_stat_archiver
UNION ALL SELECT 'pg_stat_statements',jsonb_build_object(
    'instalado',EXISTS(SELECT FROM pg_extension WHERE extname='pg_stat_statements'),
    'disponible',EXISTS(SELECT FROM pg_available_extensions WHERE name='pg_stat_statements'),
    'precargado',current_setting('shared_preload_libraries') ~ '(^|[, ])pg_stat_statements([, ]|$)');
ROLLBACK;
