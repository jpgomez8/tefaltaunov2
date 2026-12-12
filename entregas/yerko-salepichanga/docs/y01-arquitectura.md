# SalePichanga Y01

## Desarrollo local

Requisitos verificados en el informe Y01. Ejecutar `npm ci` y `npm run prisma:generate` desde la raíz. Mantener en ejecución el PostgreSQL C012 de `Documents/GitHub/SalePichanga` y configurar el backend con `.env.backend` o las variables de proceso. Usar `.env.backend.example` como plantilla. El secreto del rol aplicativo vive fuera de Git. `npm run start:dev` compila y arranca el servidor local. Después de cambios en TypeScript, ejecutar de nuevo la compilación. `npm start` ejecuta el artefacto compilado.

| Variable | Uso |
| --- | --- |
| NODE_ENV | development, test o production. Swagger solo en development en /api/v1/docs. |
| HOST, PORT | Por defecto 127.0.0.1 y 3000. |
| CORS_ORIGINS | Lista separada por comas de orígenes exactos y sin barra final. HTTPS en producción. Vacía por defecto. |
| DATABASE_RUNTIME_URL | URL PostgreSQL para comunidad_deportiva_app y salepichanga_db. Usar el puerto del contenedor y codificar los caracteres especiales de la credencial. |
| DATABASE_INTROSPECTION_URL | Solo para el proceso de Prisma CLI. Usar una credencial autorizada y conexión en lectura. |

## Contratos para módulos

- `src/config` valida al arrancar. `src/common` aplica el prefijo /api/v1, CORS, validación, errores y registro. `src/database` controla acceso y cierre del pool.
- Crear cada módulo futuro dentro de `src/modules/<dominio>`. Declarar controlador, servicios y DTOs explícitos. Registrar el módulo en AppModule. Usar class-validator en los DTOs y declarar los contratos Swagger.
- La validación global transforma DTOs, acepta únicamente propiedades declaradas y rechaza propiedades ajenas. Los errores llevan statusCode, code y requestId. El servidor genera x-request-id y lo devuelve en la cabecera. El logger JSON registra método, estado, duración e identificador. Excluir cuerpos, cabeceras, secretos, URLs y detalles de PostgreSQL.
- El servicio de base encapsula Prisma Client. Las consultas usan plantillas parametrizadas de Prisma. `consultarCuposPublicados` devuelve entero o null, según el contrato C012. La existencia de un modelo Prisma describe el esquema. Los permisos se verifican en PostgreSQL.
- Todas las conexiones del backend usan el rol aplicativo con transacciones en lectura por defecto. Cada consulta de Y01 es una sola sentencia. Para futuras operaciones que requieran una transacción, conservar una conexión y una transacción por operación, aplicar READ COMMITTED y mantener el orden encuentro antes de inscripción. Aplicar idempotencia y reintentos según los SQLSTATE del contrato auditado. La autenticación y las escrituras requieren las verificaciones de F-09 y B-N01.
- `GET /api/v1/health` ejecuta SELECT 1. Devuelve 200 con `{"status":"ok"}` o 503 genérico. El cierre de Nest desconecta Prisma.
- `npm test` ejecuta pruebas de configuración y HTTP con el servicio de base simulado. Con NODE_ENV=test y DATABASE_RUNTIME_URL suministradas al proceso, `npm run test:integration` verifica el health y los permisos reales exclusivamente con consultas de lectura. Usar un clúster aislado para pruebas futuras que escriban datos.

## Database First

Suministrar DATABASE_INTROSPECTION_URL únicamente al proceso que ejecuta `npm run prisma:pull`. Revisar el diff de `prisma/schema.prisma` y regenerar con `npm run prisma:generate`. Las migraciones SQL auditadas conservan la autoridad sobre DDL y ACL. Excluir de este flujo db push, migrate reset y migrate dev contra C012.

El schema introspectado conserva UUID, tipos nativos, nulabilidad, valores por defecto, PK, FK y relaciones. Incluye la PK compuesta de reconfirmaciones, las claves únicas compuestas y varios índices parciales como predicados raw. PostgreSQL conserva además 26 CHECK de negocio detectados por la introspección, restricciones NOT NULL, funciones, triggers, ACL y detalles de índices como expresiones que el cliente no modela completamente. Consultar el DDL de `database/schema/esquema_c012.sql` y `database/docs/contrato_integracion_postgresql.json` para la semántica completa.

## Referencias del piloto

Se revisaron Diseño técnico y de datos y Requerimientos del piloto, v0.3 del 23 de noviembre de 2026, encontrados en Descargas. Ambos figuran como borrador. La matriz Y01 conserva su alcance y el contrato PostgreSQL. La planificación compartida y la referencia Git de Jean Paul requieren una fuente accesible para cotejo.

