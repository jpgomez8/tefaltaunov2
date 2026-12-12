# C014 en Docker · 10 de diciembre de 2026

Se restauraron los archivos de montaje de Docker desde las copias auditadas de backend. Dos montajes de archivos eran directorios vacíos. Se inició el contenedor existente salepichanga-postgres, con el mismo volumen salepichanga_postgres_data y puerto 127.0.0.1:5436.

Se verificaron PostgreSQL 18.6, C013 y la guarda C012. C014 se aplicó en una transacción. Se comprobaron la creación y publicación, el rechazo de otro organizador, la invitación, el detalle y listado públicos, el cierre, la cancelación, la denegación de escritura al rol público y la atribución de cuatro eventos al usuario de sesión con sus roles técnicos. La prueba revirtió su transacción y comprobó la ausencia de usuarios, sesiones, filas de catálogo, encuentros, eventos de auditoría de prueba y contexto residual.

La API compilada devolvió HTTP 200 en health, los tres catálogos y el listado público. Mis encuentros devolvió 401 sin sesión. Los tres catálogos activos están vacíos en el entorno persistente. Se usó un proceso HTTP temporal para la verificación. El contenedor PostgreSQL quedó iniciado.

F-09 y B-N01 siguen abiertos para las restantes operaciones de negocio.
