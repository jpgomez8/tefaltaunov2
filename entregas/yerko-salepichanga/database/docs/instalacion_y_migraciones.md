# Instalación y migraciones · C012

## Instalación limpia

Requiere PostgreSQL 18 y sus herramientas oficiales. La prueba se ejecutó con 18.6 en Windows, UTF-8 y locale `Spanish_Chile.1252`. Para Linux, usa una combinación de proveedor y locale disponible y verifica ordenamientos, unicidad y comparaciones con la regresión. Aprovisiona la cuenta administrativa mediante el procedimiento de tu instalación y usa credenciales protegidas.

1. En un clúster nuevo, ejecuta `database/schema/roles_c012.sql` como administrador con `psql -X -v ON_ERROR_STOP=1`. Los tres roles de la aplicación se crean sin credenciales. Si ya existen, revisa atributos, pertenencias y privilegios antes de reutilizarlos.
2. Crea una base vacía UTF-8 desde `template0`, con nombre `salepichanga_db` y propietario administrativo. En un ensayo con otro nombre, enlaza su valor explícito mediante `-v base_destino=...`.
3. Conéctate exclusivamente a esa base y aplica `database/schema/instalar_c012.sql` con `psql -X -v ON_ERROR_STOP=1 -f`. El instalador valida base vacía, PostgreSQL 18 y destino distinto del clúster original. Aplica el esquema consolidado dentro de una transacción.
4. Verifica 12 tablas vacías, 24 funciones, 26 triggers de usuario y permisos limitados del rol aplicativo. Usa el [ensayo automatizado](../operations/ensayar_recuperacion_c012.ps1) como referencia reproducible.

El ensayo registró cero filas en la instalación limpia. Los datos históricos de referencia tienen procedencia sin confirmar y quedan fuera del esquema versionado. Los catálogos iniciales se cargarán únicamente desde fuentes aprobadas.

## Actualización y reversión

Una instalación limpia ya incorpora C012. Para actualizar una base existente, identifica su versión real y comprueba cada precondición del [historial de migraciones](historial_c001_c012.json). Ejecuta primero aplicación y reversión en una copia aislada. Compara huellas y ACL, verifica respaldo y recuperación, y obtén autorización antes del cambio persistente.

Los SQL de `database/deploy/` tienen guardas específicas del servidor original. Los de `database/migrations/` y `database/rollback/` corresponden a los ensayos previos de SalePichanga. C001 está incorporada en C002. Los paquetes ejecutados en origen siguieron el orden C002–C005, C006–C007, C008–C009, C010 y C011–C012. Revierte cada paquete en orden inverso y sigue las guardas de conservación. C004 y C010 requieren un plan que preserve el historial si sus nuevas estructuras ya se usaron.

## Restauración completa

Para continuar con los datos existentes, usa el respaldo Custom, los roles seleccionados y el [plan de restauración](respaldo_y_recuperacion.md). La restauración y la instalación limpia son procedimientos con objetivos distintos.
