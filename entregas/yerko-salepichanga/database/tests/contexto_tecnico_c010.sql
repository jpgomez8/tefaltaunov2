\set ON_ERROR_STOP on
BEGIN;
DO $guard$
BEGIN
    IF current_database() <> 'salepichanga_db'
       OR (SELECT system_identifier FROM pg_control_system()) <> 7715991822231725152 THEN
        RAISE EXCEPTION 'Se requiere el clúster aislado';
    END IF;
END;
$guard$;
SET LOCAL ROLE salepichanga_owner;
DO $test$
DECLARE
    marca uuid := gen_random_uuid();
BEGIN
    INSERT INTO public.auditoria (entidad, entidad_id, accion)
    VALUES ('prueba_contexto_c010', marca, 'INSERT');
    IF NOT EXISTS (SELECT FROM public.auditoria WHERE entidad_id=marca
        AND rol_conexion=session_user AND rol_ejecucion='salepichanga_owner'
        AND usuario_id IS NULL) THEN
        RAISE EXCEPTION 'C010 no distingue los roles de conexión y ejecución';
    END IF;
END;
$test$;
ROLLBACK;
DO $rolled_back$
BEGIN
    IF EXISTS (SELECT FROM public.auditoria WHERE entidad='prueba_contexto_c010') THEN
        RAISE EXCEPTION 'La prueba dejó una entrada residual';
    END IF;
END;
$rolled_back$;
\echo C010|ROLES-Y-ROLLBACK|APROBADA
