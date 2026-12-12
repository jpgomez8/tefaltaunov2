# Manual operativo · PostgreSQL C012

## Entorno local verificado

PostgreSQL 18.6, UTF-8, America/Santiago, puerto 5432 y 100 conexiones configuradas, con tres reservadas a superusuarios. El servidor escucha en `*`, TLS está desactivado, las seis reglas HBA inspeccionadas usan SCRAM y el archivado WAL está desactivado. Autovacuum y el colector de logs están activos. `pg_stat_statements` está disponible y no instalado ni precargado. Estos son ajustes locales. El despliegue productivo requiere red privada con lista de orígenes autorizados, TLS con validación de certificado y una política de registro aprobada.

Ejecuta [monitoreo_c012.sql](../operations/monitoreo_c012.sql) con `psql -X -w -v ON_ERROR_STOP=1 -f` y una identidad de monitorización autorizada. La consulta de HBA requiere permisos administrativos. La salida separa configuración, disponibilidad, conexiones, transacciones, bloqueos, tamaño, tuplas muertas, último autovacuum, WAL y contadores acumulados. Conserva capturas sucesivas para calcular diferencias y evita almacenar texto de consultas o credenciales. Usa también una sonda externa de conexión y latencia cuando exista infraestructura autorizada. [Estadísticas oficiales de PostgreSQL](https://www.postgresql.org/docs/18/monitoring-stats.html)

## Mantenimiento y conexiones

- Revisa diariamente tamaño, conexiones, bloqueos y errores. Revisa semanalmente crecimiento de auditoría, sesiones vencidas y tuplas muertas. Conserva evidencias y verifica reinicios de contadores antes de atribuir tendencias.
- Confía ordinariamente en autovacuum y autoanalyze. Considera `ANALYZE` dirigido tras carga autorizada si las estimaciones se desvían. Planea `VACUUM` dirigido cuando lo justifiquen las estadísticas. `VACUUM FULL`, reconstrucción de índices y cambios persistentes requieren ventana, respaldo y autorización.
- Compara uso y tamaño de índices con planes y consultas representativas. Identifica crecimiento de auditoría y sesiones antes de proponer retención. La eliminación de históricos requiere una decisión separada.
- Dimensiona el futuro pool dentro del presupuesto de conexiones y reserva capacidad de administración. Usa `READ COMMITTED` para escrituras. C011 rechaza `REPEATABLE READ` en cinco tablas críticas con `0A000`. C012 usa `NOWAIT` cuando una actualización de inscripción necesita un encuentro ocupado.
- Tras errores transaccionales ejecuta rollback antes de devolver la conexión. Reintenta la transacción completa ante `40001` y `40P01` con límite y espera variable. Ante `55P03`, revisa orden de bloqueos y repite solo bajo el contrato de idempotencia. Configura timeouts por operación y limpia el contexto antes de reutilizar conexiones.
- Mantén identidades separadas para propietario, app, auditoría y administración según permisos verificados. Rota secretos en su almacén, restringe acceso a auditoría y vuelve a verificar ACL después de restaurar o migrar. Las escrituras del rol aplicativo dependen de F-09 y B-N01. [Contrato de integración](contrato_integracion_postgresql.json)

## Incidentes

| Síntoma | Evidencia y respuesta |
|---|---|
| Bloqueo prolongado o deadlock | Captura PID, bloqueadores, espera, SQLSTATE y ventana. Revisa el orden de bloqueos. Terminar conexiones requiere autorización. |
| Serialización o timeout | Correlaciona `40001`, `55P03` o `57014` con la transacción. Aplica rollback y el contrato de reintentos. |
| Saturación de conexiones | Revisa estados, ocupación y transacciones prolongadas. Reduce carga con los mecanismos operativos autorizados. Cambiar límites globales requiere aprobación. |
| Crecimiento de almacenamiento | Registra tamaño por tabla e índice, WAL y capacidad libre del volumen. Define expansión, archivo o retención con el responsable. |
| Fallo de respaldo o restauración | Aísla el conjunto incompleto, conserva el último verificado y documenta el error. Reintenta en un clúster nuevo y comprueba huellas. |
| Migración fallida o error de integridad | Verifica estado del commit con catálogo y huellas. Detén escrituras si hay riesgo y sigue el plan de recuperación. |
| Acceso no autorizado | Conserva tiempos, roles técnicos y evidencia. Restringe o rota credenciales por el canal autorizado y revisa ACL y auditoría. |

## Umbrales iniciales propuestos

| Señal | Punto de partida |
|---|---|
| Conexiones | Aviso al 70 % y crítico al 85 % del presupuesto utilizable durante 5 min. |
| Disco | Aviso por debajo del 25 % libre y crítico por debajo del 15 %. Revisar antes de ensayos de recuperación. |
| Transacciones | Aviso por transacción de más de 60 s o bloqueo sostenido más de 30 s. |
| Deadlocks | Alertar ante incremento del contador y correlacionar con logs. |
| Respaldo | Avisar a primer fallo y si el último válido supera 25 h para una frecuencia diaria. |
| Auditoría | Investigar aumento semanal mayor al 25 % tras establecer una línea base. |
| Consulta de cupos | Revisar si P95 supera 40 ms de forma sostenida en una carga comparable. La línea base local tuvo P95 hasta 18,17 ms. |

Los umbrales son propuestas para calibración. La operación todavía requiere elección de infraestructura, TLS, agenda de respaldos, destino externo, alertas y responsables. El plan de incidentes y las consultas no terminan sesiones ni modifican datos automáticamente.
