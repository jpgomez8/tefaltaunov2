# C015 en Docker · 11 de diciembre de 2026

Se aplicó C015 con autorización al contenedor salepichanga-postgres. PostgreSQL 18.6 quedó saludable en 127.0.0.1:5436 con el volumen original salepichanga_postgres_data.

## Respaldo y recuperación

Se tomó un respaldo completo C014 en formato custom de pg_dump y un archivo de roles sin verificadores de contraseña. El directorio protegido quedó fuera de Git en %LOCALAPPDATA%\SalePichanga\backups\pre-C015-20261211-001653, con SHA256SUMS.txt. El SHA-256 del respaldo es 70A510F03A8925A2DA675775EE9A138761F0BA02D334DA24DEF825D1A3964092.

Se restauraron roles y base en PostgreSQL 18.6 desechable, con pg_restore en una transacción y salida ante error. Coincidieron las huellas del esquema y de los datos de origen y restaurados. El contenedor de restauración se retiró. Para un incidente de C015, el SQL versionado de reversión conserva las filas y retira solo las funciones nuevas. Para recuperar C014 desde el archivo, verificar el manifiesto y restaurar en un destino separado, aprovisionando allí las credenciales de rol por un canal seguro.

## Verificación posterior al despliegue

En una transacción sobre el contenedor persistente se verificaron altas, idempotencia, aceptación, rechazo, retiro, baja, recuperación del cupo, denegación al actor ajeno, denegación de escrituras al rol público y los siete eventos de auditoría con actor y roles correctos. Se ejecutó ROLLBACK y se comprobó la ausencia de las cuentas, sesiones, catálogos, encuentro, postulaciones, auditoría de prueba y contexto temporal.

El gateway SCRAM real alcanzó C015 y la función rechazó una consulta sin sesión con SQLSTATE 28000. El backend compilado respondió health HTTP 200 y Mis postulaciones HTTP 401 sin sesión. Se detuvo el proceso HTTP temporal. PostgreSQL quedó iniciado.

H26 quedó verificado. Los pendientes de cobertura, coordinación, catálogos reales, HTTPS, PR y los módulos adicionales siguen documentados en el informe Y04. F-09 y B-N01 conservan sus verificaciones pendientes para otros dominios.
