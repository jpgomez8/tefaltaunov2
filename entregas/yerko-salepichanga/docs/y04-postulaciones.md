# Y04 · Postulaciones, cupos y entrega técnica

La aplicación autorizada de C015 y la verificación persistente posterior están registradas en [el acta de despliegue](y04-despliegue-c015.md). Este informe conserva el dictamen previo al despliegue.

Sala de trabajo: `entregas/yerko-salepichanga`. Base `4fa3102` con Y01, Y02 y Y03. Rama `feature/yerko/registrations-capacity`. No hay remoto compartido verificado y develop sigue provisional en Y01.

## REST, estados y privacidad

| Método y ruta en /api/v1 | Resultado |
| --- | --- |
| POST /encuentros/:id/postulaciones | 201 pendiente nueva. 200 con registro existente pendiente o confirmado. Acepta mensaje opcional de hasta 500 caracteres. |
| GET /encuentros/:id/postulaciones | Organizador. Nombre público, estado, fechas, mensaje e historial marcado PENDIENTE_INTEGRACION. |
| POST /postulaciones/:id/aceptar | Organizador. Confirma usando C012. |
| POST /postulaciones/:id/rechazar | Organizador. Resuelve una pendiente sin alterar cupos. |
| POST /postulaciones/:id/retirar | Postulante propietario. Retira una pendiente sin alterar cupos. |
| POST /postulaciones/:id/dar-de-baja | Jugador confirmado propietario. Libera el cupo antes del inicio en un publicado. |
| GET /mis-postulaciones | Perfil autenticado. Resumen de encuentro, estado y acciones disponibles. |

Listas con filtro de estado efectivo y offset de 0 a 5000. Página de hasta 50 filas, orden descendente por fecha e ID. El navegador usa el esquema Y02 de cookie y CSRF en escrituras. Un enlace de invitación usa el mismo ID del detalle y del POST. Angular conserva el returnTo según Y02. Los datos del partido y sus cupos públicos se leen por el contrato Y03. Una postulación pendiente no ocupa plaza. Las reservas y reconfirmaciones siguen las funciones vigentes de PostgreSQL.

| Origen | Transición | Actor y condición | Cupos |
| --- | --- | --- | --- |
| Sin fila | PENDIENTE | Usuario activo distinto del organizador, encuentro publicado abierto y cupo efectivo positivo | Sin consumo |
| PENDIENTE | CONFIRMADA | Organizador, encuentro abierto, capacidad disponible; función confirmar_inscripcion | Consume uno |
| PENDIENTE | RECHAZADA | Organizador, encuentro abierto | Sin cambio |
| PENDIENTE | RETIRADA | Jugador propietario, encuentro abierto | Sin cambio |
| PENDIENTE | VENCIDA | Cierre del organizador por C014, o estado efectivo al llegar la fecha sin modificar la fila | Sin cambio |
| CONFIRMADA | BAJA_JUGADOR | Jugador propietario antes del inicio; función dar_baja_inscripcion | Libera uno sin levantar el cierre |
| PENDIENTE/CONFIRMADA | CANCELADA_PARTIDO | Cancelación del organizador por C014 y cascada C012 | Encuentro fuera del listado |

Los comandos hacen idempotente la repetición del mismo estado de destino tras verificar permisos. La segunda alta devuelve la postulación pendiente o confirmada. Si el registro ya está resuelto o el estado no permite la transición, devuelve 409. El filtro presenta el estado efectivo y conserva estado_persistido como referencia. El trigger C012 conserva resuelta_por anterior para rechazo y retiro. El actor verificable de esa operación se registra en auditoría, junto con los roles técnicos.

## PostgreSQL, seguridad y recuperación

C015 agrega dos funciones accesibles solo al gateway de autenticación y una proyección interna sin acceso de PUBLIC. El ejecutor es el propietario técnico de C014. Comunidad deportiva conserva los permisos públicos de C014. No se otorgan privilegios de tabla, acceso directo al registro de auditoría ni ejecución directa de confirmar_inscripcion o dar_baja_inscripcion.

Nest valida DTO, cookie y CSRF, despacha consultas parametrizadas, traduce SQLSTATE y reintenta una vez 40001, 40P01 y 55P03. No repite conflictos de negocio ni errores de conexión ambiguos. PostgreSQL revalida la sesión activa y propiedad, bloquea en orden sesión, cuenta, encuentro e inscripción, y usa la restricción única encuentro–usuario y los triggers C012. Las transiciones y su evento de auditoría quedan en la misma transacción. El contexto privado de C014 se limpia o revierte junto con el comando.

Ensayo reproducible: `pwsh -NoProfile -File database/tests/y02_aislado.ps1 -Y04`. C015 es reversible con el script homónimo en database/rollback. La reversión retira exclusivamente las funciones nuevas y conserva las postulaciones. Activación persistente requiere autorización, respaldo seguro, verificación del destino C014 y verificación de flujos con ROLLBACK. Las credenciales existentes de Y02 siguen fuera de Git.

## Coordinación y catálogos

Para asistencia, historial resuelto, revisión, reportes, moderación y auditoría administrativa, Jean Paul debe integrar sus módulos usando SessionGuard, CsrfGuard, los mismos perfiles y contratos de errores. La operación de dominio debe volver a validar sesión y rol relativo al recurso en PostgreSQL y atribuir su actor en la misma transacción. No usar el rol de conexión ni un UUID como prueba de identidad. El historial permitido por RF-05 deberá conectar una proyección acotada de recuentos resueltos al contrato PENDIENTE_INTEGRACION. Reservar el acceso a contactos e instrucciones privadas para el contrato aprobado de participantes confirmados.

El piloto admite futbolito. El script de referencia propuesto para la actividad está en database/operations. La comuna y los recintos requieren acordar cobertura, fuente de códigos oficiales, nombre y dirección de cada recinto y procedencia de coordenadas. Validar referencias, desduplicar por claves auditadas y ensayar primero en aislamiento. Mantener las filas sintéticas solo en los fixtures. La carga definitiva requiere aprobación.

## Trazabilidad del piloto y cierre A–H

| Área | Dictamen |
| --- | --- |
| A · planificación compartida | Documentos v0.3 revisados; coordinación y remoto compartidos pendientes. |
| B–C · arquitectura y PostgreSQL | Y01 implementado y probado. Base Prisma Database First y separación de conexiones verificadas. |
| D–E · autenticación y seguridad | Y02 desplegado mediante C013. RF-01 verificado para flujos actuales. HTTPS de despliegue y atribución en otros dominios pendientes. |
| F–G · catálogos y encuentros | Y03 desplegado mediante C014. RF-02 y RF-03 backend; RF-10, RF-12 y RF-15 aportan detalle, enlace y duplicación. Faltan carga acordada y frontend. |
| H · postulaciones y cupos | RF-04 y RF-11 backend; RF-05 confirmación y rechazo con historial pendiente; RF-06 baja y cierre/cancelación; RF-09 estado persistido personal. C015 pendiente de autorización persistente. |
| Jean Paul y frontend | RF-07 asistencia, RF-08 reportes y sus flujos administrativos quedan para sus módulos y la integración conjunta. |

F-09 y B-N01 se evalúan en Y04 para los flujos de postulaciones. El cierre global requiere verificar las operaciones de los módulos restantes. Y01–Y03 cuentan con entregables técnicos locales y despliegues aplicables. Y04 se mantiene condicionado hasta el despliegue autorizado y verificación en persistente. La planificación, coordinación, PR y el backend completo tienen dependencias independientes.

## Evidencia de cierre local · 11 de diciembre de 2026

Node.js 24, NestJS 11.2.12, Express 5.3.0, TypeScript 5.9.3, Prisma 7.10.1 y PostgreSQL 18.6. Al cierre hay 29 endpoints definidos en controllers, siete nuevos en Y04. Hay ocho módulos propios contando el módulo raíz y Prisma. Se añadieron los archivos de registrations, común de SQLSTATE, C015, reversión, pruebas y propuesta de carga. Se actualizaron AppModule, el servicio de encuentros, el arnés de pruebas y una expectativa del listado Y03 para permitir datos de otras suites.

El persistente salepichanga-postgres está saludable en 127.0.0.1:5436 con el volumen salepichanga_postgres_data. Una consulta de lectura confirmó C014, ausencia de C015, 12 tablas públicas, guarda NOWAIT de C012 y catálogos vacíos. C015 solo se aplicó en un clúster PostgreSQL 18.6 desechable. Revertir recuperó la huella de C014 y reaplicar reprodujo C015. Los datos de prueba públicos conservaron su huella. C015 SHA-256: 4A151CAE2E5351A3F49D002E731CB1B1CE05D4C947795A36428B16E17F0BAE01. El arnés también verificó reversión y reaplicación de C013 y C014, además de la guarda 0A000 de C012.

| Control | Ronda final |
| --- | --- |
| Jest | 47 casos únicos aprobados, 0 fallidos. 30 unitarios/HTTP simulados y 17 de integración/E2E. Y04 agregó siete unitarios parametrizados y seis de integración/E2E. Las aserciones dentro de esos casos no se contabilizan como casos adicionales. |
| SQL adicional Y04 | Dos bloques de comprobaciones. Actor, roles, unicidad, auditoría sin duplicados, ausencia de sobrecupos y contexto residual, vencimiento efectivo y rechazo de sesión expirada o revocada y de cuenta inactiva. |
| Concurrencia | Altas simultáneas con el mismo usuario y con usuarios distintos, recuperación de 55P03 confirmado en PostgreSQL, confirmaciones sobre el último cupo, confirmación compitiendo con cierre, cancelación y retiro, y baja compitiendo con una nueva confirmación. En las cuatro últimas colisiones se observó wait_event_type Lock en conexiones físicas distintas. Reuso tras rollback comprobado. |
| Instalación y build | npm ci, Prisma generate, typecheck, build, lint y formato aprobados. Swagger compilado comprobado para las siete operaciones y el DTO de mensaje. |
| Dependencias | npm audit de ejecución reportó cero vulnerabilidades. La instalación íntegra reportó 18 moderadas en herramientas de desarrollo. |
| Cobertura unitaria global | 44,60% líneas, 39,46% ramas y 27,86% funciones. Se midió todo src, excluyendo Prisma generado. La cobertura de líneas de Y02 era 49,28% con un código base menor. La medición no agrega E2E. |
| Cobertura unitaria crítica | Módulo de postulaciones 41,02% líneas, 34,54% ramas y 33,33% funciones. Servicio 64,70% líneas, 58,62% ramas y 55,55% funciones. DTO 100% de líneas. Se propone como umbral futuro 70% líneas y 60% ramas para el servicio. La medición actual queda por debajo. |

La primera ronda falló al montar cookies en el arnés Y04. La siguiente detectó que una expectativa de Y03 suponía una base sin otras suites. Se corrigieron ambos defectos de prueba. Quedan sin cobertura directa separada en Y04 algunas combinaciones de estado y sesión a través de HTTP y el ciclo HTTPS de despliegue. La denegación de sesión expirada, revocada y de cuenta inactiva se verificó en los comandos de C015. Los reintentos automáticos de SQLSTATE se midieron unitariamente; la recuperación después de 55P03 también se comprobó con PostgreSQL. El banco aislado se retiró al terminar.

| H01–H27 | Estado |
| --- | --- |
| H01–H03 | Contexto, rama, esquema inscripciones, restricciones y firmas recuperados. |
| H04–H14 | Implementación y contratos de los siete endpoints, estados, cupos, invitaciones y lista personal verificados. |
| H15 | Concurrencia de altas, último cupo, transiciones cruzadas y recuperación 55P03 verificadas con conexiones reales. |
| H16–H19 | Idempotencia, identidad/auditoría, migración reversible y estrategia de catálogos. Carga de referencias definitiva pendiente de coordinación. |
| H20–H21 | Pruebas representativas aprobadas y cobertura medida. Restan los escenarios identificados y el umbral propuesto. |
| H22–H24 | Regresión, calidad, Swagger, trazabilidad y entrega técnica documentados. |
| H25 | Commit local sobre 4fa3102. PR pendiente de remoto compartido verificado. |
| H26 | Pendiente de aprobación de respaldo seguro, C015 y comprobación persistente. |
| H27 | Dictamen individual condicionado emitido. El backend completo y las etapas I–P quedan fuera del cierre. |

Con criterio conservador, 24 de 27 actividades H tienen sus entregables locales comprobados (88,9%); H20 y H21 tienen evidencia parcial y H26 espera autorización. Y01–Y03 tienen cierre técnico local y Y04 queda condicionado, equivalente a tres de cuatro prompts individuales en ese estado. Los 47 casos Jest y las comprobaciones independientes de calidad, catálogo y migraciones son medidas distintas del avance.

## Aprobación consolidada

Se solicita autorización para generar y verificar un respaldo seguro fuera de Git, aplicar C015 al volumen persistente en C014 y verificar postulaciones, cupos, identidad y auditoría en transacciones con rollback. La carga de catálogos se mantiene como una decisión posterior.

## Trazabilidad original del piloto · H27

Fuente: **SalePichanga | Requerimientos del piloto**, v0.3, y **Diseño técnico y de datos**, v0.3, ambos del 23 de noviembre de 2026. Los estados distinguen la entrega individual del requisito completo.

| ID | Requisito original, sintetizado | Evidencia y estado |
| --- | --- | --- |
| RF-01 | Registro e ingreso y sesión válida para escrituras. | C013 y guardas verificadas en escritura de encuentros y postulaciones. Pendiente para asistencia y dominios JP. |
| RF-02 | Publicar con fechas, comuna, cancha, vacantes y aporte. Cierre por defecto al inicio o antes si se indica. | Y03/C014, implementado y verificado en backend. Formulario y catálogos reales pendientes. |
| RF-03 | Listado vigente por inicio con filtros y tarjeta pública. Detalle privado para confirmados. | Y03/C014 y baja Y04 conservan listado y cupos; pendiente detalle privado para confirmados y pantalla Jugar. Parcial. |
| RF-04 | Postular una vez, consultar estado y retirar una pendiente. | Y04/C015, verificado con unicidad, retiro y cierre efectivo. Interfaz pendiente. |
| RF-05 | Organizador revisa, acepta o rechaza, con nombre público y recuentos resueltos. | C015 comprueba propiedad y último cupo. Historial figura PENDIENTE_INTEGRACION; no representa «Sin historial». Parcial. |
| RF-06 | Baja del confirmado antes del inicio, cierre/cancelación del organizador y reapertura por cupo liberado cuando proceda. | Y03/Y04 backend comprobado, incluida baja con convocatoria cerrada. |
| RF-07 | Asistencia de confirmados vigentes, consulta propia, revisión y resolución. | Pendiente de Jean Paul y frontend. |
| RF-08 | Reportes de participantes con revisión privada. | Pendiente de Jean Paul y frontend. |
| RF-09 | Estado actual de partidos y postulaciones sin dependencia de notificaciones. | Listados propios Y03/Y04 disponibles. Integración y refresco de interfaz pendientes. |
| RF-10 | Compartir detalle público, volver tras autenticación e indicar estado actual. | Enlace, retorno de login y estados públicos verificados. Persistencia del destino durante registro y navegación pendientes. |
| RF-11 | Botón solicitar cupo con aporte y horario, ingreso por listado o invitación. | C015 usa el mismo endpoint, confirma pendiente después de persistir. Botón y flujo de interfaz pendientes. |
| RF-12 | Navegación Jugar, Mis partidos, Perfil y Organizar, con enlace y duplicación. | Y03 crea borrador sin jugadores y genera enlace. Navegación pendiente. |
| RF-13 | Actualizar al volver al foco y como máximo cada 15 segundos. | API refleja disponibilidad de C015. Polling y foco pendientes de frontend. |
| RF-14 | Retener filtros y posición, manejar vacío y fallo y mostrar antigüedad de datos. | API de filtros disponible. Experiencia de pantalla pendiente. |
| RF-15 | Compartir desde Organizar, abrir en navegador/PWA y conservar destino y estado. | Ruta Y03 y unicidad Y04 verificadas. Reanudación en navegador/PWA pendiente. |

## Progreso H27 vigente

H26 pasó en el persistente tras restaurar el respaldo previo en un entorno independiente. H27 concluyó con **APROBADO CON OBSERVACIONES**. H20–H21 conservan pendientes de cobertura y variantes de pruebas. El resto de las actividades H tiene evidencias locales comprobadas: **25/27 (92,6 %)**. El dictamen previo de esta página se conserva como registro histórico. Ver [cierre individual](cierre-individual-yerko.md), [transferencia técnica](entrega-tecnica-jean-paul.md) e [inventario](inventario-pruebas-backend.md).
