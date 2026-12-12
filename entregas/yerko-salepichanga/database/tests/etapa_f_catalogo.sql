\set ON_ERROR_STOP on
\if :{?version_esperada}
\else
\set version_esperada C010
\endif
BEGIN READ ONLY;
SET LOCAL search_path = pg_catalog;
SET LOCAL salepichanga.version_prueba TO :'version_esperada';
DO $test$
DECLARE
    version_esperada text := current_setting('salepichanga.version_prueba');
    funciones integer;
    triggers integer;
BEGIN
    IF current_database() <> 'salepichanga_db'
       OR (SELECT system_identifier FROM pg_control_system()) <> 7715991822231725152 THEN
        RAISE EXCEPTION 'Destino no aislado';
    END IF;
    CASE version_esperada
        WHEN 'C010' THEN funciones := 23; triggers := 21;
        WHEN 'C012' THEN funciones := 24; triggers := 26;
        ELSE RAISE EXCEPTION 'No hay inventario de prueba para %', version_esperada;
    END CASE;
    IF (SELECT count(*) FROM pg_tables WHERE schemaname='public') <> 12
       OR (SELECT count(*) FROM information_schema.columns WHERE table_schema='public') <> 139
       OR (SELECT count(*) FROM pg_constraint WHERE connamespace='public'::regnamespace) <> 167
       OR (SELECT count(*) FROM pg_constraint WHERE connamespace='public'::regnamespace AND contype='f') <> 22
       OR (SELECT count(*) FROM pg_indexes WHERE schemaname='public') <> 47
       OR (SELECT count(*) FROM pg_proc WHERE pronamespace='public'::regnamespace AND prokind='f') <> funciones
       OR (SELECT count(*) FROM pg_trigger t JOIN pg_class c ON c.oid=t.tgrelid
           WHERE c.relnamespace='public'::regnamespace AND NOT t.tgisinternal AND t.tgenabled='O') <> triggers THEN
        RAISE EXCEPTION 'Inventario distinto de %', version_esperada;
    END IF;
    RAISE NOTICE 'F-CAT-01|APROBADA|inventario %', version_esperada;
    IF EXISTS(SELECT FROM pg_constraint WHERE connamespace='public'::regnamespace AND NOT (convalidated AND conenforced))
       OR EXISTS(SELECT FROM pg_index i JOIN pg_class c ON c.oid=i.indrelid
                 WHERE c.relnamespace='public'::regnamespace AND NOT (indisvalid AND indisready AND indislive))
       OR EXISTS(SELECT FROM pg_class WHERE relnamespace='public'::regnamespace AND relkind='r'
                 AND relowner <> 'salepichanga_owner'::regrole) THEN
        RAISE EXCEPTION 'Integridad estructural o propiedad inesperada';
    END IF;
    RAISE NOTICE 'F-CAT-02|APROBADA|restricciones índices y propietarios';
    IF (SELECT count(*) FROM pg_proc WHERE pronamespace='public'::regnamespace
         AND has_function_privilege('comunidad_deportiva_app',oid,'EXECUTE')) <> 1
       OR NOT has_function_privilege('comunidad_deportiva_app','public.consultar_cupos_publicados(uuid)','EXECUTE')
       OR EXISTS(SELECT FROM pg_proc p WHERE p.pronamespace='public'::regnamespace
          AND (NOT EXISTS (SELECT FROM pg_options_to_table(p.proconfig) WHERE option_name='search_path')
               OR EXISTS(SELECT FROM aclexplode(coalesce(p.proacl,acldefault('f',p.proowner)))
                         WHERE grantee=0 AND privilege_type='EXECUTE'))) THEN
        RAISE EXCEPTION 'Superficie de ejecución inesperada';
    END IF;
    RAISE NOTICE 'F-CAT-03|APROBADA|permiso aplicativo acotado y rutas explícitas';
END;
$test$;
ROLLBACK;
