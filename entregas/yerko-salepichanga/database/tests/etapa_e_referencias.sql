\set ON_ERROR_STOP on
BEGIN;
SET LOCAL search_path = pg_catalog;
SET LOCAL statement_timeout = '15s';
DO $test$
DECLARE
    persona uuid;
    sesion uuid;
    encuentro public.encuentros%ROWTYPE;
    campo text;
    codigo text;
    marca text := gen_random_uuid()::text;
BEGIN
    IF current_database() <> 'salepichanga_db'
       OR (SELECT system_identifier FROM pg_control_system()) <> 7715991822231725152 THEN
        RAISE EXCEPTION 'Prueba reservada para el clúster aislado';
    END IF;
    SELECT * INTO STRICT encuentro FROM public.encuentros ORDER BY id LIMIT 1;
    INSERT INTO public.usuarios(nombres, apellidos, nombre_publico, email, password_hash)
    VALUES ('Prueba', 'Aislada', 'Prueba de referencias', marca || '@example.invalid', 'sintetico-' || marca)
    RETURNING id INTO STRICT persona;
    INSERT INTO public.sesiones(usuario_id,token_hash,expira_en)
    VALUES (persona, 'sintetico-' || marca, now()+interval '1 hour') RETURNING id INTO STRICT sesion;
    DELETE FROM public.usuarios WHERE id = persona;
    IF EXISTS (SELECT FROM public.sesiones WHERE id=sesion) THEN
        RAISE EXCEPTION 'La sesión no siguió ON DELETE CASCADE';
    END IF;
    RAISE NOTICE 'E-REF01|APROBADA|00000|sesión sintética eliminada por cascada';

    BEGIN
        INSERT INTO public.sesiones(usuario_id,token_hash,expira_en)
        VALUES (persona, 'referencia-' || marca, now()+interval '1 hour');
        RAISE EXCEPTION 'La referencia de sesión inválida fue aceptada';
    EXCEPTION WHEN foreign_key_violation THEN
        GET STACKED DIAGNOSTICS campo = CONSTRAINT_NAME;
        IF campo <> 'fk_sesion_usuario' THEN RAISE; END IF;
    END;
    RAISE NOTICE 'E-REF02|APROBADA|23503|sesión con titular inexistente rechazada';

    BEGIN
        DELETE FROM public.actividades WHERE id=encuentro.actividad_id;
        RAISE EXCEPTION 'La eliminación restringida fue aceptada';
    EXCEPTION WHEN SQLSTATE '23001' THEN
        GET STACKED DIAGNOSTICS campo = CONSTRAINT_NAME, codigo = RETURNED_SQLSTATE;
        IF campo <> 'fk_encuentro_actividad' THEN RAISE; END IF;
    END;
    IF NOT EXISTS (SELECT FROM public.actividades WHERE id=encuentro.actividad_id) THEN
        RAISE EXCEPTION 'La actividad histórica no quedó intacta';
    END IF;
    RAISE NOTICE 'E-REF03|APROBADA|%|ON DELETE RESTRICT conserva la actividad', codigo;
END;
$test$;
ROLLBACK;
