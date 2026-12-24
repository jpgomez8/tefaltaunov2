# JP02 incidentes y réplica

El organizador registra un incidente asociado a un jugador presente de un partido finalizado. La consulta de postulantes integra el recuento incidentes_reportados y el historial de relatos. El propio jugador puede consultar sus incidentes.

## Acceso y contratos

Todas las rutas llevan /api/v1. Las escrituras usan sesión, origen autorizado y X-XSRF-TOKEN.

| Método y ruta | Acción |
|---|---|
| POST /encuentros/:id/reportes | Organizador envía jugador_id, categoria y descripcion. Solo participantes con asistencia PRESENTE, partido finalizado y término alcanzado. |
| GET /encuentros/:id/reportes | Organizador consulta sus reportes en el partido, con offset y máximo de 50. |
| POST /reportes/:id/replica | Jugador denunciado envía descripcion una sola vez. |
| GET /mis-incidentes | Historial propio con réplica y puede_replicar, paginado. |
| GET /postulaciones/:id/incidentes | Historial del postulante, visible solo al organizador del encuentro de esa postulación. |

Las categorías reutilizan el catálogo SQL existente. AGRESION_FISICA representa violencia física y rechaza réplicas. AGRESION_VERBAL y las demás categorías permiten una réplica. Mostrar estas etiquetas como incidentes reportados por el organizador. No se calculan puntajes ni sanciones.

La descripción y réplica admiten de 1 a 2000 caracteres tras quitar espacios externos. Repetir la misma creación o réplica conserva el registro existente. Una segunda réplica distinta devuelve conflicto. La réplica no aumenta el recuento.

## Base y pruebas

C017 agrega replica y replicada_en, funciones SECURITY DEFINER acotadas y atribución técnica de auditoría para reportes. La aplicación no recibe acceso directo a reportes. El bloqueo de encuentro serializa creaciones repetidas. El de reporte protege la réplica única.

Ejecutar pwsh -NoProfile -File database/tests/y02_aislado.ps1 -JP02. El arnés incluye C012–C017, pruebas anteriores y escenarios HTTP de creación, duplicación, réplica, violencia, autorización, CSRF, privacidad y auditoría. Los fixtures son sintéticos en PostgreSQL desechable.

La reversión de C017 se bloquea si existen réplicas para impedir perderlas. Las bases existentes requieren respaldo y aplicación explícita de C017. Las nuevas bases Compose la incluyen en la inicialización.

## Conexión Angular

El frontend usa /api/v1 por un proxy local a 127.0.0.1:3000. Configurar AUTH_ORIGIN=http://127.0.0.1:4200 en el backend de desarrollo. Obtener /auth/csrf antes de escrituras y usar el mecanismo XSRF de HttpClient. Consultar sesión en /usuarios/me.

El registro envía nombres, apellidos, nombre_publico, email y password. Tras login se consulta el perfil. La ausencia de sesión produce 401 y la vista lleva a iniciar sesión.

Las pantallas de incidentes, postulantes y asistencias se implementarán en la fase de interfaz.
