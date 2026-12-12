\set fila random(1, :filas)
SELECT public.obtener_cupos_efectivos(id) FROM bench.encuentros WHERE fila=:fila;
