# Respaldo y recuperación · C012

## Captura y verificación

Desde PowerShell en Windows, ejecuta `database/operations/respaldar_c012.ps1`. Usa PostgreSQL 18, autenticación ya configurada en el perfil y una carpeta privada fuera del repositorio. El ejecutor valida identidad y C012, protege el directorio y genera un respaldo Custom completo, un SQL de esquema, los roles seleccionados sin credenciales, huellas e inventario. Solo genera manifiesto cuando los comandos y la comprobación antes y después de la captura pasan. Para Linux o cloud, conserva esta secuencia y sustituye la ACL NTFS por permisos del sistema o del almacén de secretos.

Verifica cada SHA-256 antes de restaurar. `pg_dump` conserva los objetos y ACL de la base. El SQL de roles provisiona las tres identidades de este proyecto con sus atributos verificados. Los roles administrativos, sus credenciales y la configuración del servidor se aprovisionan en destino. No se distribuyen roles ajenos al proyecto. Todos los respaldos históricos se conservan según el inventario privado.

## Orden de recuperación

1. Congela escrituras por el canal operativo autorizado, registra el incidente y conserva el clúster afectado y la evidencia. Decide si necesitas recuperar datos, revertir un cambio de esquema o reconstruir infraestructura.
2. Selecciona el respaldo confirmado más reciente anterior al incidente. Verifica fecha, versión, tamaño, SHA-256 y acceso a la copia externa. En caso de corrupción conserva el archivo afectado y registra el punto temporal real de la copia disponible.
3. Aprovisiona PostgreSQL 18 en un servidor o clúster distinto. Usa locale compatible, roles seleccionados, propietarios y credenciales nuevas. Restringe el acceso de red antes de cargar el archivo.
4. Restaura Custom con `pg_restore --create --exit-on-error` hacia la base de mantenimiento de ese clúster. En SalePichanga, el SQL de roles se ejecuta antes de restaurar y el propietario histórico de la base debe existir. Para el ensayo local ejecuta `database/operations/ensayar_recuperacion_c012.ps1 -Respaldo <directorio>`, que crea su propio clúster y lo detiene.
5. Compara catálogo, roles, secuencias, ACL, huellas, restricciones y permisos efectivos. Ejecuta regresión y registra la duración real. Autoriza el cambio de destino solo tras validar los resultados y el alcance de pérdida.

| Incidente | Recuperación |
|---|---|
| Base eliminada, archivos dañados o fallo de servidor | Reconstruir un clúster independiente y restaurar el último Custom verificado. |
| Eliminación accidental de filas | Restaurar en paralelo, identificar el corte de datos y preparar reconciliación revisada. La reintroducción en origen requiere autorización. |
| Migración defectuosa | Usar reversión probada si preserva la evidencia y el historial. Si la guarda impide revertir, recuperar en paralelo o preparar una corrección hacia adelante. |
| Pérdida de configuración o roles | Reprovisionar settings y roles a partir del manifiesto y del SQL seleccionado. Rotar credenciales y verificar membresías y ACL. |
| Recuperación física o PITR | Requiere respaldo base físico y archivado continuo de WAL, con restauración ensayada. El clúster local tiene archivado desactivado. |

## Objetivos propuestos y retención

**RPO inicial propuesto: 24 h** con copias diarias verificadas. **RTO inicial propuesto: 4 h** incluyendo aprovisionamiento, recuperación, validación y cambio de destino. Ambos requieren aprobación comercial. Los tiempos del ensayo local se informan por separado y solo cubren el alcance medido.

Propuesta 3-2-1: mantener el dato primario y dos copias, en dos medios, con una copia cifrada fuera del sitio. Retener inicialmente 14 diarias, 8 semanales, 12 mensuales y cada copia previa a migración hasta que se acepte su reversión o sustitución. Aplicar cifrado en tránsito y reposo, permisos dedicados, revisión periódica de SHA-256 y ensayo trimestral de recuperación. Cualquier eliminación programada exige política aprobada y verificación de la cadena de copias.

Para un RPO menor, evaluar respaldo base físico y archivado WAL con retención continua, restauración PITR independiente y medición de ambos objetivos. Las capacidades externas, cifrado externo, calendario y PITR quedan como diseño propuesto. [Respaldo y recuperación PITR en PostgreSQL](https://www.postgresql.org/docs/18/continuous-archiving.html)
