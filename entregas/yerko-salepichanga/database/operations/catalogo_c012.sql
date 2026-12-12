\set ON_ERROR_STOP on
BEGIN READ ONLY;
SET LOCAL search_path=pg_catalog;
SELECT 'database' AS seccion, to_jsonb(q) AS datos FROM (
    SELECT datname, pg_get_userbyid(datdba) AS propietario, datacl::text AS acl,
           datcollate, datctype, datlocprovider, pg_encoding_to_char(encoding) AS encoding
    FROM pg_database WHERE datname=current_database()
) q
UNION ALL SELECT 'db_setting', to_jsonb(q) FROM (
    SELECT d.setconfig, CASE WHEN d.setrole=0 THEN NULL ELSE pg_get_userbyid(d.setrole) END AS rol
    FROM pg_db_role_setting d WHERE d.setdatabase=(SELECT oid FROM pg_database WHERE datname=current_database())
) q
UNION ALL SELECT 'role',to_jsonb(q) FROM (
    SELECT rolname,rolcanlogin,rolinherit,rolsuper,rolcreatedb,rolcreaterole,rolreplication,rolbypassrls,rolconnlimit,rolconfig
    FROM pg_roles WHERE rolname IN ('salepichanga_owner','salepichanga_consulta_cupos','comunidad_deportiva_app')
) q
UNION ALL SELECT 'membership',to_jsonb(q) FROM (
    SELECT pg_get_userbyid(roleid) AS rol, pg_get_userbyid(member) AS miembro,
           admin_option, inherit_option, set_option
    FROM pg_auth_members
    WHERE pg_get_userbyid(roleid) IN ('salepichanga_owner','salepichanga_consulta_cupos','comunidad_deportiva_app')
       OR pg_get_userbyid(member) IN ('salepichanga_owner','salepichanga_consulta_cupos','comunidad_deportiva_app')
) q
UNION ALL SELECT 'sequence',to_jsonb(q) FROM (
    SELECT sequencename,sequenceowner,data_type::text,start_value,min_value,max_value,increment_by,cycle,cache_size,last_value
    FROM pg_sequences WHERE schemaname='public'
) q
UNION ALL SELECT 'extension',to_jsonb(q) FROM (
    SELECT extname,extversion FROM pg_extension
) q
ORDER BY 1,2;
ROLLBACK;
