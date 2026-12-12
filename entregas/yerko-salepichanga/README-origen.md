# SalePichanga

Entorno local de PostgreSQL 18.6, candidata v1.0.0-rc.1, esquema auditado C012.

## Docker

- Iniciar: docker compose up -d --wait
- Consultar el estado: docker compose ps
- Detener: docker compose stop
- Reiniciar: docker compose restart postgres

La conexión se publica solo en 127.0.0.1. La base es salepichanga_db. Usa POSTGRES_PORT de .env (5436 por defecto). Las credenciales locales se guardan en .env y las variables están documentadas en .env.example. El rol administrativo es postgres y el rol de consulta es comunidad_deportiva_app.

La imagen PostgreSQL 18 usa el volumen salepichanga_postgres_data en /var/lib/postgresql. Los roles y el esquema consolidado se aplican únicamente al inicializar un volumen vacío. El esquema limpio mantiene sus tablas sin datos históricos. Reiniciar conserva el volumen.

database/ contiene la candidata verificada. En el manifiesto auditado, la entrada README.md corresponde a database/releases/README-auditado.md. docker/ contiene el arranque de PostgreSQL.
