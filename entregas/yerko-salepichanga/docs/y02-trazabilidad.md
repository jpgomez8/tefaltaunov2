# Matriz Y02 · RF-01

| Actividad | Evidencia y estado |
| --- | --- |
| D01 | Base Git Y01 e943a6a conservada. C012 persistente sin sp_auth. Validado. |
| D02 | Diseño de sesiones persistentes y CSRF en y02-diseno.md. Validado. |
| D03 | AuthModule, SessionsModule y UsersModule sobre NestJS. Implementado. |
| D04 | Registro, Argon2id, rechazo de propiedades internas y unicidad concurrente. Validado en aislado. |
| D05 | Login, respuesta genérica, rotación y limitación por IP. Validado en aislado. |
| D06 | Persistencia de hash, expiración, revocación y cuenta inactiva. Validado en aislado. |
| D07 | HttpOnly, SameSite y Path verificados en HTTP local. Secure verificado en configuración, pendiente HTTPS de despliegue. |
| D08 | Origen, vigencia y firma CSRF vinculada a la sesión. Validado en aislado. |
| D09 | Perfil propio, edición limitada y nombre público. Validado en aislado. Cambio de contraseña y retención pendientes de definición. |
| D10 | Siete rutas y modelos Swagger. Implementado. Angular queda para su etapa. |
| E01 | Guard, decorador y política por recurso. Política validada con hechos de prueba. Integración con comandos de dominio pendiente. |
| E02 | Identidad derivada de sesión y rechazo de UUID o digest como credencial. Validado para autenticación. F-09 sigue abierto para negocio. |
| E03 | Auditoría transaccional de alta, login, rotación, perfil y logout. B-N01 sigue abierto para operaciones de negocio y coordinación de AuditModule. |
| E04 | Prisma con pool de tamaño uno reutilizó el mismo PID para dos cuentas tras rollback y commit. Validado. |
| E05 | C013 y reversión. Base aislada aplicada, revertida y reaplicada. Pendiente aprobación antes de aplicación persistente. |
| E06 | Helmet, límite de cuerpo, rate limiting, denegación de campos y errores genéricos. Proxy y HTTPS de despliegue pendientes. |
| E07 | Retorno interno restringido a detalle de encuentro. Validado. |
| E08 | Pruebas unitarias y cobertura medidas. |
| E09 | Ocho casos integrados y bloques adicionales en el arnés SQL. Pruebas de dominio pendientes de sus módulos. |
| E10 | Regresión técnica Y01, documentación y contrato. Coordinación y PR pendientes de referencia remota. |

RF-01 queda verificado para los flujos de autenticación en PostgreSQL aislado. El entorno persistente sigue en C012 y la activación requiere aprobación de C013. Las escrituras de encuentros y demás dominios conservan sus restricciones.
