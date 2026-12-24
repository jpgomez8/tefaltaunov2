# Entrega de Yerko Andrés · SalePichanga

Esta entrega reúne PostgreSQL, Docker, el backend NestJS y las evidencias de Y01–Y04. La base técnica local proviene del commit `3e078eb` de SalePichanga. Esta carpeta usa su propio proyecto Docker, su propio volumen y un puerto distinto de Falta Uno. Los 12 modelos públicos de SalePichanga y el esquema del monorepo requieren una decisión de integración de Jean Paul antes de conectar Angular a esta API.

## Levantar una copia limpia en Windows

Desde `entregas/yerko-salepichanga`, con Node.js 24, PowerShell 7 y Docker Desktop en modo Linux:

1. Copiar `.env.example` a `.env`. Configurar tres contraseñas distintas. Para facilitar el uso en URL, se pueden generar con `[Convert]::ToHexString([Security.Cryptography.RandomNumberGenerator]::GetBytes(32))` por separado. El puerto PostgreSQL predeterminado es 55436 y solo se publica en loopback.
2. Ejecutar `docker compose up -d --wait`. En un volumen nuevo PostgreSQL 18.6 instala la base C012, aplica C013, C014 y C015 en orden y aprovisiona los roles. Los catálogos quedan vacíos hasta acordar los datos reales.
3. Copiar `.env.backend.example` a `.env.backend.local`. Completar `DATABASE_RUNTIME_URL` con una URL PostgreSQL para `comunidad_deportiva_app` y `DATABASE_AUTH_URL` para `salepichanga_auth_gateway`, ambas para `127.0.0.1:55436/salepichanga_db`. Usar las contraseñas correspondientes del paso 1, codificadas para URL si procede. Configurar `AUTH_ORIGIN=http://127.0.0.1:4200` y una clave hexadecimal independiente de 32 bytes en `AUTH_CSRF_KEY`.
4. Ejecutar `npm ci`, `npm run prisma:generate`, `npm run build` y `npm start`. Verificar `GET http://127.0.0.1:3000/api/v1/health`. Swagger de desarrollo está en `/api/v1/docs`.
5. Ejecutar `npm test` para pruebas unitarias. El arnés `pwsh -NoProfile -File database/tests/y02_aislado.ps1 -Y04` crea su propio PostgreSQL desechable y verifica migraciones y E2E. Para detener la copia de desarrollo ejecutar `docker compose stop`.

Con un volumen ya inicializado, el entrypoint omite los scripts. Un cambio en `.env` requiere rotación explícita para cambiar una contraseña de PostgreSQL. Para recuperar C014 o revertir C015, usar los procedimientos del acta y los SQL de reversión. Conservar los respaldos operativos fuera de Git.

## Entregado

- Y01. Arquitectura NestJS, Prisma Database First, Swagger y health.
- Y02. Registro, login, logout, sesiones, perfiles, cookies, CSRF y seguridad HTTP. C013.
- Y03. Catálogos, ciclo de encuentros, listado, filtros, invitaciones y auditoría de organizador. C014.
- Y04. Postulaciones, cupos, idempotencia, concurrencia y auditoría. C015 y respaldo anterior restaurado en aislamiento.
- H27. Cierre individual con 29 rutas y 47 casos de prueba aprobados en la ronda consolidada. Consultar cobertura, limitaciones y evidencias en el [dictamen](docs/cierre-individual-yerko.md).

## Qué debe hacer Jean Paul

1. **Definir la integración con Falta Uno.** Comparar la API de Angular y el esquema de su monorepo con los contratos de esta entrega. Acordar el esquema y la estrategia de migración. Revisar nombres, rutas, roles, modelo de sesión y diferencias de Prisma antes de mover código o datos. Ensayar la compatibilidad en un volumen independiente.
2. **Completar las asistencias y el historial resuelto.** Validar encuentro finalizado, inscripción confirmada vigente al inicio y unicidad por inscripción. Integrar el historial en la consulta de postulantes. Separar un perfil sin asistencias resueltas de un historial que todavía no está integrado.
3. **Completar revisiones, reportes, moderación y auditoría administrativa.** Reutilizar la sesión y CSRF existentes, validar la autorización relativa al recurso y limitar los datos que cada rol puede ver. Verificar F-09 y B-N01 con dos actores, reutilización de conexión, rollback, cascadas y ACL. Aplicar la [lista de comprobaciones](docs/hallazgos-integracion-backend.md).
4. **Acordar y cargar los catálogos reales.** Confirmar futbolito, comunas del piloto y recintos con fuentes verificables. Verificar la carga en aislamiento antes de usar un volumen compartido. Los fixtures de prueba son sintéticos.
5. **Integrar el frontend y preparar operación.** Conectar los flujos acordados de autenticación, encuentros y postulaciones. Mantener invitaciones y estado de navegación, validar HTTPS y proxy y acordar recuperación de cuenta, retención y CI. La planificación compartida decide la asignación definitiva de JP01–JP04.

Consultar la [transferencia técnica](docs/entrega-tecnica-jean-paul.md), la [matriz del piloto](docs/y04-postulaciones.md) y el [inventario de pruebas](docs/inventario-pruebas-backend.md). Las actas describen verificaciones en la máquina de origen. Este repositorio no contiene los volúmenes, los respaldos operativos ni sus credenciales.

## Continuación JP01

La continuación de desarrollo agrega asistencias e historial de compromiso mediante C016. Ver [contratos y verificación](docs/jp01-asistencias-historial.md). Los volúmenes C015 existentes requieren aplicación explícita de C016 con respaldo previo.

## Continuación JP02

Reportes de incidentes del organizador y réplica del jugador mediante C017. Ver [contratos JP02 y conexión Angular](docs/jp02-incidentes.md). La vista local usa el proxy /api hacia 127.0.0.1:3000. Las bases existentes requieren respaldo y aplicación explícita de C017.
