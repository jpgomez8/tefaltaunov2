# Matriz de trazabilidad Y01

| Requisito | Evidencia | Estado |
| --- | --- | --- |
| Y01.02 Entorno | Docker en 127.0.0.1:5436, contrato auditado, dos documentos v0.3 | Verificación local. Pendiente de cotejar planificación compartida y develop. |
| Y01.03–04 Inicialización | package-lock.json, tsconfig, src, prisma, test, docs, database y Docker | Implementado. |
| Y01.05 Configuración | src/config/environment.ts, src/common/http.ts y src/main.ts | Implementado. |
| Y01.06 Database First | prisma/schema.prisma y Prisma Client generado desde C012 | 12 modelos. |
| Y01.07 Protección | src/database/prisma.service.ts y test/postgres.integration.ts | Consulta de cupos parametrizada y auditoría de ACL sin DDL ni DML. |
| Y01.08 Health | src/modules/health y pruebas HTTP | Endpoint técnico /api/v1/health. |
| Y01.09 Pruebas | test, scripts npm e informe Y01 | Evidencia de ejecución en el informe. |
| Y01.10 Integración | y01-arquitectura.md y contrato auditado | Contratos compartibles. |
| Y01.11 Git | feature/yerko/backend-foundation | Commit local. PR pendiente de repositorio compartido y develop. |
| Piloto RF-01 y F-09 | Identidad, sesión y permisos por entidad | Abierto. Requiere emisor y verificador reales, pruebas de identidad y reutilización del pool. |
| Integración B-N01 | C010 registra roles técnicos; se conserva actor histórico desconocido | Abierto, dependiente de verificar el actor humano con el emisor real. |
| Cupos | public.consultar_cupos_publicados(uuid) | Acceso restringido al contrato vigente. |

