\set ON_ERROR_STOP on
BEGIN;
SET LOCAL statement_timeout = '90s';
DO $guard$
BEGIN
    IF current_database() NOT LIKE 'fgh_carga_%'
       OR (SELECT system_identifier FROM pg_control_system()) <> 7715991822231725152 THEN
        RAISE EXCEPTION 'Carga reservada para una base desechable del clúster aislado';
    END IF;
END;
$guard$;
CREATE SCHEMA bench;
CREATE TABLE bench.usuarios (fila integer PRIMARY KEY, id uuid NOT NULL);
CREATE TABLE bench.encuentros (fila integer PRIMARY KEY, id uuid NOT NULL);
INSERT INTO bench.usuarios SELECT i, gen_random_uuid() FROM generate_series(1,:volumen) i;
INSERT INTO public.usuarios (id,nombres,apellidos,nombre_publico,email,password_hash)
SELECT id,'Carga','Sintética','Usuario '||fila,'fgh-'||fila||'@example.invalid','sintetico-'||fila
FROM bench.usuarios;
INSERT INTO bench.encuentros SELECT i,gen_random_uuid() FROM generate_series(1,:volumen / 40) i;
INSERT INTO public.encuentros(id,organizador_id,actividad_id,lugar_id,titulo,inicio_en,termino_en,
    cierre_postulaciones_en,max_participantes,vacantes_ofertadas)
SELECT b.id,u.id,referencia.actividad_id,referencia.lugar_id,'Carga FGH '||b.fila,
    now()+make_interval(days=>2+b.fila%12),now()+make_interval(days=>2+b.fila%12,hours=>1),
    now()+make_interval(days=>1+b.fila%12),18,12
FROM bench.encuentros b JOIN bench.usuarios u USING (fila)
CROSS JOIN LATERAL (SELECT actividad_id,lugar_id FROM public.encuentros ORDER BY id LIMIT 1) referencia;
UPDATE public.encuentros e SET estado='PUBLICADO'
FROM bench.encuentros b WHERE e.id=b.id AND b.fila%5<>0;
INSERT INTO public.inscripciones(encuentro_id,usuario_id)
SELECT b.id,u.id FROM bench.encuentros b
CROSS JOIN generate_series(1,10) AS posicion
JOIN bench.usuarios u ON u.fila=b.fila*20+posicion
WHERE b.fila%5<>0;
CREATE TABLE bench.inscripciones AS
SELECT e.fila, i.id, i.usuario_id, row_number() OVER (PARTITION BY e.fila ORDER BY i.id) AS posicion
FROM bench.encuentros e JOIN public.inscripciones i ON e.id=i.encuentro_id;
SELECT count(public.confirmar_inscripcion(i.id,u.id))
FROM bench.inscripciones i JOIN bench.usuarios u USING(fila) WHERE i.posicion=1;
SELECT count(public.reprogramar_encuentro(gen_random_uuid(), e.id,e.organizador_id,'Ensayo sintético',
  e.inicio_en+interval '1 hour',e.termino_en+interval '1 hour',e.cierre_postulaciones_en+interval '1 hour'))
FROM public.encuentros e JOIN bench.encuentros b ON b.id=e.id WHERE b.fila%8=0 AND e.estado='PUBLICADO';
INSERT INTO public.sesiones(usuario_id,token_hash,expira_en)
SELECT id,'fgh-token-'||fila, now()+interval '1 day' FROM bench.usuarios WHERE fila%4=0;
INSERT INTO public.reportes(encuentro_id,denunciante_id,categoria,descripcion)
SELECT b.id,u.id,'OTRO','Reporte sintético' FROM bench.encuentros b
JOIN bench.usuarios u ON u.fila=b.fila+1 WHERE b.fila%4=0;
-- Un encuentro breve permite medir asistencia sin introducir fechas imposibles.
INSERT INTO public.encuentros (organizador_id,actividad_id,lugar_id,titulo,inicio_en,termino_en,
    cierre_postulaciones_en,max_participantes,vacantes_ofertadas)
SELECT organizador_id,actividad_id,lugar_id,'FGH asistencia sintética', statement_timestamp()+interval '1 second',
    statement_timestamp()+interval '2 seconds',statement_timestamp()+interval '1 second',2,1
FROM public.encuentros ORDER BY id LIMIT 1 RETURNING id,organizador_id,termino_en \gset
SELECT (public.publicar_encuentro(:'id', :'organizador_id')).estado;
INSERT INTO public.inscripciones(encuentro_id,usuario_id)
SELECT :'id',id FROM bench.usuarios WHERE id<>:'organizador_id' LIMIT 1 RETURNING id AS inscrito \gset
SELECT (public.confirmar_inscripcion(:'inscrito', :'organizador_id')).estado;
SELECT pg_sleep(greatest(0,extract(epoch FROM :'termino_en'::timestamptz-clock_timestamp())+0.03));
SELECT (public.finalizar_encuentro(:'id', :'organizador_id')).estado;
INSERT INTO public.asistencias(inscripcion_id) VALUES (:'inscrito');
COMMIT;
ANALYZE;
