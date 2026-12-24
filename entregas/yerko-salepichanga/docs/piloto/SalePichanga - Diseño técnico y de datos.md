# SalePichanga | Diseño técnico y de datos

**Versión 0.5 · Borrador para revisión**

Aplica a los [requerimientos del piloto](SalePichanga%20-%20Requerimientos%20del%20piloto.md). Usa PostgreSQL, Prisma, NestJS y Angular, que ya están presentes en el repositorio.

## Modelo lógico

| Entidad | Relación y datos del piloto | Encaje con el esquema actual |
|---|---|---|
| Usuario | Publica encuentros, postula y consulta su historial. El permiso de organizar deriva de ser dueño del encuentro. | Reutilizar usuarios, sesiones y autenticación. Asignar moderación por un mecanismo administrativo explícito. |
| Encuentro | Pertenece a un organizador, una actividad y un lugar. Registra horario, zona, ventana de postulación, vacantes ofertadas, aporte en CLP y detalle privado de acceso. | Reutilizar encuentros y sus relaciones. Agregar campos explícitos para vacantes y costo. Mantener separado el máximo de participantes del número de plazas que gestiona la app. |
| Postulación | Pertenece a un encuentro y a un usuario. Estado, fecha de postulación y fechas de confirmación o resolución. | Reutilizar inscripciones, su clave única encuentro–usuario y el índice por encuentro y estado. Agregar estados y evitar que una solicitud nazca confirmada. |
| Asistencia | Una por inscripción confirmada vigente al inicio. Resultado, autor y fecha de registro. La revisión y corrección se incorporarán después. | Reutilizar asistencias y su unicidad por inscripción. Reutilizar el trigger de auditoría y la validación temporal. Mantener las columnas de revisión existentes para la etapa posterior. |
| Reporte | Vincula partido, denunciante y, si corresponde, usuario denunciado. Categoría, descripción y réplica del jugador cuando corresponda. | Reutilizar reportes. Validar participación en el encuentro y proteger sus lecturas. |
| Lugar y actividad | Cancha asociada a comuna y actividad de futbolito. | Reutilizar lugares, comunas y actividades. |

La ocupación es el número de inscripciones confirmadas vigentes. Los cupos libres se obtienen restando esa ocupación a las vacantes ofertadas. El piloto excluye de ese conteo a quienes ya integraban el partido por fuera de la app.

## Estados y transiciones

| Objeto | Estados y reglas |
|---|---|
| Encuentro | Borrador → publicado → finalizado. Puede cancelarse antes del inicio. El cierre de postulaciones se deriva de la fecha límite o del cierre manual registrado. Un encuentro lleno sigue publicado y recupera disponibilidad si alguien cancela antes del cierre. Finalizar solo es válido después de la hora de término y no depende de que todas las asistencias estén resueltas. |
| Postulación | Pendiente → confirmada, rechazada, retirada, vencida o cancelada por el partido. Confirmada → baja del jugador antes del inicio o cancelada por el partido. Si el cierre ya pasó, una pendiente se considera vencida de inmediato y puede persistirse posteriormente. |
| Asistencia | Sin verificar → presente o ausente. Las ausencias requieren registro explícito. JP01 permite el primer registro y reintentos del mismo resultado. La corrección y revisión quedan para una etapa posterior. Los datos antiguos sin verificar o en disputa se excluyen de los resultados definitivos. |
| Reporte | Registro del organizador y una réplica del jugador para categorías distintas de AGRESION_FISICA. No se requiere un circuito de moderación para JP02. |

Los nombres anteriores son lógicos. La migración debe mapearlos a los valores y restricciones existentes sin convertir automáticamente una inscripción previa en una postulación pendiente.

## Invariantes y concurrencia

- **Restricciones de fila.** Vacantes mayores que cero y menores o iguales al máximo del encuentro. Aporte en CLP entero y no negativo. Inicio anterior al término. Cierre de postulación a más tardar al inicio. Claves foráneas y estados admitidos mediante restricciones de PostgreSQL. Guardar instantes con `timestamptz` y la zona IANA del encuentro para mostrarlos.
- **Operaciones por encuentro.** Confirmar, cambiar capacidad, cancelar partido o dar de baja una confirmación debe compartir la misma estrategia de bloqueo de la fila del encuentro. En la transacción de aceptación se valida dueño, estado pendiente, fecha de cierre y cupo libre, y luego se confirma. Ante reintento, devolver la confirmación existente si la operación ya se aplicó. Una aceptación de otra solicitud sin capacidad debe devolver conflicto.
- **Protección en PostgreSQL.** Revisar las funciones `validar_capacidad_encuentro`, `validar_cupo_inscripcion` y `cancelar_inscripciones_encuentro` de la migración inicial. Adaptarlas al límite de vacantes y a los nuevos estados con una migración nueva. Probar la concurrencia con dos conexiones y verificar que todos los cambios de cupo adquieran los bloqueos en el mismo orden.
- **Asistencia e historial.** Permitir registro solo después del término y para confirmaciones vigentes en el momento de inicio de un encuentro no cancelado. La clave única impide registros duplicados. Escribir el resultado inicial y su evento de auditoría en la misma transacción. Derivar recuentos del historial en la consulta inicial.
- **Privacidad y autorización.** Filtrar por rol relativo al encuentro en el backend, incluida la validación de propiedad de cada recurso. Separar los campos públicos, privados y de moderación en los DTO de salida. Evitar exponer correo, teléfono y observaciones privadas en listados o perfiles. Aplicar permisos mínimos al usuario PostgreSQL de la app.

## API inicial propuesta

| Operación | Rutas propuestas |
|---|---|
| Consultar y organizar | `GET /encuentros`, `GET /encuentros/:id`, `POST /encuentros`, `POST /encuentros/:id/publicar`, `POST /encuentros/:id/cerrar`, `POST /encuentros/:id/cancelar` |
| Postular y resolver | `POST /encuentros/:id/postulaciones`, `GET /encuentros/:id/postulaciones` para su organizador, `GET /mis-postulaciones`, acciones `aceptar`, `rechazar`, `retirar` y `dar-de-baja` bajo `/postulaciones/:id` |
| Asistencia y reportes | `PUT /postulaciones/:id/asistencia` para registrar el resultado, `POST /encuentros/:id/reportes` para denunciar. Los contratos vigentes de incidentes se detallan en JP02. |

## Migración y verificación

1. Inventariar bases y datos existentes. Confirmar cómo se interpretan las capacidades e inscripciones previas antes de fijar valores históricos. Mantener la migración inicial y conservar un respaldo si hay datos de uso.
2. Probar una migración incremental sobre una base vacía y sobre una copia representativa. Agregar campos y estados, completar datos antiguos con reglas verificadas y recién entonces endurecer restricciones. Actualizar funciones, permisos y el cliente Prisma.
3. Verificar la matriz de aceptación de los requisitos con pruebas de integración. Priorizar simultaneidad por el último cupo, aceptación contra cierre o cancelación, reintento de una postulación, baja y liberación, asistencia en partido cancelado, registro auditado y acceso de terceros a información privada.
4. Levantar el backend y verificar con el usuario limitado de la app un recorrido completo de publicación, postulación, aceptación y asistencia.

**Decisión recomendada:** empezar con la migración incremental. Las relaciones principales ya existen. Reconsiderar una base nueva si la prueba de migración muestra un cambio estructural significativo y se confirma el destino de los datos existentes.

Referencias del repositorio: `packages/database/prisma/schema.prisma`, `packages/database/prisma/migrations/0_init/migration.sql`, `packages/database/sql/permisos-app.sql` y `docs/propuesta/Especificacion_completa_plataforma_multideportiva_Chile.md`.

## Arquitectura web móvil propuesta

Angular entrega una interfaz de navegación cliente con carga diferida de pantallas, lista paginada y conservación de filtros y posición al volver del detalle. La ruta /jugar es la entrada principal y muestra partidos con vacantes. La ruta pública /partidos/:id sirve como detalle común para el listado y los enlaces de invitación, y permite consultar antes de ingresar. NestJS valida identidad, autorización, fechas y disponibilidad en cada escritura. PostgreSQL aplica transacciones, claves únicas y restricciones de capacidad.

Usar un despliegue HTTPS con frontend y API bajo el mismo origen cuando sea posible. Mantener sesiones en cookies HttpOnly, Secure y SameSite apropiado, y protección CSRF en acciones de escritura. Validar el retorno posterior al acceso para aceptar solo rutas internas. Las rutas de detalle deben funcionar al recargar el navegador mediante la configuración del servidor.

La PWA agrega manifest, iconos y modo de visualización independiente. La instalación depende del navegador y del sistema operativo. Probar Android y iOS desde el inicio. Angular documenta su service worker como una utilidad de caché básica mantenida para correcciones de seguridad. Para el piloto basta evaluar caché de archivos estáticos. Mantener las respuestas de autenticación, los datos privados y la disponibilidad fuera de la caché del service worker. Registrar la última actualización en cualquier vista pública retenida.

Las acciones que asignan cupos esperan confirmación del servidor. Deshabilitar el botón durante la petición y usar claves de idempotencia o la unicidad encuentro–usuario para que un reintento no duplique la solicitud. Ante pérdida de respuesta, consultar el estado persistido antes de ofrecer otra acción. La instalación no habilita confirmaciones fuera de línea.

## Actualización de cupos y solicitudes

Para el primer piloto, refrescar al entrar, volver al primer plano y después de cada acción. Consultar cambios cada 15 segundos mientras el listado, la pantalla de solicitudes o el detalle estén visibles, deteniendo consultas cuando quede oculta. Es un intervalo inicial a ajustar con mediciones de carga y demora de decisión.

Si ese intervalo resulta insuficiente, NestJS permite eventos SSE para invalidar vistas y luego recuperar el recurso autorizado. Los eventos solo se emiten tras confirmar la transacción. Al reconectar siempre se relee el estado. La conexión en tiempo real requiere autenticación, control por recurso y una estrategia de difusión si existen varias instancias de backend. Push puede evaluarse después de comprobar soporte y permisos en los dispositivos objetivo.

## Cambios adicionales del modelo y las consultas

Registrar publicado_en, confirmada_en y resuelta_en para medir tiempos de cobertura y decisión. Agregar cierre_manual_en y los datos de costo y vacantes descritos en el modelo lógico. Duplicar un partido crea otro identificador en estado borrador con fechas revisables y sin relaciones de inscripción.

Indexar el listado por estado y fecha, y revisar el plan de consulta para el filtro de comuna mediante lugares. Definir paginación estable por inicio e identificador. La respuesta pública entrega solo los campos necesarios de la tarjeta y el estado calculado de disponibilidad. La capacidad se valida nuevamente dentro de la transacción aunque el listado haya mostrado cupos disponibles.

Mantener auditoría de transiciones para reconstruir ocupación al inicio, bajas y cancelaciones. Vincular las métricas de uso a eventos mínimos sin correos ni teléfonos. Definir retención y acceso antes de instrumentarlas.

## Secuencia de construcción y validación

1. Revisar los requisitos 0.4, los estados y los criterios de aceptación con responsables del piloto.
2. Crear un prototipo móvil del recorrido de jugador y organizador para comprobar pasos y comprensión de los estados.
3. Preparar la migración con el esquema Prisma y SQL actuales, inventariando los datos existentes antes de elegir su transformación.
4. Implementar una sección completa de listado, detalle, acceso, postulación y aceptación.
5. Incorporar asistencia, reportes y PWA. Medir instalación, conectividad, rendimiento y uso real.

La comparación con el esquema del repositorio corresponde a la revisión previa. Antes de ejecutar la migración debe repetirse contra su versión vigente.

## Referencias técnicas

- [Service worker y PWA de Angular](https://angular.dev/ecosystem/service-workers).
- [Instalación de aplicaciones web en MDN](https://developer.mozilla.org/en-US/docs/Web/Progressive_web_apps/Guides/Installing).
- [Eventos SSE en NestJS](https://docs.nestjs.com/techniques/server-sent-events).

## Consulta del listado y acceso por invitación

GET /encuentros acepta fecha local, comuna, límite y cursor. La fecha se convierte a un intervalo de instantes usando la zona horaria del partido. Devolver solo encuentros publicados cuyo inicio y cierre sean posteriores a la hora del servidor, sin cierre manual y con al menos un cupo disponible. Ordenar por inicio_en e id y devolver servidor_en junto a los resultados para interpretar vencimientos.

La respuesta paginada entrega identificador, título, inicio y término, zona, cancha, comuna, aporte y cupos disponibles calculados sobre confirmaciones vigentes. Filtrar disponibilidad antes de paginar. Mantener consultas y conteos agrupados para evitar una consulta adicional por tarjeta. La unicidad y transacciones de confirmación siguen protegiendo la capacidad cuando varios usuarios actúan sobre una tarjeta que ya cambió.

Guardar fecha y comuna en parámetros de la URL del frontend. Al volver del detalle, restaurar posición y refrescar resultados. Al consultar por cursor, eliminar duplicados por id. Un cambio relevante de disponibilidad inicia una recarga desde la primera página conservando los filtros. Las entradas que siguen en pantalla se vencen localmente al alcanzar cierre o inicio, y el servidor vuelve a validar cualquier escritura.

El enlace de invitación utiliza /partidos/:id y referencia el mismo encuentro. Para el piloto es un enlace público compartible con aprobación manual. El identificador del enlace permite consultar y solicitar, mientras que confirmar participantes requiere ser el organizador autenticado. El reenvío de la invitación conserva esas reglas. Si más adelante se requieren partidos privados o invitaciones de incorporación directa, será necesario definir visibilidad, destinatarios, caducidad y revocación antes de introducir tokens.

Al abrir el detalle, GET /encuentros/:id devuelve información pública y estado actual, incluso si está completo o cerró. Para un encuentro cancelado se muestra la cancelación y se ocultan los controles de postulación. Si no existe, se ofrece volver a Jugar. Los datos privados se agregan exclusivamente en consultas autorizadas para organizador y jugadores confirmados.

## Pruebas de aceptación adicionales

- Abrir Jugar sin sesión, filtrar fecha y comuna y descubrir un partido con vacantes.
- Confirmar el último cupo desde otro dispositivo y comprobar que desaparezca del listado en la siguiente actualización exitosa.
- Dar de baja al confirmado antes del cierre y comprobar que el partido reaparezca.
- Alcanzar el horario de cierre con la pantalla abierta y retirar la tarjeta de disponibles.
- Abrir una invitación con y sin sesión, ingresar y regresar al mismo partido.
- Abrir una invitación completa, cancelada o inexistente y mostrar el estado correspondiente sin ofrecer una solicitud inválida.
- Solicitar por invitación y regresar desde el listado para verificar que ambas entradas muestran la misma postulación.
- Probar pérdida de conexión, reintento y paginación durante cambios de disponibilidad, conservando filtros y mostrando la antigüedad de los datos.

Las pruebas de listado cubren RF-03 y RF-13 a RF-14. Las de invitación cubren RF-10 y RF-15, con RF-04 y RF-05 para unicidad y aceptación manual.

## Implementación JP01 sobre la entrega de Yerko

La implementación continúa en entregas/yerko-salepichanga, con PostgreSQL C015 como base y la migración incremental C016_asistencias_historial.sql. La generación del cliente Prisma usa el esquema existente porque C016 agrega funciones y modifica proyecciones sin cambiar las tablas.

El módulo AttendanceModule reutiliza las sesiones persistentes, CSRF, el gateway y la traducción de SQLSTATE existentes. PostgreSQL realiza autorización y escritura mediante funciones SECURITY DEFINER con search_path fijo y permisos mínimos. La auditoría existente incorpora la atribución del actor en asistencias.

| Ruta bajo /api/v1 | Uso |
|---|---|
| PUT /postulaciones/:id/asistencia | Organizador registra PRESENTE o AUSENTE después del término, con encuentro finalizado y confirmación vigente al inicio. |
| GET /encuentros/:id/asistencias | Organizador consulta participantes elegibles y su estado, incluido SIN_VERIFICAR. |
| GET /mis-asistencias | Jugador consulta sus propias asistencias, con paginación. |
| GET /mi-historial | Jugador consulta su resumen de compromiso. |
| GET /encuentros/:id/postulaciones | Integra historial_asistencia agregado para el organizador. |

La base conserva inscripciones.cancelada_en. La proyección de postulación agrega baja con cancelada_en, anticipacion_segundos, mismo_dia y ultimo_momento. El umbral es inicio_en menos cuatro horas, inclusivo, con cancelada_en estrictamente anterior al inicio. La comparación de mismo día usa zona_horaria del encuentro.

historial_asistencia contiene estado, presentes, ausentes, bajas, bajas_ultimas_4_horas y bajas_mismo_dia. La suma de presentes y ausentes excluye asistencias sin verificar y disputadas. Las bajas voluntarias cuentan separadamente y se excluyen cuando se cancela el partido. Ambos indicadores de baja pueden superponerse.

La escritura bloquea sesión y cuenta mediante lock_session, luego encuentro e inscripción. Un reintento del mismo resultado es idempotente. Un resultado contradictorio devuelve conflicto. El propietario recibe una sola entrada de auditoría por registro. No se expone consulta de historial por un usuario arbitrario ni notas privadas en el resumen.

## Verificación y operación de JP01

Ejecutar el arnés database/tests/y02_aislado.ps1 con -JP01 para preparar PostgreSQL temporal C012–C016 y ejecutar las pruebas HTTP y SQL. Los fixtures históricos solo se cargan en ese entorno desechable. El arnés verifica reversión y reaplicación de C016 antes de continuar la regresión histórica.

La migración C016 se aplica explícitamente sobre una base C015 existente después de respaldarla. Un volumen nuevo de Compose incorpora C016 mediante el inicializador. La reversión restaura las funciones y contratos anteriores y conserva los registros de asistencia existentes.


## Implementación JP02 y conexión de la vista

C017_incidentes_replicas.sql agrega replica y replicada_en a reportes y funciones SQL acotadas para creación, réplica y consultas. El módulo IncidentsModule reutiliza sesiones y CSRF. La migración conserva atribución técnica de actor para reportes. Su reversión se bloquea si hay réplicas, para conservar el texto del jugador.

| Ruta bajo /api/v1 | Uso |
|---|---|
| POST /encuentros/:id/reportes | Organizador registra jugador_id, categoria y descripcion. Exige encuentro finalizado y jugador presente. |
| GET /encuentros/:id/reportes | Organizador consulta los reportes que registró en ese partido. |
| POST /reportes/:id/replica | Jugador involucrado agrega descripcion una sola vez, salvo AGRESION_FISICA. |
| GET /mis-incidentes | Jugador consulta sus reportes recibidos y las réplicas. |
| GET /postulaciones/:id/incidentes | Organizador de esa postulación consulta antecedentes del postulante. |

El listado de postulantes agrega incidentes_reportados. Una réplica no incrementa el recuento. Los textos permanecen privados para los actores autorizados. Las operaciones bloquean sesión y cuenta, luego encuentro y, al replicar, el reporte. Repetir el mismo texto devuelve el resultado guardado.

Angular usa rutas relativas /api/v1, GET /auth/csrf antes de cada escritura y el mecanismo XSRF de HttpClient. El proxy local reenvía /api al backend en 127.0.0.1:3000. AUTH_ORIGIN local es http://127.0.0.1:4200. El formulario de registro incorpora nombres y apellidos, requeridos por el backend. La consulta de sesión usa /usuarios/me.

Para probar C017 junto con las suites anteriores, ejecutar el arnés con -JP02. Los catálogos y datos históricos del arnés son ficticios y se cargan solo en PostgreSQL desechable.
