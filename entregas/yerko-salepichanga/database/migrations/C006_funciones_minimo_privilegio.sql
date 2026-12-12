\set ON_ERROR_STOP on
-- C006 / F-11 y F-12: ruta y ACL de funciones existentes.
-- Depende de C005. Mantiene SECURITY INVOKER y las firmas.
BEGIN;
SET LOCAL search_path = pg_catalog;
SET LOCAL lock_timeout = '3s';
SET LOCAL statement_timeout = '20s';
DO $guard$
BEGIN
    IF current_database() <> 'salepichanga_db'
       OR current_setting('server_version_num')::integer / 10000 <> 18
       OR (SELECT system_identifier FROM pg_control_system()) <> 7715991822231725152 THEN
        RAISE EXCEPTION 'Destino incorrecto para C006';
    END IF;
END;
$guard$;

DO $check$
BEGIN
    IF (SELECT count(*) FROM pg_proc WHERE pronamespace='public'::regnamespace AND prokind='f') <> 19
       OR (SELECT count(*) FROM pg_proc p WHERE pronamespace='public'::regnamespace AND prokind='f'
           AND NOT EXISTS (SELECT FROM pg_options_to_table(p.proconfig) WHERE option_name='search_path')) <> 15
       OR (SELECT count(*) FROM pg_proc p WHERE pronamespace='public'::regnamespace AND prokind='f'
           AND EXISTS (SELECT FROM aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) a
                       WHERE a.grantee=0 AND a.privilege_type='EXECUTE')) <> 8
       OR EXISTS (SELECT FROM pg_proc WHERE pronamespace='public'::regnamespace AND prokind='f' AND prosecdef)
    THEN RAISE EXCEPTION 'La configuración de funciones no coincide con C006'; END IF;
END;
$check$;
ALTER FUNCTION public.cancelar_encuentro(uuid,uuid,text) SET search_path TO pg_catalog, pg_temp;
ALTER FUNCTION public.cerrar_convocatoria(uuid,uuid) SET search_path TO pg_catalog, pg_temp;
ALTER FUNCTION public.confirmar_inscripcion(uuid,uuid) SET search_path TO pg_catalog, pg_temp;
ALTER FUNCTION public.dar_baja_inscripcion(uuid,uuid) SET search_path TO pg_catalog, pg_temp;
ALTER FUNCTION public.finalizar_encuentro(uuid,uuid) SET search_path TO pg_catalog, pg_temp;
ALTER FUNCTION public.obtener_cupos_efectivos(uuid) SET search_path TO pg_catalog, pg_temp;
ALTER FUNCTION public.publicar_encuentro(uuid,uuid) SET search_path TO pg_catalog, pg_temp;
ALTER FUNCTION public.actualizar_fecha_modificacion() SET search_path TO pg_catalog, pg_temp;
ALTER FUNCTION public.cancelar_inscripciones_encuentro() SET search_path TO pg_catalog, pg_temp;
ALTER FUNCTION public.obtener_cupos_disponibles(uuid) SET search_path TO pg_catalog, pg_temp;
ALTER FUNCTION public.registrar_auditoria() SET search_path TO pg_catalog, pg_temp;
ALTER FUNCTION public.validar_asistencia() SET search_path TO pg_catalog, pg_temp;
ALTER FUNCTION public.validar_capacidad_encuentro() SET search_path TO pg_catalog, pg_temp;
ALTER FUNCTION public.validar_ciclo_encuentro() SET search_path TO pg_catalog, pg_temp;
ALTER FUNCTION public.validar_cupo_inscripcion() SET search_path TO pg_catalog, pg_temp;

REVOKE EXECUTE ON FUNCTION
    public.actualizar_fecha_modificacion(),
    public.cancelar_inscripciones_encuentro(),
    public.obtener_cupos_disponibles(uuid),
    public.registrar_auditoria(),
    public.validar_asistencia(),
    public.validar_capacidad_encuentro(),
    public.validar_ciclo_encuentro(),
    public.validar_cupo_inscripcion()
FROM PUBLIC;

DO $check$
BEGIN
    IF (SELECT count(*) FROM pg_proc WHERE pronamespace='public'::regnamespace AND prokind='f') <> 19
       OR (SELECT count(*) FROM pg_proc p WHERE pronamespace='public'::regnamespace AND prokind='f'
           AND NOT EXISTS (SELECT FROM pg_options_to_table(p.proconfig) WHERE option_name='search_path')) <> 0
       OR (SELECT count(*) FROM pg_proc p WHERE pronamespace='public'::regnamespace AND prokind='f'
           AND EXISTS (SELECT FROM aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) a
                       WHERE a.grantee=0 AND a.privilege_type='EXECUTE')) <> 0
       OR EXISTS (SELECT FROM pg_proc WHERE pronamespace='public'::regnamespace AND prokind='f' AND prosecdef)
    THEN RAISE EXCEPTION 'La configuración de funciones no coincide con C006'; END IF;
END;
$check$;
COMMIT;
