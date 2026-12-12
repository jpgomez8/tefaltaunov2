# Informe Y01 · SalePichanga · 9 de diciembre de 2026

**Dictamen.** Base técnica de backend verificada localmente. El cierre compartido queda pendiente del repositorio GitHub accesible, la rama develop, el PR y el cotejo con la planificación compartida.

## Entorno y fuentes

- Backend local en `la carpeta local original del backend`, rama `feature/yerko/backend-foundation`. El directorio solicitado no existía. Se creó como repositorio local independiente y se copiaron los artefactos SQL y Docker del proyecto ya ensamblado. Su contenedor existente se reutilizó. GitHub no devolvió un SalePichanga accesible al buscar por nombre. El proyecto Docker local tampoco tenía remoto ni historial compartido.
- Se revisaron los borradores v0.3 del 23 de noviembre de 2026 Diseño técnico y de datos y Requerimientos del piloto, localizados en Descargas, y el contrato PostgreSQL auditado. La planificación compartida y la autoría de los borradores quedan por confirmar con su fuente colaborativa.
- Docker `salepichanga-postgres` saludable, imagen `postgres:18.6`, `127.0.0.1:5436`, volumen `salepichanga_postgres_data`. Base `salepichanga_db` en PostgreSQL 18.6, UTF8 y America/Santiago.
- Node.js 24.22.0 LTS y npm 11.19.1. NestJS 11.2.12, Express 5.3.0, TypeScript 5.9.3, Prisma y adaptador 7.10.1, pg 8.23.1, Config 4.0.4, class-validator 0.14.4, class-transformer 0.5.1 y Swagger 11.4.8. Jest 30.5.2, Supertest 7.3.2, ESLint 10.16.0 y Prettier 3.10.2.

## Resultados

| Control | Evidencia |
| --- | --- |
| npm ci | Instalación limpia y reproducible con package-lock.json. |
| Prisma db pull y generación | 12 modelos obtenidos con conexión de introspección en lectura. Prisma Client 7.10.1 generado localmente. |
| Inventario PostgreSQL | 12 tablas, 139 columnas, 167 restricciones, 12 PK, 22 FK, 47 índices, 24 funciones y 26 triggers de usuario. Se verificó la guarda NOWAIT de C012. |
| Comparación con inventario auditado | Coinciden propietarios y ACL de tabla, nombres de campos, tipos, nulabilidad, defaults, definiciones de índices y triggers. Seis CHECK renderizan el cast por elemento en Docker y el cast del arreglo en el inventario. Se cotejó la misma columna, operador y lista de valores para los seis. Prisma conserva 12 PK y 22 relaciones, incluida la PK compuesta de reconfirmaciones. |
| Typecheck, build, lint y Prettier | Aprobados. |
| Pruebas HTTP y configuración | 9/9. Health 200 y 503 genérico, identificadores de solicitud, CORS, prefijo y Swagger ausente en test. |
| Pruebas reales en Docker | 2/2. Health y consulta parametrizada de cupos para UUID inexistente con resultado null. ACL sin acceso directo a las 12 tablas, lectura rechazada con 42501, única función ejecutable consultar_cupos_publicados(uuid), sin membresía en los dos roles protegidos. |
| Arranque de dist/main.js | Prueba temporal en loopback con respuesta health 200 y documento Swagger que incluye /api/v1/health. |
| Conservación de C012 | SHA-256 de pg_dump en modo schema-only con restrict-key fijo antes y después: `a934cdd6d6f3058795032d3c28a58bcdac404a3b455a8f5e0d84a1724f0e7ed1`. |
| Auditoría npm | 0 alertas con `npm audit --omit=dev`. 18 moderadas en el árbol de desarrollo asociadas a glob transitivo de Jest. Se fijó effect 3.22.6 bajo @prisma/config para resolver las alertas altas del primer lockfile. |

Durante la puesta a punto se corrigieron el tipado del callback CORS y el arnés de pruebas de Nest/Prisma. La ronda final pasó los controles. El servicio de ejecución usó exclusivamente comunidad_deportiva_app. La credencial autorizada de introspección se suministró temporalmente al proceso CLI. Se conservaron esquema, funciones, triggers, ACL y base original.

F-09 sigue abierto por la dependencia de identidad real y pruebas con pool. B-N01 sigue abierto hasta verificar el actor humano con un emisor real. Y01 no habilitó escrituras ni añadió módulos de negocio, autenticación o frontend.

Los contratos y la matriz se mantienen en [y01-arquitectura.md](y01-arquitectura.md) y [y01-trazabilidad.md](y01-trazabilidad.md).

