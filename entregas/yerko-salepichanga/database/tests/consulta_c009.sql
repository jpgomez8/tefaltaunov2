\set ON_ERROR_STOP on
BEGIN;
SELECT system_identifier = 7715991822231725152 AND current_database() = 'salepichanga_db' AS aislado
FROM pg_control_system() \gset
\if :aislado
\else
DO $$ BEGIN RAISE EXCEPTION 'Destino no aislado'; END $$;
\endif
INSERT INTO public.encuentros(organizador_id, actividad_id, lugar_id, titulo, inicio_en,
    termino_en, cierre_postulaciones_en, max_participantes, vacantes_ofertadas)
SELECT organizador_id, actividad_id, lugar_id, 'Prueba C009', now()+interval '2 days',
    now()+interval '3 days', now()+interval '1 day', 4, 2
FROM public.encuentros ORDER BY id LIMIT 1 RETURNING id, organizador_id \gset
SET LOCAL ROLE comunidad_deportiva_app;
SELECT public.consultar_cupos_publicados(:'id'::uuid) IS NULL AS borrador_oculto \gset
RESET ROLE;
SELECT (public.publicar_encuentro(:'id'::uuid, :'organizador_id'::uuid)).estado;
SET LOCAL ROLE comunidad_deportiva_app;
SELECT public.consultar_cupos_publicados(:'id'::uuid) = 2 AS cupo_visible \gset
\if :borrador_oculto
\else
DO $$ BEGIN RAISE EXCEPTION 'El borrador resulta visible'; END $$;
\endif
\if :cupo_visible
\else
DO $$ BEGIN RAISE EXCEPTION 'Saldo publicado inesperado'; END $$;
\endif
ROLLBACK;
\echo C009|VISIBLE-Y-OCULTO|APROBADA
