# Aplicación de C013 en Docker · 9 de diciembre de 2026

C013 se aplicó con autorización al contenedor salepichanga-postgres, volumen salepichanga_postgres_data, puerto 127.0.0.1:5436 y PostgreSQL 18.6. La huella previa correspondía a C012. La instalación y el aprovisionamiento SCRAM del gateway ocurrieron en la misma transacción. El gateway tiene siete funciones autorizadas y el rol de negocio conserva el acceso a consultar_cupos_publicados(uuid). El rol de negocio recibió SQLSTATE 42501 al intentar usar sp_auth.

Usando Prisma y el gateway real se verificaron el registro, el verificador Argon2id, la emisión y validación de sesión, la actualización del perfil y la revocación. Se revirtió la transacción al terminar y se comprobó la ausencia de la cuenta y sesión de prueba. En el proceso compilado temporal se comprobaron health 200, emisión CSRF 200, credenciales inválidas 401 y ausencia de CSRF 403.

En el equipo Windows, la configuración de ejecución está en %LOCALAPPDATA%\SalePichanga\backend-y02.env, fuera de Git y con ACL de archivo protegida. Ejecutar desde la carpeta backend:

```powershell
$config = Join-Path $env:LOCALAPPDATA 'SalePichanga\backend-y02.env'
node --env-file=$config dist/main.js
```

Esto inicia el backend de desarrollo en http://127.0.0.1:3000. Si cambia el puerto, ajustar también AUTH_ORIGIN. F-09 y B-N01 siguen abiertos para los flujos de negocio. HTTPS de despliegue y el PR siguen pendientes.
