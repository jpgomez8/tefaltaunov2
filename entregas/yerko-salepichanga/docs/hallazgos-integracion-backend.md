# Hallazgos abiertos de integración · H27

| ID | Definición del registro PostgreSQL | Evidencia individual | Estado global |
| --- | --- | --- | --- |
| F-09 | UUID declarado y conexión técnica no autentican al actor. | C013 resuelve sesión opaca, estado activo, expiración y revocación. C014 y C015 verifican el propietario o participante dentro de la misma transacción. SQL y E2E rechazaron actor ajeno, credencial inválida y accesos directos. Las pruebas con el mismo PID comprobaron aislamiento después de commit, rollback y error. | Abierto hasta cubrir los dominios restantes. |
| B-N01 | C010 registra conexión y ejecución técnicas. Conserva 20 entradas históricas con actor desconocido y requiere verificar el actor humano con autenticación real. | C013 registró alta sin identidad previa y actor en acciones autenticadas. C014 atribuye las transiciones y sus cascadas mediante el contexto privado. C015 verificó actor, roles técnicos e idempotencia para altas y resoluciones; H26 verificó siete eventos antes de revertir. | Abierto hasta comprobar atribución en las operaciones restantes. |

Fuente de definiciones: database/docs/hallazgos_etapas_d_e.csv y contrato de integración PostgreSQL. Las 20 entradas históricas describen la evidencia C010 de origen. No se asume su presencia en el Docker local ni se les asigna un actor retroactivo.

## Comprobaciones que debe ejecutar Jean Paul

1. Para cada escritura de asistencia, revisión, resolución de disputa, reporte y moderación, comprobar sesión válida y denegaciones con sesión inexistente, expirada, revocada, usuario inactivo, token alterado, UUID declarado y rol aplicativo directo. Comprobar CSRF sin token, de otro contexto y con origen ajeno.
2. Verificar propiedad, participación vigente y alcance de moderación para cada recurso. Usar dos cuentas y dos encuentros. Probar acceso ajeno, estados terminales y roles del catálogo USUARIO, MODERADOR y ADMIN sin aceptar la autoridad desde DTO.
3. Repetir las operaciones alternando dos actores con el mismo PID PostgreSQL. Medir después de commit, rollback y error. Probar de forma concurrente con conexiones físicas independientes y confirmar ausencia de identidad residual y efectos dobles.
4. Consultar la auditoría en el aislado y cotejar usuario de negocio, entidad, acción, rol de conexión y rol de ejecución para cada transición y cascada. Verificar que un rollback no deja eventos, que las repeticiones idempotentes no duplican efectos y que auditoría histórica o administrativa se conserva.
5. Verificar ACL positivas y negativas. Los pools no deben editar/borrar auditoría ni leer perfiles, credenciales o notas fuera de sus contratos. El historial público solo resume asistencias resueltas autorizadas y excluye pendientes y disputas.
6. Validar HTTPS, Secure, origen real, proxy y límites de despliegue en una etapa separada. La evidencia local solo valida configuración y comportamiento en loopback.

Dependencias abiertas adicionales: repositorio compartido y PR, dataset real de catálogos, política de correo/contraseña/retención, cobertura de ramas y funciones, HTTPS productivo y contrato de historial resuelto. Ninguna equivale a un hallazgo crítico demostrado nuevo en H27.
