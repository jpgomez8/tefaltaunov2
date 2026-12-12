\set ON_ERROR_STOP on
-- C-001 / F-05: cancelar_inscripciones_encuentro() y su dependencia
-- trg_inscripciones_actualizado. Conserva el valor generado por ese trigger.
-- Borrador para el clúster aislado de la Etapa A. Reversión de C-001.
BEGIN;
SET LOCAL search_path = pg_catalog;
SET LOCAL lock_timeout = '3s';
SET LOCAL statement_timeout = '15s';

DO $migration$
DECLARE
    definition text;
    changed text;
    original_fragment constant text :=
        'motivo_cancelacion = ''Encuentro cancelado'',' || chr(10) || '            actualizado_en = NOW()';
    revised_fragment constant text := 'motivo_cancelacion = ''Encuentro cancelado''';
BEGIN
    IF current_database() <> 'salepichanga_db'
       OR current_setting('server_version_num')::integer / 10000 <> 18
       OR (SELECT system_identifier FROM pg_control_system()) <> 7715991822231725152 THEN
        RAISE EXCEPTION 'Se requiere el clúster aislado de la Etapa A';
    END IF;

    LOCK TABLE public.encuentros, public.inscripciones IN SHARE ROW EXCLUSIVE MODE;

    IF NOT EXISTS (
        SELECT FROM pg_trigger
        WHERE tgrelid = 'public.inscripciones'::regclass
          AND tgname = 'trg_inscripciones_actualizado'
          AND tgfoid = 'public.actualizar_fecha_modificacion()'::regprocedure
          AND tgenabled = 'O'
          AND tgtype = 19
    ) OR position('NEW.actualizado_en := NOW()' IN
        pg_get_functiondef('public.actualizar_fecha_modificacion()'::regprocedure)) = 0 THEN
        RAISE EXCEPTION 'No se cumple el contrato del trigger de actualización';
    END IF;

    definition := pg_get_functiondef('public.cancelar_inscripciones_encuentro()'::regprocedure);
    changed := replace(definition, revised_fragment, original_fragment);
    IF changed = definition OR md5(changed) <> '7a075dce08bc9933c02e67b26f9a59df' OR position(original_fragment IN definition) > 0 THEN
        RAISE EXCEPTION 'La función no coincide con la versión esperada';
    END IF;

    EXECUTE changed;

    IF pg_get_functiondef('public.cancelar_inscripciones_encuentro()'::regprocedure) <> changed THEN
        RAISE EXCEPTION 'La definición resultante difiere de la esperada';
    END IF;
END;
$migration$;

COMMIT;
