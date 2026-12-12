\set ON_ERROR_STOP on
\if :{?base_destino}
\else
\set base_destino salepichanga_db
\endif
BEGIN;
SET LOCAL search_path = pg_catalog;
SET LOCAL salepichanga.base_instalacion TO :'base_destino';
DO $pre$
BEGIN
    IF current_database() <> current_setting('salepichanga.base_instalacion')
       OR (SELECT system_identifier FROM pg_control_system()) = 7694056213889544028
       OR current_setting('server_version_num')::integer / 10000 <> 18
       OR EXISTS (SELECT FROM pg_class WHERE relnamespace='public'::regnamespace
                  AND relkind IN ('r','p','v','m','S','f'))
       OR EXISTS (SELECT FROM pg_proc WHERE pronamespace='public'::regnamespace) THEN
        RAISE EXCEPTION 'Se requiere una base vacía de PostgreSQL 18 en un clúster distinto del origen';
    END IF;
    IF (SELECT count(*) FROM pg_roles WHERE rolname IN
        ('salepichanga_owner','salepichanga_consulta_cupos','comunidad_deportiva_app')) <> 3
    THEN RAISE EXCEPTION 'Provisionar primero roles_c012.sql'; END IF;
END;
$pre$;
\ir esquema_c012.sql
COMMIT;
