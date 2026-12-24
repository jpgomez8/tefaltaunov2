#!/bin/sh
set -eu
psql -X --set ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname "$POSTGRES_DB" \
  --file /workspace/migrations/C013_autenticacion_sesiones.sql \
  --file /workspace/migrations/C014_catalogos_encuentros.sql \
  --file /workspace/migrations/C015_postulaciones.sql \
+  --file /workspace/migrations/C016_asistencias_historial.sql \
  --file /workspace/migrations/C017_incidentes_replicas.sql
psql -X --set ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname "$POSTGRES_DB" <<'SQL'
\getenv gateway_password SALEPICHANGA_AUTH_PASSWORD
SET password_encryption = 'scram-sha-256';
ALTER ROLE salepichanga_auth_gateway PASSWORD :'gateway_password';
SQL
