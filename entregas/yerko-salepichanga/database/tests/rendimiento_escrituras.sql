\set ON_ERROR_STOP on
BEGIN;
SET LOCAL statement_timeout = '15s';
DO $guard$
BEGIN
    IF current_database() NOT LIKE 'fgh_carga_%'
       OR (SELECT system_identifier FROM pg_control_system()) <> 7715991822231725152 THEN
        RAISE EXCEPTION 'Medición reservada para una base de carga aislada';
    END IF;
END;
$guard$;
SELECT organizador_id,actividad_id,lugar_id FROM public.encuentros ORDER BY id LIMIT 1 \gset
SELECT id AS jugador FROM bench.usuarios WHERE id<>:'organizador_id' ORDER BY fila LIMIT 1 \gset
\timing on
\echo ESCRITURA crear
INSERT INTO public.encuentros(organizador_id,actividad_id,lugar_id,titulo,inicio_en,termino_en,cierre_postulaciones_en,max_participantes,vacantes_ofertadas)
VALUES (:'organizador_id',:'actividad_id',:'lugar_id','Medición reversible',now()+interval '3 days',
    now()+interval '4 days',now()+interval '2 days',4,2) RETURNING id AS encuentro \gset
\echo ESCRITURA publicar
SELECT (public.publicar_encuentro(:'encuentro',:'organizador_id')).estado;
\echo ESCRITURA postular
INSERT INTO public.inscripciones(encuentro_id,usuario_id) VALUES (:'encuentro',:'jugador') RETURNING id AS inscripcion \gset
\echo ESCRITURA confirmar
SELECT (public.confirmar_inscripcion(:'inscripcion',:'organizador_id')).estado;
\echo ESCRITURA reprogramar
SELECT public.reprogramar_encuentro(gen_random_uuid(),:'encuentro',:'organizador_id','Medición',
    now()+interval '4 days',now()+interval '5 days',now()+interval '3 days') AS revision \gset
\echo ESCRITURA reconfirmar
SELECT public.responder_reconfirmacion(:'revision',:'inscripcion',:'jugador',true);
\echo ESCRITURA baja
SELECT (public.dar_baja_inscripcion(:'inscripcion',:'jugador')).estado;
\echo ESCRITURA cierre
SELECT (public.cerrar_convocatoria(:'encuentro',:'organizador_id')).estado;
\echo ESCRITURA cancelar
SELECT (public.cancelar_encuentro(:'encuentro',:'organizador_id','Medición')).estado;
\echo ESCRITURA auditoria
INSERT INTO public.auditoria(entidad,entidad_id,accion) VALUES ('fgh_medicion',:'encuentro','INSERT');
\timing off
INSERT INTO public.encuentros(organizador_id,actividad_id,lugar_id,titulo,inicio_en,termino_en,cierre_postulaciones_en,max_participantes,vacantes_ofertadas)
VALUES (:'organizador_id',:'actividad_id',:'lugar_id','Medición reversible de asistencia',statement_timestamp()+interval '1 second',
    statement_timestamp()+interval '2 seconds',statement_timestamp()+interval '1 second',2,1)
RETURNING id AS segundo, termino_en AS termino \gset
SELECT (public.publicar_encuentro(:'segundo',:'organizador_id')).estado;
INSERT INTO public.inscripciones(encuentro_id,usuario_id) VALUES (:'segundo',:'jugador') RETURNING id AS participante \gset
SELECT (public.confirmar_inscripcion(:'participante',:'organizador_id')).estado;
SELECT pg_sleep(greatest(0,extract(epoch FROM :'termino'::timestamptz-clock_timestamp())+0.03));
SELECT (public.finalizar_encuentro(:'segundo',:'organizador_id')).estado;
\timing on
\echo ESCRITURA asistencia
INSERT INTO public.asistencias(inscripcion_id) VALUES (:'participante');
\timing off
ROLLBACK;
