\set ON_ERROR_STOP on
BEGIN ISOLATION LEVEL REPEATABLE READ READ ONLY;
SET LOCAL search_path = pg_catalog;
SET LOCAL statement_timeout = '20s';
SET LOCAL lock_timeout = '2s';
DO $guard$
BEGIN
    IF current_database() <> 'salepichanga_db'
       OR current_setting('server_version_num')::integer / 10000 <> 18 THEN
        RAISE EXCEPTION 'Se requiere salepichanga_db en PostgreSQL 18';
    END IF;
END;
$guard$;

WITH app AS (SELECT oid FROM pg_roles WHERE rolname = 'comunidad_deportiva_app'),
     objeto AS (
        SELECT c.* FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
        WHERE n.nspname = 'public' AND c.relkind IN ('r','p','v','m','S')
     ), funciones AS (
        SELECT p.* FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
        WHERE n.nspname = 'public' AND p.prokind = 'f'
     )
SELECT 'D02-funciones' AS control, count(*)::text AS valor FROM funciones
UNION ALL SELECT 'D02-tablas', count(*)::text FROM objeto WHERE relkind IN ('r','p')
UNION ALL SELECT 'D02-propietarios-tablas', string_agg(DISTINCT pg_get_userbyid(relowner), ',') FROM objeto WHERE relkind IN ('r','p')
UNION ALL SELECT 'D02-propietarios-funciones', string_agg(DISTINCT pg_get_userbyid(proowner), ',') FROM funciones
UNION ALL SELECT 'D02-membresias-app-directas', count(*)::text FROM pg_auth_members m JOIN app ON app.oid = m.member
UNION ALL SELECT 'D03-definer', count(*)::text FROM funciones WHERE prosecdef
UNION ALL SELECT 'D03-sin-search-path', count(*)::text FROM funciones WHERE NOT EXISTS (
    SELECT FROM pg_options_to_table(proconfig) WHERE option_name = 'search_path')
UNION ALL SELECT 'D04-public-execute', count(*)::text FROM funciones f
    WHERE EXISTS (SELECT FROM aclexplode(coalesce(f.proacl, acldefault('f',f.proowner))) a
        WHERE a.grantee = 0 AND a.privilege_type = 'EXECUTE')
UNION ALL SELECT 'D04-public-acl-relaciones', count(*)::text FROM objeto o
    WHERE EXISTS (SELECT FROM aclexplode(o.relacl) a WHERE a.grantee = 0)
UNION ALL SELECT 'D04-default-acl', count(*)::text FROM pg_default_acl
UNION ALL SELECT 'D05-app-execute', count(*)::text FROM funciones CROSS JOIN app
    WHERE has_function_privilege(app.oid, funciones.oid, 'EXECUTE')
UNION ALL SELECT 'D05-app-privilegios-de-tabla', count(*)::text FROM objeto CROSS JOIN app
    WHERE relkind IN ('r','p','v','m') AND
      has_table_privilege(app.oid, objeto.oid, 'SELECT, INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER, MAINTAIN')
UNION ALL SELECT 'D05-app-privilegios-de-columna', count(*)::text FROM objeto CROSS JOIN app
    WHERE relkind IN ('r','p','v','m') AND
      has_any_column_privilege(app.oid, objeto.oid, 'SELECT, INSERT, UPDATE, REFERENCES')
UNION ALL SELECT 'D05-app-privilegios-de-secuencia', count(*)::text FROM objeto CROSS JOIN app
    WHERE relkind = 'S' AND has_sequence_privilege(app.oid, objeto.oid, 'USAGE, SELECT, UPDATE')
UNION ALL SELECT 'D05-app-connect', has_database_privilege(app.oid, current_database(), 'CONNECT')::text FROM app
UNION ALL SELECT 'D05-app-temp', has_database_privilege(app.oid, current_database(), 'TEMP')::text FROM app
UNION ALL SELECT 'D05-app-public-create', has_schema_privilege(app.oid, 'public', 'CREATE')::text FROM app
UNION ALL SELECT 'D07-auditoria-sin-actor', count(*)::text FROM public.auditoria WHERE usuario_id IS NULL
UNION ALL SELECT 'D08-tablas-rls', count(*)::text FROM objeto WHERE relrowsecurity
UNION ALL SELECT 'D08-politicas', count(*)::text FROM pg_policies WHERE schemaname = 'public'
UNION ALL SELECT 'D09-claves-sensibles-auditoria', count(*)::text FROM public.auditoria
    WHERE datos_anteriores ?| ARRAY['password_hash','token_hash','email','telefono','direccion_ip','user_agent','instrucciones_privadas']
       OR datos_nuevos ?| ARRAY['password_hash','token_hash','email','telefono','direccion_ip','user_agent','instrucciones_privadas']
UNION ALL SELECT 'E01-PK', count(*)::text FROM pg_constraint WHERE connamespace='public'::regnamespace AND contype='p'
UNION ALL SELECT 'E01-restricciones-invalidas', count(*)::text FROM pg_constraint
    WHERE connamespace='public'::regnamespace AND (NOT convalidated OR NOT conenforced)
UNION ALL SELECT 'E01-indices-invalidos', count(*)::text FROM pg_index i JOIN objeto o ON o.oid=i.indrelid
    WHERE NOT (indisvalid AND indisready AND indislive)
UNION ALL SELECT 'E01-triggers-deshabilitados', count(*)::text FROM pg_trigger t JOIN objeto o ON o.oid=t.tgrelid
    WHERE NOT t.tgisinternal AND tgenabled='D'
UNION ALL SELECT 'E03-reconfirmacion-cruzada', count(*)::text
    FROM public.reconfirmaciones c JOIN public.reprogramaciones r ON r.id=c.reprogramacion_id
    JOIN public.inscripciones i ON i.id=c.inscripcion_id WHERE r.encuentro_id<>i.encuentro_id
UNION ALL SELECT 'E03-reprogramacion-inconclusa', count(*)::text FROM public.reprogramaciones WHERE aplicando
UNION ALL SELECT 'E04-sesion-cronologia', count(*)::text FROM public.sesiones
    WHERE expira_en<=creado_en OR ultima_actividad_en<creado_en OR revocada_en<creado_en
       OR ultima_actividad_en>revocada_en
UNION ALL SELECT 'E04-confirmacion-cronologia', count(*)::text FROM public.inscripciones
    WHERE confirmada_en<postulada_en OR resuelta_en<postulada_en OR cancelada_en<postulada_en
       OR cancelada_en<confirmada_en
UNION ALL SELECT 'E05-sobrecupo', count(*)::text FROM public.encuentros e WHERE e.vacantes_ofertadas <
    (SELECT count(*) FROM public.inscripciones i WHERE i.encuentro_id=e.id AND i.estado='CONFIRMADA'
       AND public.confirmacion_vigente(i.id, statement_timestamp(), false))
UNION ALL SELECT 'E05-asistencia-incompatible', count(*)::text FROM public.asistencias a
    JOIN public.inscripciones i ON i.id=a.inscripcion_id JOIN public.encuentros e ON e.id=i.encuentro_id
    WHERE e.estado<>'FINALIZADO' OR i.estado<>'CONFIRMADA' OR i.confirmada_en IS NULL
       OR i.confirmada_en>e.inicio_en OR i.cancelada_en IS NOT NULL
       OR NOT public.confirmacion_vigente(i.id,statement_timestamp(),true)
ORDER BY 1;

SELECT format('SELECT %L AS control, count(*)::text AS valor FROM %s h WHERE %s AND NOT EXISTS (SELECT FROM %s p WHERE %s);',
    'E02-' || c.conname, c.conrelid::regclass,
    string_agg(format('h.%I IS NOT NULL', a.attname), ' AND ' ORDER BY k.ord),
    c.confrelid::regclass, string_agg(format('h.%I = p.%I', a.attname, b.attname), ' AND ' ORDER BY k.ord))
FROM pg_constraint c
CROSS JOIN LATERAL unnest(c.conkey, c.confkey) WITH ORDINALITY AS k(src, dst, ord)
JOIN pg_attribute a ON a.attrelid=c.conrelid AND a.attnum=k.src
JOIN pg_attribute b ON b.attrelid=c.confrelid AND b.attnum=k.dst
WHERE c.contype='f' AND c.connamespace='public'::regnamespace AND c.confmatchtype='s'
GROUP BY c.oid, c.conname, c.conrelid, c.confrelid
ORDER BY c.conname
\gexec
ROLLBACK;
