\set ON_ERROR_STOP on
BEGIN;
-- deploy/salepichanga_aplicar_C006.sql
-- C006 / F-11 y F-12: ruta y ACL de funciones existentes.
-- Depende de C005. Mantiene SECURITY INVOKER y las firmas.

SET LOCAL search_path = pg_catalog;
SET LOCAL lock_timeout = '3s';
SET LOCAL statement_timeout = '20s';
DO $guard$
BEGIN
    IF current_database() <> 'salepichanga_db'
       OR current_setting('server_version_num')::integer / 10000 <> 18
       OR (SELECT system_identifier FROM pg_control_system()) <> 7694056213889544028 THEN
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

-- deploy/salepichanga_aplicar_C007.sql
-- C007 / F-10 y F-14. Depende de C006. Las secuencias de identidad e índices
-- vinculados siguen el propietario de sus tablas. No transfiere el esquema public.

SET LOCAL search_path = pg_catalog;
SET LOCAL lock_timeout = '3s';
SET LOCAL statement_timeout = '20s';
DO $guard$
BEGIN
    IF current_database() <> 'salepichanga_db'
       OR current_setting('server_version_num')::integer / 10000 <> 18
       OR (SELECT system_identifier FROM pg_control_system()) <> 7694056213889544028
       OR EXISTS (SELECT FROM pg_roles WHERE rolname = 'salepichanga_owner')
       OR EXISTS (
           SELECT FROM pg_proc p
           WHERE p.pronamespace = 'public'::regnamespace AND p.prokind = 'f'
             AND (NOT EXISTS (SELECT FROM pg_options_to_table(p.proconfig) WHERE option_name = 'search_path')
                  OR EXISTS (SELECT FROM aclexplode(coalesce(p.proacl, acldefault('f',p.proowner))) a
                             WHERE a.grantee = 0 AND a.privilege_type = 'EXECUTE'))
       ) THEN RAISE EXCEPTION 'Se requiere C006 y el estado de roles esperado para C007'; END IF;
END;
$guard$;

DO $owners$
BEGIN
    IF (SELECT pg_get_userbyid(relowner) FROM pg_class
        WHERE oid='public.actividades'::regclass) IS DISTINCT FROM 'postgres' THEN
        RAISE EXCEPTION 'Propietario inesperado: public.actividades';
    END IF;
    IF (SELECT pg_get_userbyid(relowner) FROM pg_class
        WHERE oid='public.asistencias'::regclass) IS DISTINCT FROM 'postgres' THEN
        RAISE EXCEPTION 'Propietario inesperado: public.asistencias';
    END IF;
    IF (SELECT pg_get_userbyid(relowner) FROM pg_class
        WHERE oid='public.auditoria'::regclass) IS DISTINCT FROM 'postgres' THEN
        RAISE EXCEPTION 'Propietario inesperado: public.auditoria';
    END IF;
    IF (SELECT pg_get_userbyid(relowner) FROM pg_class
        WHERE oid='public.comunas'::regclass) IS DISTINCT FROM 'postgres' THEN
        RAISE EXCEPTION 'Propietario inesperado: public.comunas';
    END IF;
    IF (SELECT pg_get_userbyid(relowner) FROM pg_class
        WHERE oid='public.encuentros'::regclass) IS DISTINCT FROM 'postgres' THEN
        RAISE EXCEPTION 'Propietario inesperado: public.encuentros';
    END IF;
    IF (SELECT pg_get_userbyid(relowner) FROM pg_class
        WHERE oid='public.inscripciones'::regclass) IS DISTINCT FROM 'postgres' THEN
        RAISE EXCEPTION 'Propietario inesperado: public.inscripciones';
    END IF;
    IF (SELECT pg_get_userbyid(relowner) FROM pg_class
        WHERE oid='public.lugares'::regclass) IS DISTINCT FROM 'postgres' THEN
        RAISE EXCEPTION 'Propietario inesperado: public.lugares';
    END IF;
    IF (SELECT pg_get_userbyid(relowner) FROM pg_class
        WHERE oid='public.reportes'::regclass) IS DISTINCT FROM 'postgres' THEN
        RAISE EXCEPTION 'Propietario inesperado: public.reportes';
    END IF;
    IF (SELECT pg_get_userbyid(relowner) FROM pg_class
        WHERE oid='public.sesiones'::regclass) IS DISTINCT FROM 'postgres' THEN
        RAISE EXCEPTION 'Propietario inesperado: public.sesiones';
    END IF;
    IF (SELECT pg_get_userbyid(relowner) FROM pg_class
        WHERE oid='public.usuarios'::regclass) IS DISTINCT FROM 'postgres' THEN
        RAISE EXCEPTION 'Propietario inesperado: public.usuarios';
    END IF;
    IF (SELECT pg_get_userbyid(relowner) FROM pg_class
        WHERE oid='public.reconfirmaciones'::regclass) IS DISTINCT FROM 'postgres' THEN
        RAISE EXCEPTION 'Propietario inesperado: public.reconfirmaciones';
    END IF;
    IF (SELECT pg_get_userbyid(relowner) FROM pg_class
        WHERE oid='public.reprogramaciones'::regclass) IS DISTINCT FROM 'postgres' THEN
        RAISE EXCEPTION 'Propietario inesperado: public.reprogramaciones';
    END IF;
    IF (SELECT pg_get_userbyid(proowner) FROM pg_proc
        WHERE oid='public.cancelar_encuentro(uuid,uuid,text)'::regprocedure) IS DISTINCT FROM 'postgres' THEN
        RAISE EXCEPTION 'Propietario inesperado: public.cancelar_encuentro(uuid,uuid,text)';
    END IF;
    IF (SELECT pg_get_userbyid(proowner) FROM pg_proc
        WHERE oid='public.cerrar_convocatoria(uuid,uuid)'::regprocedure) IS DISTINCT FROM 'postgres' THEN
        RAISE EXCEPTION 'Propietario inesperado: public.cerrar_convocatoria(uuid,uuid)';
    END IF;
    IF (SELECT pg_get_userbyid(proowner) FROM pg_proc
        WHERE oid='public.confirmar_inscripcion(uuid,uuid)'::regprocedure) IS DISTINCT FROM 'postgres' THEN
        RAISE EXCEPTION 'Propietario inesperado: public.confirmar_inscripcion(uuid,uuid)';
    END IF;
    IF (SELECT pg_get_userbyid(proowner) FROM pg_proc
        WHERE oid='public.dar_baja_inscripcion(uuid,uuid)'::regprocedure) IS DISTINCT FROM 'postgres' THEN
        RAISE EXCEPTION 'Propietario inesperado: public.dar_baja_inscripcion(uuid,uuid)';
    END IF;
    IF (SELECT pg_get_userbyid(proowner) FROM pg_proc
        WHERE oid='public.confirmacion_vigente(uuid,timestamp with time zone,boolean)'::regprocedure) IS DISTINCT FROM 'postgres' THEN
        RAISE EXCEPTION 'Propietario inesperado: public.confirmacion_vigente(uuid,timestamp with time zone,boolean)';
    END IF;
    IF (SELECT pg_get_userbyid(proowner) FROM pg_proc
        WHERE oid='public.reconfirmaciones_pendientes(uuid,timestamp with time zone)'::regprocedure) IS DISTINCT FROM 'postgres' THEN
        RAISE EXCEPTION 'Propietario inesperado: public.reconfirmaciones_pendientes(uuid,timestamp with time zone)';
    END IF;
    IF (SELECT pg_get_userbyid(proowner) FROM pg_proc
        WHERE oid='public.reprogramar_encuentro(uuid,uuid,uuid,text,timestamp with time zone,timestamp with time zone,timestamp with time zone,integer)'::regprocedure) IS DISTINCT FROM 'postgres' THEN
        RAISE EXCEPTION 'Propietario inesperado: public.reprogramar_encuentro(uuid,uuid,uuid,text,timestamp with time zone,timestamp with time zone,timestamp with time zone,integer)';
    END IF;
    IF (SELECT pg_get_userbyid(proowner) FROM pg_proc
        WHERE oid='public.responder_reconfirmacion(uuid,uuid,uuid,boolean)'::regprocedure) IS DISTINCT FROM 'postgres' THEN
        RAISE EXCEPTION 'Propietario inesperado: public.responder_reconfirmacion(uuid,uuid,uuid,boolean)';
    END IF;
    IF (SELECT pg_get_userbyid(proowner) FROM pg_proc
        WHERE oid='public.actualizar_fecha_modificacion()'::regprocedure) IS DISTINCT FROM 'postgres' THEN
        RAISE EXCEPTION 'Propietario inesperado: public.actualizar_fecha_modificacion()';
    END IF;
    IF (SELECT pg_get_userbyid(proowner) FROM pg_proc
        WHERE oid='public.cancelar_inscripciones_encuentro()'::regprocedure) IS DISTINCT FROM 'postgres' THEN
        RAISE EXCEPTION 'Propietario inesperado: public.cancelar_inscripciones_encuentro()';
    END IF;
    IF (SELECT pg_get_userbyid(proowner) FROM pg_proc
        WHERE oid='public.obtener_cupos_disponibles(uuid)'::regprocedure) IS DISTINCT FROM 'postgres' THEN
        RAISE EXCEPTION 'Propietario inesperado: public.obtener_cupos_disponibles(uuid)';
    END IF;
    IF (SELECT pg_get_userbyid(proowner) FROM pg_proc
        WHERE oid='public.registrar_auditoria()'::regprocedure) IS DISTINCT FROM 'postgres' THEN
        RAISE EXCEPTION 'Propietario inesperado: public.registrar_auditoria()';
    END IF;
    IF (SELECT pg_get_userbyid(proowner) FROM pg_proc
        WHERE oid='public.validar_asistencia()'::regprocedure) IS DISTINCT FROM 'postgres' THEN
        RAISE EXCEPTION 'Propietario inesperado: public.validar_asistencia()';
    END IF;
    IF (SELECT pg_get_userbyid(proowner) FROM pg_proc
        WHERE oid='public.validar_capacidad_encuentro()'::regprocedure) IS DISTINCT FROM 'postgres' THEN
        RAISE EXCEPTION 'Propietario inesperado: public.validar_capacidad_encuentro()';
    END IF;
    IF (SELECT pg_get_userbyid(proowner) FROM pg_proc
        WHERE oid='public.validar_cupo_inscripcion()'::regprocedure) IS DISTINCT FROM 'postgres' THEN
        RAISE EXCEPTION 'Propietario inesperado: public.validar_cupo_inscripcion()';
    END IF;
    IF (SELECT pg_get_userbyid(proowner) FROM pg_proc
        WHERE oid='public.finalizar_encuentro(uuid,uuid)'::regprocedure) IS DISTINCT FROM 'postgres' THEN
        RAISE EXCEPTION 'Propietario inesperado: public.finalizar_encuentro(uuid,uuid)';
    END IF;
    IF (SELECT pg_get_userbyid(proowner) FROM pg_proc
        WHERE oid='public.obtener_cupos_efectivos(uuid)'::regprocedure) IS DISTINCT FROM 'postgres' THEN
        RAISE EXCEPTION 'Propietario inesperado: public.obtener_cupos_efectivos(uuid)';
    END IF;
    IF (SELECT pg_get_userbyid(proowner) FROM pg_proc
        WHERE oid='public.publicar_encuentro(uuid,uuid)'::regprocedure) IS DISTINCT FROM 'postgres' THEN
        RAISE EXCEPTION 'Propietario inesperado: public.publicar_encuentro(uuid,uuid)';
    END IF;
    IF (SELECT pg_get_userbyid(proowner) FROM pg_proc
        WHERE oid='public.validar_ciclo_encuentro()'::regprocedure) IS DISTINCT FROM 'postgres' THEN
        RAISE EXCEPTION 'Propietario inesperado: public.validar_ciclo_encuentro()';
    END IF;
END;
$owners$;
CREATE ROLE salepichanga_owner NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS;
GRANT USAGE, CREATE ON SCHEMA public TO salepichanga_owner;
ALTER DEFAULT PRIVILEGES FOR ROLE salepichanga_owner REVOKE EXECUTE ON FUNCTIONS FROM PUBLIC;

ALTER TABLE public.actividades OWNER TO salepichanga_owner;
ALTER TABLE public.asistencias OWNER TO salepichanga_owner;
ALTER TABLE public.auditoria OWNER TO salepichanga_owner;
ALTER TABLE public.comunas OWNER TO salepichanga_owner;
ALTER TABLE public.encuentros OWNER TO salepichanga_owner;
ALTER TABLE public.inscripciones OWNER TO salepichanga_owner;
ALTER TABLE public.lugares OWNER TO salepichanga_owner;
ALTER TABLE public.reportes OWNER TO salepichanga_owner;
ALTER TABLE public.sesiones OWNER TO salepichanga_owner;
ALTER TABLE public.usuarios OWNER TO salepichanga_owner;
ALTER TABLE public.reconfirmaciones OWNER TO salepichanga_owner;
ALTER TABLE public.reprogramaciones OWNER TO salepichanga_owner;
ALTER FUNCTION public.cancelar_encuentro(uuid,uuid,text) OWNER TO salepichanga_owner;
ALTER FUNCTION public.cerrar_convocatoria(uuid,uuid) OWNER TO salepichanga_owner;
ALTER FUNCTION public.confirmar_inscripcion(uuid,uuid) OWNER TO salepichanga_owner;
ALTER FUNCTION public.dar_baja_inscripcion(uuid,uuid) OWNER TO salepichanga_owner;
ALTER FUNCTION public.confirmacion_vigente(uuid,timestamp with time zone,boolean) OWNER TO salepichanga_owner;
ALTER FUNCTION public.reconfirmaciones_pendientes(uuid,timestamp with time zone) OWNER TO salepichanga_owner;
ALTER FUNCTION public.reprogramar_encuentro(uuid,uuid,uuid,text,timestamp with time zone,timestamp with time zone,timestamp with time zone,integer) OWNER TO salepichanga_owner;
ALTER FUNCTION public.responder_reconfirmacion(uuid,uuid,uuid,boolean) OWNER TO salepichanga_owner;
ALTER FUNCTION public.actualizar_fecha_modificacion() OWNER TO salepichanga_owner;
ALTER FUNCTION public.cancelar_inscripciones_encuentro() OWNER TO salepichanga_owner;
ALTER FUNCTION public.obtener_cupos_disponibles(uuid) OWNER TO salepichanga_owner;
ALTER FUNCTION public.registrar_auditoria() OWNER TO salepichanga_owner;
ALTER FUNCTION public.validar_asistencia() OWNER TO salepichanga_owner;
ALTER FUNCTION public.validar_capacidad_encuentro() OWNER TO salepichanga_owner;
ALTER FUNCTION public.validar_cupo_inscripcion() OWNER TO salepichanga_owner;
ALTER FUNCTION public.finalizar_encuentro(uuid,uuid) OWNER TO salepichanga_owner;
ALTER FUNCTION public.obtener_cupos_efectivos(uuid) OWNER TO salepichanga_owner;
ALTER FUNCTION public.publicar_encuentro(uuid,uuid) OWNER TO salepichanga_owner;
ALTER FUNCTION public.validar_ciclo_encuentro() OWNER TO salepichanga_owner;

DO $owners$
BEGIN
    IF (SELECT pg_get_userbyid(relowner) FROM pg_class
        WHERE oid='public.actividades'::regclass) IS DISTINCT FROM 'salepichanga_owner' THEN
        RAISE EXCEPTION 'Propietario inesperado: public.actividades';
    END IF;
    IF (SELECT pg_get_userbyid(relowner) FROM pg_class
        WHERE oid='public.asistencias'::regclass) IS DISTINCT FROM 'salepichanga_owner' THEN
        RAISE EXCEPTION 'Propietario inesperado: public.asistencias';
    END IF;
    IF (SELECT pg_get_userbyid(relowner) FROM pg_class
        WHERE oid='public.auditoria'::regclass) IS DISTINCT FROM 'salepichanga_owner' THEN
        RAISE EXCEPTION 'Propietario inesperado: public.auditoria';
    END IF;
    IF (SELECT pg_get_userbyid(relowner) FROM pg_class
        WHERE oid='public.comunas'::regclass) IS DISTINCT FROM 'salepichanga_owner' THEN
        RAISE EXCEPTION 'Propietario inesperado: public.comunas';
    END IF;
    IF (SELECT pg_get_userbyid(relowner) FROM pg_class
        WHERE oid='public.encuentros'::regclass) IS DISTINCT FROM 'salepichanga_owner' THEN
        RAISE EXCEPTION 'Propietario inesperado: public.encuentros';
    END IF;
    IF (SELECT pg_get_userbyid(relowner) FROM pg_class
        WHERE oid='public.inscripciones'::regclass) IS DISTINCT FROM 'salepichanga_owner' THEN
        RAISE EXCEPTION 'Propietario inesperado: public.inscripciones';
    END IF;
    IF (SELECT pg_get_userbyid(relowner) FROM pg_class
        WHERE oid='public.lugares'::regclass) IS DISTINCT FROM 'salepichanga_owner' THEN
        RAISE EXCEPTION 'Propietario inesperado: public.lugares';
    END IF;
    IF (SELECT pg_get_userbyid(relowner) FROM pg_class
        WHERE oid='public.reportes'::regclass) IS DISTINCT FROM 'salepichanga_owner' THEN
        RAISE EXCEPTION 'Propietario inesperado: public.reportes';
    END IF;
    IF (SELECT pg_get_userbyid(relowner) FROM pg_class
        WHERE oid='public.sesiones'::regclass) IS DISTINCT FROM 'salepichanga_owner' THEN
        RAISE EXCEPTION 'Propietario inesperado: public.sesiones';
    END IF;
    IF (SELECT pg_get_userbyid(relowner) FROM pg_class
        WHERE oid='public.usuarios'::regclass) IS DISTINCT FROM 'salepichanga_owner' THEN
        RAISE EXCEPTION 'Propietario inesperado: public.usuarios';
    END IF;
    IF (SELECT pg_get_userbyid(relowner) FROM pg_class
        WHERE oid='public.reconfirmaciones'::regclass) IS DISTINCT FROM 'salepichanga_owner' THEN
        RAISE EXCEPTION 'Propietario inesperado: public.reconfirmaciones';
    END IF;
    IF (SELECT pg_get_userbyid(relowner) FROM pg_class
        WHERE oid='public.reprogramaciones'::regclass) IS DISTINCT FROM 'salepichanga_owner' THEN
        RAISE EXCEPTION 'Propietario inesperado: public.reprogramaciones';
    END IF;
    IF (SELECT pg_get_userbyid(proowner) FROM pg_proc
        WHERE oid='public.cancelar_encuentro(uuid,uuid,text)'::regprocedure) IS DISTINCT FROM 'salepichanga_owner' THEN
        RAISE EXCEPTION 'Propietario inesperado: public.cancelar_encuentro(uuid,uuid,text)';
    END IF;
    IF (SELECT pg_get_userbyid(proowner) FROM pg_proc
        WHERE oid='public.cerrar_convocatoria(uuid,uuid)'::regprocedure) IS DISTINCT FROM 'salepichanga_owner' THEN
        RAISE EXCEPTION 'Propietario inesperado: public.cerrar_convocatoria(uuid,uuid)';
    END IF;
    IF (SELECT pg_get_userbyid(proowner) FROM pg_proc
        WHERE oid='public.confirmar_inscripcion(uuid,uuid)'::regprocedure) IS DISTINCT FROM 'salepichanga_owner' THEN
        RAISE EXCEPTION 'Propietario inesperado: public.confirmar_inscripcion(uuid,uuid)';
    END IF;
    IF (SELECT pg_get_userbyid(proowner) FROM pg_proc
        WHERE oid='public.dar_baja_inscripcion(uuid,uuid)'::regprocedure) IS DISTINCT FROM 'salepichanga_owner' THEN
        RAISE EXCEPTION 'Propietario inesperado: public.dar_baja_inscripcion(uuid,uuid)';
    END IF;
    IF (SELECT pg_get_userbyid(proowner) FROM pg_proc
        WHERE oid='public.confirmacion_vigente(uuid,timestamp with time zone,boolean)'::regprocedure) IS DISTINCT FROM 'salepichanga_owner' THEN
        RAISE EXCEPTION 'Propietario inesperado: public.confirmacion_vigente(uuid,timestamp with time zone,boolean)';
    END IF;
    IF (SELECT pg_get_userbyid(proowner) FROM pg_proc
        WHERE oid='public.reconfirmaciones_pendientes(uuid,timestamp with time zone)'::regprocedure) IS DISTINCT FROM 'salepichanga_owner' THEN
        RAISE EXCEPTION 'Propietario inesperado: public.reconfirmaciones_pendientes(uuid,timestamp with time zone)';
    END IF;
    IF (SELECT pg_get_userbyid(proowner) FROM pg_proc
        WHERE oid='public.reprogramar_encuentro(uuid,uuid,uuid,text,timestamp with time zone,timestamp with time zone,timestamp with time zone,integer)'::regprocedure) IS DISTINCT FROM 'salepichanga_owner' THEN
        RAISE EXCEPTION 'Propietario inesperado: public.reprogramar_encuentro(uuid,uuid,uuid,text,timestamp with time zone,timestamp with time zone,timestamp with time zone,integer)';
    END IF;
    IF (SELECT pg_get_userbyid(proowner) FROM pg_proc
        WHERE oid='public.responder_reconfirmacion(uuid,uuid,uuid,boolean)'::regprocedure) IS DISTINCT FROM 'salepichanga_owner' THEN
        RAISE EXCEPTION 'Propietario inesperado: public.responder_reconfirmacion(uuid,uuid,uuid,boolean)';
    END IF;
    IF (SELECT pg_get_userbyid(proowner) FROM pg_proc
        WHERE oid='public.actualizar_fecha_modificacion()'::regprocedure) IS DISTINCT FROM 'salepichanga_owner' THEN
        RAISE EXCEPTION 'Propietario inesperado: public.actualizar_fecha_modificacion()';
    END IF;
    IF (SELECT pg_get_userbyid(proowner) FROM pg_proc
        WHERE oid='public.cancelar_inscripciones_encuentro()'::regprocedure) IS DISTINCT FROM 'salepichanga_owner' THEN
        RAISE EXCEPTION 'Propietario inesperado: public.cancelar_inscripciones_encuentro()';
    END IF;
    IF (SELECT pg_get_userbyid(proowner) FROM pg_proc
        WHERE oid='public.obtener_cupos_disponibles(uuid)'::regprocedure) IS DISTINCT FROM 'salepichanga_owner' THEN
        RAISE EXCEPTION 'Propietario inesperado: public.obtener_cupos_disponibles(uuid)';
    END IF;
    IF (SELECT pg_get_userbyid(proowner) FROM pg_proc
        WHERE oid='public.registrar_auditoria()'::regprocedure) IS DISTINCT FROM 'salepichanga_owner' THEN
        RAISE EXCEPTION 'Propietario inesperado: public.registrar_auditoria()';
    END IF;
    IF (SELECT pg_get_userbyid(proowner) FROM pg_proc
        WHERE oid='public.validar_asistencia()'::regprocedure) IS DISTINCT FROM 'salepichanga_owner' THEN
        RAISE EXCEPTION 'Propietario inesperado: public.validar_asistencia()';
    END IF;
    IF (SELECT pg_get_userbyid(proowner) FROM pg_proc
        WHERE oid='public.validar_capacidad_encuentro()'::regprocedure) IS DISTINCT FROM 'salepichanga_owner' THEN
        RAISE EXCEPTION 'Propietario inesperado: public.validar_capacidad_encuentro()';
    END IF;
    IF (SELECT pg_get_userbyid(proowner) FROM pg_proc
        WHERE oid='public.validar_cupo_inscripcion()'::regprocedure) IS DISTINCT FROM 'salepichanga_owner' THEN
        RAISE EXCEPTION 'Propietario inesperado: public.validar_cupo_inscripcion()';
    END IF;
    IF (SELECT pg_get_userbyid(proowner) FROM pg_proc
        WHERE oid='public.finalizar_encuentro(uuid,uuid)'::regprocedure) IS DISTINCT FROM 'salepichanga_owner' THEN
        RAISE EXCEPTION 'Propietario inesperado: public.finalizar_encuentro(uuid,uuid)';
    END IF;
    IF (SELECT pg_get_userbyid(proowner) FROM pg_proc
        WHERE oid='public.obtener_cupos_efectivos(uuid)'::regprocedure) IS DISTINCT FROM 'salepichanga_owner' THEN
        RAISE EXCEPTION 'Propietario inesperado: public.obtener_cupos_efectivos(uuid)';
    END IF;
    IF (SELECT pg_get_userbyid(proowner) FROM pg_proc
        WHERE oid='public.publicar_encuentro(uuid,uuid)'::regprocedure) IS DISTINCT FROM 'salepichanga_owner' THEN
        RAISE EXCEPTION 'Propietario inesperado: public.publicar_encuentro(uuid,uuid)';
    END IF;
    IF (SELECT pg_get_userbyid(proowner) FROM pg_proc
        WHERE oid='public.validar_ciclo_encuentro()'::regprocedure) IS DISTINCT FROM 'salepichanga_owner' THEN
        RAISE EXCEPTION 'Propietario inesperado: public.validar_ciclo_encuentro()';
    END IF;
END;
$owners$;
DO $post$
BEGIN
    IF EXISTS (SELECT FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
              WHERE n.nspname='public' AND c.relkind IN ('S','i')
                AND c.relowner <> 'salepichanga_owner'::regrole)
       OR pg_has_role('comunidad_deportiva_app', 'salepichanga_owner', 'MEMBER')
       OR EXISTS (SELECT FROM pg_roles WHERE rolname='salepichanga_owner' AND
                  (rolcanlogin OR rolsuper OR rolcreaterole OR rolcreatedb OR rolbypassrls OR rolreplication))
    THEN RAISE EXCEPTION 'Separación de propietarios incompleta'; END IF;
END;
$post$;
COMMIT;
