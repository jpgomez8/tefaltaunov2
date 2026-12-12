# Inventario de pruebas del backend · H27

La evidencia vigente sale de las rondas finales de Y04 y del acta de C015. H27 revisó sus resultados y comprobó en lectura el entorno, sin reejecutar suites.

| Archivo | Casos únicos | Clasificación y alcance |
| --- | ---: | --- |
| test/environment.spec.ts | 6 | Unitarias de configuración. |
| test/health.spec.ts | 3 | HTTP con PostgreSQL simulado. |
| test/auth-security.spec.ts | 11 | Unitarias de DTO, Argon2id, retorno seguro, roles relativos, cookies y CSRF. |
| test/encounters.spec.ts | 3 | Unitarias de fechas, cupos y campos prohibidos. |
| test/registrations.spec.ts | 7 | Unitarias de filtros, mensajes, SQLSTATE, reintentos y errores. |
| test/postgres.integration.ts | 2 | Integración PostgreSQL: health/cupos y ACL reales. Una prueba usa HTTP; se cuenta solo aquí. |
| test/auth.integration.ts | 6 | E2E de registro, login, perfil, sesiones, roles, CSRF, pool y rate limiting. |
| test/encounters.integration.ts | 3 | E2E de catálogos, ciclo, publicación, enlaces y aislamiento. |
| test/registrations.integration.ts | 6 | E2E de postulaciones, cupos, privacidad, estados y concurrencia real. |
| **Total** | **47** | **27 unitarias, 3 HTTP simuladas, 2 integración y 15 E2E.** |

**Concurrencia: cinco casos ya incluidos.** Registro duplicado Y02, publicación repetida simultánea Y03 y tres escenarios Y04: último cupo y alta duplicada; cierre/cancelación/retiro/baja compitiendo con confirmación; altas entre dos actores y recuperación de 55P03 real. Cada escenario agrupado cuenta una vez. Tres casos adicionales incluidos en E2E verifican reutilización o rollback de conexiones. Los dos bloques SQL de Y04 abarcan permisos, auditoría, unicidad, capacidad y estado efectivo vencido, sesión expirada, revocada y cuenta inactiva.

## Total consolidado de comprobaciones

**60 aprobadas** con un criterio explícito de conteo. Se suman 47 casos Jest y 13 controles fuera de Jest:

1. Instalación reproducible npm ci.
2. Generación Prisma.
3. Typecheck.
4. Build.
5. Lint.
6. Formato.
7. Auditoría npm de ejecución.
8. Swagger compilado.
9. Primer bloque SQL Y04 de invariantes, permisos y auditoría.
10. Segundo bloque SQL Y04 de vencimiento e identidad.
11. Ensayo de aplicación, reversión y reaplicación C015 y regresión C012–C014, contando la ejecución del arnés una vez en este bloque.
12. Restauración independiente del respaldo previo a C015 y contraste de esquema/datos.
13. H26 posterior a despliegue: transacción de flujos, ausencia de fixtures y conexión/backend compilado.

Los casos Jest incluidos en el arnés no se cuentan de nuevo. Esta cifra no incluye aserciones internas ni todas las ejecuciones históricas. No hubo fallos vigentes entre los casos contados. El arnés Y04 corrigió el montaje de CSRF en pruebas y ajustó una expectativa Y03 demasiado restrictiva para la regresión combinada.

## Referencias por versión

| Evidencia | Casos aprobados en su ronda | Uso |
| --- | ---: | --- |
| [Y01](y01-informe.md) | 11 | Histórica |
| [Y02](y02-informe.md) | 28 | Histórica |
| [Y03](y03-encuentros.md) | 34 | Histórica |
| [Y04](y04-postulaciones.md) | 47 | Línea vigente de suites |
| [C015 persistente](y04-despliegue-c015.md) | Controles SQL y HTTP | Verificación operacional, contada en 12 y 13 |

El material de cobertura se registró durante Y04 y se consolidó en el [cierre individual](cierre-individual-yerko.md). Restan algunas variantes HTTP de estado y sesión, pruebas de dominios JP y HTTPS de despliegue.
