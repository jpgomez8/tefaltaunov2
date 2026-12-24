# SalePichanga | Requerimientos del piloto

**Versión 0.5 · Borrador para revisión**

## Objetivo y alcance

Permitir que quien ya tiene un partido de futbolito armado cubra uno o más cupos vacantes. La pantalla principal Jugar muestra un listado actualizado de partidos que requieren jugadores. El piloto abarca publicar, descubrir una convocatoria en el listado o abrirla mediante un enlace de invitación, postular, aceptar y registrar el resultado de asistencia. La coordinación y el pago se realizan por fuera de la plataforma. La primera versión incluye reportes básicos de incidentes. Comunidades, torneos, chat, pagos integrados, reservas de canchas y recomendación automática quedan para etapas posteriores.

En las 48 respuestas finales, 33 personas solo se suman por invitación, 13 alternan ambos roles y 2 principalmente organizan. Buscar reemplazo es tedioso o muy difícil para 44 de 48. La disposición a sumar desconocidos es moderada para 23, alta para 22 y baja para 3. El historial de asistencia recibió 33 menciones y las evaluaciones, 31.

Se propone una web móvil instalable como PWA, con prioridad al recorrido del jugador y publicación breve para el organizador. La encuesta respalda la distribución de roles. La rapidez de interacción y la instalación son hipótesis para comprobar en pruebas de uso. El análisis completo está en [Análisis de 48 respuestas](SalePichanga%20-%20Análisis%20de%2048%20respuestas.md).

## Actores

- **Organizador.** Usuario que publica y gestiona su propio partido. Puede postular en partidos organizados por otras personas.
- **Jugador.** Usuario que se postula a un cupo y consulta el resultado de su postulación.
- **Moderador del piloto.** Responsable designado para revisar reportes. Puede operar con una herramienta interna.

## Requisitos y criterios de aceptación

| ID | Requisito | Criterio de aceptación |
|---|---|---|
| RF-01 | Registro e ingreso con el acceso existente. Las operaciones de escritura requieren sesión válida. | Una solicitud sin sesión no puede publicar, postular ni modificar asistencia. |
| RF-02 | Publicar un partido indicando fecha y hora de inicio y término, comuna, cancha, cantidad de vacantes y aporte individual en CLP. La convocatoria cierra a la hora de inicio por defecto. El organizador puede indicar una hora de cierre anterior. | Un partido con 10 plazas totales y 2 vacantes permite cubrir hasta 2 cupos mediante la app. Se rechazan fechas en el pasado, horarios invertidos, costos negativos y cero vacantes. |
| RF-03 | Mostrar en Jugar un listado público de convocatorias vigentes, ordenado por inicio más próximo, con filtros por fecha y comuna. Cada tarjeta muestra horario, comuna, cancha, costo y cantidad de jugadores que faltan. El detalle privado de acceso se muestra a jugadores confirmados. | Una convocatoria cancelada, cerrada, iniciada o sin vacantes no aparece entre las disponibles. El teléfono, correo y las instrucciones privadas no se incluyen en la respuesta del listado. |
| RF-04 | Postular una vez por partido. El jugador puede consultar el estado y retirar una solicitud pendiente. | Repetir la solicitud no genera filas duplicadas. Si el cierre se alcanzó antes de guardar, la postulación se rechaza. |
| RF-05 | El organizador revisa postulantes y puede aceptar o rechazar mientras la convocatoria siga abierta. Antes de decidir puede ver el nombre público, las presencias, las ausencias, las bajas totales y las bajas de último momento. | Con un cupo restante, dos aceptaciones simultáneas producen una sola confirmación. Otro usuario no puede resolver solicitudes de ese partido. Un jugador sin historial aparece como «Sin historial». |
| RF-06 | El jugador confirmado puede cancelar antes del inicio. El organizador puede cerrar la convocatoria o cancelar el partido. Si se libera un cupo antes del cierre y la convocatoria sigue abierta, vuelve a estar disponible. | La baja de un confirmado libera exactamente un cupo. Cancelar el partido invalida solicitudes pendientes y confirmaciones, sin generar ausencias. Las pendientes al cierre quedan vencidas. |
| RF-07 | Al terminar el partido, el organizador registra presente o ausente para confirmados vigentes. El jugador consulta su propio registro y su historial. Las solicitudes de revisión y las correcciones se incorporarán en una etapa posterior. | Un jugador rechazado, retirado o dado de baja antes del inicio no puede registrarse como ausente. Un registro sin verificar queda fuera de los resultados de asistencia. Repetir el mismo registro conserva el resultado existente y un único evento de auditoría. Cambiar un resultado definitivo requiere la futura función de corrección. |
| RF-08 | Solo el organizador registra incidentes de su partido, asociados a jugadores presentes. El propio jugador consulta su historial y puede agregar una réplica en incidentes distintos de agresión física. | El reporte y su réplica son visibles para el jugador involucrado, su organizador y el organizador que evalúa una postulación de ese jugador. El recuento de incidentes reportados informa antecedentes y no genera sanciones automáticas. |
| RF-09 | Cada usuario puede consultar en la app el estado actualizado de sus partidos y postulaciones. | Al volver a la pantalla después de una aceptación o cancelación, el usuario ve el estado persistido. El piloto no depende de correos ni notificaciones push. |

## Decisiones propuestas para el piloto

- Mantener una convocatoria por partido y una postulación por jugador. Una solicitud retirada o rechazada es terminal para ese partido.
- El costo se informa en pesos chilenos, incluido cero para partidos gratuitos. El organizador acepta manualmente y puede cerrar antes de completar los cupos.
- La primera señal de confianza será el número de presencias y ausencias resueltas. La verificación de identidad y las evaluaciones públicas quedan para una etapa posterior. Un correo registrado por sí solo no acredita identidad.
- Para desarrollo y pruebas se utilizarán actividad, comuna y canchas ficticias claramente identificadas. La carga de recintos reales y las solicitudes de revisión se abordarán en una etapa posterior.

## Cómo evaluar el piloto

Medir vacantes publicadas, proporción ocupada al inicio, minutos desde publicación hasta confirmación de cada cupo, asistencia entre confirmaciones con asistencia resuelta y organizadores que vuelven a publicar. Mostrar también cuántas asistencias quedaron sin resolución para interpretar la tasa. Acordar metas después de medir los primeros partidos.

El [diseño técnico y de datos](SalePichanga%20-%20Diseño%20técnico%20y%20de%20datos.md) traduce estos requisitos a estados, permisos y restricciones.

## Experiencia móvil y requisitos de calidad

| ID | Requisito | Criterio de aceptación |
|---|---|---|
| RF-10 | El organizador puede compartir un enlace de invitación que abre el mismo detalle del partido disponible en el listado. El visitante consulta la información pública antes de ingresar. | Tras iniciar sesión o registrarse, se vuelve al mismo partido con el contexto conservado. Si ya cerró, está completo o fue cancelado, se informa su estado actual y se ofrece volver al listado. |
| RF-11 | Ofrecer un botón principal «Solicitar cupo» con el aporte y horario visibles. | Un usuario con sesión puede enviar la postulación desde el detalle abierto por el listado o la invitación. Ambas entradas usan el mismo proceso. Se muestra «Solicitud pendiente» solo después de persistirla. La confirmación requiere decisión del organizador. |
| RF-12 | Usar Jugar como entrada principal, con Mis partidos y Perfil en la navegación y acceso visible a Organizar. El organizador puede compartir un enlace y duplicar datos de un partido anterior. | Duplicar abre un borrador para revisar fecha, horario, costo y cupos. No copia jugadores ni confirmaciones. |
| RNF-01 | Interfaz adaptada a celular y escritorio, con botones táctiles, etiquetas accesibles y estados de carga, vacío y error. | Recorrido completo en Chrome Android y Safari iOS, navegación con teclado y lector de pantalla, sin desplazamiento horizontal a 360 px. |
| RNF-02 | Instalar como PWA cuando el navegador lo admita y seguir operando por URL. | Manifest, iconos, HTTPS y navegación directa funcionan en el despliegue. Las instrucciones de instalación corresponden al navegador probado. |
| RNF-03 | Objetivos iniciales de rendimiento. | Medir LCP ≤ 2,5 s e INP ≤ 200 ms en el percentil 75 de sesiones móviles con volumen suficiente. Mientras tanto, registrar pruebas de laboratorio con dispositivo, red y muestra definidos. |
| RNF-04 | Gestionar conectividad y cambios de disponibilidad. | Sin conexión se informa el estado. Una postulación o aceptación pendiente de respuesta aparece en curso y se reconcilia al reconectar. Los cupos se revalidan en el servidor antes de guardar. |

## Validación del recorrido

Probar con jugadores y organizadores en celulares. Observar si logran encontrar un partido, solicitar cupo y entender la diferencia entre pendiente y confirmado. Medir tiempos, errores y repetición del organizador. La mayoría de jugadores necesita una oferta local suficiente para volver a usar la aplicación.

## Listado de partidos e invitaciones

Jugar es la pantalla inicial para visitantes y jugadores. Cada tarjeta comunica fecha, hora, cancha, comuna, aporte por persona y «Faltan N jugadores». El jugador abre el detalle y solicita cupo con las mismas reglas de aceptación manual, tanto desde el listado como desde una invitación. El enlace compartido dirige a una convocatoria pública y puede reenviarse. Los datos privados de coordinación siguen reservados a participantes confirmados.

La disponibilidad en vivo representa los cupos vigentes según el servidor. Las solicitudes pendientes todavía no ocupan plazas. La confirmación de un jugador reduce las vacantes visibles. Si el último cupo se ocupa, el partido sale del listado disponible y sigue accesible desde Mis partidos o su enlace con estado «Completo». Si se libera un cupo antes del cierre, reaparece respetando los filtros activos.

| ID | Requisito | Criterio de aceptación |
|---|---|---|
| RF-13 | Actualizar el listado mientras la pantalla está visible y al recuperar el foco. | Se consulta como máximo cada 15 segundos durante el piloto. Una actualización exitosa retira partidos completos, cerrados, cancelados o iniciados y muestra los que recuperaron vacantes. |
| RF-14 | Conservar filtros y posición al volver del detalle, y ofrecer estados de vacío o fallo. | Una búsqueda sin coincidencias permite modificar fecha o comuna. Un error muestra el último instante de actualización y la opción de reintentar. Los datos antiguos se identifican como pendientes de actualizar. |
| RF-15 | Compartir la invitación del partido desde Organizar. | El enlace abre el partido correcto en navegador o PWA según el dispositivo. Tras ingresar se conserva el destino. Un usuario que ya postuló ve su estado existente y no crea otra solicitud. |

La ventana inicial de consulta propuesta es hoy, en la comuna elegida. El usuario puede seleccionar otra fecha. El orden usa hora de inicio e identificador como desempate. Las fechas y horarios se muestran en la zona del partido. El listado también se actualiza al alcanzar el inicio o cierre de una tarjeta, sin esperar una nueva acción del usuario.

Para validar el producto, probar por separado descubrir un partido desde Jugar y abrirlo por invitación, y medir la conversión a postulación por cada entrada. La vista principal debe seguir siendo útil cuando el jugador llega sin un enlace.

## Historial de compromiso acordado para JP01

| ID | Requisito | Criterio de aceptación |
|---|---|---|
| RF-16 | Registrar la fecha de baja y calcular su anticipación al inicio. | Es de último momento cuando faltan cuatro horas o menos y el partido todavía no comenzó. Exactamente cuatro horas cuenta. A partir del inicio la baja ya no está permitida. |
| RF-17 | Mostrar el historial agregado al organizador que revisa postulantes y al propio jugador. | Incluye presencias, ausencias, bajas totales, bajas de último momento y bajas el mismo día en la zona horaria del partido. Un usuario ajeno no puede consultar ese historial por identificador arbitrario. |
| RF-18 | Separar bajas de ausencias para interpretar el compromiso. | Una baja previa al inicio libera el cupo y no se convierte en ausencia. Una cancelación del encuentro no aporta ausencias ni penaliza el historial de bajas. Las categorías de baja del mismo día y de último momento pueden coincidir. |

El indicador informa hechos y recuentos, sin aplicar puntajes ni sanciones automáticas. Un jugador nuevo aparece como Sin historial. Una solicitud pendiente no ocupa cupo. La aceptación del organizador es la confirmación definitiva de participación. Reprogramaciones y reconfirmaciones quedan para después.


## JP02 incidentes y réplica

Solo el organizador puede registrar un incidente de un encuentro finalizado, sobre un jugador con asistencia PRESENTE. Esta condición permite asociarlo a participación efectiva. Se utiliza una categoría y una descripción de hasta 2000 caracteres. La creación idéntica es idempotente.

El jugador involucrado puede agregar una sola réplica de hasta 2000 caracteres. Se conserva junto al relato original. La categoría AGRESION_FISICA representa violencia física y no admite réplica. Las otras categorías, incluida agresión verbal, sí la admiten. Ambas versiones son relatos de sus autores.

El organizador que consulta postulantes ve incidentes_reportados y puede acceder al historial del postulante. La interfaz debe mostrar el indicador solo cuando el recuento sea mayor que cero. El jugador consulta sus propios incidentes. No se calcula un puntaje de conducta ni una sanción. La auditoría técnica funciona internamente sin agregar pasos al flujo.
