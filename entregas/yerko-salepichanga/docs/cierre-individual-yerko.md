# Cierre técnico individual de Yerko Andrés · H27

**Dictamen del 11 de diciembre de 2026: APROBADO CON OBSERVACIONES.** Y01–Y04 cuentan con implementación local, evidencia de regresión y despliegue de sus cambios PostgreSQL en el entorno persistente 18.6. H26 se verificó en bacdb5c. H27 se cierra mediante esta auditoría documental. El dictamen cubre las responsabilidades de Yerko Andrés y deja abiertas la integración conjunta, la entrega remota y las responsabilidades de Jean Paul.

## Inventario y estado vigente

| Control | Resultado |
| --- | --- |
| Proyecto | entregas/yerko-salepichanga |
| Módulos | 8 clases NestJS propias. 6 módulos funcionales/técnicos (Health, Auth, Sessions, Users, Encounters y Registrations), PrismaModule y AppModule. Catálogos vive en EncountersModule. |
| API | 29 combinaciones método/ruta de controllers, incluidas 7 de Y04. Swagger agrega rutas de documentación en desarrollo y queda fuera del conteo REST. |
| Código | 30 archivos TypeScript de ejecución en src y 9 archivos TypeScript de prueba en test, 39 en total. Se excluyen Prisma generado, dependencias, SQL, configuración y documentación. |
| PostgreSQL/Docker | C015 comprobada por firma en salepichanga_db, PostgreSQL 18.6, contenedor salepichanga-postgres saludable, 127.0.0.1:5436 y volumen salepichanga_postgres_data. La consulta H27 fue de lectura. |
| Migraciones | C001–C012 forman la base auditada instalada. C013, C014 y C015 se aplicaron mediante despliegues verificados. Y04 restauró el respaldo C014 en otro clúster y comparó estructura y datos. |
| Prisma | 7.10.1, PostgreSQL con @prisma/adapter-pg 7.10.1. schema.prisma de C012 con 12 modelos y 22 relaciones. C013–C015 se integran mediante SQL parametrizado; la tabla privada de auditoría C014 se administra por SQL. Generate, typecheck y build aprobados en Y04. |
| Swagger | @nestjs/swagger 11.4.8. Documento del backend compilado validado en Y04 con las siete operaciones nuevas y el DTO de mensaje. Disponible en /api/v1/docs en desarrollo. |
| Catálogos | Actividades, comunas y lugares tienen 0 filas en el persistente. La propuesta idempotente de futbolito sigue sin aplicarse. Alcance geográfico, recintos y fuentes requieren acuerdo. |
| Git | feature/yerko/registrations-capacity contiene Y01–Y04. bacdb5c es la base técnica de cierre y el commit H27 agrega documentación. Sin remotos configurados. main y develop provisional siguen en e943a6a. |

## Pruebas, cobertura y comprobaciones

**47 casos únicos aprobados y 0 fallidos en la evidencia vigente.** Son 27 unitarios, 3 HTTP con dependencias simuladas, 2 de la suite de integración PostgreSQL y 15 E2E con PostgreSQL real. Los 5 casos de concurrencia mutante observables son un subconjunto de E2E. Tres escenarios adicionales inspeccionan la reutilización o reversión en conexiones reales. El [inventario](inventario-pruebas-backend.md) explica los criterios y el total de **60 comprobaciones consolidadas**. Se conservaron las cifras históricas de 11, 28 y 34 para Y01, Y02 y Y03. No se suman a los 47 casos vigentes; contienen regresiones superpuestas. Los fallos de rondas de desarrollo están en sus informes, sin atribuirles un acumulado deduplicado que no quedó registrado.

Cobertura unitaria Y04 reagrupada desde coverage/coverage-final.json. Excluye Prisma generado y las ejecuciones E2E. Las columnas son porcentajes; el 100 de ramas en raíz corresponde a una categoría sin ramas instrumentadas.

| Área | Líneas | Ramas | Funciones |
| --- | ---: | ---: | ---: |
| Global | 44,60 | 39,46 | 27,86 |
| App/bootstrap | 0 | — | 0 |
| Common | 77,61 | 60,00 | 70,00 |
| Config | 92,30 | 87,67 | 100,00 |
| Prisma | 33,33 | 75,00 | 0 |
| Health | 71,42 | 75,00 | 100,00 |
| Auth | 57,52 | 40,62 | 57,14 |
| Sessions | 24,32 | 22,72 | 10,00 |
| Users | 0 | 0 | 0 |
| Encounters y catálogos | 32,50 | 10,57 | 8,10 |
| Registrations | 41,02 | 34,54 | 33,33 |
| Servicio de postulaciones | 64,70 | 58,62 | 55,55 |

Usuarios y controladores se ejercitaron por E2E; su cobertura unitaria refleja el alcance de la medición. El servicio de postulaciones queda por debajo del umbral propuesto de 70 % de líneas y 60 % de ramas. Y02 obtuvo históricamente 49,28 % de líneas sobre un árbol menor. Y04 informó cero hallazgos npm de ejecución y 18 moderados en dependencias de desarrollo.

## Auditoría A–H

| Etapa | Actividades planificadas y ejecutadas | Aprobadas | Pendientes o bloqueadas |
| --- | --- | --- | --- |
| A · Planificación compartida | Revisar el piloto y acordar responsabilidades e integración. Se revisaron los documentos v0.3 y se trazaron RF-01–RF-15. | Trazabilidad individual y alcance técnico. | Acuerdo formal de planificación, acceso a la fuente colaborativa y remoto compartido. Parcial. |
| B · Arquitectura | Inicializar NestJS, contratos HTTP, lockfile, módulos y pipeline. Y01 implementó e instrumentó los componentes previstos. | Build, tipos, formato, health y contratos. | PR bloqueado por remoto. Aprobada. |
| C · PostgreSQL y Prisma | Introspectar C012, separar roles, preservar catálogo SQL y validar conectividad. Se comprobó el contrato, se generó cliente y se desplegaron C013–C015. | 12 modelos; uso de consultas parametrizadas; respaldo y restauración C014 comparados. | Integración de dominios futuros. Aprobada. |
| D · Autenticación | D01–D10 cubren alta, login, sesiones, logout, cookies, CSRF y perfiles. C013 aplicada y smoke verificado. | Sesiones persistentes, Argon2id, revocación y perfiles. | Política de recuperación/cambio de contraseña, verificación de correo y retención. Aprobada con observaciones. |
| E · Seguridad | E01–E10 cubren guards, autorización, privilegios, aislamiento, auditoría y regresión. Y02–Y04 aportan pruebas reales. | Separación de roles, actor desde sesión, CSRF, ACL, rollback y ausencia de contexto residual. | HTTPS productivo, proxy, distribución de rate limiting y pruebas JP. Aprobada con observaciones. |
| F · Catálogos | Lectura de actividades, comunas y lugares activos con filtros y páginas. C014 desplegada. | API y filtros con fixtures aislados. | Carga real bloqueada por acuerdo y fuentes. Aprobada con observaciones en alcance backend. |
| G · Encuentros | Crear, editar, publicar, listar, invitar, duplicar, cerrar, cancelar y finalizar. C014 desplegada y probada. | Propiedad, privacidad, ciclo, estado público y auditoría. | Experiencia Angular/PWA y detalle de acceso privado para participantes confirmados. Aprobada con observaciones. |
| H · Postulaciones | H01–H27 cubren siete endpoints, flujos, concurrencia, migración, despliegue y auditoría individual. C015 aplicada, respaldo verificado, fixtures revertidos, H27 documentado. | H26 y H27 verificados; cupos, idempotencia, actor, transiciones y recuperación 55P03. | H20–H21 tienen observaciones de cobertura y variantes HTTP; historial de asistencia y PR pendientes. Aprobada con observaciones. |

**A–H: 7/8 etapas con dictamen técnico local favorable (87,5 %), incluida aprobación con observaciones.** A sigue parcial por coordinación compartida. El indicador cuenta etapas, porque no hay un denominador común de actividades para A–G. **H: 25/27 actividades con entregables comprobados (92,6 %)**; H20 y H21 tienen evidencia parcial. **Prompts individuales: 4/4 ejecutados, desplegados cuando corresponde y auditados localmente (100 %)**, con observaciones y dependencias pendientes. Los porcentajes no miden el backend completo ni las etapas I–P.

## Entrega y seguridad

[F-09 y B-N01](hallazgos-integracion-backend.md) quedan abiertos globalmente. La [transferencia técnica](entrega-tecnica-jean-paul.md) describe las pruebas de identidad y atribución requeridas para los siguientes módulos. La [matriz RF-01–RF-15](y04-postulaciones.md#trazabilidad-original-del-piloto--h27) conserva el alcance original y distingue backend, frontend Angular pendiente y dominios pendientes. El inventario no declara HTTPS productivo verificado. No se publicaron ramas ni se alteró C015 durante H27.
