# Entrega técnica a Jean Paul · SalePichanga

Base de implementación individual: `bacdb5c` en `feature/yerko/registrations-capacity`. La evidencia de H27 se agrega encima de esa base. Repositorio local en `entregas/yerko-salepichanga`. La planificación colaborativa y la asignación detallada de los códigos JP01–JP04 todavía requieren cotejo con Jean Paul. Los paquetes de integración de esta guía siguen el diseño piloto v0.3.

## Stack y estructura

| Componente | Versión |
| --- | --- |
| Node.js / npm | 24.22.0 / 11.19.1 |
| NestJS / Express / TypeScript | 11.2.12 / 5.3.0 / 5.9.3 |
| PostgreSQL / Prisma CLI, Client y adapter-pg / pg | 18.6 / 7.10.1 / 8.23.1 |
| Config / Swagger / class-validator / class-transformer | 4.0.4 / 11.4.8 / 0.14.4 / 0.5.1 |
| Argon2 / Helmet / Throttler / cookie-parser | 0.45.2 / 9.0.0 / 6.8.0 / 1.4.7 |
| Jest / Supertest / ESLint / Prettier | 30.5.2 / 7.3.2 / 10.16.0 / 3.10.2 |

`src/main.ts` arranca Nest con Express. `src/app.module.ts` reúne módulos. `src/config` valida entornos. `src/common` contiene HTTP, SQLSTATE y autorización por recurso. `src/database` contiene PrismaModule y PrismaService. `src/modules` organiza health, auth, sessions, users, encounters (con catálogos) y registrations. `prisma` conserva Database First, `database` las migraciones SQL, reversión y arneses, `test` los casos Jest y `docs` los contratos y evidencias.

## Rutas disponibles

Todas las rutas siguientes llevan el prefijo `/api/v1`. El Swagger de desarrollo se sirve en `/api/v1/docs`. Los errores devuelven estado, código genérico y requestId. El logger omite cuerpo, cabeceras de credenciales y parámetros privados.

| Área | Método y ruta |
| --- | --- |
| Health | GET /health |
| Auth | GET /auth/csrf; POST /auth/registro, /auth/login, /auth/logout |
| Usuarios | GET y PATCH /usuarios/me; GET /usuarios/:id/nombre-publico |
| Catálogos | GET /catalogos/actividades, /catalogos/comunas, /catalogos/lugares |
| Lectura de encuentros | GET /encuentros, /encuentros/:id, /encuentros/mis |
| Organización | POST /encuentros; PATCH /encuentros/:id; POST /encuentros/:id/duplicar, /publicar, /cerrar, /cancelar, /finalizar, /invitacion |
| Postulaciones | GET y POST /encuentros/:id/postulaciones; GET /mis-postulaciones; POST /postulaciones/:id/aceptar, /rechazar, /retirar, /dar-de-baja |

Las listas tienen filtros y paginación de hasta 50 registros. Las tarjetas públicas omiten campos privados. Una invitación devuelve una ruta del detalle y el login acepta ese returnTo. El frontend debe conservar el destino a través del registro. El alta de postulación crea PENDIENTE; repetir una pendiente o confirmada devuelve la fila existente. El historial de asistencia sale como PENDIENTE_INTEGRACION hasta disponer del contrato real. Ver [Y02](y02-integracion.md), [Y03](y03-encuentros.md) y [Y04](y04-postulaciones.md) para DTO, filtros, errores y estados.

## Identidad, cookies y autorización

- Reutilizar AuthModule, SessionsModule, UsersModule, SessionGuard y CurrentProfile. Nest valida Argon2id y emite una sesión aleatoria de 256 bits. PostgreSQL persiste el digest versionado y resuelve identidad, expiración, revocación y cuenta activa. La vigencia absoluta es de 8 horas. La cookie de sesión es HttpOnly, SameSite=Lax, host-only y Path=/api/v1. Secure se configura para HTTPS y es obligatorio en production.
- Solicitar GET /auth/csrf antes de escrituras. Angular usa URLs relativas al mismo origen, cookie XSRF-TOKEN y encabezado X-XSRF-TOKEN. CsrfGuard exige origen exacto, firma, vigencia y vínculo con la sesión. Renovar el token tras login/logout. El proxy queda pendiente de configuración explícita; el backend local ignora X-Forwarded-For.
- RequireResource y ResourceAuthorizationGuard permiten expresar roles relativos con un adaptador que carga hechos reales. SessionGuard va primero. Un UUID o un rol técnico jamás concede identidad. Los comandos verifican en PostgreSQL sesión, actor y autorización sobre el recurso dentro de la misma transacción. Usar roles administrativos reales y probar su ámbito.
- PrismaService usa el pool público, en lectura por defecto. SessionService usa el gateway dedicado para C013–C015. Las consultas usan plantillas parametrizadas Prisma. Las operaciones nuevas deben mantener esa separación y no invocar con postgres desde el backend.

## PostgreSQL, transacciones y auditoría

| Revisión | Contrato |
| --- | --- |
| C012 | Esquema base, restricciones de cupos, orden encuentro–inscripción, NOWAIT y rechazo 0A000 para escrituras críticas bajo REPEATABLE READ. |
| C013 | sp_auth, gateway LOGIN restringido y executor NOLOGIN. Emisión, consulta, actualización y revocación mediante funciones acotadas. |
| C014 | Encapsula catálogo, consultas públicas y ciclo de encuentros. Contexto de auditoría privado vinculado a PID y transacción. |
| C015 | Encapsula altas, estados y listas de postulaciones. Usa C012 para confirmación y baja. Conserva el contexto de auditoría de C014. |

`comunidad_deportiva_app` conserva el acceso público de C014 y la consulta de cupos. `salepichanga_auth_gateway` ejecuta operaciones específicas de sesión y dominio. `salepichanga_auth_executor` es NOLOGIN y tiene permisos por columna para autenticación. `salepichanga_owner` es el ejecutor técnico de los wrappers de dominio. Los pools no tienen acceso general a tablas ni edición de auditoría.

Mantener el orden sesión → cuenta → encuentro → inscripción, hooks C012 y READ COMMITTED para escrituras. La sesión se valida al mutar. El contexto de C014 se elimina al terminar y se revierte con la transacción. El evento conserva usuario de negocio, roles técnicos y entidad. Hacer que las nuevas operaciones escriban el evento una sola vez y omitan credenciales y datos privados. Reintentar de forma acotada una transacción solo cuando corresponda a 40001, 40P01 o 55P03. Para pérdida de respuesta con resultado ambiguo, consultar estado persistido antes de repetir. No editar el historial de auditoría ni inventar actores.

## Instalación, ejecución y pruebas

Desde la raíz usar Node.js 24 y el lockfile:

```powershell
npm ci
npm run prisma:generate
npm run typecheck
npm run build
npm run lint
npm test
pwsh -NoProfile -File database/tests/y02_aislado.ps1 -Y04
```

El arnés crea y retira un PostgreSQL 18.6 desechable con C012–C015. Nunca apuntar los fixtures a un volumen persistente. Para desarrollo usar `.env.backend.example` como referencia. NODE_ENV=development, HOST=127.0.0.1, PORT=3000, CORS_ORIGINS vacío por defecto. DATABASE_RUNTIME_URL identifica el rol público y DATABASE_AUTH_URL el gateway. AUTH_ORIGIN es el origen browser exacto. AUTH_CSRF_KEY se suministra por canal seguro. DATABASE_INTROSPECTION_URL se exporta solo para el proceso CLI autorizado, y no es variable de ejecución. Aprovisionar secretos por separado, fuera de Git. Arrancar con `node --env-file=$config dist/main.js`, donde `$config` apunta a la configuración protegida local del operador.

No ejecutar db push ni Prisma Migrate sobre la base auditada. Verificar huella, respaldo y reversión antes de aplicar SQL nuevo. El [acta C015](y04-despliegue-c015.md) muestra la recuperación ensayada.

## Dependencias propuestas para JP01–JP04

| Paquete de coordinación | Dependencias y criterio |
| --- | --- |
| JP01 · Asistencias e historial | C012–C015, sesiones vigentes y participación válida al inicio, encuentro finalizado, unicidad por inscripción. Conectar el historial resuelto acotado de RF-05 y excluir pendientes y disputas. |
| JP02 · Revisiones y reportes | Reutilizar guardas, propiedad y participación; ejecutar revisión y reporte mediante funciones mínimas. Proteger autores, denunciados y contenido sensible. |
| JP03 · Moderación y auditoría administrativa | Verificar ámbito administrativo por recurso, retener actor y roles técnicos, comprobar cascadas, idempotencia, rollback y acceso denegado a historial crítico. |
| JP04 · Integración y operación | Validar HTTPS/proxy, secretos, CI, despliegue, regresión conjunta e infraestructura según planificación compartida. |

Estas asociaciones son propuestas de transferencia, no una asignación oficial. Confirmar el mapeo de JP01–JP04 y sus límites en la planificación común. Antes de cerrar F-09 o B-N01 aplicar las [comprobaciones exactas](hallazgos-integracion-backend.md) a los paquetes reales. La carga de catálogos necesita fuentes acordadas. El historial de asistencia y reglas de retención, recuperación de contraseña, HTTPS productivo y el frontend siguen pendientes.

## Transferencia Git

Comprobar URL, titular, permisos e historial del repositorio compartido acordado con Jean Paul. Obtener su referencia base antes de enlazar cualquier remoto. Si comparte ancestro, publicar la rama de trabajo con un push normal y abrir PR borrador hacia el destino acordado. Si el historial difiere, conservar ambos y acordar el modo de integración antes de publicar; la rama develop local es provisional. No se constató un remoto compartido. Como alternativa, con destino aprobado, generar un git bundle de feature/yerko/registrations-capacity fuera del repositorio, verificar con git bundle verify y entregar por un canal acordado. No transferir configuración secreta ni respaldos. No fusionar sin revisión.
