\set ON_ERROR_STOP on
BEGIN;
DO $guard$
BEGIN
    IF current_database() <> 'salepichanga_db'
       OR (SELECT system_identifier FROM pg_control_system()) <> 7715991822231725152 THEN
        RAISE EXCEPTION 'Prueba reservada para el clúster aislado';
    END IF;
END;
$guard$;
SET LOCAL ROLE salepichanga_owner;
CREATE FUNCTION public.verificacion_default_c007() RETURNS integer
LANGUAGE sql SET search_path = pg_catalog AS 'SELECT 1';
DO $check$
BEGIN
    IF public.verificacion_default_c007() <> 1
       OR has_function_privilege('comunidad_deportiva_app', 'public.verificacion_default_c007()', 'EXECUTE')
       OR has_table_privilege('comunidad_deportiva_app', 'public.auditoria', 'INSERT,UPDATE,DELETE,TRUNCATE')
       OR pg_has_role('comunidad_deportiva_app', current_user, 'SET') THEN
        RAISE EXCEPTION 'El propietario o su ACL predeterminada no están aislados';
    END IF;
    RAISE NOTICE 'C007-01|APROBADA|propietario puede crear rutina; app no recibe EXECUTE ni control sobre auditoría';
END;
$check$;
ROLLBACK;
