BEGIN TRANSACTION ISOLATION LEVEL REPEATABLE READ READ ONLY;
SET LOCAL statement_timeout = '30s';
SET LOCAL lock_timeout = '3s';
SET LOCAL search_path = pg_catalog;

DO $guard$
BEGIN
    IF current_database() <> 'salepichanga_db' OR
       current_setting('server_version_num')::integer / 10000 <> 18 THEN
        RAISE EXCEPTION 'Se esperaba salepichanga_db en PostgreSQL 18. Conexión actual: %, %',
            current_database(), current_setting('server_version');
    END IF;
END;
$guard$;

WITH relations AS (
    SELECT c.*
    FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
    WHERE n.nspname = 'public' AND c.relkind IN ('r', 'p')
), routines AS (
    SELECT p.*
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public' AND p.prokind IN ('f', 'w')
), constraints AS (
    SELECT c.* FROM pg_constraint c JOIN relations r ON r.oid = c.conrelid
), indexes AS (
    SELECT i.*, c.relname AS index_name
    FROM pg_index i JOIN relations r ON r.oid = i.indrelid
    JOIN pg_class c ON c.oid = i.indexrelid
), triggers AS (
    SELECT t.* FROM pg_trigger t JOIN relations r ON r.oid = t.tgrelid
    WHERE NOT t.tgisinternal
), expected_tables(name) AS (
    VALUES ('usuarios'), ('actividades'), ('comunas'), ('lugares'),
           ('encuentros'), ('inscripciones'), ('asistencias'), ('reportes'),
           ('sesiones'), ('auditoria')
), expected_functions(name) AS (
    VALUES ('actualizar_fecha_modificacion'), ('registrar_auditoria'),
           ('cancelar_inscripciones_encuentro'), ('validar_asistencia'),
           ('validar_capacidad_encuentro'), ('validar_cupo_inscripcion'),
           ('cancelar_encuentro'), ('cerrar_convocatoria'), ('confirmar_inscripcion'),
           ('dar_baja_inscripcion'), ('obtener_cupos_disponibles')
), counts(object_type, historical, actual) AS (
    SELECT 'tablas', 10, count(*) FROM relations
    UNION ALL SELECT 'indices', 41, count(*) FROM indexes
    UNION ALL SELECT 'claves_foraneas', 16, count(*) FROM constraints WHERE contype = 'f'
    UNION ALL SELECT 'funciones', 11, count(*) FROM routines
    UNION ALL SELECT 'triggers_de_usuario', 16, count(*) FROM triggers
), app AS (
    SELECT oid FROM pg_roles WHERE rolname = 'comunidad_deportiva_app'
), inventory(section, detail) AS (
    SELECT '01_contexto', jsonb_build_object(
        'database', current_database(), 'version', version(), 'session_user', session_user,
        'current_user', current_user, 'timezone', current_setting('TimeZone'),
        'timezone_negocio', 'America/Santiago', 'read_only', current_setting('transaction_read_only'),
        'recovery', pg_is_in_recovery(), 'database_owner', pg_get_userbyid(d.datdba),
        'database_acl', COALESCE(d.datacl, acldefault('d', d.datdba)),
        'public_owner', pg_get_userbyid(n.nspowner),
        'public_acl', COALESCE(n.nspacl, acldefault('n', n.nspowner)),
        'app_role_exists', EXISTS (SELECT FROM app))
    FROM pg_database d CROSS JOIN pg_namespace n
    WHERE d.datname = current_database() AND n.nspname = 'public'
    UNION ALL
    SELECT '02_conteos', to_jsonb(counts) || jsonb_build_object('diferencia', actual - historical)
    FROM counts
    UNION ALL
    SELECT '03_diferencias_nombres', jsonb_build_object('tipo', 'tabla',
        'nombre', coalesce(e.name, r.relname), 'diferencia',
        CASE WHEN r.oid IS NULL THEN 'faltante' ELSE 'adicional' END)
    FROM expected_tables e FULL JOIN relations r ON r.relname = e.name
    WHERE e.name IS NULL OR r.oid IS NULL
    UNION ALL
    SELECT '03_diferencias_nombres', jsonb_build_object('tipo', 'funcion',
        'nombre', coalesce(e.name, p.proname), 'diferencia',
        CASE WHEN p.name_count IS NULL THEN 'faltante'
             WHEN e.name IS NULL THEN 'adicional' ELSE 'sobrecargas' END,
        'cantidad', coalesce(p.name_count, 0))
    FROM expected_functions e FULL JOIN (
        SELECT proname, count(*) AS name_count FROM routines GROUP BY proname
    ) p ON p.proname = e.name
    WHERE e.name IS NULL OR p.name_count IS DISTINCT FROM 1
    UNION ALL
    SELECT '04_tablas', jsonb_build_object('tabla', r.relname,
        'propietario', pg_get_userbyid(r.relowner), 'rls', r.relrowsecurity,
        'rls_forzado', r.relforcerowsecurity, 'filas_estimadas', s.n_live_tup,
        'filas_muertas_estimadas', s.n_dead_tup,
        'acl', COALESCE(r.relacl, acldefault('r', r.relowner)),
        'app_dml', (SELECT jsonb_object_agg(priv, has_table_privilege(app.oid, r.oid, priv))
                   FROM app CROSS JOIN unnest(ARRAY['SELECT','INSERT','UPDATE','DELETE','TRUNCATE']) AS x(priv)))
    FROM relations r LEFT JOIN pg_stat_user_tables s ON s.relid = r.oid
    UNION ALL
    SELECT '05_columnas', jsonb_build_object('tabla', r.relname, 'posicion', a.attnum,
        'columna', a.attname, 'tipo', format_type(a.atttypid, a.atttypmod),
        'not_null', a.attnotnull, 'identidad', a.attidentity, 'generada', a.attgenerated,
        'expresion', pg_get_expr(d.adbin, d.adrelid), 'acl', a.attacl)
    FROM relations r JOIN pg_attribute a ON a.attrelid = r.oid
    LEFT JOIN pg_attrdef d ON d.adrelid = a.attrelid AND d.adnum = a.attnum
    WHERE a.attnum > 0 AND NOT a.attisdropped
    UNION ALL
    SELECT '06_restricciones', jsonb_build_object('tabla', r.relname, 'nombre', c.conname,
        'tipo', c.contype, 'validada', c.convalidated, 'aplicada', c.conenforced,
        'definicion', pg_get_constraintdef(c.oid))
    FROM constraints c JOIN relations r ON r.oid = c.conrelid
    UNION ALL
    SELECT '07_indices', jsonb_build_object('tabla', r.relname, 'nombre', i.index_name,
        'valido', i.indisvalid, 'listo', i.indisready, 'activo', i.indislive,
        'definicion', pg_get_indexdef(i.indexrelid))
    FROM indexes i JOIN relations r ON r.oid = i.indrelid
    UNION ALL
    SELECT '08_funciones', jsonb_build_object('firma', p.oid::regprocedure::text,
        'propietario', pg_get_userbyid(p.proowner), 'security_definer', p.prosecdef,
        'search_path_explicito', (SELECT option_value FROM pg_options_to_table(p.proconfig)
                                  WHERE option_name = 'search_path'),
        'acl', COALESCE(p.proacl, acldefault('f', p.proowner)),
        'app_execute', (SELECT has_function_privilege(oid, p.oid, 'EXECUTE') FROM app),
        'definicion', pg_get_functiondef(p.oid))
    FROM routines p
    UNION ALL
    SELECT '09_triggers', jsonb_build_object('tabla', r.relname, 'nombre', t.tgname,
        'habilitacion', t.tgenabled, 'funcion', t.tgfoid::regprocedure::text,
        'definicion', pg_get_triggerdef(t.oid))
    FROM triggers t JOIN relations r ON r.oid = t.tgrelid
    UNION ALL
    SELECT '10_roles', jsonb_build_object('rol', rolname, 'superusuario', rolsuper,
        'login', rolcanlogin, 'createrole', rolcreaterole, 'createdb', rolcreatedb,
        'bypassrls', rolbypassrls, 'inherit', rolinherit,
        'app_miembro', (SELECT pg_has_role(app.oid, p.oid, 'MEMBER') FROM app))
    FROM pg_roles p
    WHERE rolname IN ('postgres', 'comunidad_deportiva_app', current_user, session_user)
       OR oid IN (SELECT relowner FROM relations UNION SELECT proowner FROM routines)
       OR EXISTS (SELECT FROM app WHERE pg_has_role(app.oid, p.oid, 'MEMBER'))
    UNION ALL
    SELECT '11_politicas_rls', to_jsonb(p) FROM pg_policies p WHERE schemaname = 'public'
    UNION ALL
    SELECT '12_sesiones', jsonb_build_object('pid', pid, 'rol', usename, 'estado', state,
        'tipo', backend_type, 'inicio_transaccion', xact_start, 'espera_tipo', wait_event_type,
        'espera', wait_event, 'bloqueadores', pg_blocking_pids(pid))
    FROM pg_stat_activity WHERE datname = current_database() AND pid <> pg_backend_pid()
    UNION ALL
    SELECT '13_privilegios_predeterminados', jsonb_build_object(
        'rol', pg_get_userbyid(d.defaclrole), 'esquema', n.nspname,
        'tipo', d.defaclobjtype, 'acl', d.defaclacl)
    FROM pg_default_acl d LEFT JOIN pg_namespace n ON n.oid = d.defaclnamespace
    WHERE d.defaclnamespace = 0 OR n.nspname = 'public'
    UNION ALL
    SELECT '14_acceso_efectivo_app', jsonb_build_object(
        'connect', has_database_privilege(app.oid, current_database(), 'CONNECT'),
        'temp', has_database_privilege(app.oid, current_database(), 'TEMP'),
        'public_usage', has_schema_privilege(app.oid, 'public', 'USAGE'),
        'public_create', has_schema_privilege(app.oid, 'public', 'CREATE'))
    FROM app
)
SELECT section AS seccion, jsonb_agg(detail ORDER BY detail) AS resultado
FROM inventory GROUP BY section ORDER BY section;

ROLLBACK;
