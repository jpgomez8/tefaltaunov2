\set ON_ERROR_STOP on
\getenv app_password SALEPICHANGA_APP_PASSWORD
SET password_encryption = 'scram-sha-256';
ALTER ROLE comunidad_deportiva_app PASSWORD :'app_password';
\unset app_password
