# Y03 · Catálogos y encuentros

Base local: `f5c3158`, rama `feature/yerko/catalogos-encuentros`. C014 requiere C012 y C013. RF-02, RF-03, RF-06 (organizador), RF-09 (mis encuentros), RF-10, RF-12 (duplicación) y RF-15 (enlace) se cubren en el backend. Los flujos de postulación, confirmación, reprogramación y asistencia pertenecen a sus etapas.

## Contrato HTTP

| Método y ruta bajo /api/v1 | Contrato |
| --- | --- |
| GET /catalogos/actividades, /catalogos/comunas, /catalogos/lugares | Catálogos activos. Lugares acepta comuna. |
| GET /encuentros | Convocatorias públicas abiertas con cupos, ordenadas por inicio e ID. Filtros comuna, actividad, desde inclusivo y hasta exclusivo. |
| GET /encuentros/:id | Tarjeta pública de un encuentro que llegó a publicarse. Informa ABIERTA, COMPLETA, CERRADA, FINALIZADO o CANCELADO. |
| GET /encuentros/mis | Lista privada de encuentros propios, requiere sesión. |
| POST /encuentros | Crea un borrador. Fecha de cierre por defecto igual al inicio. |
| PATCH /encuentros/:id | Edita el borrador. Después de publicar permite los campos ordinarios bajo las restricciones de C012. Cambiar actividad, lugar u horario de un publicado queda fuera de este flujo. |
| POST /encuentros/:id/publicar, /cerrar, /cancelar, /finalizar | Transiciones del organizador, delegadas a las funciones existentes. Cancelar requiere motivo. |
| POST /encuentros/:id/invitacion | Devuelve la ruta relativa /encuentros/:id para compartir. |
| POST /encuentros/:id/duplicar | Crea otro borrador con fechas nuevas. Copia actividad, lugar, título, cupos y aporte. Las notas e instrucciones empiezan vacías. |

Las colecciones devuelven hasta 50 entradas por página y aceptan offset. Usar fechas ISO con zona explícita. Las escrituras requieren cookie de sesión, X-XSRF-TOKEN y Origin de Y02. El enlace y el listado abren el mismo recurso público. Si el visitante se autentica, el frontend puede enviar esa ruta como returnTo al login de Y02. La interfaz deberá conservar el destino durante el registro. Las respuestas públicas omiten instrucciones, notas privadas, dirección exacta, datos de contacto e ID del organizador.

## Integración PostgreSQL

El pool público conserva la consulta C009 y recibe únicamente las funciones públicas de lectura especificadas en C014. El gateway de autenticación recibe el listado propio y el comando encapsulado. Las sesiones se resuelven dentro de la función, junto con el bloqueo y la comprobación de propiedad. El UUID del encuentro selecciona el recurso. El actor se deriva del secreto opaco de Y02. El orden es sesión, cuenta, encuentro e inscripciones involucradas por C012.

El trigger de auditoría de C014 completa el actor de las filas generadas por los triggers vigentes. Toma el actor de una tabla privada, delimitada por conexión y transacción, cargada por el comando verificado. El contexto se elimina antes de devolver la respuesta o se revierte junto con la transacción. La sesión y su secreto quedan fuera de los eventos. Los cambios administrativos o históricos conservan su atribución existente. Las garantías verificadas en Y03 se limitan a sus operaciones. F-09 y B-N01 siguen pendientes de comprobar en otros módulos de negocio.

El arnés reproducible es `pwsh -NoProfile -File database/tests/y02_aislado.ps1 -Y03`. Arranca un contenedor temporal, verifica los flujos en HTTP y PostgreSQL, revierte y reaplica C014, compara huellas y retira el contenedor. La migración persistente requiere aprobación por separado.

## Resultado del ensayo · 10 de diciembre de 2026

Prisma generate, typecheck, build, ESLint y formato aprobados. Pasaron 23 pruebas unitarias/HTTP simuladas y 11 de integración/E2E con PostgreSQL 18.6, incluidas las regresiones de Y01/Y02. Y03 agregó 3 casos unitarios y 3 escenarios E2E agrupados. Los bloques SQL comprobaron la finalización de un encuentro transcurrido, el actor de auditoría, los permisos de rol, la exclusión de instrucciones privadas y la ausencia de contexto residual. La fase E2E verificó publicación simultánea idempotente y reutilización del mismo PID entre dos actores, con rollback.

Dos ensayos previos detectaron errores en el banco de pruebas: la fixture de finalización obtenía instantes ligeramente distintos para el inicio y cierre, y PowerShell entregaba incorrectamente el filtro de pg_dump. Se corrigieron ambos y la ronda completa aprobó.

C014 aplicada y reaplicada produjo la misma huella de esquema, E34C6517EAC2D17698A2C20CCE0C8906124BD4AC5A71A9827E27536A59054AD6. La reversión recuperó la huella C013 y los datos de prueba conservaron su huella. C012 conservó el rechazo 0A000 para escritura bajo REPEATABLE READ.

El contenedor persistente estaba detenido. No se inició ni se aplicó C014. Se probaron catálogos con filas sintéticas en el entorno desechable. La disponibilidad de registros de catálogo reales en el volumen persistente queda por confirmar.
