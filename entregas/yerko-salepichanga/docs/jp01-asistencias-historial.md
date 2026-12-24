# JP01 asistencias e historial de compromiso

El jugador solicita cupo y el organizador acepta. La aceptación es la confirmación que ocupa la plaza. Después de finalizar el encuentro y alcanzar su hora de término, su organizador registra PRESENTE o AUSENTE para inscripciones confirmadas vigentes al inicio.

## Contratos

Todas las rutas llevan el prefijo /api/v1 y requieren sesión. PUT también exige el origen y token CSRF existentes.

| Ruta | Contrato |
|---|---|
| PUT /postulaciones/:id/asistencia | Cuerpo con estado PRESENTE o AUSENTE. Solo el organizador. Devuelve inscripcion_id, encuentro_id, estado y registrada_en. Repetir el resultado es idempotente, cambiarlo devuelve 409. |
| GET /encuentros/:id/asistencias?offset=0 | Solo el organizador. Hasta 50 participantes elegibles, con nombre público y SIN_VERIFICAR cuando no existe resultado. |
| GET /mis-asistencias?offset=0 | Asistencias propias, paginadas. |
| GET /mi-historial | Resumen propio con estado SIN_HISTORIAL o CON_HISTORIAL y los recuentos descritos abajo. |
| GET /encuentros/:id/postulaciones | Para su organizador. historial_asistencia pasa de PENDIENTE_INTEGRACION a un resumen real. |

historial_asistencia incluye presentes, ausentes, bajas, bajas_ultimas_4_horas y bajas_mismo_dia. Las dos categorías de bajas pueden superponerse. Las cancelaciones del partido se excluyen. Los resultados sin verificar o en revisión se excluyen de presencias y ausencias.

La proyección de cada postulación agrega baja, nula si no corresponde. Incluye cancelada_en, anticipacion_segundos, mismo_dia y ultimo_momento. El umbral de último momento incluye exactamente cuatro horas y exige baja anterior al inicio. Mismo día usa la zona horaria del encuentro. Los indicadores informan conductas sin calcular sanciones o puntajes.

## Persistencia y autorización

C016 agrega funciones acotadas a sp_enc, reemplaza la proyección y listado de postulaciones y amplía la atribución del actor de auditoría a asistencias. Mantiene las tablas y sus restricciones existentes. La escritura bloquea sesión, cuenta, encuentro e inscripción, en ese orden, y reutiliza confirmar vigencia, el trigger temporal y la auditoría existentes.

La aplicación usa el gateway y no recibe acceso general a las tablas o a la función de resumen de otro usuario. El resumen de un postulante solo se obtiene a través del listado de su organizador. La respuesta excluye contactos, observaciones privadas y detalles de moderación.

## Preparación y migración

En un volumen nuevo, docker/30-c015.sh instala C013–C016 después de C012. En una base C015 existente, respaldar y ejecutar database/migrations/C016_asistencias_historial.sql con psql y ON_ERROR_STOP. La reversión está en database/rollback/C016_asistencias_historial.sql y restaura los contratos C015 conservando registros.

Los clientes nuevos que utilicen las claves baja y los recuentos de historial requieren C016. La aplicación traduce la ausencia de funciones de migración a servicio no disponible.

## Verificación

Ejecutar npm run typecheck, npm run build, npm run lint y npm test. Para PostgreSQL y HTTP, ejecutar pwsh -NoProfile -File database/tests/y02_aislado.ps1 -JP01.

El arnés crea PostgreSQL temporal, aplica C012–C016, carga los catálogos ficticios de prueba y habilita una conexión administrativa exclusivamente para preparar fixtures históricos. Las operaciones HTTP usan el gateway con todos los triggers habilitados. Al terminar verifica reversión y reaplicación de C016, esquema y conservación de datos, y completa las verificaciones históricas C012–C015.

La suite JP01 cubre presencia, ausencia, datos sin verificar o en disputa, autorización, CSRF, unicidad, resultado contradictorio, simultaneidad, rollback, auditoría, aislamiento de conexiones, revocación, umbral exacto de cuatro horas y cambio de día en America/Santiago.

Las solicitudes de revisión y la corrección de un resultado se abordarán en una etapa posterior. Reprogramaciones y reconfirmaciones permanecen fuera del alcance de este módulo.
