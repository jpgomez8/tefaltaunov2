# Informe Y02 · SalePichanga

## Git y entorno

Ruta: `entregas/yerko-salepichanga`. Se conservó `feature/yerko/backend-foundation` en `e943a6a`. `main` y `develop` local provisional parten del mismo commit. Y02 quedó en `feature/yerko/auth-security`. GitHub CLI no está instalado o disponible en esta máquina. El conector no devolvió repositorios SalePichanga accesibles. Git local carece de remoto. No hubo push ni PR.

Se mantuvo NestJS 11.2.12, TypeScript 5.9.3, Prisma 7.10.1 y Node.js 24.22.0. Se añadieron @nestjs/throttler 6.8.0, argon2 0.45.2, cookie-parser 1.4.7, helmet 9.0.0 y @types/cookie-parser 1.4.10. El lockfile incluye la resolución exacta.

Docker persistente conserva PostgreSQL 18.6, salepichanga_db y C012 en 127.0.0.1:5436. Se verificó la ausencia de sp_auth, la guarda NOWAIT y la huella de esquema de Y01: a934cdd6d6f3058795032d3c28a58bcdac404a3b455a8f5e0d84a1724f0e7ed1. Se ensayó C013 en un clúster PostgreSQL 18.6 desechable con tmpfs, etiqueta específica y puerto loopback asignado dinámicamente.

## Cambios

- AuthModule, UsersModule, SessionsModule, DTO de registro, login y perfil, servicios, cookies, guards, decoradores y política relativa a recursos. Se incorporaron al AppModule, la validación de entorno y la configuración HTTP de Y01.
- Siete endpoints descritos en [y02-integracion.md](y02-integracion.md). Swagger describe las rutas y la cookie. Se conserva una sola ruta de perfil propio.
- C013 y su reversión en database/migrations y database/rollback. El gateway de autenticación separado tiene EXECUTE sobre siete operaciones limitadas. El ejecutor NOLOGIN tiene acceso por columnas. El rol de negocio de C012 mantiene su superficie autorizada. Se incluyeron arnés y pruebas en database/tests y test.
- No se copiaron verificadores o contraseñas existentes al clúster aislado. Se usaron usuarios sintéticos creados por los flujos HTTP. Los verificadores anteriores a Y02 requieren un plan explícito si usan un formato que el login no admite.

## Evidencia

| Comprobación | Resultado |
| --- | --- |
| Prisma generate, typecheck, build, lint y formato | Aprobados. |
| Casos únicos Jest | 28 aprobados en la ronda final. 20 de pruebas unitarias/HTTP con dependencias simuladas y 8 integrados contra PostgreSQL. Los casos de Y01 incluidos en estos totales se ejecutaron como regresión. |
| Swagger compilado | Siete operaciones Y02, esquema de cookie y contraseña writeOnly comprobados. |
| Auditoría SQL aparte | Aprobada. Actor anónimo en alta, actor correcto en operaciones autenticadas, roles técnicos registrados, reversión de la edición sin evento adicional, sesión expirada, cuenta inactiva y guarda C012 con SQLSTATE 0A000. |
| Aislamiento Prisma | Mismo PID PostgreSQL en pool de tamaño uno para actores diferentes. Tras rollback se conservó el perfil original. Tras commit e intentos con UUID o digest, no se reutilizó identidad. |
| Permisos | El rol de negocio conserva C009 y no tiene USAGE en sp_auth. El gateway no puede leer directamente usuarios, sesiones o auditoria. PostgreSQL devolvió SQLSTATE 42501 en las tres lecturas. |
| Aplicación y reversión | C012 inicial y revertida SHA-256 `ACC6B263671FE66CB8CA230A89F38FCD7D17E16B9E9929DBAE64EFEF076CB844`. |
| Reaplicación | C013 aplicada y reaplicada SHA-256 `67443E49331AB38D8FD79AED6D654D84E939B3FA1679C1C22F113B5A4D7AEA7A`. La huella de datos de prueba coincidió después de revertir y reaplicar. |
| Cobertura unitaria | 48,01% sentencias, 51,86% ramas, 37,09% funciones, 49,28% líneas. Todo src, excluido Prisma generado. La cifra no agrega cobertura E2E. |

Al comienzo hubo errores de tipado en decoradores y en opciones Argon2id. La primera validación integrada detectó HTTP 500 en el segundo registro concurrente. La edición de C013 tradujo el conflicto de unicidad a 409 y pasaron los reensayos. Los 20 checks planificados se detallan en [la matriz](y02-trazabilidad.md). Son diferentes de los 28 casos únicos Jest y las comprobaciones de SQL y huellas.

## Dictamen

Flujos de autenticación, sesión y perfil verificados en PostgreSQL aislado. **F-09 y B-N01 siguen abiertos para las escrituras y la auditoría de negocio.** RF-01 se comprobó en el alcance aislado. La habilitación persistente de C013 y el aprovisionamiento del gateway requieren una aprobación consolidada. HTTPS productivo, política de cambio de contraseña y retención, y coordinación de atribución con Jean Paul quedan pendientes. PR bloqueado por falta de un remoto compartido verificado.
