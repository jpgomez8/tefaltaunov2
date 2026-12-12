\set ON_ERROR_STOP on
BEGIN;
SET LOCAL search_path = pg_catalog;
SET LOCAL statement_timeout = '10s';
DO $guard$
BEGIN
    IF current_database() <> 'salepichanga_db'
       OR (SELECT system_identifier FROM pg_control_system()) <> 7715991822231725152
       OR to_regclass('public.reconfirmaciones') IS NULL THEN
        RAISE EXCEPTION 'Se requiere C004 en el clúster aislado';
    END IF;
END;
$guard$;
DO $check$
DECLARE
    expected integer := 3;
    actual integer;
BEGIN
    SELECT count(*) INTO actual FROM pg_proc p
    CROSS JOIN LATERAL aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) a
    WHERE p.oid IN ('public.publicar_encuentro(uuid,uuid)'::regprocedure,
                    'public.finalizar_encuentro(uuid,uuid)'::regprocedure,
                    'public.obtener_cupos_efectivos(uuid)'::regprocedure)
      AND a.grantee = 0 AND a.privilege_type = 'EXECUTE';
    IF actual <> expected THEN RAISE EXCEPTION 'ACL de funciones nuevas inesperada'; END IF;
END;
$check$;
REVOKE EXECUTE ON FUNCTION public.publicar_encuentro(uuid, uuid),
    public.finalizar_encuentro(uuid, uuid),
    public.obtener_cupos_efectivos(uuid) FROM PUBLIC;
DO $check$
DECLARE
    expected integer := 0;
    actual integer;
BEGIN
    SELECT count(*) INTO actual FROM pg_proc p
    CROSS JOIN LATERAL aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) a
    WHERE p.oid IN ('public.publicar_encuentro(uuid,uuid)'::regprocedure,
                    'public.finalizar_encuentro(uuid,uuid)'::regprocedure,
                    'public.obtener_cupos_efectivos(uuid)'::regprocedure)
      AND a.grantee = 0 AND a.privilege_type = 'EXECUTE';
    IF actual <> expected THEN RAISE EXCEPTION 'ACL de funciones nuevas inesperada'; END IF;
END;
$check$;
COMMIT;
