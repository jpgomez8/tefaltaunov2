# SalePichanga Database

Versión candidata local **v1.0.0-rc.1** para PostgreSQL 18, con línea base C012. La Etapa L la aprobó con observaciones para la integración restringida. La liberación definitiva está sujeta a las condiciones del dictamen.

| Tarea | Documento o archivo |
|---|---|
| Instalar, actualizar o revertir | [Guía de instalación y migraciones](database/docs/instalacion_y_migraciones.md) |
| Respaldar, restaurar o responder a una pérdida | [Plan de recuperación](database/docs/respaldo_y_recuperacion.md) |
| Operar, mantener y atender incidentes | [Manual operativo](database/docs/manual_operativo.md) |
| Comprender el modelo | [Diccionario](database/docs/diccionario_c012.json), [diagrama Mermaid](database/docs/modelo_c012.mmd) y [funciones y triggers](database/docs/funciones_y_triggers_c012.json) |
| Revisar integración y permisos | [Contrato PostgreSQL](database/docs/contrato_integracion_postgresql.json) y [reglas de negocio](database/docs/reglas_etapa_b.csv) |
| Ejecutar y revisar pruebas | [Ejecución y reintentos](database/docs/ejecucion_y_reintentos_fgh.json), [cierre F–H](database/docs/cierre_prompt_04.json) e [informe de rendimiento](database/docs/informe_rendimiento_fgh.json) |
| Verificar la candidata | [Manifiesto de versión](database/releases/v1.0.0-rc.1.json), [SHA-256](database/releases/v1.0.0-rc.1.sha256) y [CHANGELOG](CHANGELOG.md) |
| Consultar el dictamen final | [Auditoría de la Etapa L](database/docs/auditoria_final_etapa_l.json) |

La aplicación actualmente dispone de la consulta de cupos publicados. Las escrituras de negocio permanecen restringidas hasta comprobar identidad, autorización y atribución mediante el contrato de integración. Los respaldos completos y la evidencia con huellas se guardan en un directorio privado externo.
